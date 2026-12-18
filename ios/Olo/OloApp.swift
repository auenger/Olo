import SwiftUI

@main
struct OloApp: App {
    var body: some Scene {
        WindowGroup {
            FaceView()
                .ignoresSafeArea()
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
    }
}

struct FaceView: View {
    @AppStorage(InterfaceLanguage.key) private var language = "system"
    @Environment(\.displayScale) private var scale
    @Environment(\.scenePhase) private var phase
    @StateObject private var controls = Interaction()
    @AppStorage("eyeLook") private var savedLook = ""
    @StateObject private var player = FacePlayer()

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let fps = controls.energy.fps(quiet: !controls.visible && !player.moving, settings: controls.expanded)
            TimelineView(.animation(minimumInterval: 1.0 / fps, paused: phase != .active)) { tick in
                FaceSurface(player: player, frames: player.frames, scale: scale)
                    .onChange(of: tick.date, initial: true) {
                        controls.updateVisibility()
                        player.follow = controls.target()
                        player.present = controls.hasFace
                        player.inputLevel = controls.listening ? controls.meter.value : nil
                        let phone = OloPhone.shared
                        player.voicePose = phone.speaking ? .speaking : (phone.waiting ? .thinking : nil)
                        player.advance(size: size, scale: scale)
                    }
            }
            .contentShape(Rectangle())
            .gesture(LongPressGesture(minimumDuration: 0.65).onEnded { _ in
                player.restart()
                controls.sleep(false)
            }.exclusively(before: TapGesture().onEnded {
                guard controls.faceTap() else { return }
                player.next()
                controls.sleep(player.animation.expression == .asleep)
            }))
            .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { drag in
                player.drag = CGPoint(x: 2 * drag.location.x / size.width - 1,
                                      y: 2 * drag.location.y / size.height - 1)
            }.onEnded { _ in player.drag = nil })
            .overlay(alignment: .bottomLeading) {
                if controls.energy.showStatus && !controls.expanded {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let camera = controls.cameraHealth.started != nil
                            ? "\(Int((controls.effectiveInterval * 1000).rounded())) ms" : (controls.enabled ? "重试" : "关")
                        let mic = controls.listening ? "收音" : controls.wakeListening ? "监听" :
                            (controls.micHealth.retryAt != nil ? "重试" : controls.wakeEnabled ? "暂停" : "关")
                        Text(uiText("目标 \(Int(fps)) FPS · 相机 \(camera) · 麦克风 \(mic)"))
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.42))
                            .padding(.leading, 58).padding(.bottom, 22)
                    }.allowsHitTesting(false)
                }
            }
            .accessibilityHint(uiText(controls.visible ? "轻点切换表情，拖动引导视线，长按重播启动动画" : "轻点显示控件"))
        }
        .overlay {
            ZStack {
                InteractionPanel(controls: controls)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .opacity(controls.dimControls ? 0.38 : 1)
                TalkBar(controls: controls)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .opacity(controls.dimControls ? 0.45 : 1)
                FloatingReply(controls: controls)
            }.id(language)
            .animation(.easeInOut(duration: 0.2), value: controls.dimControls)
            .allowsHitTesting(controls.visible && phase == .active && !controls.expanded)
            .accessibilityHidden(!controls.visible)
            .opacity(controls.visible ? 1 : 0)
            .animation(.easeInOut(duration: 0.32), value: controls.visible)
        }
        .allowsHitTesting(!controls.expanded)
        .accessibilityHidden(controls.expanded)
        .overlay {
            if controls.expanded {
                OloSettings(controls: controls, player: player)
                    .id(language)
                    .contentShape(Rectangle())
            }
        }
        .overlay(alignment: .top) {
            CountdownDisplay().id(language).allowsHitTesting(false)
        }
        .onAppear {
            OloPhone.shared.preparePush = { [weak face = player, weak ui = controls] command in
                guard let face, face.drag == nil, ui?.preparePush(command) == true else { return false }
                face.interruptIdle()
                if let name = command.reaction { face.playPush(name) }
                return true
            }
            OloPhone.shared.playPiEffect = { [weak face = player, weak ui = controls] name in
                if ui?.expanded == false { face?.playPush(name) }
            }
            OloPhone.shared.onReaction = { [weak face = player, weak ui = controls] cue in
                guard ui?.expanded == false else { return }
                face?.react(cue)
            }
            OloPhone.shared.showExpression = { [weak face = player] in face?.preview($0) }
            player.habits = UserDefaults.standard.object(forKey: "idleMoves") as? Bool ?? true
            if let restored = EyeLook.parse(savedLook) { player.look = restored }
        }
        .onChange(of: player.look) { savedLook = player.look.code }
        .onChange(of: phase, initial: true) {
            player.foreground = phase == .active
            if phase != .active { player.drag = nil }
            controls.scene(phase)
            #if !OLO_SKIP_HUB
            if phase == .active {
                OloPhone.shared.recording = { [weak interaction = controls] in interaction?.listening == true }
                OloPhone.shared.foregrounded()
            } else if phase == .background { OloPhone.shared.backgrounded() }
            #endif
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            controls.setWake(false)
            controls.endTalk()
            controls.disable()
        }
    }
}

private struct FaceSurface: View {
    let player: FacePlayer
    @ObservedObject var frames: FaceFrames
    let scale: Double

    var body: some View {
        ZStack {
            Color.black
            if let frame = frames.current { EyeCanvas(frame: frame, scale: scale) }
            if let sample = player.activeAmbient {
                AmbientPreview(effect: sample.effect, time: sample.seconds, look: player.look)
                    .opacity(sample.opacity)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(uiText("Olo，") + uiText(player.animation.expression.rawValue))
    }
}

private struct CountdownDisplay: View {
    @ObservedObject private var phone = OloPhone.shared

    var body: some View {
        if let timer = phone.countdown {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let seconds = timer.remaining()
                let finished = seconds == 0
                let tint = finished ? Color.orange : Color(red: 0.79, green: 0.87, blue: 0.47)
                HStack(spacing: 8) {
                    if finished {
                        Image(systemName: "bell.fill")
                    } else {
                        ZStack {
                            Circle().stroke(tint.opacity(0.22), lineWidth: 2)
                            Circle().trim(from: 0, to: CGFloat(seconds) / CGFloat(timer.duration))
                                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }.frame(width: 16, height: 16)
                    }
                    Text(uiText(finished ? "时间到" : OloCountdown.label(seconds)))
                        .font(.system(.callout, design: .rounded).weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(tint)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.black.opacity(0.9), in: Capsule())
                .overlay { Capsule().strokeBorder(tint.opacity(finished ? 1 : 0.28)) }
                .padding(.top, 14)
                .accessibilityLabel(uiText(finished ? "倒计时结束" : "倒计时剩余 \(seconds) 秒"))
            }
        }
    }
}
