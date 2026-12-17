import Foundation

@main struct MemoryCheck {
    @MainActor static func main() async {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources")
        for phrase in PhraseCache.clips.keys {
            precondition(PhraseCache.bundled(phrase, profile: nil, resources: resources) != nil)
            precondition(PhraseCache.bundled(phrase, profile: "other", resources: resources) == nil)
        }
        precondition(PhraseCache.bundled("私人对话", profile: nil, resources: resources) == nil)
        print("PASS: five built-in WAVs, profile mismatch and nonstandard replies")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("test.json")
        let memory = PiMemory(file: file) { _ in "我喜欢绿茶" }
        precondition(memory.configure(persona: "称呼我为船长", notes: "爱看星星", automatic: true))
        memory.record("我喜欢绿茶。", reply: "记下了", model: "A")
        try? await Task.sleep(nanoseconds: 50_000_000)
        precondition(memory.state.notes == "爱看星星\n我喜欢绿茶")
        memory.record("我喜欢绿茶。", reply: "好的", model: "A")
        try? await Task.sleep(nanoseconds: 50_000_000)
        precondition(memory.state.notes == "爱看星星\n我喜欢绿茶")
        for i in 1...14 { memory.record("测试\(i)？", reply: "回答\(i)", model: "A") }
        let loaded = PiMemory(file: file)
        precondition(loaded.state.turns.count == 12 && loaded.state.turns.first?.first == "测试3？")
        precondition(!loaded.prompt("继续",model:"B").contains("回答14"))
        precondition(loaded.prompt("继续",model:"A").contains("回答14"))
        memory.record("我喜欢绿茶", reply: "好的", model: "A")
        precondition(memory.configure(persona: "称呼我为船长", notes: "", automatic: false, clear: true))
        try? await Task.sleep(nanoseconds: 50_000_000)
        precondition(PiMemory(file: file).state.notes.isEmpty && memory.state.turns.isEmpty)
        print("PASS: profile, extraction, dedup, history limit, model change, clear and late result")
        guard CommandLine.arguments.contains("--live") else { return }
        let pi = PiRuntime()
        func ask(_ q: String, _ store: PiMemory) async -> String {
            await withCheckedContinuation { continuation in
                pi.run(q, model: ReplyRoute.defaultModel, memory: store, partial: nil) {
                    continuation.resume(returning: (try? $0.get()) ?? "ERROR")
                }
            }
        }
        let first = await ask("我的猫叫栗子。请只回答收到。", memory)
        print("first",first)
        pi.close()
        let restored = PiMemory(file: file)
        let second = await ask("请用我设置的称呼叫我，再告诉我我的猫叫什么？", restored)
        pi.close()
        print("restored", second)
        let fact = await PiMemory.fact("我最喜欢喝无糖乌龙茶。")
        print("fact",fact ?? "nil")
        guard second.contains("栗子"), second.contains("船长"), fact?.contains("乌龙茶") == true else { exit(1) }
        for text in [AgentPhase.question.fallback, AgentPhase.approval.fallback, PhraseCache.greeting,"你好，我是小欧。","你好。"] {
            let start = Date()
            guard let wave = await IndexTTS.generate(text) else { exit(2) }
            let middle = Date()
            let cached = await IndexTTS.generate(text)
            precondition(wave == cached)
            print("WAV",wave.count, "first",middle.timeIntervalSince(start),"reuse",Date().timeIntervalSince(middle))
        }
    }
}
