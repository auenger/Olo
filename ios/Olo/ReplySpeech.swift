import Foundation

struct SpeechRetry {
    private var failures = 0
    private var failedAt = 0.0
    mutating func failure(now: Double = ProcessInfo.processInfo.systemUptime) {
        failures += 1
        failedAt = now
    }
    mutating func success() { failures = 0 }
    func paused(seconds: Int, now: Double = ProcessInfo.processInfo.systemUptime) -> Bool {
        failures >= 2 && now - failedAt < Double(seconds)
    }
}

enum ReplySpeech: String, CaseIterable {
    case system = "手机系统", hub = "Mac 合成", remote = "外部 TTS"

    static var pairedDefault: ReplySpeech {
        (UserDefaults.standard.object(forKey: "macSpeech") as? Bool ?? true) ? .hub : .system
    }

    static func selected(online: Bool) -> ReplySpeech {
        let key = online ? "pairedReader" : "soloReader"
        let choice = ReplySpeech(rawValue: UserDefaults.standard.string(forKey: key) ?? "")
        if !online { return choice == .remote ? .remote : .system }
        return choice ?? pairedDefault
    }

    static func request(_ text: String, base: String, index: Bool, model: String,
                        voice: String, key: String) throws -> URLRequest {
        let base = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ChatEndpoint(base: base, model: "tts").url != nil, var url = URL(string: base),
              !key.contains(where: { $0.isNewline }) else { throw URLError(.badURL) }
        let suffix = index ? "synthesize" : "audio/speech"
        if !url.path.hasSuffix("/" + suffix) {
            if !index && (url.path.isEmpty || url.path == "/") { url.appendPathComponent("v1") }
            url.appendPathComponent(suffix)
        }
        let seconds = UserDefaults.standard.object(forKey: "ttsTimeout") as? Int ?? 10
        var request = URLRequest(url: url, timeoutInterval: Double(min(60,max(3,seconds))))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        guard index || (!model.isEmpty && !voice.isEmpty) else { throw URLError(.badURL) }
        let body = index ? ["text": text, "request_id": UUID().uuidString] :
            ["model": model, "input": text, "voice": voice, "response_format": "mp3"]
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    static func audio(_ text: String) async throws -> Data {
        let d = UserDefaults.standard
        let base = d.string(forKey: "ttsBase") ?? ""
        let request = try request(text, base: base, index: d.bool(forKey: "ttsIndex"),
            model: d.string(forKey: "ttsModel") ?? "tts-1", voice: d.string(forKey: "ttsVoice") ?? "alloy",
            key: d.string(forKey: "ttsKeyBase") == base ? PhoneSecrets.read("tts") : "")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = request.timeoutInterval
        let session = URLSession(configuration: config, delegate: PrivateTransport(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(for: request)
        let limit = 8 * 1024 * 1024
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.expectedContentLength <= limit
        else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard data.count >= 44, data.starts(with: "RIFF".utf8) || data.starts(with: "ID3".utf8) ||
            (data[0] == 255 && data[1] & 224 == 224) else { throw URLError(.cannotDecodeContentData) }
        return data
    }
}
