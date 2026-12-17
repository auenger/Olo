import SwiftUI
import AVFoundation
import Speech
import Combine

@MainActor
final class Interaction: ObservableObject {
    @Published var page = SettingsPage.eyes
    @Published var motionCategory = MotionCategory.idle
    @Published var expanded = false {
        didSet {
            if expanded {
                replyOpen = false
                conversation.cancel()
                pauseWake()
                if handsFree { endTalk() }
            }
        }
    }
    private let phone = OloPhone.shared
    private var limit: DispatchWorkItem?
    private var lastTalkBuffer = 0.0
    private var recording = false
    private var recordingOnMac = false
    @Published private(set) var visible = false
    private var visibility = ControlVisibility()
    @Published private(set) var dimControls = false
    @Published var replyOpen = false
    @Published private(set) var busy = false
    @Published private(set) var enabled = false
    @Published private(set) var cameraNote = "默认关闭，仅在本机检测位置"
    @Published private(set) var micNote = "首次点按授权，之后重新按住"
    @Published private(set) var listening = false
    @Published private(set) var meter = InputLevel()
    private let microphone = Microphone()
    private var cameraEpoch = InputEpoch()
    private(set) var cameraHealth = InputHealth()
    private(set) var micHealth = InputHealth()
    @Published var energy = UserDefaults.standard.data(forKey: "energyOptions")
        .flatMap { try? JSONDecoder().decode(EnergySettings.self, from: $0) } ?? EnergySettings() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(energy), forKey: "energyOptions")
            if !energy.cameraRecovery && cameraHealth.retryAt != nil { disable() }
            if !energy.micRecovery && micHealth.retryAt != nil { setWake(false) }
            if enabled { applyInterval() }
        }
    }
    var effectiveInterval: Double {
        energy.detectionSeconds(trackingInterval, conserving: cameraHealth.conserving)
    }
    private func applyInterval() {
        camera.setInterval(effectiveInterval)
    }

    @Published var deskMode = UserDefaults.standard.bool(forKey: "deskMode") {
        didSet {
            UserDefaults.standard.set(deskMode, forKey: "deskMode")
            updateIdleTimer()
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = deskMode && active && !sleeping
    }

    @Published var trackingInterval = TrackingInterval(rawValue: UserDefaults.standard.integer(forKey: "trackingMS")) ?? .balanced {
        didSet {
            UserDefaults.standard.set(trackingInterval.rawValue, forKey: "trackingMS")
            lock.interval = trackingInterval
            applyInterval()
        }
    }
    private let camera = FrontCamera()
    private var lock = FaceLock()
    private var direction: Landscape?
    private var generation = 0
    private var active = false
    private var sleeping = false

    @Published private(set) var wakeEnabled = false
    @Published private(set) var wakeListening = false
    @Published private(set) var handsFree = false
    @Published private(set) var wakeNote = ""
    @Published private(set) var followingUp = false
    @Published var followUpDelay = FollowUpDelay(rawValue: UserDefaults.standard.object(forKey: "followUpSeconds") as? Int ?? 8) ?? .normal {
        didSet {
            UserDefaults.standard.set(followUpDelay.rawValue, forKey: "followUpSeconds")
            conversation.cancel()
        }
    }
    private var conversation = ConversationWindow()
    @Published var wakePhrase = UserDefaults.standard.string(forKey: "wakePhrase") ?? WakePhrase.standard {
        didSet { UserDefaults.standard.set(wakePhrase, forKey: "wakePhrase") }
    }
    private let wake = WakeListener()
    private var gate = UtteranceGate(threshold: 0.004)
    private var earliestWake = 0.0
    private var permissionID = UUID()

    func setWake(_ enabled: Bool) {
        permissionID = UUID()
        wakeNote = ""
        if !enabled {
            conversation.cancel()
            wakeEnabled = false
            pauseWake()
            micHealth = InputHealth()
            if handsFree { endTalk() }
            return
        }
        guard !sleeping, phone.mode != .meter else { wakeNote = "请先唤醒眼睛，并选择转写或对话"; return }
        guard wakePhrase.count <= 48, (2...16).contains(WakePhrase.normalize(wakePhrase).count) else {
            wakeNote = "请输入 2 至 16 个字的唤醒词"
            return
        }
        guard wake.supported else { wakeNote = "手机缺少本机中文识别资源"; return }
        let id = permissionID
        busy = true
        Task {
            defer { busy = false }
            let mic = await AVAudioApplication.requestRecordPermission()
            guard id == permissionID else { return }
            guard mic else { wakeNote = "请在系统设置允许麦克风"; return }
            let status = await withCheckedContinuation { c in
                SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
            }
            guard id == permissionID, expanded, phone.mode != .meter else { return }
            guard status == .authorized else { wakeNote = "请在系统设置允许语音识别"; return }
            micHealth = InputHealth()
            wakeEnabled = true
        }
    }

    private func pauseWake() {
        if wakeListening {
            micHealth.suspend(at: ProcessInfo.processInfo.systemUptime)
            wakeListening = false
            wake.reset()
            microphone.stop()
        }
    }

    private func wakeFailed(_ reason: InputHealth.Failure = .microphone) {
        guard wakeEnabled else { return }
        conversation.cancel()
        pauseWake()
        if energy.micRecovery && phone.mode != .meter &&
            SFSpeechRecognizer.authorizationStatus() == .authorized &&
            AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
            let delay = micHealth.fail(reason, at: ProcessInfo.processInfo.systemUptime, retry: energy.retry)
            wakeNote = "\(reason.rawValue)，\(delay) 秒后重试"
        } else {
            setWake(false)
            wakeNote = "唤醒已停止，请检查麦克风和本机中文听写"
        }
        micNote = wakeNote
    }

    private func updateWake() {
        guard wakeEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard active, !sleeping, !expanded, !busy, !listening, !phone.waiting, !phone.speaking else {
            pauseWake()
            earliestWake = now + 0.4
            return
        }
        if wakeListening {
            if micHealth.stalled(at: now, timeout: energy.stallSeconds) { wakeFailed(.silence) }
            return
        }
        guard now >= earliestWake, now >= (micHealth.retryAt ?? 0) else { return }
        guard phone.mode != .meter, SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { wakeFailed(); return }
        if conversation.takeNext(finished: phone.replyFinished && phone.mode == .chat && phone.online == recordingOnMac,
                                 delay: followUpDelay) {
            startTalk(.followUp)
            return
        }
        do {
            micHealth.start(at: now)
            try microphone.start(capture: false, standby: { [weak self] buffer, rms in
                guard let self, self.wakeListening, self.active, !self.expanded else { return }
                self.micHealth.sample(at: ProcessInfo.processInfo.systemUptime)
                self.wake.consume(buffer, rms: rms, phrase: self.wakePhrase) { [weak self] in
                    self?.startTalk(.keyword)
                } onError: { [weak self] in self?.wakeFailed(.recognition) }
            }, report: { _, _ in })
            if !wakeNote.isEmpty { micNote = ""; wakeNote = "" }
            wakeListening = true
        } catch { wakeFailed() }
    }

    private func sound(_ rms: Double, duration: Double) {
        lastTalkBuffer = ProcessInfo.processInfo.systemUptime
        meter.update(rms: rms)
        guard handsFree else { return }
        let hadSpeech = gate.hasSpeech
        let action = gate.step(rms: rms, time: ProcessInfo.processInfo.systemUptime, duration: duration)
        if !hadSpeech && gate.hasSpeech {
            microphone.keepOnset()
            micNote = "我在听 · 停顿后自动发送"
            armRecordingLimit()
        }
        switch action {
        case .listen: break
        case .send: endTalk(send: true)
        case .cancel:
            let wasFollowUp = followingUp
            endTalk()
            micNote = wasFollowUp ? "" : "没有听到问题，已取消"
        }
    }

    func endPress(send: Bool) {
        if !handsFree { endTalk(send: send) }
    }

    func updateVisibility() {
        guard active else { return }
        if listening && ProcessInfo.processInfo.systemUptime - lastTalkBuffer >= Double(energy.stallSeconds) {
            interrupted(.silence)
        }
        updateWake()
        visibility.update(at: ProcessInfo.processInfo.systemUptime, expanded: expanded || replyOpen,
                          pairing: false, listening: listening || phone.waiting || phone.speaking, busy: busy)
        if visible != visibility.visible {
            visible = visibility.visible
            if !visible { dimControls = false }
        }
    }

    func faceTap() -> Bool {
        guard active else { return false }
        if replyOpen || dimControls {
            replyOpen = false
            dimControls = false
            _ = visibility.tap(at: ProcessInfo.processInfo.systemUptime)
            return false
        }
        guard !phone.waiting, !busy, !listening else { return false }
        if expanded {
            expanded = false
            updateVisibility()
            return false
        }
        updateVisibility()
        let advance = visibility.tap(at: ProcessInfo.processInfo.systemUptime)
        visible = visibility.visible
        return advance
    }

    func scene(_ phase: ScenePhase) {
        active = phase == .active
        updateIdleTimer()
        visibility.scene(active: active, at: ProcessInfo.processInfo.systemUptime)
        visible = visibility.visible || (phase == .inactive && busy)
        if !active {
            replyOpen = false
            dimControls = false
            if phase == .inactive && energy.micRecovery {
                conversation.cancel()
                pauseWake()
            } else if wakeEnabled || phase == .background { setWake(false) }
            endTalk()
            phone.stopReading()
        }
        if phase == .background {
            expanded = false
            phone.clearVoice()
            if deskMode { suspendCamera() } else { disable() }
        } else if active {
            refresh()
        } else if direction != nil {
            suspendCamera()
        }
    }

    func sleep(_ asleep: Bool) {
        sleeping = asleep
        updateIdleTimer()
        if asleep { setWake(false); endTalk(); phone.clearVoice(); disable() }
        else if !enabled { cameraNote = "已关闭，使用离线动画"; refresh() }
    }

    func refresh() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied:
            disable()
            cameraNote = "相机已拒绝，可在系统设置中允许"
        case .restricted:
            disable()
            cameraNote = "相机访问受系统限制"
        default: break
        }
        guard !listening else { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .restricted: micNote = "麦克风访问受系统限制"
        case .denied: micNote = "麦克风已拒绝，可在系统设置中允许"
        case .authorized: micNote = ""
        default: micNote = "首次点按授权，之后重新按住"
        }
    }

    func toggleCamera() {
        guard active, !busy else { return }
        if enabled { return disable() }
        guard !sleeping else {
            cameraNote = "请先轻点眼睛唤醒，再开启跟随"
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: enable()
        case .notDetermined:
            busy = true
            let id = generation
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                busy = false
                if granted && generation == id && !sleeping { enable() }
                else { refresh() }
            }
        default: refresh()
        }
    }

    private enum TalkStart { case press, keyword, followUp }

    func beginTalk() { startTalk(.press) }

    private func startTalk(_ trigger: TalkStart) {
        guard active, !expanded, !phone.waiting, !phone.speaking, !busy, !listening else { return }
        switch trigger {
        case .press: guard visible else { return }
        case .keyword: guard wakeListening else { return }
        case .followUp: guard wakeEnabled, phone.mode == .chat else { return }
        }
        let automatic = trigger != .press
        conversation.cancel()
        pauseWake()
        guard !sleeping else { micNote = "请先轻点眼睛唤醒"; return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            busy = true
            Task {
                _ = await AVAudioApplication.requestRecordPermission()
                busy = false
                // Permission completion never starts capture. Require a new touch.
                refresh()
            }
        case .authorized:
            do {
                if trigger != .followUp { phone.clearVoice() }
                recordingOnMac = phone.online
                recording = phone.mode != .meter
                if recording && !recordingOnMac {
                    switch SFSpeechRecognizer.authorizationStatus() {
                    case .notDetermined:
                        busy = true
                        SFSpeechRecognizer.requestAuthorization { [weak self] status in
                            DispatchQueue.main.async {
                                self?.busy = false
                                self?.micNote = status == .authorized ? "已允许识别，请重新按住" : "请在系统设置允许语音识别"
                            }
                        }
                        return
                    case .authorized: break
                    default: micNote = "请在系统设置允许语音识别"; return
                    }
                }
                try microphone.start(capture: recording) { [weak self] rms, duration in
                    self?.sound(rms, duration: duration)
                }
                dimControls = automatic
                if trigger != .followUp { replyOpen = false }
                handsFree = automatic
                followingUp = trigger == .followUp
                gate = UtteranceGate(threshold: wake.threshold,
                                     silenceLimit: followingUp ? Double(followUpDelay.rawValue) : 5)
                lastTalkBuffer = ProcessInfo.processInfo.systemUptime
                listening = true
                micNote = recording ? "松开发送 · 滑出取消" : "正在测量音量 · 松开停止"
                if automatic {
                    micNote = followingUp ? "请继续说 · 等待 \(followUpDelay.rawValue) 秒" : "我在听 · 停顿后自动发送"
                    updateVisibility()
                }
                if recording { armRecordingLimit() }
            } catch {
                if automatic { wakeFailed() }
                micNote = "麦克风不可用，请检查音频输入"
            }
        default: refresh()
        }
    }

    private func armRecordingLimit() {
        limit?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            self?.endTalk()
            self?.micNote = "超过 15 秒已取消，请说短一些"
        }
        limit = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: timer)
    }

    func endTalk(send: Bool = false) {
        guard listening else { return }
        let automatic = handsFree
        let wasFollowUp = followingUp
        listening = false
        handsFree = false
        followingUp = false
        earliestWake = ProcessInfo.processInfo.systemUptime + 0.6
        limit?.cancel()
        meter = InputLevel()
        micNote = ""
        if recording && send && active && phone.online == recordingOnMac && phone.mode != .meter {
            if let pcm = microphone.finish() {
                if wasFollowUp { replyOpen = false; phone.clearVoice() }
                conversation.sent(handsFree: automatic && wakeEnabled, chat: phone.mode == .chat, delay: followUpDelay)
                phone.send(pcm)
            } else { micNote = "录音太短或转换失败，请重试" }
        } else {
            microphone.stop()
            if recording { micNote = "已取消发送" }
        }
        recording = false
    }

    func preparePush(_ command: PushCommand) -> Bool {
        guard active, !expanded, !replyOpen, !sleeping, !listening, !busy else { return false }
        conversation.cancel()
        if command.spoken { pauseWake() }
        if !command.message.isEmpty {
            dimControls = true
            visibility.scene(active: true, at: ProcessInfo.processInfo.systemUptime)
            visible = true
        }
        return true
    }

    func disconnected() {
        replyOpen = false
        setWake(false)
        endTalk()
        micNote = "Mac 已断开，已恢复手机独立模式"
    }

    func interrupted(_ reason: InputHealth.Failure) {
        phone.stopReading()
        if listening {
            endTalk()
            micNote = "音频中断，本次录音已取消"
        }
        if wakeEnabled { wakeFailed(reason) }
    }

    private func cameraFailed(_ reason: InputHealth.Failure) {
        stopSession()
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            disable()
            cameraNote = "相机权限不可用"
            return
        }
        guard energy.cameraRecovery else {
            disable()
            cameraNote = reason.rawValue + "，请重新开启"
            return
        }
        let delay = cameraHealth.fail(reason, at: ProcessInfo.processInfo.systemUptime, retry: energy.retry)
        cameraNote = "\(reason.rawValue)，\(delay) 秒后重试"
    }

    private func suspendCamera() {
        stopSession()
        cameraHealth.suspend(at: ProcessInfo.processInfo.systemUptime)
        if enabled { cameraNote = "人脸跟随已暂停" }
    }

    private func enable() {
        cameraHealth = InputHealth()
        enabled = true
        cameraNote = "正在寻找人脸"
    }

    func disable() {
        enabled = false
        cameraHealth = InputHealth()
        cameraNote = "已关闭，使用离线动画"
        stopSession()
    }

    private func stopSession() {
        // Invalidate pending permission on background/disable, but not while the prompt is visible.
        generation += 1
        cameraEpoch.end()
        if direction != nil { camera.stop() }
        direction = nil
        lock = FaceLock(interval: trackingInterval)
    }

    var hasFace: Bool {
        enabled && lock.hasFace(at: ProcessInfo.processInfo.systemUptime)
    }

    func target() -> CGPoint? {
        guard active, enabled, !sleeping,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return nil }
        let orientation: UIInterfaceOrientation
        #if compiler(>=6.2)
        if #available(iOS 26, *) { orientation = scene.effectiveGeometry.interfaceOrientation }
        else { orientation = scene.interfaceOrientation }
        #else
        orientation = scene.interfaceOrientation
        #endif
        guard orientation.isLandscape else { return nil }
        let current: Landscape = orientation == .landscapeLeft ? .left : .right
        let now = ProcessInfo.processInfo.systemUptime
        if direction == nil {
            if let deadline = cameraHealth.retryAt, now < deadline { return nil }
            let id = generation
            cameraHealth.start(at: now)
            lock.interval = trackingInterval
            applyInterval()
            camera.start(current, epoch: cameraEpoch.begin()) { [weak self] result, time, token in
                DispatchQueue.main.async {
                    guard let self, self.generation == id else { return }
                    switch result {
                    case .failure(let reason): self.cameraFailed(reason)
                    case .success(let boxes):
                        guard self.cameraEpoch.accepts(token), time >= self.cameraHealth.lastResult,
                              ProcessInfo.processInfo.systemUptime - time < 0.65 else { return }
                        let wasConserving = self.cameraHealth.conserving
                        self.cameraHealth.sample(at: time, face: !boxes.isEmpty, quietAfter: self.energy.quietAfter)
                        if self.cameraHealth.conserving != wasConserving {
                            self.applyInterval()
                        }
                        self.lock.update(boxes, at: time)
                    }
                }
            }
        } else if direction != current {
            lock = FaceLock(interval: trackingInterval)
            camera.rotate(current, epoch: cameraEpoch.begin())
        }
        direction = current
        if cameraHealth.stalled(at: now, timeout: energy.stallSeconds) { cameraFailed(.stalled); return nil }
        let status = lock.hasFace(at: now) ? "正在跟随" : (energy.adaptive && cameraHealth.conserving ? "节能寻找人脸" : "正在寻找人脸")
        if cameraNote != status { cameraNote = status }
        return lock.target(at: now)
    }
}

