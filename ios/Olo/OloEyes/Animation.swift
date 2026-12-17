import Foundation
import CoreGraphics

enum Expression: String, CaseIterable {
    case idle = "待机", happy = "开心", curious = "好奇", surprised = "惊讶"
    case wink = "眨单眼", sad = "难过", asleep = "睡眠"
}

struct Eye {
    var x, y, width, height: Double
    var sweep = 360.0
    var line, light: Double
}

struct FaceFrame {
    var time: Double
    var pivot: CGPoint
    var angle: Double
    var left, right: Eye
    var moonBehind = false
    var spark: Firefly?
    var sleep = 0.0
    var history: [(Eye, Eye)] = []
    var look = EyePreset.soft.look
}

private func smooth(_ value: Double) -> Double {
    let x = min(1, max(0, value))
    return x * x * (3 - 2 * x)
}

private func limited(_ value: Double, _ bound: Double) -> Double {
    min(bound, max(-bound, value))
}

// Face.kt / Expressions.kt. All timestamps are seconds since the intro began.
struct FaceAnimation {
    static let intro = 1.4
    private(set) var expression = Expression.idle
    var look = EyePreset.soft.look {
        didSet { if look != oldValue { history.removeAll() } }
    }
    var target: CGPoint?
    var idlePose: IdlePose?
    var conversational = false
    private var started = 0.0
    private var last = 0.0
    private var size = CGSize.zero
    private var history: [(Eye, Eye)] = []
    private var grow = 1.0, squint = 1.0, light = 1.0
    private var angle = 0.0, smile = 0.0, shut = 0.0, sleep = 0.0
    private var glance = CGPoint.zero, gaze = CGPoint.zero, velocity = CGPoint.zero
    private var nextGlance = intro + Double.random(in: 6...14)
    private var blink = intro + Double.random(in: 2...6)
    private var lead = Bool.random() ? 1 : -1
    private var lag = Double.random(in: 0.015...0.045)

    mutating func play(_ move: Expression, at time: Double) {
        expression = move
        started = max(Self.intro, time)
    }

    mutating func frame(at time: Double, size: CGSize, scale: Double) -> FaceFrame {
        let dt = min(0.1, max(0, time - last))
        if self.size != size || time - last > 0.15 || (last < Self.intro && time >= Self.intro) {
            history.removeAll()
        }
        self.size = size
        last = time
        let base = min(size.height, size.width * 0.76) * 0.42
        let diameter = base * look.size
        let line = base * 0.15 * look.ring
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        var result: FaceFrame
        if time < Self.intro {
            let p = time / Self.intro
            let fade = min(1, p / 0.15)
            let s = smooth((p - 0.55) / 0.45)
            let offset = diameter * 0.85
            let planet = Eye(x: mid.x - offset * s, y: mid.y, width: diameter, height: diameter,
                             line: line, light: fade)
            let a = 2.5 * Double.pi * (p - 1) + 0.3
            let behind = sin(a) <= 0 && s <= 0.5
            let moonX = planet.x + cos(a) * diameter * 1.05
            let d = diameter * (0.3 * (0.75 + 0.25 * sin(a)) * (1 - s) + s)
            let moon = Eye(x: moonX * (1 - s) + (mid.x + offset) * s,
                           y: mid.y + sin(a) * diameter * 0.28 * (1 - s), width: d, height: d,
                           line: line * (0.5 + 0.5 * s), light: fade * (behind ? 0.7 : 1))
            result = FaceFrame(time: time, pivot: mid, angle: -15 * (1 - s),
                               left: planet, right: moon, moonBehind: behind)
        } else {
            result = face(time, dt, diameter, line, mid, scale)
        }
        result.look = look
        result.history = history
        history.append((result.left, result.right))
        if history.count > max(6, Int(look.trailLength)) { history.removeFirst() }
        return result
    }

