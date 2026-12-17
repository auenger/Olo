import SwiftUI
import AppKit

@main struct ReplyCardCheck {
    final class Model: ObservableObject {
        @Published var expanded = false
    }

    struct Host: View {
        @ObservedObject var model: Model
        var body: some View {
            ReplyCard(question: "为什么月亮有时会在白天出现？",
                      answer: String(repeating: "月亮也会在白天升起。", count: 60),
                      latency: "首句起播", expanded: $model.expanded)
                .frame(width: model.expanded ? 330 : 190, height: model.expanded ? 240 : nil)
                .frame(width: 330, height: 240, alignment: .topLeading)
        }
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let model = Model()
        let window = NSWindow(contentRect: NSRect(x: -3000, y: 0, width: 330, height: 240),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Host(model: model))
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        func tap(_ point: NSPoint) {
            for event in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: event, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        for _ in 0..<3 {
            tap(NSPoint(x: 100, y: 210))
            precondition(model.expanded)
            tap(NSPoint(x: 296, y: 210))
            precondition(!model.expanded)
        }
        print("PASS: open and collapse long reply three times")
    }
}
