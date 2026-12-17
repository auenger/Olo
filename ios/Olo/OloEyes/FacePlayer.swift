import Foundation
import Combine

// Only the drawing surface observes the frame stream.
final class FaceFrames: ObservableObject {
    @Published fileprivate(set) var current: FaceFrame?
}

final class FacePlayer: ObservableObject {
    let frames = FaceFrames()
    var frame: FaceFrame? { frames.current }
    var animation = FaceAnimation()
    @Published var look = EyePreset.soft.look {
        didSet { animation.look = look }
    }
    var follow: CGPoint?
    var drag: CGPoint?
    var present = false
    @Published private(set) var moving = true
    var inputLevel: Double?
    var voicePose: ExtraMove?
    private var activeVoice: (move: ExtraMove, start: Double)?
    var foreground = true {
        didSet {
            if foreground != oldValue {
                resumed = true
                idle.interrupt(at: frame?.time ?? 0)
                if !foreground { extra = nil; ambient = nil }
            }
        }
    }
    @Published var habits = true {
        didSet { idle.interrupt(at: frame?.time ?? 0) }
    }
    private let random: (Range<Int>) -> Int
    private var idle = IdleSchedule()
    private var extra: (move: ExtraMove, start: Double)?
    private var ambientDuration = 12.0
    private var ambient: (effect: AmbientEffect, start: Double)?

    var activeAmbient: (effect: AmbientEffect, seconds: Double, opacity: Double)? {
        guard foreground, let current = ambient ?? idle.ambient, let frame else { return nil }
        let duration = ambient == nil ? IdleAction.themeDuration : ambientDuration
        let age = frame.time - current.start
        guard (0..<duration).contains(age) else { return nil }
        let edge = max(0, min(1, age / 0.45, (duration - age) / 0.65))
        return (current.effect, age, edge * edge * (3 - 2 * edge))
    }
    private var start: TimeInterval?
    private var selection = 0
    private var resumed = false

    init(random: @escaping (Range<Int>) -> Int = { Int.random(in: $0) }) {
        self.random = random
    }

    func advance(size: CGSize, scale: Double, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard foreground else { return }
        if start == nil { start = now }
        let time = now - (start ?? now)
        let listening = inputLevel != nil && animation.expression != .asleep
        if listening && animation.expression != .idle { animation.play(.idle, at: time) }
        if listening || drag != nil || animation.expression == .asleep { extra = nil; ambient = nil }
        if let current = extra, time >= current.start + current.move.duration { extra = nil }
        if let current = ambient, time >= current.start + ambientDuration { ambient = nil }
        var pose: IdlePose?
        // A selected gesture owns its brief choreography even while speech is playing.
        let visual = idle.previewing || extra != nil || ambient != nil
        let speakingOrThinking = !visual && drag == nil && animation.expression == .idle ? voicePose : nil
        if activeVoice?.move != speakingOrThinking {
            activeVoice = speakingOrThinking.map { ($0, time) }
        }
        animation.conversational = listening || activeVoice != nil
        let isInterrupted = listening || speakingOrThinking != nil || resumed || drag != nil || animation.expression != .idle
        if isInterrupted {
            idle.interrupt(at: time)
            resumed = false
        }
        let extraPreview = extra.map { time >= $0.start } ?? false
        if listening, let inputLevel {
            var hearing = IdlePose()
            hearing.grow = 1.06 + 0.12 * min(1, max(0, inputLevel))
            hearing.tilt = -3
            pose = hearing
        } else if let current = activeVoice ?? (extraPreview ? extra : nil) {
            let phase = (time - current.start) / current.move.duration
            pose = current.move.pose(phase.truncatingRemainder(dividingBy: 1)).idlePose
        } else if let sample = ambient, time >= sample.start {
            var neutral = IdlePose(); neutral.look = .zero; pose = neutral
        } else if !isInterrupted {
            pose = idle.sample(at: time, present: present, enabled: habits, random: random)
        }
        // Explicit previews may direct the gaze. Automatic moves never displace a tracked face.
        let tracking = present && speakingOrThinking != .thinking && !idle.previewing && !extraPreview && ambient == nil
        animation.target = drag ?? (tracking ? follow : pose?.look) ?? follow
        animation.idlePose = pose
        var result = animation.frame(at: time, size: size, scale: scale)
        // A gesture takes the gaze immediately, while the interrupted light fades in place.
        if result.spark == nil, let last = frame, var dot = last.spark {
            dot.intensity -= (time - last.time) / 0.2
            if dot.intensity > 0 { result.spark = dot }
        }
        // Publish transitions only. The rest of the UI never observes frame ticks.
        let activeMotion = time < FaceAnimation.intro || present || drag != nil || listening
            || voicePose != nil || pose != nil || result.spark != nil
            || (animation.expression != .idle && animation.expression != .asleep)
        if moving != activeMotion { moving = activeMotion }
        frames.current = result
    }

