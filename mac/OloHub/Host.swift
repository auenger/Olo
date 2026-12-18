import Foundation
import Combine
import Network

final class OloHost: ObservableObject {
    @Published private(set) var status = "尚未配对"
    @Published private(set) var code: String?
    @Published private(set) var awaitingApproval = false
    @Published private(set) var active = false
    @Published private(set) var online = false
    @Published private(set) var turn = VoiceTurn()
    let playback = VoicePlayback()
    @Published private(set) var warmStatus = ""
    private(set) var warming: Task<Void, Never>?
    private var synthesis: SentenceStream?
    private var fromPhone = false
    private var lastReaction: Reaction?
    #if SMOKE
    var route = ReplyRoute.magpie
    var piPID: Int32? { voice.piPID }
    #else
    private var route: ReplyRoute { .selected }
    #endif
    private let voice = VoiceService()
    private var listener: NWListener?
    private var peer: OloLink?
    private var expiry: DispatchWorkItem?
    @Published private(set) var supportsCountdown = false
    @Published private(set) var countdown: OloCountdown?
    @Published private(set) var onFinish: PushCommand?
    @Published private(set) var timerStatus = ""
    private var timerJob: Task<Void, Never>?
    private var timerSpeech: Task<Void, Never>?
    private var preparedWave: Data?
    private var timerID = UUID()
    @Published private(set) var pushNames: [String] = []
    var pushReady: Bool { !pushNames.isEmpty }
    var availableNames: [String] { pushReady ? pushNames : Reaction.allCases.map(\.rawValue) }
    @Published private(set) var sending = false
    @Published private(set) var pushStatus = ""
    @Published var apiStatus = "未启动"
    lazy var api = ControlAPI(host: self)
    lazy var monitor = AgentMonitor(host: self)
    private(set) var pairingID = UUID()
    private var pushID: UUID?
    private var pushJob: Task<Void, Never>?
    private var pushTimeout: DispatchWorkItem?
    private var completion: ((Int, String) -> Void)?

    func push(_ input: PushCommand, whileValid: @escaping () -> Bool = { true }, done: @escaping (Int, String) -> Void = { _, _ in }) {
        guard let seconds = input.countdownSeconds else {
            return send(input, whileValid: whileValid, done: done)
        }
        // Keep the phone protocol unchanged. Only the Mac owns the optional action.
        var action = input
        action.countdownSeconds = nil
        let hasAction = !action.message.isEmpty || action.spoken || action.reaction != nil
        if hasAction {
            guard seconds > 0 else { return done(400, "取消倒计时不能附带动作") }
            if let error = action.error { return done(400, error) }
            if let name = action.reaction, !availableNames.contains(name) { return done(400, "未知动效") }
        }
        send(PushCommand(countdownSeconds: seconds)) { [weak self] code, message in
            if code == 200 {
                self?.scheduleCountdown(seconds, action: hasAction ? action : nil)
            }
            done(code, message)
        }
    }

