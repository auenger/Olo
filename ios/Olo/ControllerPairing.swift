import SwiftUI
import Network
import AVFoundation

enum VoiceMode: String, CaseIterable {
    case meter = "本机音量"
    case asr = "仅转写"
    case chat = "模型对话"
}

// Keep only the approved foreground connection alive after leaving the connection page.
final class OloPhone: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private enum Output { case wave(Data), speech(String) }
    private var pending: [Output] = []
    private var muted = false
    private(set) var replyFinished = false
    private var cue: Reaction?
    private var reacted = false
    var onReaction: (Reaction) -> Void = { _ in }

    private func showReaction() {
        guard !reacted, let cue, UIApplication.shared.applicationState == .active,
              UserDefaults.standard.object(forKey: "conversationEffects") as? Bool ?? true else { return }
        reacted = true
        onReaction(cue)
    }

    private var receivedParts = 0
    private var sentAt = 0.0
    private var textAt = 0.0
    @Published private(set) var latency = ""
    private var audio: AVAudioPlayer?
    private var current: AVSpeechUtterance?
    private let speaker = AVSpeechSynthesizer()
    @Published private(set) var synthesizing = false
    @Published private(set) var speaking = false
    private var shouldRead: Bool { UserDefaults.standard.object(forKey: "readReply") as? Bool ?? true }

    override init() {
        super.init()
        speaker.delegate = self
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard player === audio else { return }
        guard flag else { playbackFailed(); return }
        if remoteText != nil { speechRetry.success(); remoteText = nil }
        audio = nil
        playNext()
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        if player === audio { playbackFailed() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        if current === utterance { stopReading() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard current === utterance else { return }
        current = nil
        playNext()
    }

    func stopReading() {
        replyFinished = false
        if let remoteSpeech {
            remoteSpeech.cancel()
            self.remoteSpeech = nil
            waiting = false
            synthesizing = false
        }
        let cancel = waiting && synthesizing && !muted
        muted = true
        cue = nil
        pending.removeAll()
        current = nil
        remoteText = nil
        let old = audio
        audio = nil
        old?.stop()
        speaker.stopSpeaking(at: .immediate)
        releaseOutput()
        if cancel { link?.sendPayload(.stopSpeech, Data([1])) }
    }

    private func releaseOutput() {
        if speaking { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        speaking = false
    }

    private func playNext() {
        guard audio == nil, current == nil else { return }
        guard !muted, shouldRead, UIApplication.shared.applicationState == .active else {
            stopReading()
            return
        }
        guard !pending.isEmpty else {
            // Keep the microphone closed during any gap between sentences.
            if !synthesizing {
                replyFinished = speaking && !waiting
                releaseOutput()
            }
            return
        }
        if !speaking {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            speaking = true
            showReaction()
        }
        switch pending.removeFirst() {
        case .wave(let data):
            guard let player = try? AVAudioPlayer(data: data) else { playbackFailed(); return }
            audio = player
            player.delegate = self
            if !player.play() { playbackFailed() }
            else if latency.isEmpty {
                let now = ProcessInfo.processInfo.systemUptime
                latency = String(format: "首句起播 · 发送后 %.2f 秒 · 文字后 %.2f 秒", now - sentAt, now - textAt)
            }
        case .speech(let text):
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            current = utterance
            speaker.speak(utterance)
            DispatchQueue.main.asyncAfter(deadline: .now()+6) { [weak self, weak utterance] in
                guard let self, let utterance, self.current === utterance, !self.speaker.isSpeaking else { return }
                self.stopReading()
            }
        }
    }

    static let shared = OloPhone()
    @Published var wifi = "正在检查 Wi-Fi…"
    @Published var discovery = ""
    @Published var devices = [NWEndpoint]()
    @Published var status = "尚未配对"
    @Published var active = false
    @Published var online = false
    @Published var entering = false
    @Published var code = PairingCode()
    @Published private(set) var deviceName = ""
    private let pi = MobilePi()
    var playPiEffect: (String) -> Void = { _ in }
    private var speechRetry = SpeechRetry()
    private var remoteText: String?
    func resetSpeechRetry() { speechRetry.success() }

    private func playbackFailed() {
        guard let text = remoteText else { stopReading(); return }
        remoteText = nil
        let old = audio
        audio = nil
        old?.stop()
        speechRetry.failure()
        latency = uiText("外部语音暂不可用，改用系统朗读")
        pending.insert(.speech(text), at: 0)
        playNext()
    }

    private var remoteSpeech: Task<Void, Never>?
    private var reader = ReplySpeech.system

    private func requestSpeech(_ text: String) {
        timeout?.cancel()
        let interval = UserDefaults.standard.object(forKey:"ttsRetry") as? Int ?? 60
        if speechRetry.paused(seconds:interval) {
            waiting = false
            synthesizing = false
            latency = uiText("外部语音暂不可用，改用系统朗读")
            pending.append(.speech(text))
            playNext()
            return
        }
        synthesizing = true
        textAt = ProcessInfo.processInfo.systemUptime
        remoteSpeech = Task { @MainActor [weak self] in
            let audio = try? await ReplySpeech.audio(text)
            guard let self, !Task.isCancelled else { return }
            self.remoteSpeech = nil
            self.waiting = false
            self.synthesizing = false
            self.remoteText = text
            guard let audio else { self.playbackFailed(); return }
            self.pending.append(.wave(audio))
            self.playNext()
        }
    }

    private let standalone = VoiceService()
    var showExpression: (Expression) -> Void = { _ in }
    private static var independentMode: VoiceMode {
        VoiceMode(rawValue: UserDefaults.standard.string(forKey: "independentMode") ?? "") ?? .meter
    }
    @Published var mode = OloPhone.independentMode {
        didSet {
            if !online { UserDefaults.standard.set(mode.rawValue, forKey: "independentMode") }
            clearVoice()
        }
    }
    @Published private(set) var waiting = false
    @Published private(set) var transcript = ""
    @Published private(set) var response = ""
    private var timeout: DispatchWorkItem?
    private var link: OloLink?
    private var browser: NWBrowser?
    private var monitor: NWPathMonitor?

    func clearVoice() {
        stopReading()
        synthesizing = false
        latency = ""
        transcript = ""
        response = ""
    }

    func send(_ pcm: Data) {
        guard mode != .meter, !waiting, !speaking else { return }
        replyFinished = false
        reader = ReplySpeech.selected(online: online)
        muted = false
        receivedParts = 0
        reacted = false
        cue = nil
        sentAt = ProcessInfo.processInfo.systemUptime
        waiting = true
        if !online {
            standalone.run(pcm, route: nil) { [weak self] kind, text in
                guard let self, !self.online, self.waiting else { return }
                self.receive(kind, Data(text.utf8))
                if kind == .transcript && self.mode == .chat { self.respond(text) }
            }
            return
        }
        let macVoice = shouldRead && reader == .hub
        let timer = DispatchWorkItem { [weak self] in self?.stop("语音超时，请重新配对") }
        timeout = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + (macVoice ? 155 : 70), execute: timer)
        link?.sendPayload(mode == .chat ? (macVoice ? .streamChat : .expressiveChat) : .transcribe, pcm)
    }

    private func respond(_ text: String) {
        if let intent = LocalIntent.match(text) {
            if case .eyes(let name) = intent, let expression = Expression(rawValue: name) {
                showExpression(expression)
            }
            receive(.reply, Data(intent.reply.utf8))
            return
        }
        guard PhoneModel.configured, let config = PhoneModel.read() else {
            receive(.failure, Data(VoiceFailure.invalid.rawValue.utf8))
            return
        }
        if MobilePi.enabled {
            pi.run(text, endpoint: config, effects: FacePlayer.pushNames) { [weak self] result in
                guard let self, !self.online, self.waiting else { return }
                switch result {
                case .success(let output):
                    if FacePlayer.pushNames.contains(output.cue) { self.playPiEffect(output.cue) }
                    self.receive(.reply, Data(output.reply.utf8))
                case .failure(let error): self.receive(.failure, Data(error.rawValue.utf8))
                }
            }
            return
        }
        standalone.answer(text, route: .model(config)) { [weak self] result in
            guard let self, !self.online, self.waiting else { return }
            switch result {
            case .success(let reply): self.receive(.reply, Data(reply.utf8))
            case .failure(let error): self.receive(.failure, Data(error.rawValue.utf8))
            }
        }
    }

    @Published private(set) var countdown: OloCountdown?
    private var countdownCleanup: DispatchWorkItem?

    private func setCountdown(_ seconds: Int) {
        countdownCleanup?.cancel()
        countdownCleanup = nil
        countdown = OloCountdown(seconds)
        guard let timer = countdown else { return }
        let cleanup = DispatchWorkItem { [weak self] in
            guard self?.countdown?.deadline == timer.deadline else { return }
            self?.countdown = nil
        }
        countdownCleanup = cleanup
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds + 8), execute: cleanup)
    }

    var preparePush: (PushCommand) -> Bool = { _ in false }

    private func receivePush(_ data: Data) {
        guard let (packet, wave) = PushPacket.decode(data) else { return }
        let command = packet.command
        func acknowledge(_ accepted: Bool, _ message: String) {
            let receipt = PushReceipt(id: packet.id, accepted: accepted, message: message)
            if let bytes = try? JSONEncoder().encode(receipt) { link?.sendPayload(.receipt, bytes) }
        }
        if let seconds = command.countdownSeconds {
            guard online, UIApplication.shared.applicationState == .active else {
                return acknowledge(false, "请先将 Olo 切回前台")
            }
            setCountdown(seconds)
            return acknowledge(true, seconds == 0 ? "倒计时已取消" : "iPhone 已开始倒计时")
        }
        guard online, !waiting, !speaking, UIApplication.shared.applicationState == .active else {
            return acknowledge(false, "iPhone 忙碌，请稍后重试")
        }
        if let name = command.reaction, !FacePlayer.pushNames.contains(name) { return acknowledge(false, "未知动效") }
        if command.spoken && !shouldRead { return acknowledge(false, "iPhone 已关闭朗读回复") }
        guard preparePush(command) else { return acknowledge(false, "请回到眼睛画面并结束收音或互动") }
        if !command.message.isEmpty {
            transcript = ""
            response = command.message
            latency = ""
        }
        if command.spoken {
            muted = false
            cue = nil
            replyFinished = false
            sentAt = ProcessInfo.processInfo.systemUptime
            textAt = sentAt
            pending.append(wave.map(Output.wave) ?? .speech(command.message))
            playNext()
            latency = ""
            guard speaking else { return acknowledge(false, "iPhone 无法播放语音") }
        }
        acknowledge(true, command.spoken ? (wave == nil ? "已交给 iPhone 朗读" : "iPhone 已开始播放 IndexTTS") : "iPhone 已接收")
    }

    private func receive(_ kind: OloWire.Kind, _ data: Data) {
        if kind == .push { receivePush(data); return }
        guard waiting else { return }
        switch kind {
        case .reaction:
            if !muted, !reacted, cue == nil {
                cue = Reaction(rawValue: String(decoding: data, as: UTF8.self))
                if speaking { showReaction() }
            }
            return
        case .wave, .wavePart:
            guard synthesizing, receivedParts < 3 else { return }
            receivedParts += 1
            if !muted { pending.append(.wave(data)) }
            if kind == .wavePart { playNext(); return }
        case .transcript:
            transcript = String(decoding: data, as: UTF8.self)
            if mode == .chat { return }
        case .speechEnd:
            guard synthesizing else { return }
        case .synthesizing:
            if !synthesizing { textAt = ProcessInfo.processInfo.systemUptime }
            response = String(decoding: data, as: UTF8.self)
            synthesizing = true
            return
        case .speechTail:
            guard synthesizing else { return }
            if !muted { pending.append(.speech(String(decoding: data, as: UTF8.self))) }
        case .reply:
            response = String(decoding: data, as: UTF8.self)
            if mode == .chat {
                if !shouldRead { showReaction() }
                let short = SpeechPlan.segments(response).joined()
                if shouldRead && !muted && reader == .remote { requestSpeech(short); return }
                pending.append(.speech(short))
            }
        case .failure:
            if !synthesizing { response = uiText(String(decoding: data, as: UTF8.self)) }
            muted = true
            stopReading()
        default: return
        }
        timeout?.cancel()
        synthesizing = false
        waiting = false
        if kind == .reply && !shouldRead && !muted {
            pending.removeAll()
            replyFinished = !response.isEmpty
        } else {
            playNext()
        }
    }

    private static let trustKey = "hub.reconnect.v1"
    private var credential: Data?
    private var foreground = false
    private var restoring = false
    private var retry: DispatchWorkItem?
    private var backoff = 1
    @Published private(set) var remembered = false
    @Published private(set) var paused = false
    @Published private(set) var trustError = ""
    var recording: () -> Bool = { false }

    func foregrounded() {
        foreground = true
        if credential == nil, let key = Data(base64Encoded: PhoneSecrets.read(Self.trustKey)), key.count == 32 {
            credential = key
            remembered = true
        }
        if browser == nil && !active { search() }
    }

    func backgrounded() {
        foreground = false
        disappear()
        if active { stop() }
    }

    func pauseConnection() {
        paused = remembered
        stop()
    }

    func resumeConnection() {
        paused = false
        backoff = 1
        search()
    }

    func forget() {
        guard PhoneSecrets.save(Self.trustKey, "") else { trustError = "无法删除配对凭据"; return }
        credential = nil
        remembered = false
        paused = false
        trustError = ""
        stop("已忘记 Mac")
    }

    private func retrySearch() {
        guard foreground, remembered, !paused, !active else { return }
        retry?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.search() }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(backoff), execute: work)
        backoff = min(30, backoff * 2)
    }

    func appear() {
        guard monitor == nil else { return }
        let path = NWPathMonitor(requiredInterfaceType: .wifi)
        monitor = path
        path.pathUpdateHandler = { [weak self, weak path] update in
            DispatchQueue.main.async {
                guard let self, let path, self.monitor === path else { return }
                self.wifi = update.status == .satisfied ? "Wi-Fi 路径可用" : "暂无可用 Wi-Fi 路径"
            }
        }
        path.start(queue: .main)
        search()
    }

    func disappear() {
        monitor?.cancel()
        monitor = nil
        if active && !online && !restoring { stop() }
        if !foreground || !remembered || paused { endSearch() }
    }

    private func endSearch() {
        retry?.cancel()
        retry = nil
        browser?.cancel()
        browser = nil
        devices = []
    }

    func search() {
        guard foreground, monitor != nil || (remembered && !paused), !active else { return }
        endSearch()
        discovery = "正在启动局域网搜索…"
        let scan = NWBrowser(for: .bonjour(type: OloLAN.service, domain: "local."), using: OloLAN.parameters)
        browser = scan
        scan.stateUpdateHandler = { [weak self, weak scan] state in
            guard let self, let scan, self.browser === scan else { return }
            switch state {
            case .ready: self.discovery = "正在搜索附近的 Mac…"
            case .failed(let error), .waiting(let error):
                self.devices = []
                if !OloLAN.denied(error) { self.retrySearch() }
                self.discovery = OloLAN.denied(error) ? "本地网络访问受限，请在设置中允许访问" : "搜索暂停，请检查局域网和本地网络权限"
            default: break
            }
        }
        scan.browseResultsChangedHandler = { [weak self, weak scan] results, _ in
            guard let self, let scan, self.browser === scan else { return }
            let endpoints = results.map(\.endpoint)
            self.devices = endpoints.filter {
                if case .service(let name, _, _, _) = $0 { return !name.hasPrefix(OloLAN.resumePrefix) }
                return false
            }.sorted { String(describing: $0) < String(describing: $1) }
            guard !self.paused, let key = self.credential else { return }
            let target = OloLAN.resumeName(key)
            for endpoint in endpoints {
                guard case .service(let name, _, _, _) = endpoint, name == target else { continue }
                if self.waiting || self.speaking || self.recording() { self.retrySearch(); return }
                self.connect(endpoint, resume: key) { [weak self] in self?.showExpression(.happy) }
                break
            }
        }
        scan.start(queue: .main)
    }

    func connect(_ endpoint: NWEndpoint, resume: Data? = nil, eyes: @escaping () -> Void) {
        guard foreground, !active, resume != nil || devices.contains(endpoint),
              case .service(let service, _, _, _) = endpoint else { return }
        restoring = resume != nil
        let name = restoring ? "Olo Hub" : service
        endSearch()
        active = true
        deviceName = name
        code = PairingCode()
        status = "正在连接 \(name)…"
        let client = OloLink(NWConnection(to: endpoint, using: OloLAN.parameters), host: false, resume: resume)
        client.pushNames = FacePlayer.pushNames + [PushCommand.timerCapability]
        if resume == nil { client.pushNames.append(OloLAN.resumeCapability) }
        client.onRemember = { [weak self] key in
            guard let self else { return }
            guard PhoneSecrets.save(Self.trustKey, key.base64EncodedString()) else {
                self.trustError = "无法保存配对凭据"
                return
            }
            self.trustError = ""
            self.credential = key
            self.remembered = true
        }
        link = client
        client.onCode = { [weak self] in
            self?.status = "请输入 \(name) 窗口中的配对码"
            self?.entering = true
        }
        client.onOnline = { [weak self, weak client] in
            if resume != nil, let self, self.waiting || self.speaking || self.recording() {
                client?.close()
                return
            }
            self?.backoff = 1
            self?.paused = false
            self?.pi.cancel()
            self?.standalone.cancel()
            self?.waiting = false
            self?.online = true
            self?.mode = .chat
            self?.status = "已连接 · \(name)"
        }
        client.onEyes = eyes
        client.onPayload = { [weak self] kind, data in self?.receive(kind, data) }
        client.onEnd = { [weak self, weak client] in
            self?.stop(client?.reason ?? "已断开")
        }
        client.start()
    }

    func submit() {
        guard entering, code.complete else { return }
        entering = false
        status = "等待 Mac 确认，请点「允许配对」"
        link?.submit(code.digits)
        code = PairingCode()
    }

    func stop(_ message: String = "已断开") {
        let failedResume = restoring && !online
        restoring = false
        endSearch()
        if !failedResume {
            timeout?.cancel()
            waiting = false
            pi.cancel()
            standalone.cancel()
        }
        link?.onEnd = {}
        link?.close()
        link = nil
        active = false
        online = false
        if !failedResume {
            setCountdown(0)
            mode = Self.independentMode
        }
        entering = false
        code = PairingCode()
        status = remembered && !paused && foreground ? "等待自动重连" : message
        if failedResume { retrySearch() } else { search() }
    }
}

