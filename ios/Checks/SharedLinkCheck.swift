import Foundation
import Network
import OloCore

// Use the actual Swift Hub and the mobile adapter. No personal credentials or LAN peers.
@main
enum SharedLinkCheck {
    static var server: NWListener!
    static var hub: OloLink!
    static var phone: MobileLink!
    static var saved: KotlinByteArray?
    static var round = 0
    static var approvals = 0
    static let request = PushPacket(id: UUID(), command: PushCommand(text: "测试", speak: true, reaction: "下雪"))
    static let audio = Data("RIFF".utf8) + Data(repeating: 12, count: 131072)
    static let pcm = Data(repeating: 8, count: 480000)

    static func main() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        server = try NWListener(using: params)
        server.newConnectionHandler = { connection in
            hub = OloLink(connection, host: true, resume: saved?.nativeData)
            hub.onApproval = {
                approvals += 1
                precondition(round == 0)
                hub.approve()
            }
            hub.onPayload = { kind, data in
                switch kind {
                case .pushReady:
                    let names = try! JSONDecoder().decode([String].self, from: data)
                    precondition(names.contains("countdown.v1") && names.contains("下雪"))
                    precondition(names.contains("reconnect.v1") == (round == 0))
                    if round == 0 { hub.sendPayload(.remembered, Data()) }
                    hub.testEyes()
                case .streamChat:
                    precondition(data == pcm)
                    hub.sendPayload(.push, request.encode(wave: audio)!)
                case .receipt:
                    let receipt = try! JSONDecoder().decode(PushReceipt.self, from: data)
                    precondition(receipt.id == request.id && receipt.accepted && approvals == 1)
                    precondition(saved != nil)
                    phone.close()
                    hub.close()
                    if round == 0 { round += 1; connect() }
                    else {
                        print("PASS: Swift Hub ↔ KMP phone, PIN, remembered key, reconnect, eyes, PCM, WAV and receipt")
                        exit(0)
                    }
                default: fatalError("Unexpected payload")
                }
            }
            hub.start()
        }
        server.stateUpdateHandler = { state in if case .ready = state { connect() } }
        server.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { fatalError("Timed out") }
        dispatchMain()
    }

    static func connect() {
        let connection = NWConnection(host: "127.0.0.1", port: server.port!, using: .tcp)
        phone = MobileLink(connection, resume: saved, names: ["下雪"])
        phone.onCode = {
            precondition(round == 0)
            phone.submit(hub.code!)
        }
        phone.onRemember = { key in
            precondition(key == hub.credential)
            let policy = Reconnect()
            policy.remember(secret: key.coreBytes, crypto: AppleLinkCrypto())
            precondition(policy.inspect(name: OloLAN.resumeName(key), busy: false) == .resume)
            saved = policy.credential
        }
        phone.onEyes = { phone.sendPayload(.stream, pcm) }
        phone.onPayload = { kind, data in
            precondition(kind == .push)
            let push = try! PhonePush.companion.decode(data: data.coreBytes)
            precondition(push.wave?.nativeData == audio && push.text == "测试" && push.speak)
            phone.sendPayload(.receipt, push.receipt(accepted: true, message: "已接收").nativeData)
        }
        phone.start()
    }
}
