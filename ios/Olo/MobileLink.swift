import Foundation
import Network
import CryptoKit
import OloCore

extension Data {
    var coreBytes: KotlinByteArray { AppleBytes.shared.fromData(data: self) }
}

extension KotlinByteArray {
    var nativeData: Data { AppleBytes.shared.toData(bytes: self) }
}

// CryptoKit supplies primitives only. Each socket owns a new ephemeral key.
final class AppleLinkCrypto: NSObject, OloCore.Crypto {
    private let secret = Curve25519.KeyAgreement.PrivateKey()
    lazy var hello = (secret.publicKey.rawRepresentation +
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }).coreBytes

    func agree(remote: KotlinByteArray) -> KotlinByteArray {
        guard let peer = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: remote.nativeData),
              let shared = try? secret.sharedSecretFromKeyAgreement(with: peer) else {
            return Data().coreBytes // The shared engine rejects invalid agreements.
        }
        return shared.withUnsafeBytes { Data($0) }.coreBytes
    }

    func hash(bytes: KotlinByteArray) -> KotlinByteArray {
        Data(SHA256.hash(data: bytes.nativeData)).coreBytes
    }

    func mac(key: KotlinByteArray, bytes: KotlinByteArray) -> KotlinByteArray {
        Data(HMAC<SHA256>.authenticationCode(for: bytes.nativeData,
            using: SymmetricKey(data: key.nativeData))).coreBytes
    }

    func equal(a: KotlinByteArray, b: KotlinByteArray) -> Bool {
        let left = a.nativeData, right = b.nativeData
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for (x, y) in zip(left, right) { difference |= x ^ y }
        return difference == 0
    }
}

// NWConnection is confined to the main queue. The shared session owns every
// protocol transition, including length checks, PIN confirmation and heartbeats.
final class MobileLink {
    private let connection: NWConnection
    private let session: PhoneSession
    private var deadline: DispatchWorkItem?
    private var pending = 0
    private var closed = false
    private var started = false
    private(set) var reason = "连接中断或对方已取消"
    var onCode = {}
    var onOnline = {}
    var onEyes = {}
    var onEnd = {}
    var onRemember: (Data) -> Void = { _ in }
    var onPayload: (OloCore.Kind, Data) -> Void = { _, _ in }

    init(_ connection: NWConnection, resume: KotlinByteArray?, names: [String]) {
        self.connection = connection
        session = PhoneSession(crypto: AppleLinkCrypto(), resume: resume, names: names)
    }

    func start() {
        armTimeout()
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, !self.closed else { return }
            switch state {
            case .ready:
                guard !self.started else { return }
                self.started = true
                self.read()
            case .waiting(let error), .failed(let error):
                if OloLAN.denied(error) || self.connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
                    self.close("请在设置中允许本地网络访问")
                } else { self.close("连接失败，请检查局域网和防火墙") }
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
        deadline?.cancel()
        connection.cancel()
        onEnd()
    }

    private func armTimeout() {
        deadline?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.close("连接或配对已超时") }
        deadline = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(Int(session.timeoutSeconds)), execute: item)
    }

    func submit(_ input: String) {
        guard !closed else { return }
        do {
            write(try session.submit(digits: input))
            armTimeout()
            read()
        } catch { close("配对码错误，请在 Mac 重新开始配对") }
    }

    func sendPayload(_ kind: OloCore.Kind, _ data: Data) {
        guard !closed else { return }
        do { write(try session.send(kind: kind, data: data.coreBytes)) }
        catch { close() }
    }

    private func write(_ bytes: KotlinByteArray) {
        guard !closed, pending < 8 else { close(); return }
        pending += 1
        connection.send(content: bytes.nativeData, completion: .contentProcessed { [weak self] error in
            self?.pending -= 1
            if error != nil { self?.close() }
        })
    }

    private func read(_ count: Int = 1) {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, done, error in
            guard let self, !self.closed else { return }
            guard error == nil, let data, data.count == count else { self.close(); return }
            do {
                if count == 1 {
                    self.read(Int(try self.session.readSize(prefix: Int32(data[data.startIndex]))))
                    return
                }
                if count == 4 {
                    let length = data.reduce(Int32(0)) { ($0 << 8) | Int32($1) }
                    self.read(Int(try self.session.extendedSize(length: length)))
                    return
                }
                let step = try self.session.accept(record: data.coreBytes)
                self.armTimeout()
                if let bytes = step.outbound { self.write(bytes) }
                if step.needsCode { self.onCode(); return }
                if step.connected { self.onOnline() }
                if let key = step.credential { self.onRemember(key.nativeData) }
                if let kind = step.kind, let payload = step.payload {
                    if kind == .eyes { self.onEyes() }
                    else { self.onPayload(kind, payload.nativeData) }
                }
                if done { self.close() } else { self.read() }
            } catch { self.close() }
        }
    }
}
