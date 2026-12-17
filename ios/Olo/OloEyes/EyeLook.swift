import Foundation

enum EyePreset: String, CaseIterable {
    case soft = "柔和", holographic = "全息", classic = "经典", neon = "霓虹", minimal = "极简", retro = "复古"

    var look: EyeLook {
        var v = EyeLook()
        switch self {
        case .soft:
            v.soft = true
            v.edges = false
            v.glint = false
            v.scan = false
            v.trailLength = 3
        case .holographic: break
        case .classic:
            v.holo = false
            v.scan = false
        case .neon:
            v.glow = 2.2
            v.fringeSize = 1.8
            v.sheen = 0.4
            v.scan = false
            v.trailLength = 9
        case .minimal:
            v.holo = false
            v.ring = 0.6
            v.glow = 0
            v.scan = false
        case .retro:
            v.scanCount = 120
            v.scanThickness = 0.55
            v.fringeSize = 1.4
            v.sheen = 0.6
        }
        return v
    }
}

// Field names match Settings.kt. Android ignores the iOS-only soft flag.
struct EyeLook: Codable, Equatable {
    var holo = true, fringes = true, trail = true, edges = true, glint = true, scan = true
    var size = 1.0, ring = 1.0, fringeSize = 1.0, fringeSpeed = 1.0
    var trailLength = 6.0, glow = 1.0, sheen = 1.0, scanCount = 360.0, scanThickness = 0.35
    var soft = false

    var title: String { EyePreset.allCases.first { $0.look == self }?.rawValue ?? "自定义" }
    private static let prefix = "OLO-EYES:"
    var code: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return Self.prefix + String(decoding: (try? encoder.encode(self)) ?? Data(), as: UTF8.self)
    }

    static func parse(_ input: String, base: EyeLook = EyeLook()) -> EyeLook? {
        guard input.utf8.count <= 4096 else { return nil }
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        else if text.hasPrefix("ORBIT-EYES:") { text.removeFirst("ORBIT-EYES:".count) }
        guard let fields = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let defaults = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any],
              fields.keys.contains(where: { defaults[$0] != nil }) else { return nil }
        var merged = defaults.merging(fields) { _, new in new }
        if fields["soft"] == nil && fields["holo"] != nil { merged["soft"] = false }
        guard let data = try? JSONSerialization.data(withJSONObject: merged),
              var v = try? JSONDecoder().decode(EyeLook.self, from: data) else { return nil }
        v.size = min(1.3, max(0.6, v.size))
        v.ring = min(2, max(0.4, v.ring))
        v.fringeSize = min(3, max(0.2, v.fringeSize))
        v.fringeSpeed = min(3, max(0, v.fringeSpeed))
        v.trailLength = min(15, max(2, v.trailLength.rounded(.down)))
        v.glow = min(3, max(0, v.glow))
        v.sheen = min(1.6, max(0, v.sheen))
        v.scanCount = min(400, max(30, v.scanCount))
        v.scanThickness = min(0.9, max(0.05, v.scanThickness))
        return v
    }
}
