import AppKit
import SwiftUI

// Exercise the same SwiftUI buttons in an offscreen host. Events go only to this window.
@main
struct MotionTabsCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let window = NSWindow(contentRect: NSRect(x: -3000, y: 0, width: 480, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        var selection = MotionCategory.idle
        let binding = Binding(get: { selection }, set: { selection = $0 })
        func mount() {
            let tabs = MotionTabs(selection: binding).frame(width: 480, height: 100)
            window.contentView = NSHostingView(rootView: tabs)
            window.orderFront(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        }
        mount()
        let order: [MotionCategory] = [.expressions, .ambient, .idle, .ambient, .expressions, .idle]
        for i in 0..<36 {
            let expected = order[i % order.count]
            let index = MotionCategory.allCases.firstIndex(of: expected)!
            // Three equal 158 pt targets with 3 pt of outer padding.
            let x = 3 + index * 158 + [8, 79, 150][(i / order.count) % 3]
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: 50), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: i, clickCount: 1, pressure: 1)!
                window.sendEvent(event)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.025))
            if i.isMultiple(of: 5) { mount() }
            precondition(selection == expected, "Expected \(expected), got \(selection) at x=\(x)")
        }
        print("PASS: 36 motion tab clicks with repeated view remounts")
    }
}