    private mutating func face(_ t: Double, _ dt: Double, _ diameter: Double,
                               _ line: Double, _ mid: CGPoint, _ scale: Double) -> FaceFrame {
        let elapsed = t - started
        let duration = expression == .wink ? 0.65 : 2.5
        if expression != .asleep && elapsed >= duration { expression = .idle }
        var growth = 1.0, opening = 1.0, brightness = 1.0
        var tilt = 0.0, boost = 0.0, wink = 0.0
        var focus = target
        let sleeping = expression == .asleep ? 1.0 : 0.0
        let closing = max(sleeping, idlePose?.lid ?? 0)
        var smiling = expression == .happy ? 1.0 : 0.0
        var leftWink = 0.0
        switch expression {
        case .idle:
            if let pose = idlePose {
                growth = pose.grow
                opening = pose.opening
                brightness = pose.light
                tilt = pose.tilt
                boost = pose.boost
                smiling = pose.smile
                wink = pose.right
                leftWink = pose.left
                focus = focus ?? .zero
                // Avoid unrelated blinks cutting across the choreography.
                if !conversational { blink = max(blink, t + 2) }
            }
        case .happy: opening = 0.75
        case .curious:
            tilt = 12
            boost = 0.12
        case .surprised:
            growth = 1.25
            opening = 1.1
        case .wink:
            let p = elapsed / duration
            wink = smooth(min(p / 0.15, (1 - p) / 0.35))
            tilt = 5 * wink
            boost = 0.05 * wink
        case .sad:
            opening = 0.6
            brightness = 0.75
            focus = CGPoint(x: 0, y: 0.6)
        case .asleep:
            let breath = sin(t * 2 * .pi / 5)
            growth += 0.04 * breath
            opening = 0.5 + 0.03 * breath
            brightness = 0.32 + 0.1 * breath
            focus = .zero
        }
        func ease(_ from: Double, _ to: Double, _ rate: Double) -> Double {
            from + (to - from) * (1 - pow(1 - rate, dt / 0.033))
        }
        grow = ease(grow, growth, 0.3)
        squint = ease(squint, opening, 0.3)
        light = ease(light, brightness, 0.15)
        angle = ease(angle, tilt, 0.25)
        smile = ease(smile, smiling, 0.55)
        shut = ease(shut, closing, 0.35)
        sleep = ease(sleep, sleeping, 0.04)

        if t >= nextGlance && focus == nil {
            glance = Double.random(in: 0...1) < 0.35 ? .zero :
                CGPoint(x: .random(in: -0.75...0.75), y: .random(in: -0.2...0.2))
            nextGlance = t + .random(in: 6...14)
        }
        let goal = focus ?? glance
        let spring = focus == nil ? 60.0 : 191.0
        let damping = focus == nil ? 1.7 * sqrt(60.0) : 23.5
        // Keep the gaze spring stable across 10–60 FPS without slowing idle motion.
        let steps = max(1, Int(ceil(dt * 30 - 0.0001)))
        let step = dt / Double(steps)
        for _ in 0..<steps {
            velocity.x += (spring * (goal.x - gaze.x) - damping * velocity.x) * step
            velocity.y += (spring * (goal.y - gaze.y) - damping * velocity.y) * step
            gaze.x += velocity.x * step
            gaze.y += velocity.y * step
        }

        if t > blink + 0.23 + lag {
            blink = t + .random(in: 2...6)
            lead = Bool.random() ? 1 : -1
            lag = .random(in: 0.015...0.045)
        }
        let x = limited(gaze.x, 1.2), y = limited(gaze.y, 1.2)
        let d = diameter * grow
        let gap = d * (0.7 - 0.25 * abs(x))
        let vertical = 1 - 0.35 * abs(y)
        let tallest = d * vertical * max(squint, 1) * (1 + 0.15 * abs(x) + boost)
        let reach = line * (look.holo ? 1.4 : 0.6)
        let roomX = max(0, mid.x - gap / 2 - d - reach)
        let roomY = max(0, mid.y - tallest / 2 - reach)
        let cx = mid.x + limited(x * size.width * 0.22, roomX)
        let cy = mid.y + limited(y * size.height * 0.32, roomY)
        let pop = 1 - 0.35 * abs(smiling - smile)
        let lids = 1 - 0.85 * sin(.pi * shut)
        let arch = smooth((shut - 0.4) / 0.2)
        func eye(_ side: Double) -> Eye {
            let age = t - blink - (Int(side) == lead ? 0 : lag)
            let open = closing > 0 ? 1 : (age < 0.09 ? 1 - smooth(age / 0.09) : smooth((age - 0.09) / 0.14))
            let factor = 1 - 0.15 * x * side - boost * side
            let winking = 1 - 0.95 * (side > 0 ? wink : leftWink)
            let h = max(d * factor * vertical * squint * open * winking * pop * lids, 1 / scale)
            return Eye(x: cx + side * (gap + d) / 2, y: cy + h * (0.3 * smile + 0.35 * arch),
                       width: d * factor * (1 - 0.3 * abs(x)) * (1 + 0.1 * smile),
                       height: h * (1 - 0.4 * smile), sweep: 360 - max(200 * smile, 220 * arch),
                       line: line * (1 - 0.6 * shut), light: light)
        }
        return FaceFrame(time: t, pivot: CGPoint(x: cx, y: cy), angle: angle,
                         left: eye(-1), right: eye(1), spark: idlePose?.spark, sleep: sleep)
    }
}
