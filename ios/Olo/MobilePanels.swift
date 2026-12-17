import SwiftUI
import AVFoundation

struct PiPanel: View {
    @ObservedObject var phone: OloPhone
    let configure: () -> Void
    @AppStorage("piEnabled") private var enabled = true
    @AppStorage("piTools") private var tools = true
    @AppStorage("autoCompact") private var compact = true
    @AppStorage("autoMemory") private var autoMemory = false
    private var profile: String { MobilePi.profile(ChatEndpoint(base: PhoneModel.base, model: PhoneModel.model)) }
    @AppStorage("persona") private var persona = MobilePi.persona
    @AppStorage("piNote") private var note = ""
    @State private var memory = PhoneSecrets.read("memory")
    @State private var session = MobilePi.saved
    @State private var confirm = false
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(uiText("Pi Agent Core · 手机独立模式"), isOn: $enabled)
            Text(uiText(phone.online ? "当前由 Mac 接管，手机会话和记忆不会发送给 Hub。" :
                "使用「语音对话」中的兼容模型。开启后会将近期对话、摘要及保存的记忆发给该模型。"))
                .font(.footnote).foregroundStyle(.secondary)
            Button(uiText("设置独立模型对话"), action: configure)
            Toggle(uiText("允许 Pi 调用表情与动效"), isOn: $tools).disabled(!enabled)
            Toggle(uiText("自动压缩上下文"), isOn: $compact).disabled(!enabled)
            Text(uiText("根据上下文用量自动摘要，关闭后仅保留最近 48 轮。"))
                .font(.footnote).foregroundStyle(.secondary)
            Text(uiText("最近 \(session.turns.count) 轮 · 已压缩 \(session.compactions) 次  "))
            if !note.isEmpty { Text(uiText(note)).foregroundStyle(.secondary) }
            if !session.summary.isEmpty {
                DisclosureGroup(uiText("查看摘要")) { Text(session.summary).textSelection(.enabled) }
            }
            Button(uiText("新对话")) { confirm = true }.disabled(phone.waiting)
                .alert(uiText("开始新对话？"), isPresented: $confirm) {
                    Button(uiText("取消"), role: .cancel) {}
                    Button(uiText("清除并开始"), role: .destructive) {
                        note = MobilePi.Session(bank: session.bank).save() ? "" : "清除失败"
                        session = MobilePi.saved
                    }
                } message: { Text(uiText("清除当前手机会话和摘要，保留人格和长期记忆。")) }
        }.oloPanel().onChange(of: phone.waiting) { if !phone.waiting { session = MobilePi.saved } }
        VStack(alignment: .leading, spacing: 10) {
            Toggle(uiText("允许 Pi 管理长期记忆"), isOn: $autoMemory).disabled(!enabled || phone.waiting)
            Text(uiText("Pi 可摘录你的原话，更新或遗忘自动记忆。按服务和模型分开保存，手动笔记不会被改动。关闭后不再使用自动记忆。"))
                .font(.footnote).foregroundStyle(.secondary)
            if let items = session.bank?[profile], !items.isEmpty {
                Text(uiText("自动记忆")).bold()
                ForEach(items.indices, id: \.self) { index in
                    HStack {
                        Text(items[index])
                        Spacer()
                        Button(uiText("遗忘"), role: .destructive) {
                            let next = session.forgetting(index, for: profile)
                            if next.save() { session = next; note = "已遗忘一条记忆" }
                            else { note = "记忆未保存" }
                        }.disabled(phone.waiting)
                    }
                }
            }
        }.oloPanel()
        VStack(alignment: .leading, spacing: 10) {
            Text(uiText("人格与说话风格")).bold()
            TextField(uiText("人格与说话风格"), text: $persona, axis: .vertical).lineLimit(2...5)
                .onChange(of: persona) { persona = String(persona.prefix(1000)) }
            Text(uiText("长期记忆 · 手动编辑")).bold()
            TextField(uiText("长期记忆 · 手动编辑"), text: $memory, axis: .vertical).lineLimit(2...6)
                .onChange(of: memory) { memory = String(memory.prefix(2000)); message = "" }
            Text(uiText("只填写愿意交给模型的信息。清空后保存即可删除。历史对话中已有的内容需另开新对话清除。"))
                .font(.footnote).foregroundStyle(.secondary)
            Button(uiText("保存记忆")) { message = PhoneSecrets.save("memory",memory) ? "记忆已保存" : "记忆未保存" }
            if !message.isEmpty { Text(uiText(message)) }
        }.textFieldStyle(.roundedBorder).oloPanel()
    }
}

struct SpeechPanel: View {
    @AppStorage("soloReader") private var solo = ReplySpeech.system
    @AppStorage("pairedReader") private var paired = ReplySpeech.pairedDefault
    @AppStorage("readReply") private var enabled = true
    @AppStorage("ttsTimeout") private var timeout = 10
    @AppStorage("ttsRetry") private var retry = 60
    @AppStorage("ttsBase") private var base = ""
    @AppStorage("ttsIndex") private var index = false
    @AppStorage("ttsModel") private var model = "tts-1"
    @AppStorage("ttsVoice") private var voice = "alloy"
    @AppStorage("ttsKeyBase") private var keyBase = ""
    @State private var key = ""
    @State private var message = ""
    @State private var preview: Task<Void,Never>?
    @State private var player: AVAudioPlayer?
    @State private var system = AVSpeechSynthesizer()

