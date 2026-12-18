import SwiftUI
import ServiceManagement

struct LoginItem: View {
    let colors: Palette
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { status == .enabled }, set: change)) {
                Label(uiText("登录 Mac 时启动 Olo Hub"), systemImage: "power").font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch).tint(colors.switchOn)
            .disabled(status == .requiresApproval)
            if status == .requiresApproval || errorMessage != nil {
                Text(errorMessage ?? uiText("请在系统设置的登录项中允许 Olo Hub。"))
                    .foregroundStyle(colors.secondary)
                Button(uiText("打开登录项设置")) { SMAppService.openSystemSettingsLoginItems() }
            }
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        status = SMAppService.mainApp.status
        errorMessage = nil
    }

    private func change(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            errorMessage = error.localizedDescription
        }
        status = SMAppService.mainApp.status
    }
}
