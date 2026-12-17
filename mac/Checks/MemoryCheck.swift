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
        try! FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let old = #"{"persona":"称呼我为船长","notes":"爱看星星","automatic":true,"model":"A","turns":[["早安","你好"]]}"#
        try! Data(old.utf8).write(to:file)
        let memory = PiMemory(file:file) { prompt,_ in
            if prompt.contains("去重") { return #"{"action":"merge","id":1,"quote":"我偏爱绿茶"}"# }
            if prompt.contains("压缩") { return "已整理前情" }
            return #"{"action":"remember","id":0,"quote":"我喜欢绿茶"}"#
        }
        precondition(memory.state.compactEnabled && memory.state.notes == "爱看星星")
        memory.record("我喜欢绿茶。", reply:"好",model:"A")
        await memory.settle()
        precondition(memory.state.bank?["A"] == ["我喜欢绿茶"] && memory.state.notes == "爱看星星")
        memory.record("我偏爱绿茶。",reply:"好",model:"A",edit:.init(action:"remember",id:0,quote:"我偏爱绿茶"))
        await memory.settle()
        precondition(memory.state.bank?["A"] == ["我偏爱绿茶"])
        let change = PiMemory.Edit(action:"update",id:1,quote:"我改喝咖啡")
        precondition(memory.record("我改喝咖啡。",reply:"好",model:"A",edit:change))
        precondition(!memory.record("我最喜欢茶",reply:"好",model:"A",edit:change))
        precondition(!memory.record("密码是123456",reply:"好",model:"A",edit:.init(action:"remember",id:0,quote:"密码是123456")))
        precondition(!memory.prompt("继续",model:"B").contains("咖啡"))
        precondition(memory.prompt("继续",model:"A").contains("咖啡"))
        precondition(memory.record("请忘记饮品",reply:"好",model:"A",edit:.init(action:"forget",id:1,quote:"忘记饮品")))
        precondition(memory.state.bank?["A"] == [] && !memory.prompt("继续",model:"A").contains("咖啡"))
        for i in 1...8 { memory.record("测试\(i)？",reply:"答",model:"A") }
        memory.record("继续？",reply:"答",model:"A",tokens:7200)
        await memory.settle()
        let loaded = PiMemory(file:file)
        precondition(loaded.state.summary == "已整理前情" && loaded.state.turns.count == 4)
        precondition(loaded.state.compactions == 1 && loaded.state.notes == "爱看星星")
        memory.record("我喜欢绿茶",reply:"好",model:"A")
        memory.configure(persona:"称呼我为船长",notes:"手动",automatic:false,compact:false,clear:true)
        await Task.yield()
        precondition(memory.state.turns.isEmpty && memory.state.summary == nil && memory.state.bank?["A"] == [])
        for i in 1...52 { memory.record("测试\(i)",reply:"答",model:"A",tokens:9900) }
        precondition(memory.state.turns.count == 48 && memory.state.compactions == 0)
        memory.configure(persona:"称呼我为船长",notes:"手动",automatic:false,compact:true,clear:true)
        print("PASS: legacy migration, tool writes, merge, correction, deletion, model isolation, stale tasks and compaction")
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
        let recallOK = second.contains("栗子") && second.contains("船长")
        restored.configure(persona:"称呼我为船长",notes:"手动",automatic:true,organize:false,clear:true)
        let examples = ["我最喜欢喝无糖乌龙茶，请记住。","我现在最喜欢喝拿铁，请更新我的饮品偏好。","请忘记我的饮品偏好。"]
        for (question,expected) in zip(examples,["乌龙茶","拿铁",""]) {
            let answer = await ask(question,restored)
            print("Pi",answer,restored.status,restored.state.bank?[ReplyRoute.defaultModel] ?? [])
            let items = restored.state.bank?[ReplyRoute.defaultModel] ?? []
            guard restored.state.notes == "手动",
                  expected.isEmpty ? items.isEmpty : items.count == 1 && items[0].contains(expected)
            else { pi.close(); exit(3) }
        }
        pi.close()
        let qwen = PiMemory(file:folder.appendingPathComponent("review.json"))
        qwen.configure(persona:"小欧",notes:"手动",automatic:true)
        qwen.record("我最喜欢喝无糖乌龙茶。",reply:"好",model:"A")
        await qwen.settle()
        print("Qwen",qwen.status,qwen.state.bank?["A"] ?? [])
        guard qwen.state.bank?["A"]?.first?.contains("乌龙茶") == true else { exit(4) }
        qwen.record("上次我说了什么？",reply:"你喜欢乌龙茶。",model:"A",tokens:7500)
        await qwen.settle()
        print("summary",qwen.state.summary ?? "nil")
        guard recallOK, qwen.state.compactions == 1 else { exit(5) }
        if CommandLine.arguments.contains("--memory-only") { return }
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
