import Foundation
import Combine

enum AgentSource: String, Codable, CaseIterable {
    case codex, claude, pi
    var title: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .pi: "Pi"
        }
    }

    func fallback(_ phase: AgentPhase) -> String {
        phase.fallback.replacingOccurrences(of: "Codex", with: title)
    }
}

struct AgentEvent: Decodable {
    var source: AgentSource?
    var agent: AgentSource { source ?? .codex }
    enum Kind: String, Decodable {
        case start = "UserPromptSubmit", approval = "PermissionRequest", tool = "PostToolUse"
        case question = "Question", questionAsync = "QuestionAsync"
        case cancelled = "UserInterrupt", failure = "StopFailure", stop = "Stop", interrupt = "Interrupt", end = "SessionEnd"
    }
    let kind: Kind
    let session: String
    let turn: String
    let project: String
    let result: String?
    let call: String?

    var valid: Bool {
        !session.isEmpty && session.count <= 128 && turn.count <= 128 && project.count <= 80 &&
            (kind == .end || agent == .claude || !turn.isEmpty) && (call?.count ?? 0) <= 128 &&
            (result == nil || kind == .stop)
    }
}

struct AgentRecord: Identifiable {
    let id = UUID()
    let source: AgentSource
    let session: String
    let turn: String
    let project: String
    let started = Date()
    var updated = Date()
    var phase = AgentPhase.running
    var approvalCall: String?
    var lastToolCall: String?
    var questionCalls: [String] = []
    var asyncQuestion = false
    var final = false
    var note = ""
    var summaryNote = ""
    var delivery = ""
    var revision = UUID()
}

