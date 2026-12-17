import Foundation

// UI labels only. Keep protocol names, stored enum values and user messages unchanged.
enum InterfaceLanguage {
    static let key = "oloInterfaceLanguage"
    static func resolved(_ selection: String) -> String {
        if selection == "en" || selection == "zh" { return selection }
        return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") == true ? "zh" : "en"
    }
    static var current: String { resolved(UserDefaults.standard.string(forKey: key) ?? "system") }
    static let table: [String:String] = {
        guard let url = Bundle.main.url(forResource: "Interface", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([String:String].self, from: data) else { return [:] }
        return items
    }()
    static let templates: [(NSRegularExpression,String)] = table.keys.filter { $0.contains("{0}") }
        .sorted { $0.count > $1.count }.compactMap { key in
            var pattern = NSRegularExpression.escapedPattern(for: key)
            for i in 0...3 {
                pattern = pattern.replacingOccurrences(of: NSRegularExpression.escapedPattern(for: "{\(i)}"), with: "(.+?)")
            }
            guard let regex = try? NSRegularExpression(pattern: "^" + pattern + "$"), let value = table[key] else { return nil }
            return (regex,value)
        }

    static func english(_ text: String, depth: Int = 0) -> String {
        if let word = table[text] { return word }
        guard depth < 3, text.range(of: "[一-鿿]", options: .regularExpression) != nil else { return text }
        for (regex, template) in templates {
            guard let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
            var output = template
            for i in 1..<m.numberOfRanges {
                if let r = Range(m.range(at: i), in: text) {
                    output = output.replacingOccurrences(of: "{\(i-1)}", with: english(String(text[r]), depth: depth+1))
                }
            }
            return output
        }
        for prefix in ["上次异常 · ", "当前 · ", "唤醒词 · ", "最近收到事件 · ",
                       "摘要不可用 · ", "提醒未确认 · ", "到点提醒 · ", "测试成功 · ", "配对码 ", "清空", "Olo，"] {
            if text.hasPrefix(prefix), let word = table[prefix] {
                return word + english(String(text.dropFirst(prefix.count)), depth: depth+1)
            }
        }
        if text.contains(" · ") {
            return text.components(separatedBy: " · ").map { english($0,depth:depth+1) }.joined(separator:" · ")
        }
        return text
    }
}

func uiText(_ value: String) -> String {
    InterfaceLanguage.current == "en" ? InterfaceLanguage.english(value) : value
}
