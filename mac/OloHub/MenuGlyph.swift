import AppKit

enum OloMenuGlyph {
    static let image: NSImage = {
        let size = NSSize(width: 23, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            func ring(_ rect: NSRect) {
                let outline = NSBezierPath(ovalIn: rect)
                outline.appendOval(in: rect.insetBy(dx: 1.65, dy: 1.65))
                outline.windingRule = .evenOdd
                outline.fill()
            }
            ring(NSRect(x: 1, y: 3, width: 9.2, height: 12))
            ring(NSRect(x: 13, y: 3.8, width: 8.3, height: 10.4))
            NSBezierPath(ovalIn: NSRect(x: 16.45, y: 8.7, width: 1.8, height: 1.8)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Olo 萤火虫眼睛"
        return image
    }()
}