struct InteractionPanel: View {
    @ObservedObject var controls: Interaction
    @ObservedObject private var phone = OloPhone.shared

    var body: some View {
        HStack(spacing: 12) {
            if controls.enabled || controls.cameraNote.hasPrefix("前置相机") {
                Label(uiText(controls.cameraNote), systemImage: "viewfinder")
                    .font(.caption).foregroundStyle(.white.opacity(0.8))
            }
            if phone.online {
                Button { open(.mac) } label: {
                    Label("Mac", systemImage: "desktopcomputer")
                        .font(.caption.bold()).foregroundStyle(oloLime).frame(height: 44)
                }
            }
            Button { open(controls.page) } label: {
                Image(systemName: "gearshape").font(.title3)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.11), in: Circle())
                    .foregroundStyle(.white.opacity(0.85))
            }.accessibilityLabel(uiText("互动设置"))
        }
        .disabled(controls.listening || controls.busy)
        .padding(.trailing, 58).padding(.top, 14)
    }

    private func open(_ page: SettingsPage) {
        controls.refresh()
        controls.page = page
        controls.expanded = true
    }
}

private let oloLime = Color(red: 0.79, green: 0.87, blue: 0.47)

struct TalkBar: View {
    @ObservedObject private var phone = OloPhone.shared
    @ObservedObject var controls: Interaction

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                if controls.listening {
                    ProgressView(value: controls.meter.value)
                        .tint(oloLime)
                        .frame(width: 135)
                }
                if controls.followingUp {
                    Text(uiText(controls.micNote)).foregroundStyle(oloLime)
                } else if phone.synthesizing && !phone.speaking {
                    Text(uiText("正在合成…")).foregroundStyle(oloLime)
                } else if phone.waiting && !phone.speaking {
                    Text(uiText(phone.transcript.isEmpty ? (phone.online ? "Mac 正在转写…" : "手机正在转写…") : "正在生成回复…")).foregroundStyle(oloLime)
                } else if phone.response.isEmpty && phone.transcript.isEmpty {
                    if !controls.micNote.isEmpty { Text(uiText(controls.micNote)) }
                    if controls.wakeListening { Text(uiText("唤醒词 · " + controls.wakePhrase)).foregroundStyle(oloLime) }
                    Text(uiText(phone.mode == .meter ? "仅本机音量" : (phone.online ? uiText("Mac · 内网明文 · ") : "iPhone · ") + uiText(phone.mode.rawValue)))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .allowsHitTesting(false)
            if controls.handsFree {
                Button { controls.endTalk() } label: {
                    Label(uiText(controls.followingUp ? "结束对话" : "取消收音"), systemImage: "waveform")
                        .font(.footnote.bold()).foregroundStyle(.black)
                        .frame(width: 124, height: 48).background(oloLime, in: Capsule())
                }
            } else if phone.speaking || phone.synthesizing {
                Button { phone.stopReading() } label: {
                    Label(uiText("停止朗读"), systemImage: "stop.fill")
                        .font(.footnote.bold())
                        .frame(width: 124, height: 48)
                        .background(oloLime.opacity(0.22), in: Capsule())
                }
            } else {
                Label(uiText(phone.waiting ? "处理中" : controls.listening ? (phone.mode == .meter ? "松开停止" : "松开发送") : "按住说话"), systemImage: "mic.fill")
                .font(.footnote.bold())
                .foregroundStyle(controls.listening ? Color.black : .white)
                .frame(width: 124, height: 48)
                .background(controls.listening ? oloLime : Color.white.opacity(0.12), in: Capsule())
                .overlay { HoldControl(controls: controls) }
                .disabled(phone.waiting)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .padding(.trailing, 60)
        .padding(.bottom, 20)
        .onChange(of: phone.online) { _, online in
            if !online { controls.disconnected() } else { controls.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            if let type = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               type == AVAudioSession.InterruptionType.began.rawValue {
                controls.interrupted(.audio)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)) { _ in
            controls.interrupted(.reset)
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { event in
            if let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
               reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                controls.interrupted(.route)
            }
        }
    }
}


// A separate overlay keeps the face geometry independent of reply length.
struct FloatingReply: View {
    @ObservedObject private var phone = OloPhone.shared
    @ObservedObject var controls: Interaction

    var body: some View {
        if !phone.transcript.isEmpty || !phone.response.isEmpty {
            GeometryReader { proxy in
                let wide = controls.replyOpen
                ReplyCard(question: phone.transcript, answer: phone.response, latency: phone.latency,
                          expanded: $controls.replyOpen)
                    .frame(width: wide ? min(450, proxy.size.width * 0.49) : min(190, proxy.size.width * 0.24),
                           height: wide ? proxy.size.height - 110 : nil, alignment: .topLeading)
                    .padding(.leading, 58).padding(.top, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}
