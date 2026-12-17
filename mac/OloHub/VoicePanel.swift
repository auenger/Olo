import SwiftUI

struct VoicePanel: View {
    @ObservedObject var host: OloHost
    let colors: Palette
    @AppStorage("replyRoute") private var route = ReplyRoute.pi
    @AppStorage("voiceModel") private var model = ReplyRoute.defaultModel
    @AppStorage("piPath") private var piPath = ""
    @AppStorage("codexPath") private var path = ""
    @State private var models = [String]()
    @State private var discovery = ""
    private var turn: VoiceTurn { host.turn }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(uiText(turn.status), systemImage: "waveform").font(.headline)
                Spacer()
                if turn.busy {
                    ProgressView().controlSize(.small)
                    Button(uiText("取消")) { host.cancelTurn() }
                } else if !turn.pcm.isEmpty {
                    Button(uiText("清除本轮")) { host.clearTurn() }
                }
            }
            if !turn.pcm.isEmpty {
                Text([turn.source, String(format: "音频 %.1f 秒", Double(turn.pcm.count)/32000),
                      turn.asr, turn.generation, turn.synthesis].map(uiText).filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.callout).foregroundStyle(colors.secondary)
                if !turn.transcript.isEmpty { result("转写", turn.transcript) }
                if !turn.reply.isEmpty { result("回复", turn.reply) }
                if let cue = turn.reaction { Label(uiText(cue.rawValue), systemImage: "sparkles").foregroundStyle(colors.firefly) }
                if !turn.spoken.isEmpty && turn.spoken != turn.reply { result("口播", turn.spoken) }
                HStack {
                    Button(uiText("回放原音")) { host.replay() }
                    if !turn.reply.isEmpty { Button(uiText("朗读回复")) { host.playback.read(turn.reply) } }
                    Button(uiText("停止播放")) { host.playback.stop() }
                }
                if !turn.reply.isEmpty {
                    HStack {
                        Button(uiText("测试 IndexTTS 合成")) { host.synthesize() }.disabled(turn.busy)
                        if !turn.waves.isEmpty {
                            Button(uiText("试听合成音频")) { host.playback.playWaves(turn.waves) }
                        }
                    }
                }
            } else {
                Text(uiText("手机选择「Mac 转写」或「模型对话」，支持按住说话或前台唤醒。也可用合成中文测试。"))
                    .foregroundStyle(colors.body)
            }
            HStack {
                Button(uiText("预热语音")) { host.prewarm() }.disabled(turn.busy || host.warming != nil)
                Text(uiText(host.warmStatus)).font(.caption).foregroundStyle(colors.secondary)
            }
            Divider()
            HStack {
                Button(uiText("测试转写")) { host.testSpeech(chat: false) }
                Button(uiText("测试转写与回复")) { host.testSpeech(chat: true) }
                Button(uiText("测试分句合成")) { host.testSpeech(chat: true, spoken: true) }
            }.disabled(turn.busy)
            Text(uiText("原音只在内存中保留一轮。Pi 的文字历史可在设置中清除。"))
                .font(.caption).foregroundStyle(colors.secondary)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.raised, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(colors.line))

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(uiText("对话处理方式")).font(.headline)
                Spacer()
                Picker(uiText("对话处理方式"), selection: $route) {
                    ForEach(ReplyRoute.allCases, id: \.self) { Text(uiText($0.rawValue)).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 276)
            }
            if route != .codex {
                HStack {
                    TextField(uiText("模型 ID"), text: $model).textFieldStyle(.roundedBorder)
                    Menu(uiText("选择模型")) {
                        ForEach(models, id: \.self) { id in Button(id) { model = id } }
                    }.frame(width: 104).disabled(models.isEmpty)
                }
                HStack {
                    Button(uiText("刷新列表")) { Task { await refresh() } }
                    Button(uiText("恢复默认")) { model = ReplyRoute.defaultModel }
                    Text(uiText(discovery)).foregroundStyle(colors.secondary)
                }
                if route == .pi {
                    TextField(uiText("Pi 可执行文件路径，留空自动查找"), text: $piPath).textFieldStyle(.roundedBorder)
                    Text(uiText(RuntimePath.executable("pi")?.path ?? "未找到 Pi CLI")).font(.caption)
                    Text(uiText("Pi 经 Magpie 调用模型。重新连接后恢复最近 12 轮文字。在设置中管理人格和记忆。"))
                }
                Text(uiText("使用本机 Magpie（127.0.0.1:3425）。转写文字可能由所选模型发往云端。"))
            } else {
                TextField(uiText("Codex 可执行文件路径，留空自动查找"), text: $path).textFieldStyle(.roundedBorder)
                Text(uiText(CodexRuntime.executable?.path ?? "未找到 Codex CLI"))
                    .font(.caption).foregroundStyle(colors.secondary).textSelection(.enabled)
                Text(uiText("使用 Mac 已登录的 Codex。每轮只发送转写文字，使用只读临时会话，关闭 Shell、应用和钩子。"))
            }
            Text(uiText("中文识别在 Mac 本机完成。「仅转写」不会调用模型或 Agent。"))
                .font(.callout).foregroundStyle(colors.secondary)
        }
        .disabled(turn.busy)
        .onChange(of: route) { _ in host.clearTurn() }
        .onChange(of: model) { _ in host.clearTurn() }
        .onChange(of: piPath) { _ in host.clearTurn() }
        .task { if route != .codex { await refresh() } }
    }

    private func result(_ label: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(uiText(label)).foregroundStyle(colors.secondary)
            Text(text).textSelection(.enabled).lineSpacing(3).privacySensitive()
        }
    }

    @MainActor private func refresh() async {
        struct ListResponse: Decodable {
            struct Model: Decodable { let id: String }
            let data: [Model]
        }
        discovery = "正在读取…"
        do {
            let req = URLRequest(url: URL(string: "http://127.0.0.1:3425/v1/models")!, timeoutInterval: 5)
            let (data, _) = try await URLSession.shared.data(for: req)
            models = try Set(JSONDecoder().decode(ListResponse.self, from: data).data.map(\.id)).sorted()
            discovery = "共 \(models.count) 个模型"
        } catch {
            models = []
            discovery = "无法连接 Magpie"
        }
    }
}
