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

// The preview has its own player so it never interrupts voice or the home face.
final class MotionSample: Identifiable {
    let title: String
    let player = FacePlayer()
    private let play: (FacePlayer) -> Void

    init(title: String, play: @escaping (FacePlayer) -> Void) {
        self.title = title
        self.play = play
        player.habits = false
    }

    func advance(look: EyeLook, size: CGSize, scale: Double, time: Double) {
        if player.look != look { player.look = look }
        if player.frame == nil {
            player.advance(size: size, scale: scale, now: 0)
            player.advance(size: size, scale: scale, now: FaceAnimation.intro)
            play(player)
        }
        player.advance(size: size, scale: scale, now: FaceAnimation.intro + time)
    }
}

struct LiveEyes: View {
    @Environment(\.previewHeight) private var screenHeight
    let look: EyeLook
    var animated = true
    var sample: Binding<MotionSample?> = .constant(nil)
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animation = FaceAnimation()
    @State private var frame: FaceFrame?
    @State private var start = Date()

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated || (reduceMotion && sample.wrappedValue == nil))) { tick in
                ZStack {
                    Color.black
                    if let frame { EyeCanvas(frame: frame, scale: scale, scanHeight: screenHeight) }
                    if let ambient = sample.wrappedValue?.player.activeAmbient {
                        AmbientPreview(effect: ambient.effect, time: ambient.seconds, look: look)
                            .opacity(ambient.opacity)
                    }
                }
                .onChange(of: tick.date, initial: true) { render(tick.date, geometry.size) }
                .onChange(of: look) { render(tick.date, geometry.size) }
                .onChange(of: geometry.size) { render(tick.date, geometry.size) }
            }
        }.accessibilityHidden(true)
    }

    private func render(_ date: Date, _ size: CGSize) {
        guard min(size.width, size.height) > 0 else { return }
        if let current = sample.wrappedValue {
            current.advance(look: look, size: size, scale: scale, time: max(0, date.timeIntervalSince(start)))
            frame = current.player.frame
            if !current.player.moving { sample.wrappedValue = nil }
            return
        }
        let time = animated && !reduceMotion ? max(0, date.timeIntervalSince(start)) : 0
        if animation.look != look { animation.look = look }
        animation.target = CGPoint(x: 0.65 * tanh(sin(time * 1.5) * 4), y: 0.24 * sin(time * 2))
        frame = animation.frame(at: FaceAnimation.intro + time, size: size, scale: scale)
    }
}
