import Foundation

@main
struct SentenceCheck {
    @MainActor static func main() async {
        let source = "已完成口算并用减法核对，结果是42。"
        let spoken = #"{"outcome":"success","speech":"老板，口算已核对完毕，结果是四十二。"}"#
        precondition(AgentSummary.parse(spoken, source: source)?.phase == .success)
        precondition(AgentSummary.parse(spoken, source: "已完成，结果是43。") == nil)
        precondition(AgentSummary.parse(spoken, source: "已完成部分，42 项测试失败。") == nil)
        precondition(AgentSummary.parse(spoken.replacingOccurrences(of: "四十二", with: "42"), source: "已完成，结果是四十二。") != nil)
        let tests = #"{"outcome":"success","speech":"老板，一百二十八项测试全部通过。"}"#
        precondition(AgentSummary.parse(tests, source: AgentSummary.example) != nil)
        let monitorHost = OloHost()
        let suite = "test.events." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let monitor = AgentMonitor(host: monitorHost, defaults: defaults)
        monitor.summarize = false
        func event(_ kind: CodexEvent.Kind, session: String = "A") {
            monitor.receive(CodexEvent(kind: kind, session: session, turn: kind == .end ? "" : "1",
                                       project: "Test", result: nil, call: nil))
        }
        event(.start)
        event(.start, session: "B")
        event(.end)
        precondition(monitor.records.first?.phase == .running && monitor.records.last?.phase == .done)
        event(.stop)
        let revision = monitor.records.first!.revision
        event(.end)
        event(.stop)
        precondition(monitor.records.first?.final == true && monitor.records.first?.revision == revision)
        event(.interrupt, session: "B")
        event(.end, session: "B")
        precondition(monitor.records.first?.phase == .interrupted)
        print("PASS: equivalent and mismatched spoken numbers, early SessionEnd, late Stop, explicit interrupt")
        var results: [String] = []
        let queue = SentenceStream(warm: nil, generate: { part in
            part == "第三句。" ? nil : Data(part.utf8)
        }) { event in
            switch event {
            case .audio(let bytes, _, _): results.append(String(decoding: bytes, as: UTF8.self))
            case .fallback(let text): results.append("fallback:" + text)
            case .end: results.append("end")
            }
        }
        queue.update(["第一句。"], final: false)
        queue.update(["第一句。"], final: false)
        queue.update(["第一句。", "第二句。", "第三句。"], final: true)
        for _ in 0..<100 where results.count < 3 { try? await Task.sleep(nanoseconds: 2_000_000) }
        precondition(results == ["第一句。", "第二句。", "fallback:第三句。"])

        let early = SentenceStream(warm: nil, generate: { Data($0.utf8) }) { event in
            if case .end = event { results.append("end") }
            if case .audio = event { results.append("audio") }
        }
        early.update(["已就绪。"], final: false)
        for _ in 0..<100 where results.last != "audio" { try? await Task.sleep(nanoseconds: 2_000_000) }
        early.update(["已就绪。"], final: true)
        precondition(results.suffix(2) == ["audio", "end"])
        let cancelled = SentenceStream(warm: nil, generate: { Data($0.utf8) }) { _ in fatalError("late audio") }
        cancelled.update(["取消"], final: true)
        cancelled.cancel()
        await Task.yield()
        print("PASS: sentence order, deduplication, tail fallback, early audio and cancellation")
    }
}
