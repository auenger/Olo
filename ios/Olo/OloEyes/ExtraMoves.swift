import Foundation
import CoreGraphics

// Screen-only portion of Expressions.kt, Olo v0.1.2. Hardware angles are intentionally ignored.
enum ExtraMove: String, CaseIterable, Identifiable {
    case perk, wake, nod, shakeHead = "shake_head", lookAway = "look_away"
    case looking, lookingDown = "looking_down", searching, lookingScreen = "looking_screen"
    case lookingLeft = "looking_screen_left", lookingRight = "looking_screen_right"
    case alert, hatch, petted
    case listening, hearing, thinking, speaking, dozing
    case waveBack = "wave_back", shh, love, celebrate
    var id: String { rawValue }
    var title: String {
        switch self {
        case .perk: "竖起耳朵"
        case .wake: "应声醒来"
        case .nod: "点头"
        case .shakeHead: "摇头"
        case .lookAway: "移开视线"
        case .looking: "正视"
        case .lookingDown: "看桌面"
        case .searching: "寻找屏幕"
        case .lookingScreen: "看屏幕"
        case .lookingLeft: "看左侧屏幕"
        case .lookingRight: "看右侧屏幕"
        case .alert: "提醒"
        case .listening: "聆听"
        case .hearing: "收音状态"
        case .thinking: "思考状态"
        case .speaking: "说话状态"
        case .dozing: "打盹"
        case .hatch: "初醒"
        case .petted: "被摸摸"
        case .waveBack: "挥手回应"
        case .shh: "嘘"
        case .love: "比心回应"
        case .celebrate: "庆祝"
        }
    }
    var duration: Double {
        switch self {
        case .perk: 0.9
        case .wake: 1.5
        case .listening, .hearing, .thinking, .speaking, .dozing: 5
        case .hatch: 4.5
        default: 2.5
        }
    }

    func pose(_ p: Double) -> ScreenPose {
        let p = min(1, max(0, p))
        let swell = sin(p * .pi)
        func smooth(_ v: Double) -> Double {
            let x = min(1, max(0,v))
            return x*x*(3-2*x)
        }
        func hold(_ rise: Double = 0.1, _ fall: Double = 0.15) -> Double {
            smooth(min(p/rise, (1-p)/fall))
        }
        var s = ScreenPose()
        switch self {
        case .perk:
            let k = hold(0.10,0.45); s.grow += 0.08*k; s.light += 0.08*k
        case .wake:
            let k = hold(0.06,0.35); s.grow += 0.10*k; s.light += 0.07*k; s.tilt = 8*k
        case .nod: s.bob.y = 0.45*sin(4 * .pi*p) * swell
        case .shakeHead: s.bob.x = 0.60*sin(4 * .pi*p) * swell
        case .lookAway: s.gaze = CGPoint(x: 0.90,y: -0.20)
        case .looking: s.grow = 1.15; s.gaze = .zero
        case .lookingDown: s.grow = 1.10; s.gaze = CGPoint(x: 0,y: 1)
        case .searching: s.grow = 1.08; s.open = 0.95; s.gaze = .zero
        case .lookingScreen: s.grow = 1.10; s.gaze = .zero
        case .lookingLeft: s.grow = 1.10; s.gaze = CGPoint(x: -0.95,y: 0.15)
        case .lookingRight: s.grow = 1.10; s.gaze = CGPoint(x: 0.95,y: 0.15)
        case .alert: s.grow = 1 + 0.14*abs(sin(p * 3 * .pi)); s.light = 1.04
        case .listening: s.grow = 1.06
        case .hearing: s.grow = 1.06 + 0.09 * pow(sin(p * 3 * .pi), 2)
        case .thinking:
            let cycle = p * 2 * .pi
            let glance = cos(cycle)
            s.gaze = CGPoint(x: 0.38 * glance, y: -0.36 - 0.10 * sin(2 * cycle))
            s.tilt = -5 * glance
            s.grow = 0.97 + 0.035 * sin(cycle)
            s.open = 0.81 + 0.09 * cos(2 * cycle)
            s.light = 0.94 + 0.05 * sin(cycle)
        case .speaking:
            let voice = pow(sin(p * 7 * .pi), 2) * (0.8 + 0.2 * cos(p * 4 * .pi))
            s.grow = 1 + 0.05 * voice
            s.open = 1 - 0.16 * voice
            s.bob.y = 0.055 * sin(p * 6 * .pi)
            s.tilt = 2.5 * sin(p * 2 * .pi)
        case .dozing:
            s.grow = 0.90; s.open = 0.55; s.light = 0.38; s.lid = 0.85
            s.gaze = CGPoint(x: 0.45 * sin(p * .pi), y: 0.24)
        case .hatch:
            s.light = 0.65 + 0.35*smooth(p/0.6)
            s.open = 0.13 + 0.92*smooth((p-0.25)/0.35)
            s.grow = 1 + 0.08*smooth((p-0.4)/0.2)
            if p < 0.6 { s.gaze = .zero }
            else if p < 0.72 { s.gaze = CGPoint(x: -0.7,y: 0) }
            else if p < 0.84 { s.gaze = CGPoint(x: 0.7,y: 0) }
            else { s.tilt = 10 }
        case .petted: s.open = 0.35 + 0.20*(1-swell); s.smile = 0.80*hold(); s.tilt = 6*swell
        case .waveBack: s.smile = 0.70*hold(); s.bob.x = 0.25*sin(p*4 * .pi)*swell
        case .shh: s.open = 0.60; s.light = 0.80; s.bob.y = 0.12*sin(p*2 * .pi)*swell
        case .love: s.smile = 0.90*hold(); s.grow = 1+0.08*swell; s.light = 1.05
        case .celebrate: s.smile = 1; s.grow = 1+0.12*abs(sin(p*3 * .pi))
        }
        return s
    }
}

struct ScreenPose {
    var grow = 1.0, open = 1.0, light = 1.0, tilt = 0.0, smile = 0.0
    var lid = 0.0
    var gaze: CGPoint?
    var bob = CGPoint.zero
}
