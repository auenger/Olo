import Foundation

// Only named, temporary visuals can cross this boundary.
enum Reaction: String, CaseIterable {
    case happy = "开心", curious = "好奇", surprised = "惊讶", wink = "眨单眼", sad = "难过"
    case nod = "点头", wave = "挥手", celebrate = "庆祝", love = "比心"
    case firefly = "萤火虫", stretch = "伸展", blink = "慢眨", peek = "探看", yawn = "哈欠"
    case clear = "晴天", rain = "下雨", snow = "下雪", night = "夜空", wind = "微风"
    case fireworks = "烟花", birthday = "生日", hearts = "爱心"

    #if os(macOS)
    static let guidance = """
    你可以让自己的眼睛播放一个短动画。用户明确要求时或情绪、天气话题很贴切时，在回答最开头加一个标记，如【动效:下雪】。可选值仅有
    \(allCases.map(\.rawValue).joined(separator: "、"))。
    普通问答省略标记。不要解释标记，不要把天气动画当实时天气，不能操作其他设备。
    """

    static func extract(_ raw: String) -> (text: String, cue: Reaction?) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var cue: Reaction?
        while text.hasPrefix("【动效:") || text.hasPrefix("【动效：") {
            guard let end = text.firstIndex(of: "】") else { return ("", nil) }
            let value = text[..<end].dropFirst(4).trimmingCharacters(in: .whitespaces)
            if cue == nil { cue = Reaction(rawValue: value) }
            text = String(text[text.index(after: end)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (text, cue)
    }

    static func requested(in question: String) -> Reaction? {
        guard !["别", "不要", "不用", "取消", "停止", "关闭"].contains(where: question.contains),
              ["播放", "来个", "做个", "表演", "给我看", "让你的眼睛", "切换到", "展示"].contains(where: question.contains)
        else { return nil }
        return allCases.first { question.contains($0.rawValue) }
    }
    #endif
}
