import Foundation

// Called on the main queue. Only one MLX request runs at once, while Pi and the
// phone can independently keep generating text and playing the previous WAV.
final class SentenceStream {
    enum Event {
        case audio(Data, final: Bool, elapsed: Double)
        case fallback(String)
        case end
    }

    private let emit: (Event) -> Void
    private let generate: (String) async -> Data?
    private var job: Task<Void, Never>?
    private var parts: [String] = []
    private var delivered = 0
    private var complete = false
    private var failed = false
    private var closed = false
    private let start = ProcessInfo.processInfo.systemUptime

    init(warm: Task<Void, Never>?, generate: ((String) async -> Data?)? = nil,
         emit: @escaping (Event) -> Void) {
        self.generate = { text in
            if let generate {
                await warm?.value
                return await generate(text)
            }
            return await IndexTTS.generate(text, warm: warm)
        }
        self.emit = emit
    }

    func update(_ plan: [String], final: Bool) {
        guard !closed, !complete else { return }
        // If a provider rewrites a draft, never repeat or splice revised speech.
        if plan.starts(with: parts) { parts = plan }
        complete = final
        pump()
    }

    func cancel() {
        closed = true
        job?.cancel()
        job = nil
    }

    private func pump() {
        guard !closed, job == nil else { return }
        guard delivered < parts.count, !failed else {
            if complete {
                closed = true
                emit(failed ? .fallback(parts.dropFirst(delivered).joined()) : .end)
            }
            return
        }
        let text = parts[delivered]
        job = Task { @MainActor [weak self, generate] in
            guard !Task.isCancelled else { return }
            let data = await generate(text)
            guard let self, !self.closed, !Task.isCancelled else { return }
            self.job = nil
            if let data {
                self.delivered += 1
                self.closed = self.complete && self.delivered == self.parts.count
                self.emit(.audio(data, final: self.closed, elapsed: ProcessInfo.processInfo.systemUptime - self.start))
            } else {
                self.failed = true
            }
            self.pump()
        }
    }
}
