import Foundation
#if os(iOS)
import OloCore
#else
import CryptoKit
#endif
import Network
import dnssd

enum OloLAN {
    #if !os(iOS)
    static let resumeCapability = "reconnect.v1"
    static let resumePrefix = "Olo-R-"
    static func resumeName(_ credential: Data) -> String {
        let hash = SHA256.hash(data: Data("OloLink2/discovery".utf8) + credential)
        return resumePrefix + hash.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
    #endif
    static let service = "_ololink._tcp"
    static var parameters: NWParameters {
        let p = NWParameters.tcp
        p.prohibitedInterfaceTypes = [.cellular, .other]
        p.preferNoProxies = true
        // Inbound local-link enforcement is on the listener. Limit TCP to one hop too.
        (p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.hopLimit = 1
        return p
    }
    static func denied(_ error: NWError) -> Bool {
        if case .dns(let code) = error { return code == kDNSServiceErr_PolicyDenied }
        return false
    }
}

#if os(iOS)
enum OloWire {
    typealias Kind = OloCore.Kind
}
#else
// Hub and Swift protocol fixtures. Mobile clients use shared/PhoneSession.
struct OloWire {
    static let maxWave = 2_000_000
    enum Kind: UInt8 {
        case commit = 16, hello, reveal, confirm, approved, ping, pong, eyes, transcribe, chat, transcript, reply, failure, spokenChat, synthesizing, wave
        case streamChat, wavePart, speechTail, stopSpeech, speechEnd, expressiveChat, reaction
        case pushReady, push, receipt, remembered
        var size: Int {
            switch self {
            case .commit, .confirm, .approved: return 33
            case .hello, .reveal: return 65
            default: return 41
            }
        }
    }
    enum Failure: Error { case invalid }
    static func length(_ byte: UInt8) throws -> Int {
        guard [33,41,65].contains(byte) else { throw Failure.invalid }
        return Int(byte)
    }

    typealias Secret = Curve25519.KeyAgreement.PrivateKey
    private enum Phase { case commit, hello, reveal, input, confirm, approval, approved, verified, failed }
    private var phase: Phase
    let host: Bool
    private let secret: Secret
    private let local: Data
    private var commitment = Data()
    private var key: SymmetricKey?
    private let resume: Data?
    private var pairingKey: Data?
    var credential: Data? { verified ? pairingKey : nil }
    var resuming: Bool { resume != nil }
    private(set) var code: String?
    private var sent: UInt64 = 0
    private var received: UInt64 = 0
    var verified: Bool { phase == .verified }
    var needsApproval: Bool { phase == .approval }

    init(host: Bool, resume: Data? = nil, secret: Secret = Secret(), nonce: Data = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }) {
        precondition(nonce.count == 32)
        self.resume = resume
        self.host = host
        self.secret = secret
        local = secret.publicKey.rawRepresentation + nonce
        phase = host ? .hello : .commit
    }
    private func commit(_ value: Data) -> Data {
        Data(SHA256.hash(data: Data("OloLink2/Mac/commit".utf8) + value))
    }
    var challenge: Data { Data([Kind.commit.rawValue]) + commit(local) }
    static func digits(_ value: UInt32) -> String { String(format: "%04u", value % 10000) }

    private mutating func derive(_ peer: Data) throws {
        let remote = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer.prefix(32))
        let shared = try secret.sharedSecretFromKeyAgreement(with: remote)
        let mac = host ? local : peer
        let phone = host ? peer : local
        let salt = Data(SHA256.hash(data: Data("OloLink2/Mac".utf8) + mac + Data("/iOS".utf8) + phone))
        func deriveKey(_ purpose: String) -> SymmetricKey {
            shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt,
                sharedInfo: Data(purpose.utf8), outputByteCount: 32)
        }
        if let resume {
            guard resume.count == 32 else { throw Failure.invalid }
            // Both peers must prove the saved secret against this fresh exchange.
            let context = deriveKey("OloLink2/resume").withUnsafeBytes { Data($0) }
            key = SymmetricKey(data: HMAC<SHA256>.authenticationCode(for: context, using: SymmetricKey(data: resume)))
            return
        }
        pairingKey = deriveKey("OloLink2/pairing").withUnsafeBytes { Data($0) }
        key = deriveKey("OloLink2/frames")
        code = Self.digits(deriveKey("OloLink2/SAS").withUnsafeBytes {
            $0.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        })
    }
    private func signed(_ record: Data, fromHost: Bool) -> Data {
        Data((fromHost ? "OloLink2/Mac" : "OloLink2/iOS").utf8) + record
    }
    private func seal(_ record: Data) throws -> Data {
        guard let key else { throw Failure.invalid }
        return record + Data(HMAC<SHA256>.authenticationCode(for: signed(record, fromHost: host), using: key))
    }
    private func check(_ record: Data) throws {
        guard let key, HMAC<SHA256>.isValidAuthenticationCode(record.suffix(32),
            authenticating: signed(record.dropLast(32), fromHost: !host), using: key)
        else { throw Failure.invalid }
    }
    mutating func handshake(_ record: Data) throws -> Data? {
        guard let byte = record.first, let kind = Kind(rawValue: byte), record.count == kind.size else { throw Failure.invalid }
        let body = Data(record.dropFirst())
        switch (phase, kind) {
        case (.commit, .commit):
            commitment = body
            phase = .reveal
            return Data([Kind.hello.rawValue]) + local
        case (.hello, .hello):
            try derive(body)
            phase = .confirm
            return Data([Kind.reveal.rawValue]) + local
        case (.reveal, .reveal):
            guard commit(body) == commitment else { throw Failure.invalid }
            try derive(body)
            if resuming {
                phase = .approved
                return try seal(Data([Kind.confirm.rawValue]))
            }
            phase = .input
        case (.confirm, .confirm):
            try check(record)
            phase = .approval
        case (.approved, .approved):
            try check(record)
            phase = .verified
        default: throw Failure.invalid
        }
        return nil
    }
    mutating func submit(_ input: String) throws -> Data {
        guard phase == .input else { throw Failure.invalid }
        phase = .failed
        guard input == code else { throw Failure.invalid }
        code = nil
        phase = .approved
        return try seal(Data([Kind.confirm.rawValue]))
    }
    mutating func approve() throws -> Data {
        guard needsApproval else { throw Failure.invalid }
        code = nil
        phase = .verified
        return try seal(Data([Kind.approved.rawValue]))
    }
    private func allowed(_ kind: Kind, fromHost: Bool, bytes: Int) -> Bool {
        switch kind {
        case .ping, .eyes, .remembered: return fromHost && bytes == 0
        case .pong: return !fromHost && bytes == 0
        case .speechEnd: return fromHost && bytes == 1
        case .stopSpeech: return !fromHost && bytes == 1
        case .pushReady: return !fromHost && (1...8192).contains(bytes)
        case .receipt: return !fromHost && (1...1024).contains(bytes)
        case .push: return fromHost && (1...Self.maxWave).contains(bytes)
        case .reaction: return fromHost && (1...32).contains(bytes)
        case .chat, .spokenChat, .streamChat, .expressiveChat, .transcribe: return !fromHost && (2...480000).contains(bytes) && bytes.isMultiple(of: 2)
        case .wave, .wavePart: return fromHost && (44...Self.maxWave).contains(bytes)
        case .reply, .synthesizing, .transcript, .failure, .speechTail: return fromHost && (1...8192).contains(bytes)
        default: return false
        }
    }

    mutating func send(_ kind: Kind, payload: Data = Data()) throws -> Data {
        guard verified, sent < .max, allowed(kind, fromHost: host, bytes: payload.count)
        else { throw Failure.invalid }
        sent += 1
        return try seal(Data([kind.rawValue]) + withUnsafeBytes(of: sent.bigEndian) { Data($0) } + payload)
    }
    mutating func receive(_ record: Data) throws -> Kind {
        guard verified, record.count >= 41, let kind = Kind(rawValue: record[record.startIndex]),
              allowed(kind, fromHost: !host, bytes: record.count - 41),
              received < .max, record.dropFirst().prefix(8).elementsEqual(withUnsafeBytes(of: (received + 1).bigEndian) { Data($0) })
        else { throw Failure.invalid }
        try check(record)
        received += 1
        return kind
    }
}

