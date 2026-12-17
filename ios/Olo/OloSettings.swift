import SwiftUI

enum SettingsPage: String, CaseIterable {
    case eyes = "Olo Eyes", motion = "互动与动效", mac = "连接 Mac", voice = "语音对话", pi = "Pi 助手", reader = "语音播报", power = "常驻与节能"

    var symbol: String {
        switch self {
        case .eyes: "eye"
        case .motion: "sparkles"
        case .mac: "desktopcomputer"
        case .voice: "waveform"
        case .pi: "brain"
        case .reader: "speaker.wave.2"
        case .power: "leaf"
        }
    }
}

struct OloSettings: View {
    @AppStorage(InterfaceLanguage.key) private var language = "system"
    @ObservedObject var controls: Interaction
    @ObservedObject var player: FacePlayer
    @ObservedObject private var phone = OloPhone.shared
    @AppStorage("conversationEffects") private var conversationEffects = true
    @AppStorage("readReply") private var readReply = true
    @AppStorage("idleMoves") private var idleMoves = true
    @FocusState private var focused: SettingsField?
    @State private var keyboardHeight: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }
    private var accent: Color { dark ? Color(red: 0.79, green: 0.87, blue: 0.47) : Color(red: 0.35, green: 0.44, blue: 0.12) }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ScrollView { sidebar(height: geo.size.height) }
                    .frame(width: min(222, geo.size.width * 0.27))
                    .background(Color.primary.opacity(0.025))
                Divider()
                VStack(spacing: 0) {
                    HStack {
                        Text(uiText(controls.page.rawValue)).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Menu {
                            Picker(uiText("语言"), selection: $language) {
                                Text(uiText("跟随系统")).tag("system")
                                Text("简体中文").tag("zh")
                                Text("English").tag("en")
                            }
                        } label: {
                            Image(systemName: "globe").frame(width: 44, height: 44)
                        }.accessibilityLabel(uiText("语言"))
                        Button(uiText("完成")) { controls.expanded = false }
                            .font(.subheadline.bold())
                            .foregroundStyle(dark ? Color.black : .white)
                            .padding(.horizontal, 20).frame(height: 36)
                            .background(dark ? Color.white : Color(white: 0.22), in: Capsule())
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 6)
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                switch controls.page {
                                case .eyes: LookEditor(look: $player.look)
                                case .motion: motion
                                case .mac:
                                    ControllerPairingSheet(onTestEyes: { player.preview(Expression.happy) },
                                                           voice: { controls.page = .voice })
                                case .voice: voice
                                case .pi: PiPanel(phone: phone) { controls.page = .voice }
                                case .reader: SpeechPanel()
                                case .power: EnergyPanel(controls: controls)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("settingsTop")
                            .padding(.horizontal, 22).padding(.bottom, 26)
                        }
                        .id(controls.page)
                        .scrollDismissesKeyboard(.interactively)
                        .padding(.bottom, keyboardHeight)
                        .onChange(of: focused) {
                            if let focused { proxy.scrollTo(focused, anchor: .center) }
                        }
                        .onChange(of: keyboardHeight) {
                            if let focused { proxy.scrollTo(focused, anchor: .center) }
                        }
                        .onChange(of: phone.entering) {
                            if phone.entering { proxy.scrollTo("settingsTop", anchor: .top) }
                        }
                    }
                }
            }
            .environment(\.previewHeight, geo.size.height)
            .padding(.horizontal, geo.size.width > 760 ? 48 : 20)
        }
        .onChange(of: controls.page) {
            focused = nil
            keyboardHeight = 0
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { event in
            guard let keyboard = event.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
                  let screen = (event.object as? UIScreen) ?? UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene }).first?.screen else { return }
            keyboardHeight = focused == nil ? 0 : screen.bounds.intersection(keyboard).height
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
        }
        .font(.subheadline)
        .toggleStyle(.switch)
        .tint(accent)
        .background((dark ? Color(white: 0.095) : Color(red: 0.95, green: 0.95, blue: 0.93)).ignoresSafeArea())
    }

    private func sidebar(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                HStack(spacing: 4) {
                    Ellipse().stroke(lineWidth: 1.6).frame(width: 13, height: 16)
                    Ellipse().stroke(lineWidth: 1.6).frame(width: 11, height: 14)
                        .overlay(Circle().fill(accent).frame(width: 4, height: 4))
                }
                Text("Olo").font(.system(.title3, design: .rounded, weight: .semibold))
            }.frame(height: 40)
            if height >= 458 {
                LiveEyes(look: player.look)
                    .frame(height: min(118, height - 412))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.bottom, 6)
            }
            ForEach(SettingsPage.allCases, id: \.self) { page in
                let selected = controls.page == page
                Button { controls.page = page } label: {
                    HStack(spacing: 10) {
                        Image(systemName: page.symbol).frame(width: 20)
                        Text(uiText(page.rawValue)).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        if page == .mac && phone.online {
                            Circle().fill(accent).frame(width: 7, height: 7)
                        }
                    }
                    .fontWeight(selected ? .semibold : .regular)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(selected ? Color.primary.opacity(0.09) : .clear, in: Capsule())
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    @ViewBuilder private var motion: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle(isOn: Binding(get: { controls.enabled }, set: { _ in controls.toggleCamera() })) {
                Label(uiText("人脸跟随"), systemImage: "viewfinder")
            }.disabled(controls.busy)
            Text(uiText(controls.cameraNote)).font(.caption).foregroundStyle(.secondary)
            LabeledContent(uiText("人脸检测间隔")) {
                Picker(uiText("人脸检测间隔"), selection: $controls.trackingInterval) {
                    ForEach(TrackingInterval.allCases, id: \.self) { interval in
                        Text(uiText("\(interval.rawValue) 毫秒")).tag(interval)
                    }
                }.pickerStyle(.menu).labelsHidden()
            }
            Button(uiText("调整自适应节能与恢复策略")) { controls.page = .power }
                .font(.caption).frame(minHeight: 36)
            Divider()
            Toggle(isOn: $idleMoves) { Label(uiText("待机动效"), systemImage: "sparkles") }
                .onChange(of: idleMoves) { player.habits = idleMoves }
            if idleMoves {
                Text(uiText("随机轮播全部 \(IdleAction.all.count) 种表情、动作、天气和节日动效。提醒和功能状态不参与随机播放。"))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.oloPanel()
        Text(uiText("动效预览")).font(.headline)
        MotionTabs(selection: $controls.motionCategory)
        if player.animation.expression == .asleep {
            Text(uiText("请先回到主画面，轻点眼睛唤醒。"))
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                switch controls.motionCategory {
                case .idle:
                    ForEach([IdleMove.firefly] + IdleMove.allCases.filter { $0 != .firefly }, id: \.self) { move in
                        preview(move.rawValue) { player.preview(move) }
                    }
                case .expressions:
                    ForEach(Expression.allCases.filter { $0 != .idle && $0 != .asleep }, id: \.self) { move in
                        preview(move.rawValue) { player.preview(move) }
                    }
                    ForEach(ExtraMove.allCases) { move in preview(move.title) { player.preview(move) } }
                case .ambient:
                    ForEach(AmbientEffect.allCases.filter { $0 != .none }) { effect in
                        preview(effect.title) { player.preview(effect) }
                    }
                }
            }
            .id(controls.motionCategory)
        }
        permissions
    }

    private func preview(_ title: String, play: @escaping () -> Void) -> some View {
        Button {
            controls.expanded = false
            play()
        } label: {
            Text(uiText(title)).frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var permissions: some View {
        Link("打开系统权限设置", destination: URL(string: UIApplication.openSettingsURLString)!)
            .frame(minHeight: 44)
    }

    @ViewBuilder private var voice: some View {
        HStack {
            Label(uiText(phone.online ? "Mac 已接管" : "iPhone 独立运行"),
                  systemImage: phone.online ? "desktopcomputer" : "iphone").font(.headline)
            Spacer()
            Button(uiText(phone.online ? "管理连接" : "连接 Mac")) { controls.page = .mac }
                .buttonStyle(.bordered).disabled(phone.waiting)
        }
        if !phone.transcript.isEmpty || !phone.response.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(uiText("本次对话")).font(.headline)
                if !phone.latency.isEmpty { Text(uiText(phone.latency)).font(.caption).foregroundStyle(.secondary) }
                if !phone.transcript.isEmpty { Text(phone.transcript).foregroundStyle(.secondary) }
                if !phone.response.isEmpty { Text(phone.response) }
            }.textSelection(.enabled).oloPanel()
        }
        VStack(alignment: .leading, spacing: 12) {
            Label(uiText("按住说话"), systemImage: "mic").font(.headline)
            Picker(uiText("按住说话"), selection: $phone.mode) {
                ForEach(VoiceMode.allCases, id: \.self) { mode in
                    Text(uiText(mode == .asr && phone.online ? "Mac 转写" : mode.rawValue)).tag(mode)
                }
            }.pickerStyle(.segmented).disabled(phone.waiting || phone.speaking)
            Text(phone.mode == .meter ? uiText("仅在 iPhone 测量音量，眼睛跟随声音变化。") :
                 uiText(phone.online ? "音频送到 Mac 识别，内网未加密。对话使用 Mac 选择的模型或 Agent，文字可能发往云端。" :
                    "中文识别在 iPhone 本机完成，配对后由 Mac 接管。") + " " + uiText("最多 15 秒，滑出取消。"))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if phone.mode == .chat {
                Divider()
                if phone.online {
                    Toggle(uiText("Pi 对话动效"), isOn: $conversationEffects)
                }
                Toggle(uiText("朗读回复"), isOn: $readReply)
                    .onChange(of: readReply) { if !readReply { phone.stopReading() } }
                HStack {
                    Button(uiText("Pi 助手")) { controls.page = .pi }
                    Button(uiText("语音播报")) { controls.page = .reader }
                }.buttonStyle(.bordered)
            }
        }.oloPanel()
        VStack(alignment: .leading, spacing: 10) {
            Toggle(uiText("前台关键词唤醒"), isOn: Binding(get: { controls.wakeEnabled }, set: controls.setWake))
                .disabled(controls.busy || phone.mode == .meter)
            SettingsInput(field: .phrase, hint: WakePhrase.standard, value: $controls.wakePhrase, focus: $focused)
                .disabled(controls.wakeEnabled)
            Text(uiText(phone.mode == .meter ? "选择转写或模型对话后可开启。" :
                 "开启后回到眼睛画面，手机麦克风会持续监听。说出唤醒词，看到「我在听」后再提问，停顿约 1 秒自动发送。唤醒前音频只在本机处理。后台或断线后自动关闭。"))
                .font(.footnote).foregroundStyle(.secondary)
            if phone.mode == .chat {
                Divider()
                Text(uiText("连续对话")).font(.headline)
                Picker(uiText("连续对话"), selection: $controls.followUpDelay) {
                    ForEach(FollowUpDelay.allCases, id: \.self) { delay in
                        Text(uiText(delay == .off ? "关闭" : "\(delay.rawValue) 秒")).tag(delay)
                    }
                }.pickerStyle(.segmented)
                Text(uiText(controls.followUpDelay == .off ? "每次提问都需要先说唤醒词。" :
                     "仅在关键词唤醒后生效。每轮回复结束后自动收音，等待 \(controls.followUpDelay.rawValue) 秒。无人说话或点「结束对话」即回到待唤醒状态。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !controls.wakeNote.isEmpty { Text(uiText(controls.wakeNote)).foregroundStyle(.orange) }
        }.oloPanel()
        .onChange(of: phone.mode) { if phone.mode == .meter { controls.setWake(false) } }
        if !phone.online {
            PhoneModelEditor(focus: $focused) { phone.mode = .chat }.disabled(phone.waiting)
        }
        permissions
    }
}

extension View {
    func oloPanel() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
