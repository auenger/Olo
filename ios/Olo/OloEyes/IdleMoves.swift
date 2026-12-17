import Foundation
import CoreGraphics

struct Firefly {
    var x, y, intensity: Double
}

struct IdlePose {
    var grow = 1.0, opening = 1.0, light = 1.0
    var tilt = 0.0, boost = 0.0, smile = 0.0
    var left = 0.0, right = 0.0, lid = 0.0
    var look: CGPoint?
    var spark: Firefly?
}

// Expressions.kt IDLE_MOVES in source order.
enum IdleMove: String, CaseIterable {
    case slowBlink = "慢眨", content = "满足", wonder = "疑惑", ponder = "沉思"
    case sneeze = "喷嚏", hiccup = "打嗝", stretch = "伸展", firefly = "萤火虫"
    case rollEyes = "转眼", peek = "探看", shiver = "发抖", glitch = "全息漂移"
    case blinkGame = "轮流眨眼", dizzy = "晕乎乎", boing = "弹跳"
    case yawn = "哈欠", daydream = "白日梦", doubleTake = "回眸", startled = "吃惊"

    var seconds: Double {
        switch self {
        case .slowBlink: 2
        case .content: 3
        case .wonder: 2.5
        case .ponder: 3.5
        case .sneeze: 1.8
        case .hiccup: 2.4
        case .stretch: 2.6
        case .firefly: 6
        case .rollEyes: 2.6
        case .peek: 3
        case .shiver: 1.2
        case .glitch: 1.3
        case .blinkGame: 3
        case .dizzy: 2.6
        case .boing: 1.4
        case .yawn: 2.4
        case .daydream: 5
        case .doubleTake: 1.8
        case .startled: 0.9
        }
    }

    func pose(_ progress: Double) -> IdlePose {
        let p = max(0, min(1, progress)), tau = 2 * Double.pi
        let swell = sin(p * .pi)
        func ramp(_ x: Double) -> Double {
            let q = min(1, max(0, x))
            return q * q * (3 - 2 * q)
        }
        func bump(_ center: Double, _ width: Double) -> Double {
            ramp(1 - abs(p - center) / width)
        }
        var v = IdlePose()
        switch self {
        case .slowBlink:
            v.opening -= 0.9 * swell
            v.smile = 0.3 * swell
        case .content:
            v.smile = 0.6 * ramp(min(p / 0.1, (1 - p) / 0.15))
            v.opening = 0.85
        case .wonder:
            v.tilt = -10 * swell
            v.boost = -0.1 * swell
        case .ponder:
            v.look = CGPoint(x: -0.4, y: 0.5)
            v.opening = 0.7
            v.tilt = -6 * swell
        case .sneeze:
            let inhale = min(1, p / 0.45)
            let release = ramp((p - 0.4) / 0.11)
            let recover = ramp((p - 0.55) / 0.18)
            v.opening = 0.6 - 0.3 * inhale - 0.25 * release + 0.55 * recover + 0.4 * ramp((p - 0.58) / 0.42)
            v.grow += 0.08 * inhale - 0.18 * release + 0.1 * recover
            v.look = CGPoint(x: 0, y: -0.25 * inhale + 0.6 * release - 0.35 * recover)
        case .hiccup:
            let hic = bump(0.1, 0.1) + bump(0.45, 0.1) + bump(0.8, 0.1)
            v.look = CGPoint(x: 0, y: -0.25 * hic)
            v.grow += 0.08 * hic
        case .stretch:
            let tall = sin(min(1, p / 0.4) * .pi)
            let wide = sin(max(0, min(1, (p - 0.4) / 0.4)) * .pi)
            v.opening += 0.3 * tall - 0.4 * wide
            v.grow += 0.05 * tall + 0.12 * wide
        case .firefly:
            let x = 0.8 * sin(p * tau * 1.3)
            let y = -0.45 + 0.3 * sin(p * tau * 2.1)
            let fade = ramp(min(p / 0.1, (1 - p) / 0.15))
            v.spark = Firefly(x: x, y: y, intensity: fade)
            v.look = CGPoint(x: x * 0.9, y: y * 0.9)
            v.grow = 1.08
            if p > 0.85 { v.smile = 0.5 * sin((p - 0.85) / 0.15 * .pi) }
        case .rollEyes:
            v.look = CGPoint(x: sin(p * tau) * 0.7, y: -cos(p * tau) * 0.5)
            v.opening = 0.9
        case .peek:
            v.grow = 0.75
            v.light = 0.9
            v.look = CGPoint(x: sin(p * tau) * 0.9, y: 0.1)
        case .shiver:
            v.look = CGPoint(x: 0.06 * sin(p * tau * 2) * swell, y: 0)
            v.opening = 0.8
        case .glitch:
            // Replace random jumps and strobing with one soft lateral drift.
            v.look = CGPoint(x: 0.16 * sin(p * tau) * swell, y: 0)
            v.light -= 0.12 * swell
            v.smile = 0.3 * bump(0.8, 0.2)
        case .blinkGame:
            // One alternating pair instead of eleven accelerating closures.
            let both = 0.65 * bump(0.76, 0.13)
            v.left = 0.85 * bump(0.17, 0.17) + both
            v.right = 0.85 * bump(0.48, 0.17) + both
            v.tilt = 6 * bump(0.88, 0.12)
            v.smile = 0.4 * bump(0.88, 0.12)
        case .dizzy:
            let a = min(1, p / 0.55) * 2 * tau
            let wobble = ramp((p - 0.55) / 0.45)
            v.look = CGPoint(x: cos(a) * 0.6 * (1 - wobble), y: sin(a) * 0.4)
            v.tilt = 12 * sin(wobble * tau) * (1 - wobble)
            v.opening -= 0.2 * bump(0.75, 0.25)
        case .boing:
            let b = sin(p * .pi * 6) * exp(-3 * p)
            v.grow += 0.22 * b
            v.opening -= 0.3 * b
        case .yawn:
            v.opening = 0.22 + 0.15 * max(0, (p - 0.6) / 0.4)
            v.grow += 0.12 * swell
            v.look = CGPoint(x: 0, y: -0.3 * swell)
        case .daydream:
            v.opening = 0.85
            v.light = 0.85
            v.look = CGPoint(x: -0.5, y: -0.6)
        case .doubleTake:
            let glance = bump(0.32, 0.12)
            v.look = CGPoint(x: 0.7 * glance, y: 0.1 * glance)
            v.grow += 0.3 * bump(0.48, 0.12)
            v.smile = ramp((p - 0.55) / 0.15)
            v.opening += 0.15 * bump(0.48, 0.12) - 0.25 * v.smile
        case .startled:
            v.grow += 0.3 * swell
            v.opening += 0.15 * swell
            v.look = CGPoint(x: 0, y: -0.15 * swell)
        }
        return v
    }
}

