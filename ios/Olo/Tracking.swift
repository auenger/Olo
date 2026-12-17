import Foundation
import CoreGraphics
import ImageIO

// The connection supplies unrotated, unmirrored front-camera pixels.
// UIInterfaceOrientation left/right are opposite to UIDeviceOrientation.
// Vision returns boxes in the oriented image, so never mirror a second time.
enum Landscape {
    case left, right

    func orientation(mirrored: Bool = true) -> CGImagePropertyOrientation {
        switch self {
        case .left: return mirrored ? .upMirrored : .up
        case .right: return mirrored ? .downMirrored : .down
        }
    }

    static func gaze(_ box: CGRect) -> CGPoint {
        CGPoint(x: 2 * box.midX - 1, y: 1 - 2 * box.midY)
    }
}

enum TrackingInterval: Int, CaseIterable {
    case fast = 100, responsive = 200, balanced = 300, relaxed = 500
    var seconds: Double { Double(rawValue) / 1000 }
    var hold: Double { max(0.65, seconds * 2.15) }
}

struct FaceLock {
    var interval: TrackingInterval = .balanced
    private var point: CGPoint?
    private var seen = 0.0

    func hasFace(at now: Double) -> Bool {
        point != nil && now - seen < interval.hold
    }

    func target(at now: Double) -> CGPoint {
        now - seen < interval.hold ? point ?? .zero : .zero
    }

    mutating func update(_ boxes: [CGRect], at now: Double) {
        guard now >= seen else { return }
        if now - seen >= interval.hold { point = nil }
        guard let previous = point else {
            guard let largest = boxes.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return }
            point = Landscape.gaze(largest)
            seen = now
            return
        }

        // Prefer the nearest center. Don't jump to a distant bystander on one missed frame.
        func distance(_ p: CGPoint) -> CGFloat { hypot(p.x - previous.x, p.y - previous.y) }
        guard let next = boxes.map(Landscape.gaze).min(by: { distance($0) < distance($1) }),
              distance(next) <= 0.55 else { return }
        seen = now
        if distance(next) > 0.04 {
            point = CGPoint(x: previous.x + (next.x - previous.x) * 0.45,
                            y: previous.y + (next.y - previous.y) * 0.45)
        }
    }
}

// Separate each press and camera orientation epoch from queued callbacks.
struct InputEpoch {
    private(set) var id = 0
    private(set) var active = false

    mutating func begin() -> Int {
        id += 1
        active = true
        return id
    }

    mutating func end() { active = false }
    func accepts(_ token: Int) -> Bool { active && token == id }
}

struct InputLevel {
    private(set) var value = 0.0

    mutating func update(rms: Double) {
        let db = 20 * log10(max(0.00001, rms.isFinite ? rms : 0))
        let level = min(1, max(0, (db + 56) / 46))
        value += (level - value) * (level > value ? 0.4 : 0.18)
    }
}

struct EnergySettings: Codable, Equatable {
    var adaptive = true
    var showStatus = false
    var quietAfter = 30
    var searchMS = 1000
    var idleFPS = 15
    var activeFPS = 30
    var cameraRecovery = true
    var micRecovery = true
    var retry = Retry.normal
    var stallSeconds = 5

    enum Retry: String, Codable, CaseIterable {
        case fast = "1 / 2 / 5 秒", normal = "2 / 5 / 10 秒", slow = "5 / 10 / 30 秒"
        func delay(_ attempt: Int) -> Int {
            let steps: [Int]
            switch self {
            case .fast: steps = [1, 2, 5]
            case .normal: steps = [2, 5, 10]
            case .slow: steps = [5, 10, 30]
            }
            return steps[min(attempt, 2)]
        }
    }

    func fps(quiet: Bool, settings: Bool) -> Double {
        Double(settings || (adaptive && quiet) ? idleFPS : activeFPS)
    }

    func detectionSeconds(_ interval: TrackingInterval, conserving: Bool) -> Double {
        adaptive && conserving ? max(interval.seconds, Double(searchMS) / 1000) : interval.seconds
    }
}

// Driven by the foreground timeline. No retry timer survives a manual stop.
struct InputHealth {
    enum Failure: String, Error {
        case setup = "相机启动失败"
        case interruption = "相机被系统中断"
        case runtime = "相机运行异常"
        case vision = "人脸检测失败"
        case stalled = "视频帧超时"
        case microphone = "麦克风不可用"
        case audio = "系统音频中断"
        case route = "音频设备断开"
        case reset = "音频服务重置"
        case silence = "音频数据超时"
        case recognition = "本机语音识别不可用"
    }

    private(set) var started: Double?
    private(set) var lastResult = 0.0
    private(set) var lastFailure: Failure?
    private(set) var retries = 0
    private(set) var retryAt: Double?
    private(set) var conserving = false
    private(set) var accumulated = 0.0
    func uptime(at now: Double) -> Int {
        Int(accumulated + (started.map { max(0, now - $0) } ?? 0))
    }
    private var lastPresence = 0.0
    private var failures = 0

    mutating func start(at now: Double) {
        if retryAt != nil { retries += 1 }
        retryAt = nil
        started = now
        lastResult = now
        lastPresence = now
        conserving = false
    }

    mutating func suspend(at now: Double) {
        if let started { accumulated += max(0, now - started) }
        started = nil
        retryAt = nil
        conserving = false
    }

    mutating func fail(_ reason: Failure, at now: Double, retry: EnergySettings.Retry) -> Int {
        suspend(at: now)
        lastFailure = reason
        let delay = retry.delay(failures)
        failures += 1
        retryAt = now + Double(delay)
        return delay
    }

    mutating func sample(at time: Double, face: Bool = false, quietAfter: Int? = nil) {
        guard let started, time >= lastResult else { return }
        lastResult = time
        if time - started >= 10 { failures = 0 }
        if face { lastPresence = time }
        if let quietAfter { conserving = time - lastPresence >= Double(quietAfter) }
    }

    func stalled(at now: Double, timeout: Int) -> Bool {
        started != nil && now - lastResult >= Double(timeout)
    }
}
