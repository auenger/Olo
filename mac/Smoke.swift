import Foundation
import AVFoundation
import Network
import CryptoKit
import Combine

@main
struct Smoke {
    static let host = OloHost()
    static var phone: OloLink?
    static var observations = Set<AnyCancellable>()
    static var delivered = false
    static var reminders = 0
    static var notices = 0
    static func rejects(_ block: () throws -> Void) {
        do { try block(); fatalError("accepted invalid input") } catch {}
    }
    static func main() throws {
        func wire(_ host: Bool, _ n: UInt8) throws -> OloWire {
            let bytes = Data(repeating: n, count: 32)
            return OloWire(host: host, secret: try OloWire.Secret(rawRepresentation: bytes), nonce: bytes)
        }
        precondition(OloWire.digits(7) == "0007" && OloWire.digits(10000) == "0000")
        var leadingZero = false
        for seed in UInt8(4)...255 {
            var sender = try wire(true, 1), receiver = try wire(false, seed)
            let request = try receiver.handshake(sender.challenge)!
            let response = try sender.handshake(request)!
            guard let digits = sender.code, digits.first == "0" else { continue }
            _ = try receiver.handshake(response)
            precondition(digits.count == 4)
            let confirmation = try receiver.submit(digits)
            _ = try sender.handshake(confirmation)
            leadingZero = sender.needsApproval
            break
        }
        precondition(leadingZero)
        var mac = try wire(true, 1), ios = try wire(false, 2)
        let hello = try ios.handshake(mac.challenge)!
        let reveal = try mac.handshake(hello)!
        rejects { _ = try mac.handshake(hello) }
        var fake = reveal
        fake[5] ^= 1
        rejects { _ = try ios.handshake(fake) }
        _ = try ios.handshake(reveal)
        let code = mac.code!
        precondition(ios.code == code && !ios.verified && !mac.verified)
        var wrong = ios
        rejects { _ = try wrong.submit(code == "0000" ? "0001" : "0000") }
        rejects { _ = try wrong.submit(code) }
        var other = try wire(false, 3)
        _ = try other.handshake(mac.challenge)
        _ = try other.handshake(reveal)
        let bad = try other.submit(other.code!)
        rejects { _ = try mac.handshake(bad) }
        rejects { _ = try mac.approve() }
        let proof = try ios.submit(code)
        _ = try mac.handshake(proof)
        rejects { _ = try mac.handshake(proof) }
        rejects { _ = try mac.send(.eyes) }
        let approval = try mac.approve()
        rejects { _ = try ios.send(.pong) }
        rejects { _ = try ios.handshake(proof) }
        _ = try ios.handshake(approval)
        rejects { _ = try ios.handshake(approval) }
        rejects { _ = try ios.send(.eyes) }
        let trust = ios.credential!
        precondition(mac.credential == trust)
        var resumed = OloWire(host: true, resume: trust)
        var client = OloWire(host: false, resume: trust)
        let reply = try client.handshake(resumed.challenge)!
        let offer = try resumed.handshake(reply)!
        let token = try client.handshake(offer)!
        precondition(client.code == nil && resumed.code == nil)
        rejects { _ = try resumed.handshake(proof) }
        _ = try resumed.handshake(token)
        rejects { _ = try client.handshake(approval) }
        _ = try client.handshake(resumed.approve())
        precondition(client.verified && resumed.verified && client.credential == nil)
        var another = OloWire(host: true, resume: trust)
        var invalid = OloWire(host: false, resume: Data(repeating: 0, count: 32))
        let badHello = try invalid.handshake(another.challenge)!
        let badOffer = try another.handshake(badHello)!
        let badProof = try invalid.handshake(badOffer)!
        rejects { _ = try another.handshake(token) }
        rejects { _ = try another.handshake(badProof) }
        rejects { _ = try another.approve() }
        let frame = try mac.send(.eyes)
        var altered = frame
        altered[10] ^= 1
        rejects { _ = try ios.receive(altered) }
        let event = try ios.receive(frame)
        precondition(event == .eyes)
        rejects { _ = try ios.receive(frame) }
        for b: UInt8 in [0,1,32,66,255] { rejects { _ = try OloWire.length(b) } }
        rejects { _ = try ios.send(.chat, payload: Data(count: 480002)) }
        rejects { _ = try ios.send(.chat, payload: Data(count: 3)) }
        rejects { _ = try mac.send(.chat, payload: Data(count: 64)) }
        let audio = try ios.send(.transcribe, payload: Data(count: 480000))
        var damaged = audio
        damaged[1000] ^= 1
        rejects { _ = try mac.receive(damaged) }
        let kind = try mac.receive(audio)
        precondition(kind == .transcribe)
        rejects { _ = try mac.receive(audio) }
        let idle = OloLink(NWConnection(host: "127.0.0.1", port: 47391, using: .tcp), host: true)
        var ended = 0
        idle.onEnd = { ended += 1 }
        idle.close()
        idle.close()
        idle.testEyes()
        precondition(ended == 1 && !idle.online)
        precondition(SpeechPlan.segments("你好，我是你的桌面伙伴，今天想聊点什么？").count == 2)
        precondition(SpeechPlan.segments("温度 22.5 度。\n\n以下是详细信息。") == ["温度 22.5 度。"])
        precondition(SpeechPlan.segments("好的。现在开始！第三句。第四句。").count == 3)
        rejects { _ = try ios.send(.wavePart, payload: Data(count: 100)) }
        rejects { _ = try mac.send(.wavePart, payload: Data(count: OloWire.maxWave + 1)) }
        precondition(SpeechPlan.segments("这一句还没写完", final: false).isEmpty)
        precondition(SpeechPlan.segments("先给结论。下一句还没", final: false) == ["先给结论。"])
        precondition(SpeechPlan.segments("首句。\n\n仅供显示的详细说明。", final: false) == ["首句。"])
        precondition(Reaction.extract("【动效:下雪】雪花飘起来了。").cue == .snow)
        precondition(Reaction.extract("【动效：未知】你好。").text == "你好。")
        precondition(Reaction.requested(in: "给我播放萤火虫") == .firefly)
        precondition(Reaction.requested(in: "不要播放下雨") == nil)
        rejects { _ = try ios.send(.reaction, payload: Data("开心".utf8)) }
        let endpoint = ChatEndpoint(base: "https://example.org/v1/", model: "test", key: "sample")
        let request = endpoint.request("你好")
        precondition(request?.url?.absoluteString == "https://example.org/v1/chat/completions")
        precondition(request?.value(forHTTPHeaderField: "Authorization") == "Bearer sample")
        precondition(ChatEndpoint(base: "http://10.0.0.1:8080", model: "m").url?.path == "/v1/chat/completions")
        precondition(ChatEndpoint(base: "http://10.0.0.1.example.org", model: "m").url == nil)
        precondition(ChatEndpoint(base: "https://example.org/v1/chat/completions", model: "m").url?.path == "/v1/chat/completions")
        precondition(LocalIntent.match("现在几点了？") == .clock)
        precondition(LocalIntent.match("切换到开心表情。") == .eyes("开心"))
        precondition(LocalIntent.match("你好") == nil)
        let push = PushPacket(id: UUID(), command: PushCommand(text: "第一行\n第二行", speak: true, reaction: "开心"))
        let fallback = PushPacket.decode(push.encode(wave: nil)!)!
        precondition(fallback.0.id == push.id && fallback.0.command.spoken && fallback.1 == nil)
        precondition(PushPacket.decode(Data("bad packet".utf8)) == nil)
        precondition(PushPacket.decode(push.encode(wave: Data(count: 45))!) == nil)
        precondition(PushCommand(text: String(repeating: "长", count: 101), speak: true).error != nil)
        rejects { _ = try ios.send(.push, payload: push.encode(wave: nil)!) }
        rejects { _ = try mac.send(.receipt, payload: Data([1])) }
        let clock = OloCountdown(90, now: 200)!
        precondition(clock.remaining(at: 200.1) == 90 && clock.remaining(at: 289.4) == 1)
        precondition(clock.remaining(at: 290) == 0 && clock.remaining(at: 302) == 0)
        precondition(OloCountdown.label(90) == "01:30" && OloCountdown.label(3661) == "1:01:01")
        print("protocol + local cancellation + endpoint + intents OK")
        if CommandLine.arguments.contains("--unit") { return }
        if CommandLine.arguments.contains("--reconnect") {
            Task { @MainActor in await reconnectCheck() }
            dispatchMain()
        }
        let pushTest = CommandLine.arguments.contains("--push")
        if pushTest {
            host.api = ControlAPI(host: host, port: .any)
            host.api.start()
        }
        let spoken = CommandLine.arguments.contains("--tts")
        var sample: Data?
        if CommandLine.arguments.contains("--voice") {
            if spoken || CommandLine.arguments.contains("--pi") { host.route = .pi }
            if CommandLine.arguments.contains("--agent") { host.route = .codex }
            let pcm = try VoiceTurn.sample(URL(fileURLWithPath: CommandLine.arguments.last!))
            let playback = try VoicePlayback.player(pcm)
            precondition(abs(playback.duration - Double(pcm.count) / 32000) < 0.01)
            sample = pcm
        }
        host.$status.sink { print($0) }.store(in: &observations)
        host.onReady = { port in
            let connection = NWConnection(host: "127.0.0.1", port: port, using: OloLAN.parameters)
            let link = OloLink(connection, host: false)
            if pushTest { link.pushNames += ["思考彗星", "提醒提示", PushCommand.timerCapability] }
            phone = link
            link.onCode = {
                precondition(!host.online && !link.online)
                link.submit(host.code!)
            }
            link.onEyes = {
                precondition(link.online && host.online && host.code == nil)
                link.sendPayload(.transcribe, Data(count: 100))
            }
            var step = 0
            var replyTime = Date()
            var questionTime = Date()
            var segment = 0
            var piPID: Int32?
            let start = Date()
            link.onPayload = { kind, bytes in
                if kind == .push {
                    let (packet, wave) = PushPacket.decode(bytes)!
                    let command = packet.command
                    if let seconds = command.countdownSeconds {
                        precondition(wave == nil && [0, 1, 90].contains(seconds) && command.message.isEmpty)
                    } else if command.message == "时间到" {
                        precondition(command.spoken && command.reaction == "提醒提示")
                        reminders += 1
                    } else if command.spoken && command.message != "完成啦。" {
                        precondition(command.reaction == "提醒提示" || command.cue == .celebrate || command.cue == .curious)
                        precondition(command.message.contains("128") || command.message.contains("确认") || command.message.contains("等你回答") || command.message.contains("异常中断"))
                        precondition(wave != nil && (try! AVAudioPlayer(data: wave!)).duration > 0)
                        notices += 1
                        print("Agent audio", command.message, command.reaction ?? "")
                    } else if command.spoken {
                        precondition(command.cue == .celebrate && command.message == "完成啦。")
                        guard let wave, let player = try? AVAudioPlayer(data:wave), player.duration > 0 else {
                            print("Missing or invalid IndexTTS WAV in push check")
                            exit(1)
                        }
                        print("IndexTTS WAV verified", player.duration)
                    } else {
                        precondition(wave == nil)
                        precondition(command.cue == .snow || command.reaction == "思考彗星" || command.reaction == "提醒提示" || command.message == "你好" || command.message == "忙碌")
                    }
                    let receipt = PushReceipt(id: packet.id, accepted: command.message != "忙碌", message: "测试")
                    link.sendPayload(.receipt, try! JSONEncoder().encode(receipt))
                    return
                }
                if kind == .reaction {
                    let cue = Reaction(rawValue: String(decoding: bytes, as: UTF8.self))
                    precondition(cue != nil && host.turn.reaction == cue)
                    print("reaction OK", cue!.rawValue)
                    return
                }
                if spoken && kind == .speechEnd {
                    precondition(segment > 0 && segment == SpeechPlan.segments(host.turn.reply).count)
                    print("TCP early WAV + speechEnd OK", host.turn.synthesis)
                    delivered = true
                    link.close()
                    return
                }
                if spoken && (kind == .wavePart || kind == .wave) {
                    let player = try! AVAudioPlayer(data: bytes)
                    precondition(step == 4 && player.duration > 0 && host.turn.waves[segment] == bytes)
                    segment += 1
                    print(String(format: "TCP segment %d text→audio %.3fs question→audio %.3fs duration %.3fs", segment, Date().timeIntervalSince(replyTime), Date().timeIntervalSince(questionTime), player.duration))
                    if kind == .wavePart { return }
                    precondition(segment == SpeechPlan.segments(host.turn.reply).count)
                    print("TCP WAV OK", host.turn.synthesis)
                    delivered = true
                    link.close()
                    return
                }
                let text = String(decoding: bytes, as: UTF8.self)
                if step == 0 {
                    precondition(kind == .failure && text == VoiceFailure.empty.rawValue)
                    if let sample {
                        step = 1
                        link.sendPayload(.transcribe, sample)
                        return
                    }
                } else {
                    precondition(!text.contains("【动效"))
                    print(String(format: "%.2fs", Date().timeIntervalSince(start)), kind, text)
                    guard kind != .failure else { exit(1) }
                    if step < 3 {
                        precondition(kind == .transcript && text.contains("你好"))
                        step += 1
                        if step == 2 {
                            questionTime = Date()
                            link.sendPayload(spoken ? .streamChat : .chat, sample!)
                        }
                        return
                    }
                    if spoken {
                        guard kind == .synthesizing && (step == 3 || step == 4) else { print(host.turn.status); exit(1) }
                        if step == 3 { replyTime = Date() }
                        step = 4
                        return
                    }
                    precondition(kind == .reply && !text.isEmpty)
                    precondition(!host.turn.busy && host.turn.reply == text && !host.turn.asr.isEmpty)
                    precondition(host.turn.source.contains(host.route.rawValue))
                    if host.route == .pi {
                        if piPID == nil {
                            piPID = host.piPID
                            precondition(piPID != nil)
                            step = 2
                            link.sendPayload(.chat, sample!)
                            return
                        }
                        precondition(piPID == host.piPID)
                        host.clearTurn()
                        precondition(host.piPID == nil && host.turn.pcm.isEmpty)
                        print("Pi reuse + clear OK")
                    }
                }
                delivered = true
                link.close()
            }
            link.start()
        }
        host.$awaitingApproval.sink { pending in
            if pending { DispatchQueue.main.async { host.approve() } }
        }.store(in: &observations)
        host.$online.sink { online in
            if online {
                DispatchQueue.main.async {
                    Task { @MainActor in
                        await host.warming?.value
                        if spoken { print(host.warmStatus) }
                        if pushTest {
                            // Match production pairing before racing timer cancellation against synthesis.
                            guard await IndexTTS.warm() else { print("IndexTTS unavailable for push checks"); exit(1) }
                            for _ in 0..<100 where !host.pushReady || !host.apiStatus.hasPrefix("http") {
                                try? await Task.sleep(nanoseconds: 20_000_000)
                            }
                            precondition(host.pushReady && host.apiStatus.hasPrefix("http"))
                            await testAPI()
                        }
                        host.testEyes()
                    }
                }
            }
            else if delivered { print("loopback + disconnect OK"); exit(0) }
        }.store(in: &observations)
        DispatchQueue.main.asyncAfter(deadline: .now() + (sample == nil && !pushTest ? 14 : 90)) { print("timeout"); exit(1) }
        host.loopback()
        dispatchMain()
    }
}

