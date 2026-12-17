import SwiftUI
import AppKit

@main struct PairingPadCheck {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        final class State: ObservableObject {
            @Published var code = PairingCode()
            var submitted = [String]()
        }
        struct Host: View {
            @ObservedObject var state: State
            var body: some View {
                NumberPad(code: $state.code) { state.submitted.append(state.code.digits) }
                    .frame(width: 270, height: 208)
            }
        }
        let state = State()
        let window = NSWindow(contentRect: NSRect(x: -3000, y: 0, width: 270, height: 208),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Host(state: state))
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        func tap(_ index: Int) {
            let point = NSPoint(x: 42 + (index % 3) * 93, y: 185 - (index / 3) * 54)
            for event in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: event, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: index, clickCount: 1, pressure: 1)!)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.025))
        }
        for number in 1...9 {
            tap(number - 1)
            precondition(state.code.digits == String(number))
            tap(9)
        }
        tap(9)
        tap(10)
        tap(10)
        tap(11)
        precondition(state.submitted.isEmpty)
        tap(2)
        tap(7)
        tap(0)
        precondition(state.code.digits == "0038")
        tap(9)
        tap(6)
        tap(11)
        precondition(state.submitted == ["0037"])
        print("PASS: all keypad targets, leading zeros, length, delete and confirm")
        for width in [330, 502] {
            let preview = PairingPad(code: .constant(state.code), device: "Olo MacBook Pro", submit: {}, cancel: {})
                .font(.system(size: 15)).frame(width: CGFloat(width)).padding(16)
                .tint(Color(red: 0.35, green: 0.44, blue: 0.12)).background(Color.white)
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: preview)
            renderer.scale = 2
            let image = NSBitmapImageRep(cgImage: renderer.cgImage!)
            try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/tmp/OloPairing-\(width).png"))
        }
    }
}