enum IdleAction: Hashable {
    case move(IdleMove), extra(ExtraMove), expression(Expression), ambient(AmbientEffect)

    // Opt in decorative poses only. Functional indicators are driven by real
    // activity, explicit previews or the controller.
    static let gestures: [ExtraMove] = [
        .perk, .wake, .nod, .shakeHead, .lookAway, .looking, .lookingDown,
        .searching, .lookingScreen, .lookingLeft, .lookingRight, .hatch,
        .petted, .waveBack, .shh, .love, .celebrate
    ]
    static let themes: [AmbientEffect] = [
        .clear, .night, .cloudy, .rain, .snow, .wind, .fog, .storm,
        .birthday, .newYear, .fireworks, .christmas, .halloween, .valentine
    ]
    static let all = IdleMove.allCases.map(Self.move) + gestures.map(Self.extra)
        + Expression.allCases.filter { $0 != .idle && $0 != .asleep }.map(Self.expression)
        + themes.map(Self.ambient)

    static let themeDuration = 4.5
    var seconds: Double {
        switch self {
        case .ambient: Self.themeDuration
        case .move(let move): move.seconds
        case .extra(let move): move.duration
        case .expression(let expression): expression == .wink ? 0.65 : 2.5
        }
    }

    func pose(_ p: Double) -> IdlePose {
        switch self {
        case .move(let move): return move.pose(p)
        case .extra(let move): return move.pose(p).idlePose
        case .ambient: return IdlePose()
        case .expression(let expression):
            var v = IdlePose()
            switch expression {
            case .happy: v.opening = 0.75; v.smile = 1
            case .curious: v.tilt = 12; v.boost = 0.12
            case .surprised: v.grow = 1.25; v.opening = 1.1
            case .wink:
                let x = min(1, max(0, min(p / 0.15, (1 - p) / 0.35)))
                v.right = x * x * (3 - 2 * x)
                v.tilt = 5 * v.right
                v.boost = 0.05 * v.right
            case .sad: v.opening = 0.6; v.light = 0.75; v.look = CGPoint(x: 0, y: 0.6)
            case .idle, .asleep: break
            }
            return v
        }
    }
}

extension ScreenPose {
    var idlePose: IdlePose {
        var v = IdlePose()
        v.grow = grow; v.opening = open; v.light = light
        v.tilt = tilt; v.smile = smile; v.lid = lid
        let direction = gaze ?? .zero
        v.look = CGPoint(x: direction.x + bob.x, y: direction.y + bob.y)
        return v
    }
}

struct IdleSchedule {
    private(set) var next = FaceAnimation.intro + 20
    private(set) var action: IdleAction?
    var ambient: (effect: AmbientEffect, start: Double)? {
        guard case .ambient(let effect) = action else { return nil }
        return (effect, start)
    }
    private var remaining: [IdleAction] = []
    private var previous: IdleAction?
    private var start = 0.0
    private(set) var previewing = false

    mutating func interrupt(at t: Double) {
        action = nil
        previewing = false
        next = max(next, t + 8)
    }

    mutating func preview(_ choice: IdleMove, at t: Double) {
        interrupt(at: t)
        start = max(t, FaceAnimation.intro)
        previewing = true
        action = .move(choice)
    }

    mutating func sample(at t: Double, present: Bool, enabled: Bool,
                         random: (Range<Int>) -> Int = { Int.random(in: $0) }) -> IdlePose? {
        guard t >= FaceAnimation.intro else { return nil }
        if !enabled && !previewing {
            interrupt(at: t)
            return nil
        }
        if let action {
            if t < start + action.seconds { return action.pose((t - start) / action.seconds) }
            if previewing { next = max(next, t + 8) }
            self.action = nil
            previewing = false
        }
        guard enabled, t >= next else { return nil }
        if remaining.isEmpty { remaining = IdleAction.all }
        var index = random(remaining.indices)
        if remaining[index] == previous { index = (index + 1) % remaining.count }
        let choice = remaining.remove(at: index)
        previous = choice
        action = choice
        start = t
        next = t + Double(random(present ? 25000..<70000 : 15000..<45000)) / 1000
        return choice.pose(0)
    }
}