    private func stop() {
        preview?.cancel()
        preview = nil
        player?.stop()
        player = nil
        system.stopSpeaking(at: .immediate)
        message = ""
    }

    private func test() {
        stop()
        message = "正在请求外部 TTS…"
        preview = Task { @MainActor in
            let bytes = try? await ReplySpeech.audio(uiText("你好，我是小欧。"))
            guard !Task.isCancelled else { return }
            player = bytes.flatMap { try? AVAudioPlayer(data: $0) }
            if player?.play() == true {
                OloPhone.shared.resetSpeechRetry()
                message = "已收到外部音频"
            } else { message = "请检查外部 TTS 地址、密钥和网络" }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(uiText("朗读回复"), isOn: $enabled)
                .onChange(of: enabled) { if !enabled { OloPhone.shared.stopReading() } }
            Text(uiText("手机独立时")).bold()
            Picker(uiText("手机独立时"), selection: $solo) {
                ForEach([ReplySpeech.system, .remote], id: \.self) { Text(uiText($0.rawValue)).tag($0) }
            }.pickerStyle(.segmented)
            Text(uiText("连接 Mac 后")).bold()
            Picker(uiText("连接 Mac 后"), selection: $paired) {
                ForEach(ReplySpeech.allCases, id: \.self) { Text(uiText($0.rawValue)).tag($0) }
            }.pickerStyle(.segmented)
            Text(uiText("Mac 合成使用 IndexTTS 分句播放。主动推送优先播放 Hub 随消息发送的音频。"))
                .font(.footnote).foregroundStyle(.secondary)
            HStack {
                Button(uiText("试听系统语音")) {
                    stop()
                    let line = AVSpeechUtterance(string: uiText("你好，我是小欧。"))
                    line.voice = AVSpeechSynthesisVoice(language: InterfaceLanguage.current == "en" ? "en-US" : "zh-CN")
                    system.speak(line)
                }
                Button(uiText("停止试听"), action: stop)
            }.buttonStyle(.bordered)
        }.oloPanel().onDisappear { stop() }
        VStack(alignment: .leading, spacing: 10) {
            Text(uiText("外部 TTS")).bold()
            Picker(uiText("外部 TTS"), selection: $index) {
                Text(uiText("OpenAI 兼容")).tag(false)
                Text("IndexTTS").tag(true)
            }.pickerStyle(.segmented)
            Text(uiText("请求超时（秒）"))
            Picker(uiText("请求超时（秒）"), selection: $timeout) {
                ForEach([5,10,15,30,60],id: \.self) { Text(String($0)).tag($0) }
            }.pickerStyle(.segmented)
            Text(uiText("重试间隔（秒）"))
            Picker(uiText("重试间隔（秒）"), selection: $retry) {
                ForEach([15,30,60,120,300],id: \.self) { Text(String($0)).tag($0) }
            }.pickerStyle(.segmented)
            Text(uiText("失败时改用系统朗读。连续失败两次后暂停请求，间隔结束后在下次播报时重试。试听始终直连。"))
                .font(.footnote).foregroundStyle(.secondary)
            Text(uiText("选用后会向此地址发送回复文字。填写服务根地址或完整接口。更换地址会清除语音密钥。") + " " + uiText("服务商可能收费。"))
                .font(.footnote).foregroundStyle(.secondary)
            TextField(uiText(index ? "服务地址 · /synthesize" : "服务地址 · /v1/audio/speech"), text: $base)
                .keyboardType(.URL).onChange(of: base) {
                    stop()
                    key = ""
                    keyBase = ""
                    _ = PhoneSecrets.save("tts","")
                }
            if !index {
                HStack {
                    TextField(uiText("语音模型"), text: $model)
                    TextField(uiText("音色"), text: $voice)
                }
            }
            SecureField(uiText("TTS API Key · 可选"), text: $key)
                .onAppear { if keyBase == base { key = PhoneSecrets.read("tts") } }
            HStack {
                Button(uiText("保存语音密钥")) {
                    OloPhone.shared.resetSpeechRetry()
                    let ok = PhoneSecrets.save("tts",key)
                    keyBase = ok ? base : ""
                    message = ok ? "语音密钥已保存" : "无法保存语音密钥"
                }
                Button(uiText("试听外部语音"), action: test)
                Button(uiText("停止试听"), action: stop)
            }.buttonStyle(.bordered)
            if !message.isEmpty { Text(uiText(message)).font(.footnote) }
        }.onChange(of: [base, model, voice, String(index), String(timeout)]) {
            OloPhone.shared.resetSpeechRetry()
        }.textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder).oloPanel()
    }
}
