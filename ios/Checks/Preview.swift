import SwiftUI
import AppKit
import CoreImage

@main
struct PreviewCheck {
    static func energyChecks() throws {
        var options = EnergySettings()
        var camera = InputHealth()
        camera.start(at: 0)
        for second in 0...60 {
            camera.sample(at: Double(second), face: second == 45, quietAfter: options.quietAfter)
            let interval = options.detectionSeconds(.balanced, conserving: camera.conserving)
            precondition(interval == ((30..<45).contains(second) ? 1 : 0.3))
            precondition(!camera.stalled(at: Double(second), timeout: 5))
        }
        precondition(camera.stalled(at: 65, timeout: 5))
        var now = 65.0
        for delay in [2, 5, 10, 10] {
            precondition(camera.fail(.stalled, at: now, retry: .normal) == delay)
            now += Double(delay)
            precondition(camera.retryAt == now && camera.started == nil)
            camera.start(at: now)
        }
        precondition(camera.retries == 4 && camera.uptime(at: now) == 65)
        camera.sample(at: now + 12)
        precondition(camera.fail(.vision, at: now + 13, retry: .normal) == 2)
        camera.suspend(at: now + 14)
        precondition(camera.retryAt == nil && !camera.stalled(at: now + 50, timeout: 5))
        var mic = InputHealth()
        mic.start(at: 0)
        for i in 0...3600 {
            mic.sample(at: Double(i))
            precondition(!mic.stalled(at: Double(i) + 1, timeout: 5))
        }
        precondition(mic.stalled(at: 3605, timeout: 5))
        precondition(mic.fail(.silence, at: 3605, retry: .fast) == 1)
        mic.start(at: 3606)
        precondition(mic.retries == 1 && mic.lastFailure == .silence)
        precondition(options.fps(quiet: true, settings: false) == 15)
        precondition(options.fps(quiet: false, settings: false) == 30)
        options.activeFPS = 60
        options.searchMS = 2000
        precondition(options.detectionSeconds(.fast, conserving: true) == 2)
        options.adaptive = false
        precondition(options.detectionSeconds(.fast, conserving: true) == 0.1)
        precondition(options.fps(quiet: true, settings: false) == 60)
        let copy = try JSONDecoder().decode(EnergySettings.self, from: JSONEncoder().encode(options))
        precondition(copy == options)
        print("PASS: adaptive intervals, FPS, settings, stalled streams, retry and suspension")
    }

