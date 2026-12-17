// Driven by the face timeline's monotonic clock. No delayed work survives a scene change.
struct ControlVisibility {
    private var deadline = 0.0
    private var active = false
    private var pinned = false
    private(set) var visible = false

    mutating func scene(active: Bool, at now: Double) {
        self.active = active
        pinned = false
        visible = active
        deadline = now + 4
    }

    mutating func update(at now: Double, expanded: Bool, pairing: Bool, listening: Bool, busy: Bool) {
        guard active else { return }
        let hold = expanded || pairing || listening || busy
        if hold || pinned { deadline = now + 4 }
        pinned = hold
        visible = now < deadline
    }

    // Only taps on an already visible, unobstructed face can advance expressions.
    mutating func tap(at now: Double) -> Bool {
        guard active, !pinned else { return false }
        let advance = visible && now < deadline
        visible = true
        deadline = now + 4
        return advance
    }
}
