import SwiftUI

enum ControllerPage: String, CaseIterable {
    case devices = "连接设备"
    case push = "主动控制"
    case voice = "语音与 Agent"
    case monitor = "Agent 监听"
    case settings = "设置"

    var symbol: String { self == .monitor ? "bell.badge" : self == .devices ? "iphone" : self == .push ? "paperplane" : self == .voice ? "waveform" : "slider.horizontal.3" }
}

extension OloHost {
    var summary: String {
        if online { return "手机已连接" }
        if reconnecting { return "等待自动重连" }
        if awaitingApproval { return "等待 Mac 批准" }
        if code != nil { return "等待输入配对码" }
        return active ? "配对中" : "未连接"
    }
}

private extension View {
    @ViewBuilder func sidebarFocusStyle() -> some View {
        if #available(macOS 14, *) {
            focusEffectDisabled()
        } else {
            self
        }
    }
}

struct MainWindow: View {
    @ObservedObject var host: OloHost
    @Binding var showMenuIcon: Bool
    @ObservedObject var delegate: AppDelegate
    @FocusState private var focusedPage: ControllerPage?
    @AppStorage(InterfaceLanguage.key) private var language = "system"
    @AppStorage("appearance") private var appearance = Appearance.system
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var scheme
    private var colors: Palette { Palette(appearance.scheme ?? scheme) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            colors.line.frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(uiText(delegate.page.rawValue))
                        .font(.system(size: 25, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    if delegate.page == .devices {
                        DevicePanel(host: host, colors: colors)
                        if host.online {
                            Button(uiText("查看语音与 Agent")) { delegate.page = .voice }
                                .buttonStyle(ActionStyle(primary: false))
                        }
                    } else if delegate.page == .push {
                        PushPanel(host: host, colors: colors)
                    } else if delegate.page == .monitor {
                        AgentPanel(monitor: host.monitor, host: host, colors: colors)
                    } else if delegate.page == .voice {
                        VoicePanel(host: host, colors: colors)
                    } else {
                        settings
                    }
                }
                .frame(maxWidth: 600, alignment: .leading)
                .padding(34)
                .frame(maxWidth: .infinity)
            }
            .id(delegate.page)
        }
        .frame(minWidth: 690, minHeight: 480)
        .background(colors.page)
        .foregroundStyle(colors.text)
        .preferredColorScheme(appearance.scheme)
        .onAppear {
            delegate.openController = openWindow
            host.restorePairing()
            if UserDefaults.standard.object(forKey: "localControlAPI") as? Bool ?? true { host.api.start() }
        }
        .onChange(of: delegate.page) { page in
            if focusedPage != nil { focusedPage = page }
        }
        .onChange(of: host.awaitingApproval) { pending in
            if pending { delegate.page = .devices }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            OloSignature(colors: colors)
                .padding(.horizontal, 10).padding(.vertical, 21)
            ForEach(ControllerPage.allCases, id: \.self) { item in
                let selected = item == delegate.page
                Button {
                    delegate.page = item
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol).font(.system(size: 15)).frame(width: 18)
                        Text(uiText(item.rawValue)).font(.system(size: 13, weight: selected ? .medium : .regular))
                    }
                    .foregroundStyle(selected || focusedPage == item ? colors.text : colors.body)
                    .padding(.horizontal, 13)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                    .background(selected ? colors.line : Color.clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focused($focusedPage, equals: item)
                .sidebarFocusStyle()
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
            Button {
                delegate.page = .devices
            } label: {
                HStack(spacing: 9) {
                    Circle().fill(host.online ? colors.firefly : colors.secondary)
                        .frame(width: 7, height: 7)
                    Text(uiText(host.summary)).font(.callout)
                }
                .foregroundStyle(colors.body)
                .padding(14)
            }
            .buttonStyle(.plain)
            .help(uiText("查看设备连接"))
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
        .frame(width: 182)
        .background(colors.sidebar)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label(uiText("语言"), systemImage: "globe").font(.headline)
                Spacer()
                Picker(uiText("语言"), selection: $language) {
                    Text(uiText("跟随系统")).tag("system")
                    Text("简体中文").tag("zh")
                    Text("English").tag("en")
                }.labelsHidden().pickerStyle(.segmented).frame(width: 250)
            }
            colors.line.frame(height: 1)
            HStack {
                Text(uiText("外观")).font(.headline)
                Spacer()
                Picker(uiText("外观"), selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { mode in
                        Text(uiText(mode.title)).tag(mode)
                    }
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 204)
            }
            colors.line.frame(height: 1)
            #if !OLO_DEVELOPMENT
            LoginItem(colors: colors)
            colors.line.frame(height: 1)
            #endif
            Toggle(isOn: $showMenuIcon) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(uiText("在菜单栏显示 Olo Hub")).font(.headline)
                    Text(uiText("快速查看连接状态、打开主窗口或测试表情。"))
                        .foregroundStyle(colors.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch).tint(colors.switchOn)
            .accessibilityLabel(uiText("在菜单栏显示 Olo Hub"))
            colors.line.frame(height: 1)
            Text(uiText("关闭窗口后，连接会继续保持。点击 Dock 图标可重新打开窗口。"))
                .foregroundStyle(colors.body)
            MemoryPanel(memory: .shared, colors: colors, busy: host.turn.busy)
            Button(uiText("语音与 Agent 设置")) { delegate.page = .voice }
                .buttonStyle(ActionStyle(primary: false))
        }
    }
}