    static func trackingChecks() {
        // Use Apple's EXIF transform to simulate Vision's oriented coordinate space.
        let image = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))
        let box = CGRect(x: 0.125, y: 0.625, width: 0.25, height: 0.25)
        func mapped(_ side: Landscape, mirrored: Bool) -> CGPoint {
            let transform = image.orientationTransform(for: side.orientation(mirrored: mirrored))
            return Landscape.gaze(box.applying(transform))
        }
        precondition(mapped(.left, mirrored: false) == CGPoint(x: -0.5, y: -0.5))
        precondition(mapped(.left, mirrored: true) == CGPoint(x: 0.5, y: -0.5))
        precondition(mapped(.right, mirrored: false) == CGPoint(x: 0.5, y: 0.5))
        precondition(mapped(.right, mirrored: true) == CGPoint(x: -0.5, y: 0.5))

        // The same physical point in the opposite raw orientation must
        // land on the same screen point. Mirroring affects only X.
        for x in [0.125, 0.5, 0.875] {
            for y in [0.125, 0.5, 0.875] {
                let raw = CGRect(x: x - 0.0625, y: y - 0.0625, width: 0.125, height: 0.125)
                let opposite = raw.applying(image.orientationTransform(for: .down))
                let left = Landscape.gaze(raw.applying(image.orientationTransform(for: Landscape.left.orientation())))
                let right = Landscape.gaze(opposite.applying(image.orientationTransform(for: Landscape.right.orientation())))
                precondition(left == right && left == CGPoint(x: 1 - 2*x, y: 1 - 2*y))
            }
        }
        var lock = FaceLock()
        let stranger = CGRect(x: 0.8, y: 0.1, width: 0.1, height: 0.1)
        lock.update([stranger, box], at: 1)
        let first = Landscape.gaze(box)
        precondition(lock.target(at: 1) == first)
        lock.update([box.offsetBy(dx: 0.01, dy: 0)], at: 1.1)
        precondition(lock.target(at: 1.1) == first)
        lock.update([stranger.insetBy(dx: -0.1, dy: -0.1), box.offsetBy(dx: 0.1, dy: 0)], at: 1.2)
        let moved = lock.target(at: 1.2)
        precondition(moved.x > first.x && moved.x < first.x + 0.2)
        lock.update([stranger], at: 1.3)
        lock.update([], at: 1.5)
        precondition(lock.target(at: 1.6) == moved)
        precondition(lock.target(at: 1.9) == .zero)
        lock.update([stranger], at: 2)
        precondition(lock.target(at: 2) == Landscape.gaze(stranger))
        lock.update([stranger.offsetBy(dx: -0.1, dy: 0)], at: 1.99)
        precondition(lock.target(at: 2) == Landscape.gaze(stranger))
        precondition(!lock.hasFace(at: 2.66))

        precondition(TrackingInterval.balanced.rawValue == 300)
        for interval in TrackingInterval.allCases {
            var tracked = FaceLock(interval: interval)
            tracked.update([box], at: 1)
            precondition(tracked.hasFace(at: 1 + 2 * interval.seconds))
            precondition(!tracked.hasFace(at: 1 + interval.hold + 0.01))
        }
        var epoch = InputEpoch()
        let old = epoch.begin()
        let rotated = epoch.begin()
        precondition(!epoch.accepts(old) && epoch.accepts(rotated))
        epoch.end()
        precondition(!epoch.accepts(rotated))
        let nextPress = epoch.begin()
        precondition(epoch.accepts(nextPress) && !epoch.accepts(rotated))
        var level = InputLevel()
        level.update(rms: 0)
        precondition(level.value == 0)
        level.update(rms: 1)
        precondition(abs(level.value - 0.4) < 0.0001)
        level.update(rms: .nan)
        precondition(level.value < 0.4 && level.value > 0)
        for _ in 0..<50 { level.update(rms: 2) }
        precondition((0.99...1).contains(level.value))
        for _ in 0..<50 { level.update(rms: 0) }
        precondition(level.value < 0.001)
    }

    static func idleChecks() {
        var schedule = IdleSchedule()
        let first = FaceAnimation.intro + 20
        precondition(schedule.sample(at: first - 0.001, present: false, enabled: true) == nil)
        precondition(IdleAction.all.count == 55 && !IdleAction.all.contains(.expression(.asleep)))
        for effect in [AmbientEffect.timer, .thinking, .privacy, .reminder, .focus, .agent, .music] {
            precondition(!IdleAction.all.contains(.ambient(effect)) && FacePlayer.pushNames.contains(effect.title))
        }
        for move in [ExtraMove.alert, .listening, .hearing, .thinking, .speaking, .dozing] {
            precondition(!IdleAction.all.contains(.extra(move)) && FacePlayer.pushNames.contains(move.title))
        }
        precondition(IdleAction.all.contains(.ambient(.birthday)) && IdleAction.all.contains(.ambient(.snow)))
        var last: IdleAction?
        for _ in 0..<3 {
            var seen = Set<IdleAction>()
            for n in IdleAction.all.indices {
                let time = schedule.next
                let present = n.isMultiple(of: 2)
                _ = schedule.sample(at: time, present: present, enabled: true) { $0.lowerBound }
                let choice = schedule.action!
                precondition(seen.insert(choice).inserted && last != choice)
                last = choice
                precondition(schedule.next == time + (present ? 25 : 15))
                precondition(schedule.sample(at: time + choice.seconds, present: present, enabled: true) == nil)
            }
            precondition(seen == Set(IdleAction.all))
        }
        print("PASS: three complete random cycles of 55 temporary actions")
        schedule = IdleSchedule()
        schedule.interrupt(at: first)
        precondition(schedule.sample(at: first + 7, present: true, enabled: true) == nil)
        precondition(schedule.sample(at: first + 8, present: true, enabled: false) == nil)
        for move in IdleMove.allCases {
            schedule.preview(move, at: 400)
            for i in 0..<100 {
                let t = 400 + move.seconds * Double(i) / 100
                let pose = schedule.sample(at: t, present: false, enabled: false)!
                precondition(pose.opening > 0 && pose.grow > 0 && (0...1).contains(pose.light))
                precondition((pose.spark != nil) == (move == .firefly))
            }
            precondition(schedule.sample(at: 400 + move.seconds, present: false, enabled: false) == nil)
        }
        let light = [0.0, 0.05, 0.1, 0.85, 0.925, 1].map { IdleMove.firefly.pose($0).spark!.intensity }
        for (actual, expected) in zip(light, [0.0, 0.5, 1, 1, 0.5, 0]) {
            precondition(abs(actual - expected) < 0.00001)
        }
    }

    static func visibilityChecks() {
        var hud = ControlVisibility()
        func tick(_ now: Double, expanded: Bool = false, pairing: Bool = false,
                  listening: Bool = false, busy: Bool = false) {
            hud.update(at: now, expanded: expanded, pairing: pairing, listening: listening, busy: busy)
        }
        hud.scene(active: true, at: 10)
        tick(13.999)
        precondition(hud.visible)
        tick(14)
        precondition(!hud.visible)
        precondition(!hud.tap(at: 15) && hud.visible)
        precondition(hud.tap(at: 18))
        tick(21.99)
        precondition(hud.visible)
        // A tap at the deadline must only reveal, even before the next frame.
        precondition(!hud.tap(at: 22) && hud.visible)
        tick(25, expanded: true)
        tick(45, expanded: true)
        precondition(hud.visible && !hud.tap(at: 46))
        tick(47, pairing: true)
        tick(70, pairing: true)
        precondition(hud.visible)
        tick(80, listening: true)
        tick(99, listening: true)
        precondition(hud.visible)
        tick(100, busy: true)
        tick(130, busy: true)
        precondition(hud.visible)
        tick(131)
        tick(134.99)
        precondition(hud.visible)
        tick(135)
        precondition(!hud.visible)
        hud.scene(active: false, at: 136)
        tick(200, expanded: true, listening: true)
        precondition(!hud.tap(at: 201) && !hud.visible)
        hud.scene(active: true, at: 220)
        precondition(hud.visible)
        tick(224)
        precondition(!hud.visible)
    }

    @MainActor static func main() throws {
        visibilityChecks()
        idleChecks()
        trackingChecks()
        try energyChecks()
        let player = FacePlayer { range in
            // Force automatic fireflies with and without a tracked person.
            if range.count == IdleAction.all.count { return IdleAction.all.firstIndex(of: .move(.firefly))! }
            return range.lowerBound
        }
        let size = CGSize(width: 844, height: 390)
        let winter = FacePlayer { range in
            range.count == IdleAction.all.count ? IdleAction.all.firstIndex(of: .ambient(.snow))! : range.lowerBound
        }
        for time in [0.0, 21.5, 22.5] { winter.advance(size: size, scale: 2, now: time) }
        precondition(winter.activeAmbient?.effect == .snow && winter.activeAmbient?.opacity == 1)
        winter.voicePose = .thinking
        winter.advance(size: size, scale: 2, now: 22.6)
        precondition(winter.activeAmbient == nil && winter.moving)
        var tick = 0
        func advance(_ count: Int) -> FaceFrame {
            for _ in 0..<count {
                player.advance(size: size, scale: 3, now: Double(tick) / 60)
                tick += 1
            }
            return player.frame!
        }
        let folder = URL(fileURLWithPath: "/tmp/OloFrames")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        @MainActor func save(_ frame: FaceFrame, _ name: String) throws {
            let view = EyeCanvas(frame: frame, scale: 3).frame(width: size.width, height: size.height)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let image = NSBitmapImageRep(cgImage: renderer.cgImage!)
            precondition(image.pixelsWide == 2532)
            try image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
        }
        precondition(advance(1).left.light == 0)
        let moon = advance(30)
        precondition(moon.right.width < moon.left.width && moon.history.count == 6)
        try save(moon, "intro")
        let idle = advance(54)
        precondition(idle.time == 1.4 && idle.history.isEmpty)
        precondition(abs(idle.left.width - 163.8) < 0.001 && idle.left.width == idle.right.width)
        try save(idle, "idle")
        precondition(EyeLook.parse("bad code") == nil)
        precondition(EyeLook.parse(#"OLO-EYES:{"size":9,"trailLength":98,"scanCount":-1}"#)?.size == 1.3)
        precondition(EyeLook.parse(#"{"glint":"bad"}"#) == nil)
        for preset in EyePreset.allCases {
            let look = preset.look
            precondition(EyeLook.parse(look.code) == look)
            var custom = FaceAnimation()
            custom.look = look
            let snapshot = custom.frame(at: 1.4, size: size, scale: 3)
            try save(snapshot, "look-" + preset.rawValue)
            precondition(abs(snapshot.left.line - 24.57 * look.ring) < 0.001)
            custom.look.trailLength = 15
            custom.look.size = 1.3
            custom.target = CGPoint(x: 0.8, y: -0.3)
            for i in 1...20 {
                let shot = custom.frame(at: 1.4 + Double(i) / 60, size: size, scale: 3)
                if i == 20 { precondition(shot.history.count == 15) }
            }
        }
        for move in Expression.allCases.dropFirst() {
            player.next()
            precondition(player.animation.expression == move)
            let f = advance(18)
            switch move {
            case .happy: precondition(abs(f.left.sweep - 160) < 1)
            case .curious: precondition(f.angle > 10 && f.left.width > f.right.width)
            case .surprised: precondition(f.left.width > 200)
            case .wink: precondition(f.right.height < f.left.height / 10)
            case .sad: precondition(f.pivot.y > 195)
            case .asleep: precondition(f.left.sweep == 140 && f.left.light < 0.6)
            case .idle: break
            }
            try save(f, move.rawValue)
        }
        let sleep = advance(120)
        try save(sleep, "sleep")
        let cycle = (0..<300).map { _ in advance(1).left.light }
        precondition(cycle.max()! - cycle.min()! > 0.18)
        player.next()
        player.follow = CGPoint(x: -1, y: 0)
        player.drag = CGPoint(x: 1, y: 0)
        precondition(advance(30).pivot.x > 550)
        player.drag = nil
        precondition(advance(40).pivot.x < 300)
        player.follow = nil
        player.restart()
        precondition(advance(1).time == 0)
        let blinks = (0..<490).map { _ in advance(1) }
        precondition(blinks.contains { $0.time > 1.4 && $0.left.height < 10 })
        player.habits = false
        player.preview(.firefly)
        let spark = advance(60)
        precondition(spark.spark!.intensity == 1 && spark.pivot.x > 500)
        try save(spark, "firefly")
        let crossing = advance(150)
        precondition(crossing.spark!.x < 0 && crossing.pivot.x < 400)
        try save(crossing, "firefly-left")
        player.drag = CGPoint(x: 1, y: 0)
        let fading = advance(1)
        precondition(fading.spark!.intensity < 1 && fading.spark!.intensity > 0)
        let dragged = advance(29)
        precondition(dragged.spark == nil && dragged.pivot.x > 550)
        player.drag = nil
        player.preview(.firefly)
        _ = advance(10)
        player.foreground = false
        let paused = player.frame!.time
        precondition(advance(1800).time == paused)
        player.foreground = true
        precondition(advance(1).spark == nil)
        for _ in 0..<6 { player.next() }
        player.preview(.firefly)
        let asleep = advance(60)
        precondition(player.animation.expression == .asleep && asleep.spark == nil)
        player.next()
        player.habits = true
        player.present = true
        player.follow = CGPoint(x: -0.8, y: 0.25)
        var sawSpark = false
        for _ in 0..<1800 {
            if advance(1).spark != nil { sawSpark = true }
            precondition(player.animation.target == player.follow)
        }
        precondition(sawSpark)
        player.follow = nil
        player.present = false
        player.restart()
        precondition(advance(1284).spark == nil)
        precondition(advance(61).spark!.intensity == 1 && player.frame!.pivot.x > 500)
        let previews = AmbientEffect.allCases.filter { $0 != .none }
        let poseMoves = ExtraMove.allCases.filter { ![.listening, .hearing, .thinking, .speaking, .dozing].contains($0) }
        precondition(IdleMove.allCases.count + poseMoves.count + 5 == 42)
        for move in ExtraMove.allCases {
            for i in 0...60 {
                let pose = move.pose(Double(i)/60)
                precondition(pose.grow.isFinite && pose.grow > 0 && pose.open > 0)
                precondition((0...1.12).contains(pose.light))
            }
            player.preview(move)
            let rendered = advance(40)
            precondition(rendered.left.height.isFinite && rendered.right.height.isFinite)
        }
        func ambientPixels(_ effect: AmbientEffect) -> Data? {
            let view = AmbientPreview(effect: effect, time: 2.4).frame(width: 480, height: 240)
            let renderer = ImageRenderer(content: view)
            return renderer.cgImage?.dataProvider?.data as Data?
        }
        let blank = ambientPixels(.none)
        for effect in previews {
            let pixels = ambientPixels(effect)
            precondition(pixels != nil && pixels != blank, effect.title)
        }
        player.inputLevel = 0.3
        _ = advance(30)
        player.inputLevel = nil
        let names = FacePlayer.pushNames
        precondition(names.count > 60 && Set(names).count == names.count)
        precondition(names.contains("思考彗星") && names.contains("慢眨") && !names.contains("睡眠"))
        print("Push effects:", names.count)
        player.voicePose = .thinking
        _ = advance(30)
        for _ in 0..<3 {
            let frames = (0..<300).map { _ in advance(1) }
            let positions = frames.map { $0.pivot.x }
            precondition(positions.max()! - positions.min()! > 80)
            for offset in stride(from: 0, to: 300, by: 30) {
                let angles = frames[offset..<(offset+30)].map { $0.angle }
                precondition(angles.max()! - angles.min()! > 0.1)
            }
        }
        player.voicePose = .speaking
        _ = advance(60)
        let speech = (0..<300).map { _ in advance(1).left.width }
        precondition(speech.max()! > 1.025 * speech.min()!)
        print("PASS: 15s thinking motion and 5s speech motion")
        player.react(.firefly)
        precondition(advance(60).spark != nil)
        player.react(.snow)
        _ = advance(60)
        precondition(player.activeAmbient?.effect == .snow)
        _ = advance(220)
        precondition(player.activeAmbient == nil)
        player.react(.happy)
        precondition(advance(25).left.sweep < 180)
        player.voicePose = nil
        player.preview(.timer)
        _ = advance(60)
        precondition(player.activeAmbient?.effect == .timer && player.activeAmbient?.opacity == 1)
        player.drag = CGPoint(x: 0.4, y: 0)
        _ = advance(1)
        precondition(player.activeAmbient == nil)
        player.drag = nil
        player.preview(.rain)
        _ = advance(800)
        precondition(player.activeAmbient == nil)
        player.present = true
        player.follow = CGPoint(x: -0.65, y: 0.2)
        player.inputLevel = 0
        let quiet = advance(60)
        player.inputLevel = 1
        let loud = advance(60)
        precondition(loud.left.width > quiet.left.width * 1.08)
        precondition(player.animation.target == player.follow && loud.pivot.x < 400)
        try save(loud, "listening")
        player.drag = CGPoint(x: 1, y: 0)
        precondition(advance(30).pivot.x > 550)
        player.drag = nil
        player.inputLevel = nil
        precondition(advance(60).left.width < quiet.left.width)
        player.animation.play(.asleep, at: player.frame!.time)
        player.inputLevel = 1
        precondition(advance(60).left.sweep == 140)
        print("PASS: auto-hide, meter, cancellation, listening, face tracking, idle, 42 actions, 5 simulated moods and \(previews.count) ambient previews;", folder.path)
    }
}
