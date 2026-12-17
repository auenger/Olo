import SwiftUI

struct PairingCode: Equatable {
    private(set) var digits = ""
    var complete: Bool { digits.count == 4 }

    mutating func append(_ digit: Int) {
        guard (0...9).contains(digit), !complete else { return }
        digits.append(String(digit))
    }

    mutating func delete() {
        if !digits.isEmpty { digits.removeLast() }
    }
}

struct PairingPad: View {
    @Binding var code: PairingCode
    let device: String
    let submit: () -> Void
    let cancel: () -> Void
    @State private var reveal = false

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Label(device, systemImage: "desktopcomputer")
                    .font(.subheadline.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                HStack {
                    Text(uiText("输入配对码")).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Button { reveal.toggle() } label: {
                        Image(systemName: reveal ? "eye.slash" : "eye")
                            .frame(width: 40, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityLabel(uiText(reveal ? "隐藏配对码" : "显示配对码"))
                }
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { i in
                        let filled = i < code.digits.count
                        let active = i == code.digits.count
                        Text(uiText(filled ? (reveal ? String(Array(code.digits)[i]) : "●") : ""))
                            .font(.system(size: reveal ? 22 : 12, weight: .medium, design: .rounded))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                            .overlay {
                                if active { RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 1.5) }
                            }
                    }
                }
                .privacySensitive()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(uiText("已输入 \(code.digits.count) 位，共 4 位"))
                Text(uiText("输入 Mac 上的 4 位数字，保留开头的 0。"))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(uiText("取消配对"), role: .destructive, action: cancel).frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NumberPad(code: $code, submit: submit)
                .frame(maxWidth: .infinity)
        }
    }
}

struct NumberPad: View {
    @Binding var code: PairingCode
    let submit: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(1...3, id: \.self) { col in digit(row * 3 + col) }
                }
            }
            HStack(spacing: 8) {
                Button { code.delete() } label: { Image(systemName: "delete.left") }
                    .buttonStyle(KeyStyle()).disabled(code.digits.isEmpty)
                    .accessibilityLabel(uiText("删除上一位"))
                digit(0)
                Button { if code.complete { submit() } } label: {
                    Text(uiText("确认")).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                }.buttonStyle(KeyStyle(confirm: true)).disabled(!code.complete)
            }
        }
    }

    private func digit(_ value: Int) -> some View {
        Button { code.append(value) } label: {
            Text(String(value)).font(.system(size: 22, weight: .medium, design: .rounded))
        }
        .buttonStyle(KeyStyle()).disabled(code.complete)
        .accessibilityIdentifier("pair.digit.\(value)")
    }

    private struct KeyStyle: ButtonStyle {
        var confirm = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.colorScheme) private var scheme

        func makeBody(configuration: Configuration) -> some View {
            let accent = confirm && enabled
            return configuration.label
                .foregroundStyle(accent ? (scheme == .dark ? Color.black : .white) : .primary)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background {
                    if accent { RoundedRectangle(cornerRadius: 12).fill(.tint) }
                    else { RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.065)) }
                }
                .contentShape(Rectangle())
                .opacity(!enabled ? 0.38 : configuration.isPressed ? 0.55 : 1)
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
        }
    }
}
