import Foundation
func make(_ host: Bool, _ seed: UInt8) throws -> OloWire {
    let bytes = Data(repeating: seed, count: 32)
    return OloWire(host: host, secret: try OloWire.Secret(rawRepresentation: bytes), nonce: bytes)
}
var hub = try make(true, 1), phone = try make(false, 2)
func emit(_ label: String, _ record: Data) {
    let header = record.count <= 41 || (!hub.verified && record.count == 65) ? Data([UInt8(record.count)]) : Data([0]) + withUnsafeBytes(of: UInt32(record.count).bigEndian) { Data($0) }
    print(label + "=" + (header + record).base64EncodedString())
}
emit("commit", hub.challenge)
let hello = try phone.handshake(hub.challenge)!
emit("hello", hello)
let reveal = try hub.handshake(hello)!
emit("reveal", reveal)
_ = try phone.handshake(reveal)
print("digits=" + hub.code!)
let confirm = try phone.submit(hub.code!)
emit("confirm",confirm)
_ = try hub.handshake(confirm)
let approved = try hub.approve()
emit("approved",approved)
_ = try phone.handshake(approved)
emit("ping",try hub.send(.ping))
emit("pong",try phone.send(.pong))
emit("ready", try phone.send(.pushReady,payload:Data("[\"下雪\",\"countdown.v1\"]".utf8)))
emit("push",try hub.send(.push,payload:Data("{\"id\":\"00000000-0000-0000-0000-000000000001\",\"command\":{\"reaction\":\"下雪\"}}\n".utf8)))
emit("pcm",try phone.send(.streamChat,payload:Data([0,0,1,0])))
