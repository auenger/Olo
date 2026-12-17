import SwiftUI

private let cyan = Color(red: 0, green: 240/255, blue: 1)
private let magenta = Color(red: 1, green: 43/255, blue: 214/255)
private let sheen = [0xFFD1F4, 0xD1E8FF, 0xD6FFF0, 0xFFF4CF, 0xE4D4FF]

private func sheenAt(_ position: Double) -> Color {
    let p = (position - floor(position)) * Double(sheen.count)
    let i = Int(p) % sheen.count
    func channel(_ shift: Int) -> Double {
        let a = Double((sheen[i] >> shift) & 255)
        let b = Double((sheen[(i + 1) % sheen.count] >> shift) & 255)
        return (a + (b - a) * (p - floor(p))) / 255
    }
    return Color(red: channel(16), green: channel(8), blue: channel(0))
}

private extension Eye {
    func path(_ pixel: Double, grow: Double = 0, dx: Double = 0, dy: Double = 0) -> Path {
        let w = max(pixel, width + 2 * grow), h = max(pixel, height + 2 * grow)
        if sweep >= 359.5 {
            return Path(ellipseIn: CGRect(x: x + dx - w/2, y: y + dy - h/2, width: w, height: h))
        }
        // Stretch only the arc geometry, keeping the stroke width constant.
        let start = 270 - sweep / 2
        let end = start + sweep
        var arc = Path()
        arc.addArc(center: .zero, radius: 1, startAngle: .degrees(start),
                   endAngle: .degrees(end), clockwise: false)
        return arc.applying(CGAffineTransform(translationX: x + dx, y: y + dy).scaledBy(x: w/2, y: h/2))
    }
}

struct EyeCanvas: View {
    let frame: FaceFrame
    let scale: Double
    var scanHeight: Double? = nil

