import SwiftUI

enum SettingsPage: String, CaseIterable {
    case eyes = "Olo Eyes", motion = "互动与动效", mac = "连接 Mac", voice = "语音对话", pi = "Pi 助手", reader = "语音播报", power = "常驻与节能"

    var symbol: String {
        switch self {
        case .eyes: "eye"
        case .motion: "sparkles"
        case .mac: "desktopcomputer"
        case .voice: "waveform"
        case .pi: "brain"
        case .reader: "speaker.wave.2"
        case .power: "leaf"
        }
    }
}

struct SettingsSidebar: View {
    @Binding var selection: SettingsPage
    let look: EyeLook
    let online: Bool
    let height: CGFloat
    let accent: Color
    var sample: Binding<MotionSample?> = .constant(nil)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                HStack(spacing: 4) {
                    Ellipse().stroke(lineWidth: 1.6).frame(width: 13, height: 16)
                    Ellipse().stroke(lineWidth: 1.6).frame(width: 11, height: 14)
                        .overlay(Circle().fill(accent).frame(width: 4, height: 4))
                }
                Text("Olo").font(.system(.title3, design: .rounded, weight: .semibold))
            }.frame(height: 40)
            LiveEyes(look: look, sample: sample)
                .id(sample.wrappedValue?.id)
                .frame(height: min(112, height * 0.23))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.bottom, 6)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(SettingsPage.allCases, id: \.self) { page in
                            let selected = selection == page
                            Button { selection = page } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: page.symbol).frame(width: 20)
                                    Text(uiText(page.rawValue)).lineLimit(1).minimumScaleFactor(0.8)
                                    Spacer(minLength: 0)
                                    if page == .mac && online {
                                        Circle().fill(accent).frame(width: 7, height: 7)
                                    }
                                }
                                .fontWeight(selected ? .semibold : .regular)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .background(selected ? Color.primary.opacity(0.09) : .clear, in: Capsule())
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(page)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                .onChange(of: selection, initial: true) {
                    proxy.scrollTo(selection)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}
