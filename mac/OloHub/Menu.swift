import SwiftUI

private let windowID = "controller"

final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    @Published var page = ControllerPage.devices
    var openController: OpenWindowAction?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let openController else { return true }
        openController(id: windowID)
        return false
    }
}

@main
struct OloHub: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(InterfaceLanguage.key) private var language = "system"
    @StateObject private var host = OloHost()
    @AppStorage("showMenuIcon") private var showMenuIcon = true

    var body: some Scene {
        Window(HubBuild.name, id: windowID) {
            MainWindow(host: host, showMenuIcon: $showMenuIcon, delegate: delegate).id(language)
        }
        .defaultSize(width: 800, height: 540)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(uiText("设置…")) {
                    delegate.page = .settings
                    delegate.openController?(id: windowID)
                }
                .keyboardShortcut(",")
            }
        }

        MenuBarExtra(isInserted: $showMenuIcon) {
            ControllerMenu(host: host, delegate: delegate).id(language)
        } label: {
            Image(nsImage: OloMenuGlyph.image).accessibilityLabel("Olo Hub")
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct ControllerMenu: View {
    @ObservedObject var host: OloHost
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(uiText(host.summary))
        Button(uiText("打开 Olo Hub")) {
            delegate.page = .devices
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: windowID)
        }
        Button(uiText("主动控制…")) {
            delegate.page = .push
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: windowID)
        }
        if host.online {
            Button(uiText("测试表情")) { host.testEyes() }
        }
        Divider()
        Button(uiText("退出 Olo Hub")) { NSApp.terminate(nil) }
    }
}