    private func scheduleCountdown(_ seconds: Int, action: PushCommand?) {
        timerJob?.cancel()
        timerSpeech?.cancel()
        preparedWave = nil
        timerID = UUID()
        let id = timerID
        countdown = OloCountdown(seconds)
        onFinish = action
        timerStatus = seconds == 0 ? "已取消倒计时" : ""
        guard let timer = countdown else { return }
        if let action, action.spoken {
            timerSpeech = Task { @MainActor [weak self] in
                // Prepare near expiry, so a long timer does not keep the model hot.
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds - 20)) * 1_000_000_000)
                guard !Task.isCancelled, self?.timerID == id, self?.turn.busy == false else { return }
                let data = await IndexTTS.generate(action.message, warm: self?.warming)
                guard !Task.isCancelled, self?.timerID == id else { return }
                self?.preparedWave = data
            }
        }
        timerJob = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            guard let self, !Task.isCancelled, self.timerID == id else { return }
            self.timerSpeech?.cancel()
            self.countdown = nil
            self.onFinish = nil
            guard let action else { self.timerStatus = "倒计时结束"; return }
            self.deliverReminder(action, id: id, until: timer.deadline + 10)
        }
    }

    private func deliverReminder(_ action: PushCommand, id: UUID, until: Double) {
        guard id == timerID, online else { return }
        timerStatus = "正在发送到点提醒…"
        send(action, prepared: true, wave: preparedWave) { [weak self] code, message in
            guard let self, self.timerID == id else { return }
            if code == 409, !message.contains("关闭朗读"), ProcessInfo.processInfo.systemUptime + 2 <= until {
                self.timerStatus = "设备忙，稍后重试提醒"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                    self?.deliverReminder(action, id: id, until: until)
                }
                return
            }
            self.preparedWave = nil
            self.timerStatus = (code == 200 ? "到点提醒 · " : "提醒未确认 · ") + message
        }
    }

    private func send(_ input: PushCommand, prepared: Bool = false, wave: Data? = nil,
                      whileValid: @escaping () -> Bool = { true },
                      done: @escaping (Int, String) -> Void) {
        if let error = input.error { return done(400, error) }
        if let name = input.reaction, !availableNames.contains(name) { return done(400, "未知动效，请查看 /v1/status") }
        guard online, let peer else { return done(503, "请先连接 iPhone") }
        guard pushReady else { return done(409, "等待 iPhone 支持主动控制，需要构建 15 或更高版本") }
        if input.countdownSeconds != nil && !supportsCountdown { return done(409, "倒计时需要 iPhone 构建 17 或更高版本") }
        guard (!turn.busy || input.countdownSeconds != nil), !sending else { return done(409, "正在处理其他请求") }
        let id = UUID()
        let command = PushCommand(text: input.message, speak: input.spoken, reaction: input.reaction, countdownSeconds: input.countdownSeconds)
        sending = true
        pushID = id
        completion = done
        pushStatus = command.spoken && !prepared ? "正在合成语音…" : "正在发送…"
        pushJob = Task { @MainActor [weak self, weak peer] in
            var wave = wave
            if command.spoken && !prepared {
                wave = await IndexTTS.generate(command.message, warm: self?.warming)
            }
            guard let self, self.pushID == id, let peer, self.peer === peer else { return }
            guard whileValid() else { self.finishPush(410, "任务状态已改变，已撤销提醒"); return }
            let packet = PushPacket(id: id, command: command)
            guard let bytes = packet.encode(wave: wave) ?? packet.encode(wave: nil) else {
                self.finishPush(400, "内容过长")
                return
            }
            self.pushStatus = "等待 iPhone 确认…"
            let deadline = DispatchWorkItem { [weak self] in
                if self?.pushID == id { self?.finishPush(504, "未收到回执，发送结果未知") }
            }
            self.pushTimeout = deadline
            DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: deadline)
            peer.sendPayload(.push, bytes)
        }
    }

    private func finishPush(_ statusCode: Int, _ message: String) {
        guard let done = completion else { return }
        completion = nil
        pushID = nil
        pushTimeout?.cancel()
        pushTimeout = nil
        pushJob?.cancel()
        pushJob = nil
        sending = false
        pushStatus = message
        done(statusCode, message)
    }

    @Published private(set) var remembered = false
    @Published private(set) var reconnecting = false
    @Published private(set) var trustError = ""
    private var credential: Data?
    private var restored = false
    private var retry: DispatchWorkItem?

    func restorePairing() {
        guard !restored else { return }
        restored = true
        credential = TrustedPhone.load()
        remembered = credential != nil
        resumePhone()
    }

    func resumePhone() {
        guard !active, let credential else { return }
        #if SMOKE
        listen(advertise: false, resume: credential)
        #else
        listen(advertise: true, resume: credential)
        #endif
    }

    func forgetPhone() {
        guard TrustedPhone.save(nil) else { trustError = "无法删除配对凭据"; return }
        credential = nil
        remembered = false
        trustError = ""
        stop("已忘记手机")
    }

    private func lost(_ message: String, delay: Double = 1) {
        stop(message)
        guard remembered else { return }
        let item = DispatchWorkItem { [weak self] in self?.resumePhone() }
        retry = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func start() { listen(advertise: true) }

    #if SMOKE
    var onReady: (NWEndpoint.Port) -> Void = { _ in }
    func loopback() { listen(advertise: false) }
    #endif

    private func listen(advertise: Bool, resume: Data? = nil) {
        stop()
        reconnecting = resume != nil
        let params = OloLAN.parameters
        params.acceptLocalOnly = true
        #if SMOKE
        if !advertise { params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any) }
        #endif
        do {
            let server = try NWListener(using: params)
            listener = server
            active = true
            status = "正在发布 Bonjour 服务，请允许本地网络访问…"
            if advertise {
                server.service = NWListener.Service(name: resume.map(OloLAN.resumeName), type: OloLAN.service, domain: "local.")
                server.serviceRegistrationUpdateHandler = { [weak self, weak server] change in
                    guard let self, let server, self.listener === server else { return }
                    switch change {
                    case .add(.service(let name, _, _, _)):
                        if resume != nil { self.status = "正在等待已配对的手机"; return }
                        self.status = "在手机上选择「\(name)」"
                    case .remove: self.status = "等待局域网恢复…"
                    default: break
                    }
                }
            }
            if resume == nil {
                let timer = DispatchWorkItem { [weak self] in self?.lost("配对已过期") }
                expiry = timer
                DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: timer)
            }
            server.stateUpdateHandler = { [weak self, weak server] state in
                guard let self, let server, self.listener === server else { return }
                switch state {
                case .ready:
                    #if SMOKE
                    if !advertise, let port = server.port { self.onReady(port) }
                    #endif
                    break
                case .waiting(let error), .failed(let error):
                    #if SMOKE
                    print(error)
                    exit(1)
                    #else
                    if OloLAN.denied(error) { self.stop("请在系统设置中允许本地网络访问") }
                    else { self.lost("监听失败，请检查局域网和本地网络权限", delay: 8) }
                    #endif
                case .cancelled: self.stop()
                default: break
                }
            }
            server.newConnectionHandler = { [weak self, weak server] connection in
                guard let self, let server, self.listener === server, self.peer == nil
                else { connection.cancel(); return }
                let link = OloLink(connection, host: true, resume: resume)
                self.peer = link
                self.status = "正在建立连接…"
                link.onCode = { [weak self, weak link] in
                    self?.code = link?.code
                    self?.status = "请在手机上输入此码（90 秒内）"
                }
                link.onApproval = { [weak self] in
                    self?.awaitingApproval = true
                    self?.status = "仅当你刚刚输入此码，且手机正在等待确认时才允许配对。"
                }
                link.onOnline = { [weak self] in
                    self?.online = true
                    self?.reconnecting = false
                    self?.status = "手机已连接"
                    #if SMOKE
                    if CommandLine.arguments.contains("--tts") { self?.prewarm() }
                    #else
                    self?.prewarm()
                    #endif
                }
                link.onPayload = { [weak self, weak link] kind, data in
                    guard let self, let link, self.peer === link else { return }
                    if kind == .pushReady {
                        if let names = try? JSONDecoder().decode([String].self, from: data),
                           names.count <= 160, Set(names).count == names.count,
                           names.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 96 }) {
                            self.supportsCountdown = names.contains(PushCommand.timerCapability)
                            self.pushNames = names.filter { $0 != PushCommand.timerCapability && $0 != OloLAN.resumeCapability }
                            if names.contains(OloLAN.resumeCapability), let key = link.credential {
                                if TrustedPhone.save(key) {
                                    self.credential = key
                                    self.remembered = true
                                    self.trustError = ""
                                    link.sendPayload(.remembered, Data())
                                } else { self.trustError = "无法保存配对凭据" }
                            }
                        }
                        return
                    }
                    if kind == .receipt {
                        if let result = try? JSONDecoder().decode(PushReceipt.self, from: data), result.id == self.pushID {
                            self.finishPush(result.accepted ? 200 : 409, result.message)
                        }
                        return
                    }
                    if kind == .stopSpeech {
                        if self.fromPhone && self.turn.busy { self.cancelTurn() }
                        return
                    }
                    if self.pushTimeout == nil { self.finishPush(409, "手机开始对话，已取消推送") }
                    let spoken = kind == .spokenChat || kind == .streamChat
                    if spoken { self.prewarm() }
                    self.process(data, chat: kind != .transcribe, source: link,
                                 spoken: spoken, stream: kind == .streamChat, expressive: kind == .streamChat || kind == .expressiveChat)
                }
                link.onEnd = { [weak self, weak link] in
                    self?.lost(link?.reason ?? "已断开")
                }
                link.start()
                self.retire()
            }
            server.start(queue: .main)
        } catch { lost("无法启动监听", delay: 8) }
    }

    func approve() {
        guard awaitingApproval else { return }
        awaitingApproval = false
        code = nil
        status = "正在验证连接…"
        peer?.approve()
    }
    private func retire() {
        expiry?.cancel()
        listener?.cancel()
        listener = nil
    }
    func stop(_ message: String = "已断开") {
        retry?.cancel()
        retry = nil
        reconnecting = false
        pairingID = UUID()
        finishPush(503, "手机已断开")
        supportsCountdown = false
        scheduleCountdown(0, action: nil)
        timerStatus = ""
        pushNames = []
        pushStatus = ""
        warming?.cancel()
        warming = nil
        warmStatus = ""
        lastReaction = nil
        clearTurn()
        retire()
        peer?.onEnd = {}
        peer?.close()
        peer = nil
        code = nil
        awaitingApproval = false
        online = false
        active = false
        status = message
    }
    func clearTurn() {
        synthesis?.cancel()
        synthesis = nil
        voice.resetSession()
        playback.stop()
        turn = VoiceTurn()
        fromPhone = false
    }

    func cancelTurn() {
        guard turn.busy else { return }
        synthesis?.cancel()
        synthesis = nil
        voice.cancel()
        turn.busy = false
        turn.status = "已取消"
        if fromPhone { peer?.sendPayload(.failure, Data("Mac 已取消处理".utf8)) }
    }

    func testSpeech(chat: Bool, spoken: Bool = false) {
        guard !turn.busy else { return }
        guard let url = Bundle.main.url(forResource: "Sample", withExtension: "wav"),
              let pcm = try? VoiceTurn.sample(url) else {
            turn.status = "缺少中文合成测试音频"
            return
        }
        if spoken { prewarm() }
        process(pcm, chat: chat, source: nil, spoken: spoken, stream: spoken)
    }

    func replay() {
        if !playback.replay(turn.pcm) { turn.status = "无法回放，请检查 Mac 输出设备" }
    }

    func prewarm() {
        guard warming == nil else { return }
        warmStatus = "IndexTTS 预热中…"
        warming = Task { @MainActor [weak self] in
            let start = ProcessInfo.processInfo.systemUptime
            let ready = await IndexTTS.warm()
            guard let self, !Task.isCancelled else { return }
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            self.warmStatus = ready ? String(format: "IndexTTS 已就绪 · %.2f 秒", elapsed) : "IndexTTS 未就绪"
            self.warming = nil
        }
    }

    func synthesize() {
        guard !turn.busy, !turn.reply.isEmpty else { return }
        synthesis = nil
        queueSpeech(turn.reply, source: nil, stream: true, final: true)
    }

    private func queueSpeech(_ text: String, source: OloLink?, stream: Bool, final: Bool) {
        let brief = SpeechPlan.segments(text, final: final)
        guard !brief.isEmpty else { return }
        turn.reply = text
        turn.spoken = brief.joined()
        turn.busy = true
        turn.status = "IndexTTS 正在合成…"
        if synthesis == nil {
            turn.waves = []
            turn.synthesis = ""
            var first = 0.0
            synthesis = SentenceStream(warm: warming) { [weak self, weak source] event in
                guard let self else { return }
                switch event {
                case .audio(let wave, let last, let elapsed):
                    if self.turn.waves.isEmpty { first = elapsed }
                    self.turn.waves.append(wave)
                    self.turn.synthesis = String(format: "首句 %.2f 秒 · 合成 %.2f 秒", first, elapsed)
                    source?.sendPayload(last ? .wave : .wavePart, wave)
                    if !last {
                        self.turn.status = "已合成 \(self.turn.waves.count) 段，等待后续内容"
                        return
                    }
                case .fallback(let rest):
                    self.turn.busy = false
                    self.turn.status = source == nil ? "合成失败，请检查 IndexTTS" : "剩余内容已交给手机朗读"
                    source?.sendPayload(stream ? .speechTail : .reply, Data(rest.utf8))
                    return
                case .end:
                    source?.sendPayload(.speechEnd, Data([1]))
                }
                self.turn.busy = false
                self.turn.status = source == nil ? "合成完成，可试听" : "语音已发送"
            }
        }
        source?.sendPayload(.synthesizing, Data(text.utf8))
        synthesis?.update(stream ? brief : [brief.joined()], final: final)
    }

    private func process(_ pcm: Data, chat: Bool, source: OloLink?, spoken: Bool = false, stream: Bool = false, expressive: Bool = false) {
        synthesis?.cancel()
        synthesis = nil
        if source == nil || !fromPhone { clearTurn() } else { playback.stop() }
        fromPhone = source != nil
        #if !SMOKE
        voice.piMemory = fromPhone ? .shared : nil
        #endif
        let name = route
        let start = ProcessInfo.processInfo.systemUptime
        var recognized = start
        turn = VoiceTurn(status: "正在本机识别中文…", pcm: pcm, busy: true,
                         source: (fromPhone ? "iPhone" : "合成测试") + (chat ? " · " + name.rawValue : " · 仅转写"))
        func cleanReply(_ raw: String) -> String {
            guard name == .pi else { return raw }
            let parsed = Reaction.extract(raw)
            let explicit = Reaction.requested(in: self.turn.transcript)
            if self.turn.reaction == nil, !parsed.text.isEmpty, let cue = explicit ?? parsed.cue,
               explicit != nil || cue != self.lastReaction {
                self.turn.reaction = cue
                if expressive { source?.sendPayload(.reaction, Data(cue.rawValue.utf8)) }
            }
            return parsed.text
        }
        let partial: ((String) -> Void)? = stream ? { [weak self, weak source] text in
            guard let self, !self.fromPhone || (source != nil && self.peer === source) else { return }
            self.queueSpeech(cleanReply(text), source: source, stream: true, final: false)
        } : nil
        voice.run(pcm, route: chat ? name.destination : nil, partial: partial) { [weak self, weak source] event, text in
            guard let self, !self.fromPhone || (source != nil && self.peer === source) else { return }
            let now = ProcessInfo.processInfo.systemUptime
            var text = text
            if event == .reply {
                text = cleanReply(text)
                if text.isEmpty { text = "好呀。" }
                self.lastReaction = self.turn.reaction
            }
            self.turn.busy = event == .transcript && chat
            switch event {
            case .transcript:
                recognized = now
                self.turn.asr = String(format: "转写 %.2f 秒", now - start)
                self.turn.transcript = text
                self.turn.status = chat ? "等待 " + name.rawValue + " 回复…" : "转写完成"
            case .reply:
                self.turn.generation = String(format: "生成 %.2f 秒", now - recognized)
                self.turn.reply = text
                self.turn.status = String(format: "已回复 · 总耗时 %.2f 秒", now - start)
                if spoken { self.queueSpeech(text, source: source, stream: stream, final: true); return }
            default:
                self.synthesis?.cancel()
                self.turn.status = text
            }
            source?.sendPayload(event, Data(text.utf8))
        }
    }

    func testEyes() { peer?.testEyes() }
}
