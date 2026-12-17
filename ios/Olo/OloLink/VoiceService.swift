import Foundation
import Speech

enum VoiceFailure: String, Error {
    #if os(macOS)
    case missingPi = "未找到 Pi，请指定可执行文件路径"
    case pi = "Pi 调用失败，请检查 Magpie 提供商和模型配置"
    case missingCodex = "未找到 Codex，请在 Mac 设置中指定 CLI 路径"
    case codex = "Codex 调用失败，请检查 CLI 版本、登录状态和网络"
    #endif
    case speech = "中文离线识别不可用，请检查系统听写资源和权限"
    case empty = "没听清，请重新按住说话"
    case model = "模型访问失败，请检查服务地址和模型 ID"
    case auth = "模型认证失败，请检查 API Key"
    case limit = "模型请求受限，请稍后重试"
    case invalid = "请先在语音对话中配置模型"
    case timeout = "处理超时，请重试"
}

// One in-memory, mono PCM16 utterance at a time.
final class VoiceService {
    #if os(macOS)
    private let pi = PiRuntime()
    var piMemory: PiMemory?
    #if SMOKE
    var piPID: Int32? { pi.pid }
    #endif
    func resetSession() { cancel(); pi.close() }
    private let codex = CodexRuntime()
    #endif
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var request: URLSessionDataTask?
    private var timer: DispatchWorkItem?
    private var token = UUID()
    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    func cancel() {
        token = UUID()
        timer?.cancel()
        timer = nil
        #if os(macOS)
        codex.cancel()
        pi.cancelPending()
        #endif
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        request?.cancel()
        request = nil
    }

    func run(_ pcm: Data, route: VoiceRoute?, partial: ((String) -> Void)? = nil, emit: @escaping (OloWire.Kind, String) -> Void) {
        cancel()
        let id = token
        func finish(_ kind: OloWire.Kind, _ text: String) {
            guard id == self.token else { return }
            self.cancel()
            emit(kind, text)
        }
        guard pcm.count >= 6400, pcm.count <= 480000, pcm.count.isMultiple(of: 2) else {
            return finish(.failure, VoiceFailure.empty.rawValue)
        }
        let frames = AVAudioFrameCount(pcm.count / 2)
        guard let speech = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
              speech.supportsOnDeviceRecognition,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            return finish(.failure, VoiceFailure.speech.rawValue)
        }
        recognizer = speech
        buffer.frameLength = frames
        pcm.copyBytes(to: UnsafeMutableRawBufferPointer(start: buffer.int16ChannelData![0], count: pcm.count))
        let input = SFSpeechAudioBufferRecognitionRequest()
        input.requiresOnDeviceRecognition = true
        input.shouldReportPartialResults = false
        let timeout = DispatchWorkItem { finish(.failure, VoiceFailure.timeout.rawValue) }
        timer = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 16, execute: timeout)
        recognition = speech.recognitionTask(with: input) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.token == id, self.recognition != nil else { return }
                guard let result, result.isFinal else {
                    if error != nil { finish(.failure, VoiceFailure.speech.rawValue) }
                    return
                }
                self.recognition = nil
                self.timer?.cancel()
                let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return finish(.failure, VoiceFailure.empty.rawValue) }
                guard let route else { return finish(.transcript, text) }
                emit(.transcript, text)
                guard self.token == id else { return }
                self.startAnswer(text, route: route, partial: partial) { result in
                    switch result {
                    case .success(let reply): finish(.reply, reply)
                    case .failure(let error): finish(.failure, error.rawValue)
                    }
                }
            }
        }
        input.append(buffer)
        input.endAudio()
    }

    func answer(_ text: String, route: VoiceRoute,
                completion: @escaping (Result<String, VoiceFailure>) -> Void) {
        cancel()
        startAnswer(text, route: route, completion: completion)
    }

    private func startAnswer(_ text: String, route: VoiceRoute, partial: ((String) -> Void)? = nil,
                             completion: @escaping (Result<String, VoiceFailure>) -> Void) {
        let id = token
        func done(_ result: Result<String, VoiceFailure>) {
            guard self.token == id, self.timer != nil else { return }
            self.timer?.cancel()
            self.timer = nil
            self.request = nil
            #if os(macOS)
            self.codex.cancel()
            self.pi.cancelPending()
            #endif
            completion(result)
        }
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.token == id else { return }
            self.request?.cancel()
            done(.failure(.timeout))
        }
        timer = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 46, execute: timeout)
        switch route {
        #if os(macOS)
        case .pi(let model): pi.run(text, model: model, memory: piMemory, partial: partial, completion: done)
        case .codex: codex.run(text, completion: done)
        #endif
        case .model(let config):
            guard let req = config.request(text) else { return done(.failure(.invalid)) }
            let task = Self.session.dataTask(with: req) { data, response, error in
                let result = ChatEndpoint.result(data, status: (response as? HTTPURLResponse)?.statusCode)
                DispatchQueue.main.async { done(result) }
            }
            request = task
            task.resume()
        }
    }
}

enum VoiceRoute {
    case model(ChatEndpoint)
    #if os(macOS)
    case pi(String)
    case codex
    #endif
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct ChatEndpoint {
    let base: String
    let model: String
    var key = ""

    var url: URL? {
        guard let url = URL(string: base.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        let lan = host.hasSuffix(".local") || host == "localhost" || (parts.count == 4 && octets.count == 4 &&
            (octets[0] == 10 || octets[0] == 127 || (octets[0] == 192 && octets[1] == 168) ||
             (octets[0] == 172 && (16...31).contains(octets[1]))))
        guard url.scheme == "https" || (url.scheme == "http" && lan) else { return nil }
        if url.path.hasSuffix("/chat/completions") { return url }
        return (url.path.isEmpty || url.path == "/" ? url.appendingPathComponent("v1") : url)
            .appendingPathComponent("chat/completions")
    }

    func request(_ text: String) -> URLRequest? {
        guard let url, !key.contains(where: { $0.isNewline }) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 45)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "model": model, "max_tokens": 256,
            "messages": [["role":"system","content":SpeechPlan.guidance],
                         ["role":"user","content":text]]
        ])
        return req
    }

    static func result(_ data: Data?, status: Int?) -> Result<String, VoiceFailure> {
        struct Response: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]
        }
        if status == 401 || status == 403 { return .failure(.auth) }
        if status == 429 { return .failure(.limit) }
        guard status == 200, let data,
              let content = try? JSONDecoder().decode(Response.self, from: data).choices.first?.message.content
        else { return .failure(.model) }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? .failure(.model) : .success(String(trimmed.prefix(500)))
    }
}
