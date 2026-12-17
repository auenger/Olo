import SwiftUI

// Match the full screen line spacing even on a small preset tile.
private struct PreviewHeight: EnvironmentKey {
    static let defaultValue: Double? = nil
}

extension EnvironmentValues {
    var previewHeight: Double? {
        get { self[PreviewHeight.self] }
        set { self[PreviewHeight.self] = newValue }
    }
}

struct LiveEyes: View {
    @Environment(\.previewHeight) private var screenHeight
    let look: EyeLook
    var animated = true
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animation = FaceAnimation()
    @State private var frame: FaceFrame?
    @State private var start = Date()

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated || reduceMotion)) { tick in
                ZStack {
                    Color.black
                    if let frame { EyeCanvas(frame: frame, scale: scale, scanHeight: screenHeight) }
                }
                .onChange(of: tick.date, initial: true) { render(tick.date, geometry.size) }
                .onChange(of: look) { render(tick.date, geometry.size) }
                .onChange(of: geometry.size) { render(tick.date, geometry.size) }
            }
        }.accessibilityHidden(true)
    }

    private func render(_ date: Date, _ size: CGSize) {
        guard min(size.width, size.height) > 0 else { return }
        let time = animated && !reduceMotion ? max(0, date.timeIntervalSince(start)) : 0
        if animation.look != look { animation.look = look }
        animation.target = CGPoint(x: 0.65 * tanh(sin(time * 1.5) * 4), y: 0.24 * sin(time * 2))
        frame = animation.frame(at: FaceAnimation.intro + time, size: size, scale: scale)
    }
}

struct LookEditor: View {
    @Binding var look: EyeLook
    @State private var message = ""

    var body: some View {
        HStack {
            Text(uiText("当前 · " + look.title)).font(.subheadline.weight(.medium))
            Spacer()
            Button(uiText("恢复柔和")) { look = EyePreset.soft.look }
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(EyePreset.allCases, id: \.self) { preset in
                let selected = preset.look == look
                Button { look = preset.look } label: {
                    VStack(spacing: 0) {
                        LiveEyes(look: preset.look, animated: false).frame(height: 63)
                        HStack(spacing: 5) {
                            Text(uiText(preset.rawValue)).font(.subheadline.weight(.medium))
                            if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                        }.frame(height: 34)
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        if selected { RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: 2) }
                    }
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        VStack(alignment: .leading, spacing: 12) {
            Text(uiText("形状与线条")).font(.headline)
            Picker(uiText("基础样式"), selection: $look.holo) {
                Text(uiText("全息")).tag(true)
                Text(uiText("经典")).tag(false)
            }.pickerStyle(.segmented)
            slider("眼睛大小", $look.size, 0.6...1.3)
            slider("眼环粗细", $look.ring, 0.4...2)
        }.oloPanel()
        if look.holo { hologram }
        VStack(spacing: 12) {
            Toggle(uiText("CRT 扫描线"), isOn: $look.scan)
            if look.scan {
                slider("线条数量", $look.scanCount, 30...400, step: 1)
                slider("暗纹占比", $look.scanThickness, 0.05...0.9)
            }
        }.oloPanel()
        HStack {
            Button(uiText("复制外观码")) {
                UIPasteboard.general.string = look.code
                message = "已复制外观码"
            }
            Button(uiText("粘贴外观码")) {
                if let text = UIPasteboard.general.string, let value = EyeLook.parse(text, base: look) {
                    look = value
                    message = "已应用外观"
                } else { message = "未找到有效的 Olo 外观码" }
            }
        }.buttonStyle(.bordered)
        if !message.isEmpty { Text(uiText(message)).font(.caption).foregroundStyle(.secondary) }
    }

    private var hologram: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(uiText("光影与动态")).font(.headline)
            Toggle(uiText("柔和色边与残影"), isOn: $look.soft)
            Toggle(uiText("青紫色边"), isOn: $look.fringes)
            if look.fringes {
                slider("色边距离", $look.fringeSize, 0.2...3)
                slider("漂移速度", $look.fringeSpeed, 0...3)
            }
            Divider()
            Toggle(uiText("运动残影"), isOn: $look.trail)
            if look.trail { slider("残影帧数", $look.trailLength, 2...15, step: 1) }
            slider("光晕强度", $look.glow, 0...3)
            slider("彩虹光泽", $look.sheen, 0...1.6)
            Divider()
            Toggle(uiText("内外亮边"), isOn: $look.edges)
            Toggle(uiText("环绕高光"), isOn: $look.glint)
        }.oloPanel()
    }

    private func slider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        step: Double = 0.05) -> some View {
        HStack {
            Text(uiText(name)).frame(minWidth: 74, alignment: .leading)
            Slider(value: value, in: range, step: step).accessibilityLabel(uiText(name))
            Text(value.wrappedValue, format: .number.precision(.fractionLength(step == 1 ? 0 : 2)))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
        }
    }
}