// All callbacks and state changes run on the main queue.
final class OloLink {
    let connection: NWConnection
    private var wire: OloWire
    private var deadline: DispatchWorkItem?
    private var heartbeat: DispatchWorkItem?
    private var pending = 0
    private var closed = false
    private var startedHandshake = false
    private(set) var online = false
    var onOnline = {}
    var onEyes = {}
    var onRemember: (Data) -> Void = { _ in }
    var credential: Data? { wire.credential }
    var pushNames = Reaction.allCases.map(\.rawValue)
    private var announced = false
    var onPayload: (OloWire.Kind, Data) -> Void = { _, _ in }
    var onEnd = {}

    var onCode = {}
    var onApproval = {}
    var code: String? { wire.code }
    private(set) var reason = "连接中断或对方已取消"
    private var expires: DispatchTime = .distantFuture

    init(_ connection: NWConnection, host: Bool, resume: Data? = nil) {
        self.connection = connection
        wire = OloWire(host: host, resume: resume)
    }

    func submit(_ input: String) {
        guard !closed, DispatchTime.now() < expires else { close("配对已超时"); return }
        do { write(try wire.submit(input)) }
        catch { close("配对码错误，请在 Mac 重新开始配对") }
    }
    func approve() {
        guard !closed, DispatchTime.now() < expires else { close("配对已超时"); return }
        do {
            write(try wire.approve())
            armTimeout()
            ping()
        } catch { close() }
    }

