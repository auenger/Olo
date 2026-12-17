import Foundation

// Keep display text intact. Speak a short, self-contained lead without a second model request.
enum SpeechPlan {
    static let guidance = "你是桌面伙伴小欧（Olo）。用自然中文直接回答，第一句只说结论，8 至 15 字后用中文句号断句。每句话单独成句，避免长串逗号。通常只需一两句，共 45 字以内。需要详细说明时先给口语摘要，另起一段写细节。不要寒暄、表情符号或 Markdown。"

    static func segments(_ original: String, final: Bool = true) -> [String] {
        let fallback = final ? ["请看屏幕上的详细回答。"] : []
        if !final && original.contains("```") { return [] }
        let clean = original
            .replacingOccurrences(of: "(?s)```.*?(```|$)", with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"https?://[^\s，。！？]+"#, with: "链接", options: .regularExpression)
            .replacingOccurrences(of: #"[*#`~>]+"#, with: "", options: .regularExpression)
            .filter { !$0.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lead = clean.components(separatedBy: "\n\n").first,
              lead.contains(where: { $0.isLetter || $0.isNumber }) else { return fallback }
        let chars = Array(lead)
        var sentences: [String] = []
        var start = 0
        var total = 0
        for (i, char) in chars.enumerated() {
            let last = i + 1 == chars.count
            let period = char == "." && (last ? final : chars[i+1].isWhitespace)
            guard "。！？!?；;\n".contains(char) || period || (last && final) else { continue }
            let part = String(chars[start...i]).trimmingCharacters(in: .whitespacesAndNewlines)
            start = i + 1
            guard part.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            if total + part.count > 60 { break }
            total += part.count
            // Decide at a sentence boundary, independent of any future deltas.
            let letters = Array(part)
            var offset = 0
            let minLead = sentences.isEmpty && letters.count > 15 ? 4 : 8
            for j in letters.indices where sentences.count < 2 && j - offset >= (offset == 0 ? minLead : 8) && letters.count - j > 4 {
                if "，,".contains(letters[j]) && !(letters[j-1].isNumber && letters[j+1].isNumber) {
                    sentences.append(String(letters[offset...j]))
                    offset = j + 1
                }
            }
            sentences.append(String(letters[offset...]))
            if sentences.count == 3 { break }
        }
        return sentences.isEmpty ? fallback : sentences
    }
}
