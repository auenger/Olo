import SwiftUI

enum Appearance: String, CaseIterable {
    case system, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var title: String {
        switch self {
        case .system: return "系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

private extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double(rgb >> 16) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

struct Palette {
    let dark: Bool
    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    private var ink: Color { dark ? .white : .black }
    var page: Color { Color(rgb: dark ? 0x181818 : 0xF2F2ED) }
    var sidebar: Color { Color(rgb: dark ? 0x181818 : 0xEEEEE9) }
    var raised: Color { Color(rgb: dark ? 0x1F1F1F : 0xFDFDF8) }
    var text: Color { ink.opacity(dark ? 0.82 : 0.88) }
    var body: Color { ink.opacity(dark ? 0.66 : 0.70) }
    var secondary: Color { ink.opacity(dark ? 0.55 : 0.56) }
    var line: Color { ink.opacity(dark ? 0.10 : 0.08) }
    var chip: Color { ink.opacity(dark ? 0.06 : 0.05) }
    var action: Color { Color(rgb: dark ? 0xEEEEEE : 0x3C3F43) }
    var onAction: Color { Color(rgb: dark ? 0x151515 : 0xFCFCFC) }
    var firefly: Color { Color(rgb: dark ? 0xC9DE78 : 0x657B24) }
    var spark: Color { Color(rgb: dark ? 0xE3D29A : 0x8A6B22) }
    var switchOn: Color { Color(rgb: 0x417CDD) }
}

struct ActionStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let colors = Palette(scheme)
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(primary ? colors.onAction : colors.text)
            .padding(.horizontal, 16)
            .frame(minHeight: 34)
            .background(primary ? colors.action : colors.chip, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct OloSignature: View {
    let colors: Palette

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Ellipse().stroke(colors.action, lineWidth: 1.55)
                    .frame(width: 12, height: 15).offset(x: -7.6)
                Ellipse().stroke(colors.action, lineWidth: 1.55)
                    .frame(width: 10.5, height: 13.5).offset(x: 7.8, y: 0.3)
                Circle().fill(colors.spark).frame(width: 3.25, height: 3.25)
                    .offset(x: 8.4, y: -1.2)
            }
            .frame(width: 30, height: 24)
            .accessibilityHidden(true)
            Text("Olo Hub").font(.system(size: 17, weight: .semibold, design: .rounded))
        }
    }
}