    func start() {
        armTimeout()
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, !self.closed else { return }
            switch state {
            case .ready:
                guard !self.startedHandshake else { return }
                self.startedHandshake = true
                if self.wire.host { self.write(self.wire.challenge) }
                self.read()
            case .waiting(let error), .failed(let error):
                let denied = OloLAN.denied(error) || self.connection.currentPath?.unsatisfiedReason == .localNetworkDenied
                if denied { self.close("请在设置中允许本地网络访问") }
                else if self.startedHandshake { self.close() }
                else { self.close("连接失败，请检查局域网和防火墙") }
            case .cancelled: self.close()
            default: break
            }
        }
        connection.start(queue: .main)
    }

    func close(_ message: String = "连接中断或对方已取消") {
        guard !closed else { return }
        closed = true
        reason = message
        online = false
        deadline?.cancel()
        heartbeat?.cancel()
        connection.cancel()
        onEnd()
    }

    private func armTimeout(_ seconds: Int = 10) {
        deadline?.cancel()
        expires = .now() + .seconds(seconds)
        let item = DispatchWorkItem { [weak self] in self?.close("连接或配对已超时") }
        deadline = item
        DispatchQueue.main.asyncAfter(deadline: expires, execute: item)
    }
    private func ping() {
        guard !closed else { return }
        send(.ping)
        let item = DispatchWorkItem { [weak self] in self?.ping() }
        heartbeat = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: item)
    }
    func testEyes() { if online && wire.host { send(.eyes) } }
    func sendPayload(_ kind: OloWire.Kind, _ data: Data) {
        guard online else { return }
        do { write(try wire.send(kind, payload: data)) } catch { close() }
    }
    private func send(_ kind: OloWire.Kind) {
        do { write(try wire.send(kind)) } catch { close() }
    }
    private func write(_ data: Data) {
        guard !closed, pending < 8 else { close(); return }
        pending += 1
        // Zero introduces a bounded 32-bit length for variable-size records.
        let header = data.count <= 41 || (!wire.verified && data.count == 65)
            ? Data([UInt8(data.count)])
            : Data([0]) + withUnsafeBytes(of: UInt32(data.count).bigEndian) { Data($0) }
        connection.send(content: header + data, completion: .contentProcessed { [weak self] error in
            self?.pending -= 1
            if error != nil { self?.close() }
        })
    }
    private func read(_ size: Int = 1) {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: size, maximumLength: size) { [weak self] data, _, done, error in
            guard let self, !self.closed else { return }
            guard error == nil, let data, data.count == size else { self.close(); return }
            do {
                if size == 1 {
                    if data.first == 0 && self.online { self.read(4) }
                    else { self.read(try OloWire.length(data[data.startIndex])) }
                    return
                }
                if size == 4 {
                    let count = data.reduce(0) { ($0 << 8) | Int($1) }
                    guard (42...(self.wire.host ? 480041 : OloWire.maxWave + 41)).contains(count) else { throw OloWire.Failure.invalid }
                    self.read(count)
                    return
                }
                guard DispatchTime.now() < self.expires else { self.close("连接或配对已超时"); return }
                if !self.wire.verified {
                    if let reply = try self.wire.handshake(data) { self.write(reply) }
                    if self.wire.verified {
                        self.armTimeout()
                        self.markOnline()
                    } else if self.wire.needsApproval {
                        if self.wire.resuming { self.approve() } else { self.onApproval() }
                    } else if self.wire.code != nil {
                        self.armTimeout(90)
                        self.onCode()
                    }
                } else {
                    let kind = try self.wire.receive(data)
                    switch kind {
                    case .ping:
                        self.send(.pong)
                        self.armTimeout()
                        if !self.announced {
                            self.announced = true
                            if let names = try? JSONEncoder().encode(self.pushNames) {
                                self.sendPayload(.pushReady, names)
                            }
                        }
                    case .pong: self.armTimeout(); self.markOnline()
                    case .remembered:
                        if let credential = self.credential { self.onRemember(credential) }
                    case .eyes: self.onEyes()
                    case .chat, .spokenChat, .transcribe, .transcript, .reply, .synthesizing, .wave, .failure,
                         .streamChat, .wavePart, .speechTail, .stopSpeech, .speechEnd, .expressiveChat, .reaction, .pushReady, .push, .receipt:
                        guard self.online else { throw OloWire.Failure.invalid }
                        self.onPayload(kind, Data(data.dropFirst(9).dropLast(32)))
                    default: throw OloWire.Failure.invalid
                    }
                }
                if done { self.close() } else { self.read() }
            } catch { self.close() }
        }
    }
    private func markOnline() {
        guard !online, !closed else { return }
        online = true
        onOnline()
    }
}
#endif
