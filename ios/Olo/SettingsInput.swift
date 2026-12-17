import SwiftUI

enum SettingsField: Hashable {
    case phrase, service, model, secret

    var title: String {
        switch self {
        case .phrase: "唤醒词"
        case .service: "服务地址"
        case .model: "模型 ID"
        case .secret: "API Key"
        }
    }

    var icon: String {
        switch self {
        case .phrase: "waveform"
        case .service: "link"
        case .model: "cpu"
        case .secret: "key"
        }
    }
}

struct SettingsInput: View {
    let field: SettingsField
    let hint: String
    @Binding var value: String
    let focus: FocusState<SettingsField?>.Binding
    @Environment(\.isEnabled) private var enabled
    private var active: Bool { focus.wrappedValue == field }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(uiText(field.title), systemImage: field.icon)
                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                Group {
                    if field == .secret {
                        SecureField(uiText(hint), text: $value).privacySensitive()
                    } else {
                        TextField(uiText(hint), text: $value)
                    }
                }
                .keyboardType(field == .service ? .URL : field == .secret ? .asciiCapable : .default)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .textFieldStyle(.plain)
                .focused(focus, equals: field)
                .accessibilityLabel(uiText(field.title))
                .submitLabel(field == .service || field == .model ? .next : .done)
                .onSubmit {
                    switch field {
                    case .service: focus.wrappedValue = .model
                    case .model: focus.wrappedValue = .secret
                    default: focus.wrappedValue = nil
                    }
                }
                if active && !value.isEmpty {
                    Button { value = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 40, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(uiText("清空" + field.title))
                }
            }
            .padding(.leading, 13).padding(.trailing, 6)
            .frame(minHeight: 46)
            .background(Color.primary.opacity(active ? 0.025 : 0.05), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                if active { RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 1.5) }
                else { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)) }
            }
            .contentShape(Rectangle())
            .onTapGesture { if enabled { focus.wrappedValue = field } }
        }
        .opacity(enabled ? 1 : 0.6)
        .id(field)
    }
}
