import Foundation

enum LocalIntent: Equatable {
    case clock, calendar, eyes(String)

    static func match(_ text: String) -> Self? {
        let question = text.filter { !$0.isPunctuation && !$0.isWhitespace }
        switch question {
        case "几点了", "现在几点", "现在几点了", "现在是什么时间", "现在时间": return .clock
        case "今天几号", "今天星期几", "今天是星期几", "今天几月几号", "今天是几月几号": return .calendar
        default:
            for name in ["开心", "惊讶", "好奇", "难过", "眨单眼"] {
                if ["切换到" + name, "做个" + name + "的表情", name + "表情", "切换到" + name + "表情"].contains(question) {
                    return .eyes(name)
                }
            }
            return nil
        }
    }

    var reply: String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "zh_CN")
        switch self {
        case .clock: format.dateFormat = "现在是HH点mm分"
        case .calendar: format.dateFormat = "今天是M月d日，EEEE"
        case .eyes(let name): return "好呀，换成" + name + "的表情。"
        }
        return format.string(from: Date())
    }
}