struct ControllerPairingSheet: View {
    let onTestEyes: () -> Void
    @ObservedObject private var phone = OloPhone.shared
    let voice: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if phone.entering {
                PairingPad(code: $phone.code, device: phone.deviceName,
                           submit: phone.submit, cancel: { phone.stop() })
            } else {
                connection
            }
        }
        .oloPanel()
        .onAppear { phone.appear() }
        .onDisappear { phone.disappear() }
        .onChange(of: phase) { _, state in
            if state == .active { phone.appear() }
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: phone.online ? "checkmark.circle.fill" : "desktopcomputer")
                    .font(.title2).foregroundStyle(.tint)
                    .frame(width: 44, height: 44).background(.tint.opacity(0.1), in: Circle())
                VStack(alignment: .leading, spacing: 5) {
                    Text(uiText(phone.status)).font(.headline)
                    Label("Olo Link · " + uiText(phone.wifi), systemImage: "wifi").font(.caption).foregroundStyle(.secondary)
                }
            }
            if phone.active {
                HStack(spacing: 18) {
                    if phone.online {
                        Button(uiText("选择语音模式"), action: voice).buttonStyle(.borderedProminent)
                    }
                    Button(uiText(phone.online ? "断开连接" : "取消配对"), role: .destructive) { phone.pauseConnection() }
                }
            } else {
                Divider()
                if phone.devices.isEmpty {
                    Text(uiText(phone.discovery)).foregroundStyle(.secondary)
                }
                ForEach(phone.devices, id: \.self) { endpoint in
                    if case .service(let name, _, _, _) = endpoint {
                        Button { phone.connect(endpoint, eyes: onTestEyes) } label: {
                            HStack {
                                Label(name, systemImage: "laptopcomputer")
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                    }
                }
                HStack(spacing: 20) {
                    Button(uiText("重新搜索")) { phone.search() }.buttonStyle(.bordered)
                    Button(uiText("系统权限设置")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
            if phone.remembered {
                HStack {
                    if !phone.active {
                        Button(uiText(phone.paused ? "恢复连接" : "暂停重连")) {
                            if phone.paused { phone.resumeConnection() } else { phone.pauseConnection() }
                        }.buttonStyle(.bordered)
                    }
                    Button(uiText("忘记 Mac"), role: .destructive) { phone.forget() }.buttonStyle(.bordered)
                }
                Text(uiText(phone.paused ? "已暂停自动重连" : "已记住 Mac，前台自动重连")).font(.footnote)
            }
            if !phone.trustError.isEmpty { Text(uiText(phone.trustError)).foregroundStyle(.red) }
            Text(uiText(phone.online ? "Mac 已接管对话。断开后恢复手机独立配置。" :
                 "两端加入同一 Wi-Fi，在 Olo Hub 点「开始配对」。选中设备并输入四位码，最后在 Mac 上批准。连接后语音由 Mac 处理，内网传输未加密。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