    var body: some View {
        Canvas(opaque: true) { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            var face = context
            let c = frame.pivot
            face.translateBy(x: c.x, y: c.y)
            face.rotate(by: .degrees(frame.angle))
            face.translateBy(x: -c.x, y: -c.y)
            if frame.moonBehind {
                draw(frame.right, side: 1, in: face)
                face.fill(frame.left.path(1 / scale), with: .color(.black))
            }
            draw(frame.left, side: -1, in: face)
            if !frame.moonBehind { draw(frame.right, side: 1, in: face) }
            if frame.sleep > 0.01 { sleepZs(face, size) }
            if let spark = frame.spark {
                let center = CGPoint(x: size.width * (0.5 + 0.4 * spark.x),
                                     y: size.height * (0.5 + 0.4 * spark.y))
                let w = frame.left.line
                func circle(_ radius: Double) -> Path {
                    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                           width: 2 * radius, height: 2 * radius))
                }
                let gold = Color(red: 1, green: 243/255, blue: 160/255)
                let core = Color(red: 1, green: 251/255, blue: 224/255)
                context.opacity = spark.intensity
                context.blendMode = .plusLighter
                context.fill(circle(w * 1.2), with: .radialGradient(
                    Gradient(colors: [gold.opacity(0.32), gold.opacity(0)]),
                    center: center, startRadius: 0, endRadius: w * 1.2))
                context.fill(circle(w * 0.18), with: .color(core.opacity(0.6)))
            }
            if frame.look.scan {
                context.opacity = 1
                context.blendMode = .normal
                scanLines(context, size)
            }
        }
    }

    private func scanLines(_ g: GraphicsContext, _ size: CGSize) {
        // Snap the period to physical pixels so stripes stay still while the eyes move.
        let step = max(2, ((scanHeight ?? size.height) * scale / frame.look.scanCount).rounded()) / scale
        let edge = frame.look.scanThickness / 2
        let fade = min(0.12, (1 - 2 * edge) / 3)
        var dark = Path(), soft = Path()
        for y in stride(from: 0.5 / scale, to: size.height + step, by: step) {
            func band(_ fraction: Double) -> CGRect {
                let h = fraction * step
                return CGRect(x: 0, y: y - h, width: size.width, height: h * 2)
            }
            dark.addRect(band(edge))
            soft.addRect(band(edge + fade))
        }
        g.fill(soft, with: .color(.black.opacity(0.3)))
        g.fill(dark, with: .color(.black.opacity(0.714)))
    }

    // EyeDrawing.kt drawEye and drawHoloEye.
    private func draw(_ eye: Eye, side: Double, in context: GraphicsContext) {
        let w = eye.line, t = frame.time, pixel = 1 / scale
        var g = context
        g.blendMode = .plusLighter
        func stroke(_ path: Path, _ color: Color, _ width: Double, _ alpha: Double) {
            g.opacity = min(1, alpha * eye.light)
            g.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        let look = frame.look
        let ring = eye.path(pixel)
        guard look.holo else {
            g.blendMode = .normal
            stroke(ring, Color(red: 242/255, green: 1, blue: 1), w, 1)
            return
        }
        let previous = frame.history.last.map { side < 0 ? $0.0 : $0.1 } ?? eye
        if look.trail {
            let motion = min(1, hypot(previous.x - eye.x, previous.y - eye.y) / max(0.01, w * 0.3))
            let fade = motion * motion * (3 - 2 * motion)
            let history = frame.history.suffix(Int(look.trailLength))
            for (i, pair) in history.enumerated() {
                let old = side < 0 ? pair.0 : pair.1
                if look.soft {
                    guard motion > 0.001 && eye.height > w else { continue }
                    stroke(old.path(pixel), cyan, w * 0.65, 0.08 * fade * Double(i + 1) / look.trailLength)
                } else if hypot(old.x - eye.x, old.y - eye.y) > w * 0.1 {
                    let color = i.isMultiple(of: 2) || !look.fringes ? cyan : magenta
                    stroke(old.path(pixel), color, w * 0.7, 0.25 * Double(i + 1) / Double(history.count + 1))
                }
            }
        }
        if look.glow > 0 {
            stroke(ring, .white, w * 2.6, 0.05 * look.glow)
            stroke(ring, Color(red: 207/255, green: 251/255, blue: 1), w * 1.7, 0.09 * look.glow)
        }
        if look.fringes {
            let lagX = max(-w, min(w, previous.x - eye.x)) / 2
            let lagY = max(-w, min(w, previous.y - eye.y)) / 2
            let phase = t * look.fringeSpeed
            let drift = w * look.fringeSize * (look.soft
                ? 0.10 + 0.025 * sin(phase * 1.1 + side)
                : 0.12 + 0.05 * sin(phase * 2.3 + side))
            let a = phase * (look.soft ? 0.85 : 1.6) + side * 1.1
            let dx = cos(a) * drift, dy = sin(a * 0.7) * drift
            let width = w * (look.soft ? 0.86 : 0.9)
            let alpha = look.soft ? 0.68 : 0.95
            stroke(eye.path(pixel, dx: dx + lagX, dy: dy + lagY), cyan, width, alpha)
            stroke(eye.path(pixel, dx: -dx + lagX/2, dy: -dy + lagY/2), magenta, width, alpha)
        }
        let core = look.fringes ? w * 0.72 : w
        stroke(ring, .white, core, 1)
        if look.sheen > 0 {
            let phase = t * (look.soft ? 0.04 : 0.08) * side
            let colors = (0...12).map { sheenAt(Double($0) / 12 + phase) }
            let center = CGPoint(x: eye.x, y: eye.y)
            g.blendMode = .multiply
            g.opacity = min(1, (look.soft ? 0.42 : 0.6) * look.sheen * eye.light)
            g.stroke(ring, with: .conicGradient(Gradient(colors: colors), center: center, angle: .zero),
                     style: StrokeStyle(lineWidth: core, lineCap: .round))
            g.blendMode = .plusLighter
        }
        if look.edges {
            stroke(eye.path(pixel, grow: w * 0.44), .white, w * 0.08, 0.85)
            stroke(eye.path(pixel, grow: -w * 0.44), .white, w * 0.08, 0.55)
        }
        if look.glint && eye.sweep >= 359.5 {
            let start = (t * 50 + side * 120).truncatingRemainder(dividingBy: 360)
            var arc = Path()
            arc.addArc(center: .zero, radius: 1, startAngle: .degrees(start),
                       endAngle: .degrees(start + 30), clockwise: false)
            let transform = CGAffineTransform(translationX: eye.x, y: eye.y)
                .scaledBy(x: (eye.width + w) / 2, y: (eye.height + w) / 2)
            stroke(arc.applying(transform), .white, w * 0.18, 0.7)
        }
    }

    private func sleepZs(_ context: GraphicsContext, _ size: CGSize) {
        var g = context
        g.blendMode = .plusLighter
        let eye = frame.right, d = eye.width
        let w = min(size.height, size.width * 0.76) * 0.42 * 0.15 * frame.look.ring
        for i in 0..<3 {
            let p = (frame.time + Double(i) * 1.5).truncatingRemainder(dividingBy: 4.5) / 4.5
            let x = eye.x + d * (0.5 + p * 0.3 + sin(p * 2 * .pi) * 0.04)
            let y = eye.y - d * (0.15 + p * 0.65)
            let h = w * (0.9 + 1.6 * p) / 2
            var z = Path()
            z.addLines([CGPoint(x: x-h, y: y-h), CGPoint(x: x+h, y: y-h),
                        CGPoint(x: x-h, y: y+h), CGPoint(x: x+h, y: y+h)])
            g.opacity = sin(p * .pi) * 0.55 * frame.sleep
            g.stroke(z, with: .color(cyan.opacity(0.4)), style: StrokeStyle(lineWidth: w * 0.66, lineCap: .round, lineJoin: .round))
            g.stroke(z, with: .color(.white), style: StrokeStyle(lineWidth: w * 0.22, lineCap: .round, lineJoin: .round))
        }
    }

}
