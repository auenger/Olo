import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
precondition(args.count == 3, "Usage: GenerateIcons input.png output.png")
let from = URL(fileURLWithPath: args[1]) as CFURL
let to = URL(fileURLWithPath: args[2]) as CFURL
guard let source = CGImageSourceCreateWithURL(from, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                          bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("Couldn't load icon source")
}
// iOS applies its own shape. macOS receives the same artwork with transparent outside corners.
let frame = CGRect(x: 58, y: 58, width: 908, height: 908)
ctx.addPath(CGPath(roundedRect: frame, cornerWidth: 203, cornerHeight: 203, transform: nil))
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(image, in: frame)
guard let png = CGImageDestinationCreateWithURL(to, UTType.png.identifier as CFString, 1, nil),
      let output = ctx.makeImage() else { fatalError("Couldn't write icon") }
CGImageDestinationAddImage(png, output, nil)
precondition(CGImageDestinationFinalize(png))
