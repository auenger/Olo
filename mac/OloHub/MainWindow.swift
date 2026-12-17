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
        if online { return "已连接 iPhone" }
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
                    Text(delegate.page.rawValue)
                        .font(.system(size: 25, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    if delegate.page == .devices {
                        DevicePanel(host: host, colors: colors)
                        if host.online {
                            Button("查看语音与 Agent") { delegate.page = .voice }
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
                        Text(item.rawValue).font(.system(size: 13, weight: selected ? .medium : .regular))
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
                    Text(host.summary).font(.callout)
                }
                .foregroundStyle(colors.body)
                .padding(14)
            }
            .buttonStyle(.plain)
            .help("查看设备连接")
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
        .frame(width: 182)
        .background(colors.sidebar)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("外观").font(.headline)
                Spacer()
                Picker("外观", selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 204)
            }
            colors.line.frame(height: 1)
            Toggle(isOn: $showMenuIcon) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("在菜单栏显示 Olo Hub").font(.headline)
                    Text("快速查看连接状态、打开主窗口或测试表情。")
                        .foregroundStyle(colors.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch).tint(colors.switchOn)
            .accessibilityLabel("在菜单栏显示 Olo Hub")
            colors.line.frame(height: 1)
            Text("关闭窗口后，连接会继续保持。点击 Dock 图标可重新打开窗口。")
                .foregroundStyle(colors.body)
            Button("语音与 Agent 设置") { delegate.page = .voice }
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
                    Text("iPhone").font(.system(size: 16, weight: .semibold))
                    Text(host.active ? host.summary : host.status)
                        .foregroundStyle(colors.body)
                }
                Spacer(minLength: 0)
                if !host.active {
                    Button("开始配对") { host.start() }.buttonStyle(ActionStyle(primary: true))
                }
            }
            if host.active {
                colors.line.frame(height: 1)
                if host.online {
                    Label(host.turn.status, systemImage: "waveform")
                    Text(host.warmStatus).font(.caption).foregroundStyle(colors.secondary)
                } else {
                    Text(host.status).textSelection(.enabled)
                }
                if let code = host.code {
                    Text(verbatim: code)
                        .font(.system(size: 46, weight: .medium, design: .monospaced))
                        .tracking(8)
                        .frame(maxWidth: .infinity)
                        .privacySensitive()
                        .accessibilityLabel("配对码 " + code.map(String.init).joined(separator: " "))
                }
                HStack(spacing: 10) {
                    if host.online {
                        Button("测试表情") { host.testEyes() }.buttonStyle(ActionStyle(primary: true))
                    } else if host.awaitingApproval {
                        Button("允许配对") { host.approve() }.buttonStyle(ActionStyle(primary: true))
                    }
                    Button(host.online ? "断开连接" : "取消配对") { host.stop() }
                        .buttonStyle(ActionStyle(primary: false))
                }
            }
        }
        .padding(18)
        .background(colors.raised, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(colors.line))

        if host.online {
            note("在 iPhone 设置选择转写或对话。音频和文字未加密，仅限可信内网测试。")
        } else if host.code != nil {
            note("保留开头的 0，在出码后 90 秒内完成输入和批准。遇到陌生请求，请取消配对。")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text("Olo Link 配对步骤").font(.headline)
                step("1", "将 Mac 和 iPhone 接入同一局域网，允许本地网络访问。")
                step("2", "在 Mac 开始配对。打开 iPhone 的 Olo 设置，点「连接 Mac」，选择上方显示的名称。")
                step("3", "在 iPhone 输入四位配对码，点「确认」，再回到 Mac 批准。")
            }
            colors.line.frame(height: 1)
            note("仅在手动开始后开放发现，最长 2 分钟。一次只能连接一台 iPhone。")
        }
    }

    private func step(_ number: String, _ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number).font(.system(size: 12, weight: .medium))
                .frame(width: 22, height: 22).background(colors.line, in: Circle())
            Text(title).lineSpacing(3).foregroundStyle(colors.body)
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Label(text, systemImage: "info.circle")
            .font(.callout).foregroundStyle(colors.secondary)
    }
}
