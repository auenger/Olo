import SwiftUI

enum AmbientEffect: String, Identifiable, CaseIterable {
    case none, clear, night, cloudy, rain, snow, wind, fog, storm
    case birthday, newYear, fireworks, christmas, halloween, valentine
    case timer, thinking, privacy, reminder, focus, agent, music
    var id: String { rawValue }

    fileprivate var tint: Int? {
        switch self {
        case .clear: return 0xFFC857
        case .night: return 0xBFD4FF
        case .cloudy: return 0xB9C3CE
        case .rain: return 0x5AA9FF
        case .snow, .christmas: return 0xDDEFFF
        case .wind: return 0xBFD4E6
        case .fog: return 0xD5DADF
        case .storm: return 0xA98BFF
        case .halloween: return 0xFF9A3C
        case .valentine: return 0xFF8FC8
        default: return nil
        }
    }
}

/// Overlay on a same-sized, forward-facing EyeCanvas. Parent supplies seconds.
/// Geometry follows Face.kt at neutral gaze, the selected look and zoom = 0.
struct AmbientPreview: View {
    let effect: AmbientEffect
    let time: Double
    var look = EyePreset.soft.look

    var body: some View {
        Canvas(opaque: false) { context, size in
            guard time.isFinite, min(size.width, size.height) > 0 else { return }
            AmbientPainter(g: context, size: size, t: time, effect: effect, look: look).draw()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct AmbientPainter {
    var g: GraphicsContext
    let size: CGSize
    let t: Double
    let effect: AmbientEffect
    let look: EyeLook
    private var base: Double { min(size.height, size.width * 0.76) * 0.42 }
    private var d: Double { base * look.size }
    private var w: Double { base * 0.15 * look.ring }
    private var corner: CGPoint { CGPoint(x: size.width - 28, y: 28) }
    private let ice = 0xBFEFFF
    private static let party = [0xFF6B9A, 0xFFD166, 0x06D6A0, 0x4CC9F0, 0xB388FF]

    private func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
              blue: Double(hex & 255) / 255)
    }
    private func frac(_ x: Double) -> Double { x - floor(x) }
    private func point(_ c: CGPoint, _ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: c.x + x, y: c.y + y)
    }
    private func polar(_ c: CGPoint, _ r: Double, _ a: Double) -> CGPoint {
        point(c, r * cos(a), r * sin(a))
    }
    private func circle(_ c: CGPoint, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2*r, height: 2*r))
    }
    private func arc(_ c: CGPoint, _ r: Double, _ start: Double, _ span: Double) -> Path {
        var p = Path()
        p.addArc(center: c, radius: r, startAngle: .degrees(start),
                 endAngle: .degrees(start + span), clockwise: false)
        return p
    }
    private func stroke(_ p: Path, _ rgb: Int, _ width: Double, _ alpha: Double,
                        cap: CGLineCap = .round) {
        g.stroke(p, with: .color(color(rgb).opacity(alpha)),
                 style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round))
    }
    private func line(_ a: CGPoint, _ b: CGPoint, _ rgb: Int, _ width: Double, _ alpha: Double) {
        var p = Path()
        p.move(to: a)
        p.addLine(to: b)
        stroke(p, rgb, width, alpha)
    }
    private func glow(_ c: CGPoint, _ r: Double, _ rgb: Int, _ alpha: Double) {
        let tint = color(rgb)
        let gradient = Gradient(colors: [tint.opacity(alpha), tint.opacity(0)])
        g.fill(circle(c, r), with: .radialGradient(gradient, center: c, startRadius: 0, endRadius: r))
    }

    func draw() {
        var light = self
        light.g.blendMode = .plusLighter
        switch effect {
        case .none: return
        case .thinking: light.comet()
        case .music: light.bars()
        case .privacy: border(0xFF5A6A)
        case .focus: border(0xB794FF)
        case .reminder: border(0xFFC857)
        case .agent: border(0x5AB8FF)
        case .timer:
            border(0x5CFF9D)
            light.countdown(center(1))
        default:
            for side in [-1.0, 1.0] {
                let c = center(side)
                guard let rgb = effect.tint else {
                    light.party(c, side)
                    continue
                }
                // The underlying white core is in another Canvas. Composite
                // the tint directly here, then add the halo inside this layer.
                let ring = circle(c, d/2)
                stroke(ring, rgb, w * 1.05, effect == .valentine ? 0.8 : 0.9)
                switch effect {
                case .halloween:
                    let ember = 0.85 + 0.09 * sin(t*1.5 + side) * sin(t*0.8)
                    light.stroke(ring, rgb, w * 2.6, 0.2 * ember)
                case .valentine:
                    light.stroke(ring, rgb, w * 2.2, 0.14)
                    light.hearts(c, side, rgb)
                default:
                    light.stroke(ring, rgb, w * 2.4, 0.16)
                    light.weather(c, side, rgb)
                }
            }
        }
    }

    private func center(_ side: Double) -> CGPoint {
        CGPoint(x: size.width/2 + side * 0.85 * d, y: size.height/2)
    }

    private func weather(_ c: CGPoint, _ side: Double, _ rgb: Int) {
        let inner = d - 1.2*w
        var inside = self
        inside.g.clip(to: circle(c, inner/2))
        func at(_ x: Double, _ y: Double) -> CGPoint {
            point(c, (x - 0.5)*inner, (y - 0.5)*inner)
        }
        switch effect {
        case .clear:
            for i in 0..<10 {
                let k = Double(i)
                let a = k * .pi/5 + t*0.25*side
                let pulse = 0.6 + 0.4*sin(t*2 + k)
                let r = d/2 + w*0.9
                line(polar(c, r, a), polar(c, r + w*(1.2 + 0.5*pulse), a), rgb, w*0.18, 0.55*pulse)
            }
            inside.glow(c, inner*(0.35 + 0.05*sin(t*1.5)), rgb, 0.45)
        case .night:
            for i in 0..<6 {
                let seed = Double(i)*0.618 + side*0.2
                let p = at(frac(seed*3.7), frac(seed*9.1))
                let alpha = 0.55 + 0.25*sin(t*1.6 + Double(i)*1.7)
                inside.g.fill(circle(p, w*0.09), with: .color(color(rgb).opacity(alpha)))
            }
        case .rain, .storm:
            if effect == .storm {
                var bolt = Path()
                bolt.move(to: at(0.58, 0))
                bolt.addLine(to: at(0.4, 0.52))
                bolt.addLine(to: at(0.54, 0.5))
                bolt.addLine(to: at(0.38, 1))
                inside.stroke(bolt, 0xDBCFFF, w*0.16, 0.72)
            }
            for i in 0..<(effect == .storm ? 11 : 8) {
                let seed = Double(i)*0.618 + side*0.31
                let y = frac(t*0.9 + seed)*(inner + w) - w
                let p = at(frac(seed*7.13), y/inner)
                inside.line(p, point(p, -w*0.12, w*0.7), rgb, w*0.12, 0.8)
            }
        case .snow, .christmas:
            for i in 0..<10 {
                let seed = Double(i)*0.618 + side*0.27
                let sway = sin(t*1.3 + Double(i))*w*0.4
                let phase = frac(t*0.22 + seed)
                let p = point(at(frac(seed*5.31), phase), sway, 0)
                let fade = min(1, min(phase, 1-phase)*16)
                inside.g.fill(circle(p, w*0.13), with: .color(color(rgb).opacity(0.9*fade)))
            }
        case .cloudy, .fog:
            for k in [0.0, 1.0] {
                let x = frac(t*0.05 + k*0.5 + side*0.2)*1.6 - 0.3
                inside.glow(at(x, 0.4 + 0.2*k), inner*0.3, rgb, 0.35)
            }
        case .wind: // Extra preview using OloAudio's wind colour.
            for k in [0.0, 1.0, 2.0] {
                let x = frac(t*0.32 + k*0.41 + side*0.2)*1.6 - 0.5
                let y = 0.3 + k*0.2 + 0.04*sin(t*1.4 + k)
                var p = Path()
                p.move(to: at(x, y))
                p.addCurve(to: at(x+0.4, y), control1: at(x+0.15, y-0.1), control2: at(x+0.25, y+0.1))
                inside.stroke(p, rgb, w*0.1, 0.58)
            }
        default: break
        }
    }

    private func party(_ c: CGPoint, _ side: Double) {
        for i in 0..<14 {
            let k = Double(i)
            let seed = k*0.618 + side*0.37
            let rgb = Self.party[i % Self.party.count]
            if effect == .fireworks { // Extra, without ignition flashes.
                let p = frac(t*0.24 + side*0.17)
                let a = k * .pi/7 + side*0.3
                let r = d*0.75*p*(2-p)
                let origin = point(c, 0, d*(0.32*p*p - 0.18))
                line(polar(origin, r*0.83, a), polar(origin, r, a), rgb, w*0.12, 0.68*sin(.pi*p))
            } else {
                let x = (frac(seed*5.3)-0.5)*d*1.8 + sin(t*2+k)*w*0.3
                let phase = frac(t*0.18 + seed)
                let y = (phase-0.5)*d*1.8
                let s = w*0.22
                var tile = g
                tile.translateBy(x: c.x+x, y: c.y+y)
                tile.rotate(by: .degrees(t*120 + k*40))
                let fade = min(1, min(phase, 1-phase)*10)
                tile.fill(Path(CGRect(x: -s, y: -s/2, width: 2*s, height: s)),
                          with: .color(color(rgb).opacity(0.85*fade)))
            }
        }
    }

    private func hearts(_ c: CGPoint, _ side: Double, _ rgb: Int) {
        for k in [0.0, 1.0, 2.0] {
            let p = frac(t*0.25 + k/3 + side*0.17)
            let x = side*d*0.55 + sin(p*6+k)*w*0.5
            let origin = point(c, x, d*(0.3-p*0.9))
            let s = w*(0.5+0.4*p)
            func h(_ a: Double, _ b: Double) -> CGPoint { point(origin, a*s, b*s) }
            var path = Path()
            path.move(to: h(0, 0.35))
            path.addCurve(to: h(0, -0.35), control1: h(-1, -0.2), control2: h(-0.45, -0.9))
            path.addCurve(to: h(0, 0.35), control1: h(0.45, -0.9), control2: h(1, -0.2))
            path.closeSubpath()
            g.fill(path, with: .color(color(rgb).opacity(sin(.pi*p))))
        }
    }

    private func border(_ rgb: Int) {
        let step = min(18, size.width/2, size.height/2)/8
        for i in 0..<8 {
            let inset = step*(Double(i)+0.5)
            let fade = 1-Double(i)/8
            let box = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            stroke(Path(roundedRect: box, cornerRadius: max(0, 28-inset)), rgb, step,
                   i == 0 ? 0.7 : 0.22*fade*fade)
        }
    }

    private func countdown(_ c: CGPoint) {
        let r = d/2 + 1.6*w
        let width = w*0.16
        // Keep the bead moving continuously. Crossfade the arc at wrap.
        let phase = frac(t/30)
        let fade = min(1, min(phase, 1-phase)*25)
        let sweep = 360*(1-phase)
        stroke(circle(c, r), 0xFFFFFF, width, 0.07)
        let path = arc(c, r, -90, sweep)
        stroke(path, ice, width*3, 0.22*fade)
        stroke(path, 0xDFF7FF, width, 0.85*fade)
        let bead = polar(c, r, (sweep-90) * .pi/180)
        g.fill(circle(bead, width*1.3), with: .color(.white.opacity(0.9)))
    }

    private func comet() {
        let r = 9.0, width = 9.0*0.24
        let head = (t*330).truncatingRemainder(dividingBy: 360)
        stroke(circle(corner, r), 0xFFFFFF, width*0.6, 0.07)
        let part = 220.0/18
        for i in 0..<18 {
            let f = Double(i+1)/18
            let path = arc(corner, r, head-220+part*Double(i), part+1)
            stroke(path, ice, width, f*f*0.9, cap: .butt)
        }
        let dot = polar(corner, r, head * .pi/180)
        glow(dot, width*2.4, 0xFFFFFF, 0.6)
        g.fill(circle(dot, width*0.7), with: .color(.white))
    }

    private func bars() {
        let base = point(corner, sin(t*0.013)*3, 10 + cos(t*0.017)*3)
        for k in [0.0, 1.0, 2.0, 3.0] {
            let a = sin(t*(5.1+k*1.7) + k*2.1)
            let b = sin(t*(2.3+k*0.9) + k)
            let level = 0.25 + 0.55*(0.5 + 0.5*a*b) // Face.kt without beat input
            let bottom = point(base, (k-1.5)*5.5, 0)
            let top = point(bottom, 0, -20*level)
            line(bottom, top, 0xBFF6FF, 3.2*2.2, 0.18)
            line(bottom, top, 0xBFF6FF, 3.2, 0.85)
        }
    }
}

extension AmbientEffect {
    var title: String {
        switch self {
        case .none: "无"
        case .clear: "晴天"
        case .night: "晴朗夜空"
        case .cloudy: "多云"
        case .rain: "下雨"
        case .snow: "下雪"
        case .wind: "微风"
        case .fog: "雾"
        case .storm: "雷雨（无白闪）"
        case .birthday: "生日彩纸"
        case .newYear: "新年彩纸"
        case .fireworks: "柔光烟花"
        case .christmas: "圣诞雪"
        case .halloween: "万圣节"
        case .valentine: "爱心"
        case .timer: "倒计时环"
        case .thinking: "思考彗星"
        case .privacy: "隐私提示"
        case .reminder: "提醒提示"
        case .focus: "专注提示"
        case .agent: "Agent 等待提示"
        case .music: "音乐节奏"
        }
    }
}