extension Smoke {
    @MainActor static func reconnectCheck() async {
        func wait(_ condition: () -> Bool) async {
            for _ in 0..<300 {
                if condition() { return }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            fatalError("reconnect timed out")
        }
        var saved: Data?
        var approvals = 0
        host.onReady = { port in
            let link = OloLink(NWConnection(host: "127.0.0.1", port: port, using: .tcp), host: false)
            phone = link
            link.pushNames.append(OloLAN.resumeCapability)
            link.onCode = { [weak link] in link?.submit(host.code!) }
            link.onRemember = { saved = $0 }
            link.start()
        }
        host.loopback()
        await wait { host.awaitingApproval }
        host.approve()
        await wait { host.pushReady && saved != nil }
        precondition(host.remembered && saved == TrustedPhone.load())
        host.stop()
        phone?.close()
        let restarted = OloHost()
        restarted.onReady = { port in
            let link = OloLink(NWConnection(host: "127.0.0.1", port: port, using: .tcp), host: false, resume: saved)
            phone = link
            link.onCode = { fatalError("unexpected PIN") }
            link.onEyes = { approvals += 1 }
            link.start()
        }
        restarted.restorePairing()
        await wait { restarted.pushReady }
        restarted.testEyes()
        await wait { approvals == 1 }
        phone?.close()
        await wait { !restarted.online }
        await wait { restarted.pushReady }
        restarted.testEyes()
        await wait { approvals == 2 }
        restarted.forgetPhone()
        precondition(TrustedPhone.load() == nil && !restarted.active)
        print("PASS: first pairing → new Hub → reconnect after drop → eye commands → forget")
        exit(0)
    }

    @MainActor static func testAPI() async {
        func check(_ body: String, _ code: Int, browser: Bool = false, endpoint: String = "/v1/push") async {
            let url = URL(string: host.apiStatus + (body.isEmpty ? "/v1/status" : endpoint))!
            var req = URLRequest(url: url)
            if !body.isEmpty {
                req.httpMethod = "POST"
                req.httpBody = Data(body.utf8)
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            if browser { req.setValue("https://example.org", forHTTPHeaderField: "Origin") }
            let (data, result) = try! await URLSession.shared.data(for: req)
            precondition((result as! HTTPURLResponse).statusCode == code, String(decoding: data, as: UTF8.self))
        }
        await check("", 200)
        precondition(host.supportsCountdown && !host.availableNames.contains(PushCommand.timerCapability))
        await check(#"{"countdownSeconds":-1}"#, 400)
        await check(#"{"countdownSeconds":86401}"#, 400)
        await check(#"{"countdownSeconds":0,"reaction":"开心"}"#, 400)
        await check(#"{"countdownSeconds":5,"speak":true}"#, 400)
        await check(#"{"countdownSeconds":90}"#, 200)
        precondition(host.countdown?.duration == 90)
        await check(#"{"countdownSeconds":0}"#, 200)
        precondition(host.countdown == nil)
        await check(#"{"reaction":"提醒提示"}"#, 200)
        await check(#"{"countdownSeconds":1,"text":"时间到","speak":true,"reaction":"提醒提示"}"#, 200)
        await check(#"{"countdownSeconds":0}"#, 200)
        try? await Task.sleep(nanoseconds: 1_300_000_000)
        precondition(reminders == 0)
        await check(#"{"countdownSeconds":1,"text":"时间到","speak":true,"reaction":"提醒提示"}"#, 200)
        try? await Task.sleep(nanoseconds: 1_600_000_000)
        precondition(reminders == 1 && host.countdown == nil && host.timerStatus.contains("测试"))
        print("PASS: countdown, cancellation, scheduled voice + reaction and manual reminder")
        await check("{}", 400)
        await check(#"{"reaction":"未知"}"#, 400)
        await check(#"{"speak":true}"#, 400)
        await check(#"{"text":"你好"}"#, 403, browser: true)
        await check(#"{"text":"你好"}"#, 200)
        await check(#"{"reaction":"下雪"}"#, 200)
        await check(#"{"reaction":"思考彗星"}"#, 200)
        await check(#"{"text":"忙碌"}"#, 409)
        await check(#"{"text":"完成啦。","speak":true,"reaction":"庆祝"}"#, 200)
        print("PASS: HTTP → OloLink → simulated phone receipt, validation and rejection")
        let suite = "olo.monitor.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        host.monitor = AgentMonitor(host: host, defaults: defaults)
        func event(_ kind: String, turn: String = "A", result: String = "", call: String? = nil) async {
            let data = try! JSONEncoder().encode(["session":"abc","turn": turn,"kind":kind,"project":"Demo","call":call,"result":kind == "Stop" ? result : nil].compactMapValues { $0 })
            await check(String(decoding: data, as: UTF8.self), 200, endpoint: "/v1/codex")
        }
        precondition(!host.monitor.actionOnly)
        precondition(!AgentPhase.cancelled.initial.speak && AgentPhase.failure.initial.speak)
        host.monitor.actionOnly = true
        precondition(AgentPhase.allCases.filter(host.monitor.allows) == [.approval,.question])
        await event("UserPromptSubmit")
        precondition(host.monitor.records.first?.phase == .running)
        await event("PermissionRequest")
        await event("PermissionRequest")
        for _ in 0..<300 where notices == 0 { try? await Task.sleep(nanoseconds: 100_000_000) }
        precondition(notices == 1 && host.monitor.records.first?.phase == .approval)
        await event("PostToolUse")
        precondition(host.monitor.records.first?.phase == .running)
        host.monitor.actionOnly = false
        await event("Stop", result: AgentSummary.example)
        await event("Stop", result: AgentSummary.example)
        for _ in 0..<360 where notices < 2 { try? await Task.sleep(nanoseconds: 100_000_000) }
        precondition(notices == 2 && host.monitor.records.first?.phase == .success)
        host.monitor.actionOnly = true
        await event("QuestionAsync", turn: "Q", call: "ask")
        await event("PostToolUse", turn: "Q", call: "ask")
        await event("QuestionAsync", turn: "Q", call: "ask")
        for _ in 0..<300 where notices < 3 { try? await Task.sleep(nanoseconds: 100_000_000) }
        precondition(notices == 3 && host.monitor.records.first?.phase == .question)
        host.monitor.rules[.question] = AgentRule()
        await event("Question", turn: "S", call: "sync")
        await event("PostToolUse", turn: "S", call: "other")
        precondition(host.monitor.records.first?.phase == .question)
        await event("PostToolUse", turn: "S", call: "sync")
        precondition(host.monitor.records.first?.phase == .running)
        await event("Interrupt", turn: "B")
        precondition(host.monitor.records.first?.phase == .interrupted)
        host.monitor.rules[.done] = AgentRule()
        host.monitor.summarize = false
        await event("Stop", turn: "C", result: "do not speak this")
        precondition(host.monitor.records.first?.note == AgentPhase.done.fallback)
        await check(#"{"source":"unknown","kind":"Stop","session":"abc","turn":"Q","project":"Olo"}"#, 400, endpoint: "/v1/agent")
        host.monitor.actionOnly = false
        host.monitor.rules[.question] = AgentPhase.question.initial
        for (source,kind,count) in [("claude","Question",4),("pi","PermissionRequest",5),("codex","StopFailure",6)] {
            let event = ["project":"Olo","source":source,"kind":kind,"session":"same","turn":source == "claude" ? "" : "X","call":"test"]
            let body = String(decoding: try! JSONEncoder().encode(event), as: UTF8.self)
            for _ in 0..<2 { await check(body, 200, endpoint: "/v1/agent") }
            for _ in 0..<300 where notices < count { try? await Task.sleep(nanoseconds: 100_000_000) }
            precondition(notices == count && host.monitor.records.first?.source.rawValue == source)
        }
        print("PASS: Claude question, Pi approval, agent failure and duplicate events")
        await event("UserInterrupt", turn: "manual")
        precondition(host.monitor.records.first?.phase == .cancelled)
        try? await Task.sleep(nanoseconds: 200_000_000)
        precondition(notices == 6 && host.monitor.records.first?.delivery.contains("未设置") == true)
        host.monitor.enabled = false
        await event("UserPromptSubmit", turn: "D")
        precondition(host.monitor.records.isEmpty)
        print("PASS: monitor lifecycle, question, approval and completion WAV, deduplication, disabled monitor")
    }
}
