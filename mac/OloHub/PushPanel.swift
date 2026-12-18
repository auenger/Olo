import SwiftUI

struct PushPanel: View {
    @ObservedObject var host: OloHost
    let colors: Palette
    @State private var text = ""
    @State private var speak = false
    @State private var reaction = ""
    @AppStorage("localControlAPI") private var enabled = true

    private let modes = ["提醒提示", "提醒", "专注提示", "隐私提示", "Agent 等待提示", "思考彗星", "音乐节奏", "倒计时环",
                         "聆听", "收音状态", "思考状态", "说话状态", "打盹"]

    private var command: PushCommand {
        PushCommand(text: text, speak: speak, reaction: reaction.isEmpty ? nil : reaction)
    }

    private var note: String {
        if !host.online { return "先连接手机，再回到眼睛画面。" }
        if !host.pushReady { return "等待手机准备就绪，需要构建 15 或更高版本。" }
        if host.sending { return host.pushStatus }
        if host.turn.busy { return "正在处理对话" }
        if !host.pushStatus.isEmpty { return host.pushStatus }
        return "手机收音或播报时会拒绝新消息。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Label(uiText("发送到手机"), systemImage: "iphone").font(.headline)
                Button(uiText("填入问候语")) {
                    text = PhraseCache.greeting
                    speak = true
                    reaction = host.availableNames.contains("挥手") ? "挥手" : ""
                }.disabled(!text.isEmpty)
                Spacer()
                Text("\(command.message.count) / \(speak ? 100 : 1000)")
                    .monospacedDigit().foregroundStyle(colors.secondary)
            }
            TextField(uiText("输入要显示的文字，单发动效可留空"), text: $text, axis: .vertical)
                .lineLimit(2...5).textFieldStyle(.plain).padding(12)
                .background(colors.raised, in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(colors.line) }
            HStack {
                Toggle(uiText("语音播报"), isOn: $speak).toggleStyle(.switch)
                Spacer()
                Picker(uiText("动效"), selection: $reaction) {
                    Text(uiText("无")).tag("")
                    Section(uiText("提醒与功能状态")) {
                        ForEach(modes.filter(host.availableNames.contains), id: \.self) { item in
                            Text(uiText(item == "倒计时环" ? "倒计时环（预览）" : item)).tag(item)
                        }
                    }
                    Section(uiText("表情、天气与节日")) {
                        ForEach(host.availableNames.filter { !modes.contains($0) }, id: \.self) { item in
                            Text(uiText(item)).tag(item)
                        }
                    }
                }.frame(width: 202)
            }
            Text(uiText(speak ? "使用 Mac 的 IndexTTS，合成失败时交给手机朗读。" : "可以组合发送文字和动效。"))
                .font(.callout).foregroundStyle(colors.secondary)
            HStack {
                Text(uiText(note)).foregroundStyle(colors.body).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { host.push(command) } label: {
                    Label(uiText("发送"), systemImage: "paperplane.fill")
                }
                .buttonStyle(ActionStyle(primary: true))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!host.pushReady || host.turn.busy || host.sending || command.error != nil)
            }
            colors.line.frame(height: 1).padding(.vertical, 4)
            CountdownPanel(host: host, colors: colors)
            colors.line.frame(height: 1).padding(.vertical, 4)
            HStack {
                Label(uiText("本机 HTTP API"), systemImage: "terminal").font(.headline)
                Spacer()
                Toggle(uiText("启用"), isOn: $enabled).toggleStyle(.switch)
                    .onChange(of: enabled) { value in
                        if value { host.api.start() } else { host.api.stop() }
                    }
            }
            Text(uiText(enabled ? host.apiStatus : "已关闭")).font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
            Text(uiText("仅监听本机。启用后本机程序可直接调用，无需密钥。关闭窗口后服务仍运行。"))
                .foregroundStyle(colors.secondary).font(.callout)
            if enabled {
                Button(uiText("复制 curl 示例")) {
                    let board = NSPasteboard.general
                    board.clearContents()
                    board.setString(#"curl -sS http://127.0.0.1:\#(HubBuild.port)/v1/push -H 'Content-Type: application/json' -d '{"text":"任务完成啦。","speak":true,"reaction":"庆祝"}'"#, forType: .string)
                }.buttonStyle(ActionStyle(primary: false))
            }
        }
        .onChange(of: host.pushNames) { _ in if !host.availableNames.contains(reaction) { reaction = "" } }
        .tint(colors.switchOn)
    }
}