// All event handling runs on the same main queue as OloHost. The hook never
// waits for inference, TTS, or the phone's receipt.
final class AgentMonitor: ObservableObject {
    private weak var host: OloHost?
    private let defaults: UserDefaults
    private var jobs: [UUID: Task<Void, Never>] = [:]
    @Published private(set) var records: [AgentRecord] = []
    @Published private(set) var lastEvent: Date?
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "agentMonitor")
            if !enabled { clear() }
        }
    }
    @Published var muted: Set<AgentSource> {
        didSet {
            defaults.set(muted.map { $0.rawValue }, forKey: "agentMutedSources")
            for row in records where muted.contains(row.source) {
                jobs.removeValue(forKey: row.id)?.cancel()
            }
            records.removeAll { muted.contains($0.source) }
        }
    }

    func listens(_ source: AgentSource) -> Bool { enabled && !muted.contains(source) }

    @Published var actionOnly: Bool {
        didSet { defaults.set(actionOnly, forKey: "agentActionOnly") }
    }

    func allows(_ phase: AgentPhase) -> Bool {
        !actionOnly || phase == .approval || phase == .question
    }

    @Published var summarize: Bool {
        didSet { defaults.set(summarize, forKey: "agentSummaries") }
    }
    @Published var rules: [AgentPhase: AgentRule] {
        didSet { defaults.set(try? JSONEncoder().encode(rules), forKey: "agentRules") }
    }

    init(host: OloHost, defaults: UserDefaults = .standard) {
        self.host = host
        self.defaults = defaults
        enabled = defaults.object(forKey: "agentMonitor") as? Bool ?? true
        muted = Set((defaults.stringArray(forKey: "agentMutedSources") ?? []).compactMap(AgentSource.init(rawValue:)))
        actionOnly = defaults.object(forKey: "agentActionOnly") as? Bool ?? false
        summarize = defaults.object(forKey: "agentSummaries") as? Bool ?? true
        rules = defaults.data(forKey: "agentRules").flatMap {
            try? JSONDecoder().decode([AgentPhase: AgentRule].self, from: $0)
        } ?? [:]
    }

    func clear() {
        for job in jobs.values { job.cancel() }
        jobs.removeAll()
        records.removeAll()
        lastEvent = nil
    }

    func receive(_ event: AgentEvent) {
        guard listens(event.agent), event.valid else { return }
        lastEvent = Date()
        // SessionEnd has no result or interruption semantics. Mark unfinished
        // turns quietly and allow a late Stop or Interrupt to supersede it.
        if event.kind == .end {
            for i in records.indices where records[i].source == event.agent && records[i].session == event.session && !records[i].final {
                jobs.removeValue(forKey: records[i].id)?.cancel()
                records[i].revision = UUID()
                records[i].phase = .done
                records[i].note = "会话已关闭，未收到最终回复"
                records[i].delivery = ""
                records[i].updated = Date()
            }
            return
        }
        // Claude hooks do not consistently supply turn IDs. A prompt starts
        // a new turn, and subsequent hooks belong to that session's latest turn.
        let latest = records.first { $0.source == event.agent && $0.session == event.session }
        let turn = event.turn.isEmpty
            ? (event.kind == .start ? UUID().uuidString : latest?.turn ?? UUID().uuidString)
            : event.turn
        let existing = records.firstIndex { $0.source == event.agent && $0.session == event.session && $0.turn == turn }
        if let existing, records[existing].final ||
            (records[existing].phase == .done && event.kind != .stop && event.kind != .interrupt && event.kind != .failure && event.kind != .cancelled) { return }
        if existing == nil && event.kind == .tool { return }
        var record = existing.map { records[$0] } ?? AgentRecord(source: event.agent, session: event.session, turn: turn, project: event.project)
        var notify = true
        switch event.kind {
        case .start:
            guard existing == nil else { return }
        case .question, .questionAsync:
            if let call = event.call {
                guard !record.questionCalls.contains(call),
                      event.kind == .questionAsync || record.lastToolCall != call else { return }
                record.questionCalls = Array((record.questionCalls + [call]).suffix(16))
            } else if record.phase == .question { return }
            record.phase = .question
            record.asyncQuestion = event.kind == .questionAsync
            record.approvalCall = event.call
        case .approval:
            if event.call != nil && record.lastToolCall == event.call { return }
            if record.phase == .approval && record.approvalCall == event.call { return }
            record.phase = .approval
            record.approvalCall = event.call
        case .tool:
            if let existing, let call = event.call { records[existing].lastToolCall = call; record.lastToolCall = call }
            // Async PostToolUse acknowledges display, not the user's answer.
            if record.phase == .question {
                guard !record.asyncQuestion, record.approvalCall == event.call else { return }
            }
            guard record.phase == .approval || record.phase == .question,
                  record.approvalCall == nil || event.call == nil || record.approvalCall == event.call else { return }
            record.phase = .running
            notify = false
        case .end: return
        case .interrupt:
            record.phase = .interrupted
            record.final = true
        case .cancelled:
            record.phase = .cancelled
            record.final = true
        case .failure:
            record.phase = .failure
            record.final = true
        case .stop:
            record.phase = .done
            record.final = true
        }
        if let existing { records.remove(at: existing) }
        jobs.removeValue(forKey: record.id)?.cancel()
        record.revision = UUID()
        record.updated = Date()
        record.delivery = ""
        let wantsSummary = event.kind == .stop && summarize && event.result?.isEmpty == false
        record.note = wantsSummary ? "本地 Qwen 正在整理回复…" : event.agent.fallback(record.phase)
        records.insert(record, at: 0)
        if records.count > 40 {
            let index = records.lastIndex(where: { $0.final && $0.id != record.id }) ?? records.count - 1
            jobs.removeValue(forKey: records.remove(at: index).id)?.cancel()
        }
        guard notify else { return }
        let id = record.id, revision = record.revision
        let wasOnline = host?.pushReady == true
        let connection = host?.pairingID
        jobs[id] = Task { @MainActor [weak self] in
            let summary = wantsSummary ? await AgentSummary.generate(event.result ?? "") : nil
            guard let self, self.enabled, !Task.isCancelled,
                  let index = self.records.firstIndex(where: { $0.revision == revision }) else { return }
            if let summary, self.summarize {
                self.records[index].phase = summary.phase
                self.records[index].note = summary.speech
            } else if wantsSummary {
                self.records[index].note = event.agent.fallback(.done)
                self.records[index].summaryNote = "摘要未通过校验或模型不可用"
            }
            self.jobs[id] = nil
            guard wasOnline else {
                self.records[index].delivery = "仅 Mac · 手机未连接"
                return
            }
            self.deliver(revision, connection: connection, retries: 5)
        }
    }

    private func deliver(_ revision: UUID, connection: UUID?, retries: Int) {
        guard enabled, let host, let index = records.firstIndex(where: { $0.revision == revision }) else { return }
        guard host.pushReady, host.pairingID == connection else {
            records[index].delivery = "连接已改变，未播报"
            return
        }
        let row = records[index]
        guard allows(row.phase) else {
            records[index].delivery = "仅 Mac · 只提醒授权和提问"
            return
        }
        let rule = rules[row.phase] ?? row.phase.initial
        let effect = host.availableNames.contains(rule.effect) ? rule.effect : nil
        guard rule.text || rule.speak || effect != nil else {
            records[index].delivery = "仅 Mac · 此事件未设置通知或动效"
            return
        }
        records[index].delivery = "发送中…"
        let request = PushCommand(text: rule.text || rule.speak ? row.note : nil, speak: rule.speak, reaction: effect)
        host.push(request, whileValid: { [weak self] in
            self?.records.contains(where: { $0.revision == revision }) == true && self?.allows(row.phase) == true
        }) { [weak self] code, message in
            guard let self, let i = self.records.firstIndex(where: { $0.revision == revision }) else { return }
            if code == 409 && retries > 0 && !message.contains("关闭朗读") {
                self.records[i].delivery = "设备忙，等待重试"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                    self?.deliver(revision, connection: connection, retries: retries - 1)
                }
            } else { self.records[i].delivery = message }
        }
    }
}
