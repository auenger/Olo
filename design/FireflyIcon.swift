import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Reframe the existing PNG from ios/Checks/Preview.swift ("firefly") without drawing new art.
let args = CommandLine.arguments
precondition(args.count == 3)
guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil),
      let frame = CGImageSourceCreateImageAtIndex(src, 0, nil),
      let cs = CGColorSpace(name: CGColorSpace.sRGB),
      let draw = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                           bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("Can't load the Olo firefly frame") }
let size = CGSize(width: 1024, height: 1024)
draw.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
draw.fill(CGRect(origin: .zero, size: size))
let width: CGFloat = 1480
let height = width * CGFloat(frame.height) / CGFloat(frame.width)
draw.interpolationQuality = .high
draw.draw(frame, in: CGRect(x: 512 - width * 0.64, y: 512 - height * 0.55, width: width, height: height))
guard let icon = draw.makeImage(),
      let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL,
                                               UTType.png.identifier as CFString, 1, nil) else {
    fatalError("Can't create the app icon")
}
CGImageDestinationAddImage(out, icon, nil)
precondition(CGImageDestinationFinalize(out))
