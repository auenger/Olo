import SwiftUI
import AppKit

// Render the same eye paths, gaze and idle sequence as the phone.
@main struct Banner {
    @MainActor static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let face = FacePlayer()
        let size = CGSize(width: 606, height: 348)
        let lime = Color(red: 0.79, green: 0.87, blue: 0.47)
        for i in 0..<180 {
            let time = Double(i) / 20
            if i == 40 { face.preview(IdleMove.firefly) }
            face.advance(size: size, scale: 2, now: time)
            guard i >= 30, let frame = face.frame else { continue }
            try autoreleasepool {
                let view = HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Olo").font(.system(size: 110, weight: .semibold, design: .rounded)).tracking(-6)
                        Text("Give your AI a face.").font(.system(size: 33, weight: .medium, design: .rounded))
                        HStack(spacing: 12) {
                            Circle().fill(lime).frame(width: 9, height: 9)
                            Text("iPhone  ·  Android  ·  Mac").font(.system(size: 19, weight: .medium, design: .monospaced))
                        }.foregroundStyle(lime).padding(.top, 18)
                    }.foregroundStyle(Color(white: 0.97)).frame(width: 400, alignment: .leading)
                    EyeCanvas(frame: frame, scale: 2).frame(width: size.width, height: size.height)
                }.padding(.leading, 84).padding(.trailing, 30).frame(height: 398).background(.black)
                let image = ImageRenderer(content: view)
                let bitmap = NSBitmapImageRep(cgImage: image.cgImage!)
                try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(String(format: "%03d.png", i-30)))
            }
        }
    }
}
