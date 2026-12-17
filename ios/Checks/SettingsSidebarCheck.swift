import AppKit
import SwiftUI

// Mount the production sidebar at compact landscape sizes, with the final
// item selected on open and after navigating from a different page.
@main
struct SettingsSidebarCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let samples = [
            MotionSample(title: "萤火虫") { $0.preview(IdleMove.firefly) },
            MotionSample(title: "开心") { $0.preview(Expression.happy) },
            MotionSample(title: "点头") { $0.preview(ExtraMove.nod) },
            MotionSample(title: "下雪") { $0.preview(AmbientEffect.snow) }
        ]
        for sample in samples {
            for time in [0.0, 0.2, 13.0] {
                sample.advance(look: EyePreset.soft.look, size: CGSize(width: 150, height: 75), scale: 2, time: time)
                precondition(sample.player.moving == (time < 13))
                if sample.title == "下雪" && time == 0.2 {
                    precondition(sample.player.activeAmbient?.effect == .snow)
                }
            }
        }
        print("PASS: all four settings preview types start and return to idle")
        for h: CGFloat in [320, 375, 414, 540] {
            let width = min(222, h * 0.5)
            let window = NSWindow(contentRect: NSRect(x:-3000, y:0, width:width, height:h),
                                  styleMask:[.borderless], backing:.buffered, defer:false)
            window.appearance = NSAppearance(named:.darkAqua)
            let selection = Selection()
            let view = NSHostingView(rootView: Panel(selection:selection, height:h).frame(width:width,height:h))
            window.contentView = view
            window.orderFront(nil)
            for page in [SettingsPage.power, .eyes, .power] {
                selection.page = page
                RunLoop.main.run(until: Date().addingTimeInterval(0.25))
                view.layoutSubtreeIfNeeded()
                guard let scroll = findScroll(view), let document = scroll.documentView else { fatalError("Missing menu") }
                let visible = scroll.documentVisibleRect
                precondition(scroll.frame.height < h * 0.75)
                if page == .eyes { precondition(visible.minY < 2) }
                else { precondition(visible.maxY >= document.bounds.maxY - 2) }
            }
            window.orderOut(nil)
        }
        print("PASS: pinned preview and first/last selection at four landscape heights")
    }

    @MainActor static func findScroll(_ view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for child in view.subviews {
            if let scroll = findScroll(child) { return scroll }
        }
        return nil
    }

    final class Selection: ObservableObject {
        @Published var page = SettingsPage.power
    }

    struct Panel: View {
        @ObservedObject var selection: Selection
        let height: CGFloat
        var body: some View {
            SettingsSidebar(selection: $selection.page, look: EyePreset.soft.look, online: false,
                            height: height, accent: .green)
        }
    }
}
