import Foundation

struct PushCommand: Codable {
    var text: String?
    var speak: Bool?
    var reaction: String?
    var countdownSeconds: Int?
    static let timerCapability = "countdown.v1"

    var message: String { (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    var spoken: Bool { speak == true }
    var cue: Reaction? { reaction.flatMap(Reaction.init(rawValue:)) }

    var error: String? {
        if let seconds = countdownSeconds {
            guard (0...86400).contains(seconds), reaction == nil, message.isEmpty, !spoken else {
                return "倒计时请单独发送，支持 1 到 86400 秒，0 表示取消"
            }
            return nil
        }
        if let reaction, reaction.isEmpty || reaction.utf8.count > 96 { return "动效名称无效" }
        if message.isEmpty && (spoken || reaction == nil) { return "请填写消息或选择动效，语音需要文字" }
        if message.count > (spoken ? 100 : 1000) || message.utf8.count > 6000 {
            return spoken ? "语音限 100 字" : "文字限 1000 字或 6000 字节"
        }
        return nil
    }
}

#if !os(iOS)
// One authenticated record keeps a notification and its optional WAV atomic.
struct PushPacket: Codable {
    let id: UUID
    let command: PushCommand

    func encode(wave: Data?) -> Data? {
        guard var bytes = try? JSONEncoder().encode(self), bytes.count <= 16384 else { return nil }
        bytes.append(10)
        if let wave { bytes.append(wave) }
        return bytes.count <= OloWire.maxWave ? bytes : nil
    }

    static func decode(_ bytes: Data) -> (PushPacket, Data?)? {
        guard let split = bytes.prefix(16385).firstIndex(of: 10),
              let packet = try? JSONDecoder().decode(Self.self, from: bytes[..<split]),
              packet.command.error == nil else { return nil }
        let audio = bytes[bytes.index(after: split)...]
        guard audio.isEmpty || (packet.command.spoken && audio.count >= 44 && audio.starts(with: "RIFF".utf8)) else { return nil }
        return (packet, audio.isEmpty ? nil : Data(audio))
    }
}

struct PushReceipt: Codable {
    let id: UUID
    let accepted: Bool
    let message: String
}

#endif

// Both endpoints run locally after the receipt. No per-second network traffic.
struct OloCountdown {
    let duration: Int
    let deadline: TimeInterval

    init?(_ seconds: Int, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard (1...86400).contains(seconds) else { return nil }
        duration = seconds
        deadline = now + Double(seconds)
    }

    func remaining(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Int {
        max(0, min(duration, Int(ceil(deadline - now))))
    }

    static func label(_ seconds: Int) -> String {
        let minutes = (seconds / 60) % 60
        let suffix = String(format: "%02d:%02d", minutes, seconds % 60)
        return seconds >= 3600 ? "\(seconds / 3600):" + suffix : suffix
    }
}