    func preview(_ move: IdleMove) {
        guard foreground, drag == nil, animation.expression != .asleep else { return }
        let time = frame?.time ?? 0
        animation.play(.idle, at: time)
        extra = nil
        ambient = nil
        idle.preview(move, at: time)
    }

    func preview(_ expression: Expression) {
        guard foreground, drag == nil, animation.expression != .asleep else { return }
        extra = nil
        ambient = nil
        let time = max(FaceAnimation.intro, frame?.time ?? 0)
        idle.interrupt(at: time)
        animation.play(expression, at: time)
    }

    func preview(_ move: ExtraMove) {
        guard foreground, drag == nil, animation.expression != .asleep else { return }
        let time = max(FaceAnimation.intro, frame?.time ?? 0)
        animation.play(.idle, at: time)
        idle.interrupt(at: time)
        ambient = nil
        extra = (move, time)
    }

    func preview(_ effect: AmbientEffect) {
        guard foreground, drag == nil, animation.expression != .asleep else { return }
        let time = max(FaceAnimation.intro, frame?.time ?? 0)
        animation.play(.idle, at: time)
        idle.interrupt(at: time)
        extra = nil
        ambientDuration = 12
        ambient = (effect, time)
    }

    func react(_ cue: Reaction) {
        guard foreground, drag == nil, inputLevel == nil, animation.expression != .asleep else { return }
        switch cue {
        case .happy: preview(Expression.happy)
        case .curious: preview(Expression.curious)
        case .surprised: preview(Expression.surprised)
        case .wink: preview(Expression.wink)
        case .sad: preview(Expression.sad)
        case .nod: preview(ExtraMove.nod)
        case .wave: preview(ExtraMove.waveBack)
        case .celebrate: preview(ExtraMove.celebrate)
        case .love: preview(ExtraMove.love)
        case .firefly: preview(IdleMove.firefly)
        case .stretch: preview(IdleMove.stretch)
        case .blink: preview(IdleMove.slowBlink)
        case .peek: preview(IdleMove.peek)
        case .yawn: preview(IdleMove.yawn)
        case .clear: preview(AmbientEffect.clear)
        case .rain: preview(AmbientEffect.rain)
        case .snow: preview(AmbientEffect.snow)
        case .night: preview(AmbientEffect.night)
        case .wind: preview(AmbientEffect.wind)
        case .fireworks: preview(AmbientEffect.fireworks)
        case .birthday: preview(AmbientEffect.birthday)
        case .hearts: preview(AmbientEffect.valentine)
        }
        if ambient != nil { ambientDuration = 4.5 }
    }

    func restart() {
        extra = nil
        ambient = nil
        activeVoice = nil
        animation = FaceAnimation()
        animation.look = look
        idle = IdleSchedule()
        selection = 0
        start = nil
        frames.current = nil
    }

    func next() {
        extra = nil
        ambient = nil
        idle.interrupt(at: frame?.time ?? 0)
        selection = (selection + 1) % Expression.allCases.count
        animation.play(Expression.allCases[selection], at: frame?.time ?? 0)
    }
}

// The phone advertises its temporary visuals. Persistent states such as sleep
// stay under the phone's own interaction and microphone lifecycle.
extension FacePlayer {
    static let pushNames: [String] = {
        var names = Reaction.allCases.map(\.rawValue)
        let extra = IdleMove.allCases.map(\.rawValue) + ExtraMove.allCases.map(\.title)
            + AmbientEffect.allCases.filter { $0 != .none }.map(\.title)
        for name in extra where !names.contains(name) { names.append(name) }
        return names
    }()

    func interruptIdle() { idle.interrupt(at: frame?.time ?? 0) }

    func playPush(_ name: String) {
        if let cue = Reaction(rawValue: name) { react(cue) }
        else if let move = IdleMove(rawValue: name) { preview(move) }
        else if let move = ExtraMove.allCases.first(where: { $0.title == name }) { preview(move) }
        else if let effect = AmbientEffect.allCases.first(where: { $0 != .none && $0.title == name }) {
            preview(effect)
            ambientDuration = 4.5
        }
    }
}
