import Foundation

enum WakePhrase {
    static let standard = "小欧小欧"

    static func normalize(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func matches(_ text: String, phrase: String) -> Bool {
        let target = normalize(phrase)
        guard (2...16).contains(target.count) else { return false }
        let result = normalize(text)
        if target == standard {
            return result.replacingOccurrences(of: "小鸥", with: "小欧")
                .replacingOccurrences(of: "小哦", with: "小欧")
                .replacingOccurrences(of: "小殴", with: "小欧").hasSuffix(target)
        }
        return result.hasSuffix(target)
    }
}

enum FollowUpDelay: Int, CaseIterable {
    case off = 0, short = 5, normal = 8, long = 12
}

// A successful reply can authorize one more turn, never an open-ended recording.
struct ConversationWindow {
    private var pending = false

    mutating func sent(handsFree: Bool, chat: Bool, delay: FollowUpDelay) {
        pending = handsFree && chat && delay != .off
    }

    mutating func cancel() { pending = false }

    mutating func takeNext(finished: Bool, delay: FollowUpDelay) -> Bool {
        defer { pending = false }
        return pending && finished && delay != .off
    }
}

// Decide only after sustained sound. A tap or a breath cannot send a silent turn.
struct UtteranceGate {
    enum Action { case listen, send, cancel }
    private var voiced = 0.0
    private var lastSound = 0.0
    private var start: Double?
    let threshold: Double
    var silenceLimit = 5.0
    var hasSpeech: Bool { voiced >= 0.16 }

    mutating func step(rms: Double, time: Double, duration: Double) -> Action {
        if start == nil { start = time }
        if !hasSpeech && time - lastSound > 0.35 { voiced = 0 }
        if rms > threshold {
            voiced += min(duration, 0.12)
            lastSound = time
        }
        if hasSpeech && time - lastSound > 0.95 { return .send }
        if !hasSpeech && time - (start ?? time) >= silenceLimit { return .cancel }
        return .listen
    }
}