private struct CountdownPanel: View {
    @ObservedObject var host: OloHost
    let colors: Palette
    @State private var amount = "5"
    @State private var unit = 60
    @State private var mode = "仅亮起提醒"
    @State private var message = uiText("时间到啦，休息一下吧。")
    @State private var effect = ""

    private var action: PushCommand {
        PushCommand(text: mode == "仅亮起提醒" ? nil : message, speak: mode == "语音播报",
                    reaction: effect.isEmpty ? nil : effect)
    }

    private var invalid: Bool {
        mode != "仅亮起提醒" && (action.message.isEmpty || action.error != nil)
    }

    private var seconds: Int? {
        guard let n = Int(amount), (1...(86400 / unit)).contains(n) else { return nil }
        return n * unit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(uiText("倒计时"), systemImage: "timer").font(.headline)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let left = host.countdown?.remaining() ?? 0
                HStack(spacing: 10) {
                    if left > 0 {
                        Text(OloCountdown.label(left))
                            .font(.system(.title2, design: .rounded).monospacedDigit())
                        Spacer()
                        Button(uiText("取消倒计时")) { host.push(PushCommand(countdownSeconds: 0)) }
                            .buttonStyle(ActionStyle(primary: false))
                            .disabled(host.sending)
                    } else {
                        TextField(uiText("时长"), text: $amount)
                            .textFieldStyle(.roundedBorder).frame(width: 70)
                        Picker(uiText("单位"), selection: $unit) {
                            Text(uiText("秒")).tag(1)
                            Text(uiText("分钟")).tag(60)
                            Text(uiText("小时")).tag(3600)
                        }.labelsHidden().frame(width: 82)
                        Spacer()
                        Button(uiText("开始倒计时")) {
                            if let seconds {
                                var request = action
                                request.countdownSeconds = seconds
                                host.push(request)
                            }
                        }
                        .buttonStyle(ActionStyle(primary: true))
                        .disabled(seconds == nil || invalid || host.sending || !host.supportsCountdown)
                    }
                }
            }
            if host.countdown == nil {
                Picker(uiText("到点动作"), selection: $mode) {
                    ForEach(["仅亮起提醒", "文字提醒", "语音播报"], id: \.self) { Text(uiText($0)) }
                }.pickerStyle(.segmented)
                if mode != "仅亮起提醒" {
                    TextField(uiText("到点时发送的内容"), text: $message, axis: .vertical)
                        .lineLimit(1...3).textFieldStyle(.roundedBorder)
                    if invalid {
                        Text(uiText(action.message.isEmpty ? "请填写提醒内容" : (action.error ?? "")))
                            .foregroundStyle(.orange)
                    } else if action.spoken {
                        Text(uiText("手机需开启「朗读回复」。Mac 会提前合成，未就绪时由手机朗读。"))
                            .font(.callout).foregroundStyle(colors.secondary)
                    }
                }
                Picker(uiText("附加动效"), selection: $effect) {
                    Text(uiText("无")).tag("")
                    ForEach(host.availableNames.filter { $0 != "倒计时环" }, id: \.self) { name in
                        Text(uiText(name)).tag(name)
                    }
                }.onChange(of: host.pushNames) { _ in
                    if !host.availableNames.contains(effect) { effect = "" }
                }
            } else if let action = host.onFinish {
                Text([uiText(action.spoken ? "语音播报" : "到点提醒"), action.message, uiText(action.reaction ?? "")]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .lineLimit(3)
            }
            if !host.timerStatus.isEmpty {
                Text(uiText(host.timerStatus)).foregroundStyle(colors.body)
            }
            Text(uiText(host.online && !host.supportsCountdown ? "请将手机更新至构建 17 或更高版本。" :
                 "支持 1 秒至 24 小时。手机顶部显示剩余时间，到点亮起提醒。断开配对会取消。"))
                .font(.callout).foregroundStyle(colors.secondary)
        }
    }
}
