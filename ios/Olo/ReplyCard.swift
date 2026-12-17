import SwiftUI

struct ReplyCard: View {
    let question: String
    let answer: String
    let latency: String
    @Binding var expanded: Bool

    var body: some View {
        Group {
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(uiText("本次对话")).font(.headline)
                        Spacer()
                        Button { expanded = false } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }.accessibilityLabel(uiText("收起对话"))
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            messages
                            if !latency.isEmpty { Text(uiText(latency)).font(.caption).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                    }
                }
                .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 8)
                .background(Color.black.opacity(0.96), in: RoundedRectangle(cornerRadius: 20))
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.2)) }
            } else {
                Button { expanded = true } label: {
                    VStack(alignment: .leading, spacing: 5) { messages }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
                }
                .opacity(0.46)
                .accessibilityHint(uiText("展开本次完整对话"))
            }
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
        .multilineTextAlignment(.leading)
        .privacySensitive()
    }

    @ViewBuilder private var messages: some View {
        if !question.isEmpty { message("你", question, lines: 1) }
        if !answer.isEmpty { message("小欧", answer, lines: 2) }
    }

    @ViewBuilder private func message(_ name: String, _ text: String, lines: Int) -> some View {
        let tint = name == "你" ? Color.white.opacity(0.8) : Color(red: 0.79, green: 0.87, blue: 0.47)
        if expanded {
            VStack(alignment: .leading, spacing: 4) {
                Text(uiText(name)).font(.caption.bold()).foregroundStyle(tint)
                Text(text).font(.body).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(uiText(name)).fontWeight(.semibold).foregroundStyle(tint).fixedSize()
                Text(text.prefix(160).replacingOccurrences(of: "\n", with: " "))
                    .foregroundStyle(.white).lineLimit(lines)
            }
            .font(.system(size: 11))
        }
    }
}