private struct DevicePanel: View {
    @ObservedObject var host: OloHost
    let colors: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: host.online ? "iphone.radiowaves.left.and.right" : "iphone")
                    .font(.system(size: 24, weight: .light))
                    .frame(width: 42, height: 42)
                    .background(colors.chip, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(uiText("手机")).font(.system(size: 16, weight: .semibold))
                    Text(uiText(host.active ? host.summary : host.status))
                        .foregroundStyle(colors.body)
                }
                Spacer(minLength: 0)
                if !host.active && host.remembered {
                    Button(uiText("恢复连接")) { host.resumePhone() }.buttonStyle(ActionStyle(primary: true))
                }
                if !host.active || host.reconnecting {
                    Button(uiText("开始配对")) { host.start() }.buttonStyle(ActionStyle(primary: true))
                }
            }
            if host.active {
                colors.line.frame(height: 1)
                if host.online {
                    Label(uiText(host.turn.status), systemImage: "waveform")
                    Text(uiText(host.warmStatus)).font(.caption).foregroundStyle(colors.secondary)
                } else {
                    Text(uiText(host.status)).textSelection(.enabled)
                }
                if let code = host.code {
                    Text(verbatim: code)
                        .font(.system(size: 46, weight: .medium, design: .monospaced))
                        .tracking(8)
                        .frame(maxWidth: .infinity)
                        .privacySensitive()
                        .accessibilityLabel(uiText("配对码 " + code.map(String.init).joined(separator: " ")))
                }
                HStack(spacing: 10) {
                    if host.online {
                        Button(uiText("测试表情")) { host.testEyes() }.buttonStyle(ActionStyle(primary: true))
                    } else if host.awaitingApproval {
                        Button(uiText("允许配对")) { host.approve() }.buttonStyle(ActionStyle(primary: true))
                    }
                    Button(uiText(host.online ? "断开连接" : host.reconnecting ? "暂停重连" : "取消配对")) { host.stop() }
                        .buttonStyle(ActionStyle(primary: false))
                }
            }
            if host.remembered {
                HStack {
                    Text(uiText("重启后自动连接上次配对的手机")).foregroundStyle(colors.secondary)
                    Spacer()
                    Button(uiText("忘记手机"), role: .destructive) { host.forgetPhone() }
                }
            }
            if !host.trustError.isEmpty { Text(uiText(host.trustError)).foregroundStyle(colors.spark) }
        }
        .padding(18)
        .background(colors.raised, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(colors.line))

        if host.online {
            note("在手机设置选择转写或对话。音频和文字未加密，仅限可信内网测试。")
        } else if host.reconnecting {
            note("请在同一局域网打开手机上的 Olo。更换手机时点「开始配对」。")
        } else if host.code != nil {
            note("保留开头的 0，在出码后 90 秒内完成输入和批准。遇到陌生请求，请取消配对。")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text(uiText("Olo Link 配对步骤")).font(.headline)
                step("1", "将 Mac 和手机接入同一局域网，允许本地网络访问。")
                step("2", "在 Mac 开始配对。打开手机的 Olo 设置，点「连接 Mac」，选择上方显示的名称。")
                step("3", "在手机输入四位配对码，点「确认」，再回到 Mac 批准。")
            }
            colors.line.frame(height: 1)
            note("仅在手动开始后开放发现，最长 2 分钟。一次只能连接一台手机。")
        }
    }

    private func step(_ number: String, _ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number).font(.system(size: 12, weight: .medium))
                .frame(width: 22, height: 22).background(colors.line, in: Circle())
            Text(uiText(title)).lineSpacing(3).foregroundStyle(colors.body)
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Label(uiText(text), systemImage: "info.circle")
            .font(.callout).foregroundStyle(colors.secondary)
    }
}
