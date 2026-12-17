import AVFoundation
import Combine

extension ReplyRoute {
    static let defaultModel = "local-qwen-mlx/qwen4-35b-a3b-abliterated-q4-k-m"
    var destination: VoiceRoute {
        switch self {
        case .codex: return .codex
        case .pi: return .pi(UserDefaults.standard.string(forKey: "voiceModel") ?? Self.defaultModel)
        case .magpie:
            let model = UserDefaults.standard.string(forKey: "voiceModel") ?? Self.defaultModel
            return .model(ChatEndpoint(base: "http://127.0.0.1:3425/v1", model: model))
        }
    }
}

struct VoiceTurn {
    var status = "等待 iPhone 按住说话"
    var pcm = Data()
    var transcript = ""
    var reply = ""
    var busy = false
    var source = ""
    var asr = ""
    var generation = ""
    var synthesis = ""
    var waves = [Data]()
    var reaction: Reaction?
    var spoken = ""

    static func sample(_ url: URL) throws -> Data {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw VoiceFailure.empty }
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        guard let pcm = VoicePCM.encode(samples, rate: buffer.format.sampleRate) else { throw VoiceFailure.empty }
        return pcm
    }
}

// The last utterance can be replayed explicitly, without a temporary recording file.
final class VoicePlayback: NSObject, AVAudioPlayerDelegate {
    private var queue = [Data]()
    private var audio: AVAudioPlayer?
    private let speech = AVSpeechSynthesizer()

    func stop() {
        queue.removeAll()
        audio?.stop()
        audio = nil
        speech.stopSpeaking(at: .immediate)
    }

    static func player(_ pcm: Data) throws -> AVAudioPlayer {
        var wave = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ number: T) {
            withUnsafeBytes(of: number.littleEndian) { wave.append(contentsOf: $0) }
        }
        append(UInt32(pcm.count + 36))
        wave.append(Data("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(16000))
        append(UInt32(32000))
        append(UInt16(2))
        append(UInt16(16))
        wave.append(Data("data".utf8))
        append(UInt32(pcm.count))
        wave.append(pcm)
        return try AVAudioPlayer(data: wave)
    }

    func replay(_ pcm: Data) -> Bool {
        stop()
        audio = try? Self.player(pcm)
        return audio?.play() == true
    }

    func playWaves(_ waves: [Data]) {
        stop()
        queue = waves
        next()
    }

    private func next() {
        guard !queue.isEmpty else { return }
        audio = try? AVAudioPlayer(data: queue.removeFirst())
        audio?.delegate = self
        audio?.play()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        if player === audio { next() }
    }

    func read(_ text: String) {
        stop()
        let message = AVSpeechUtterance(string: text)
        message.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        speech.speak(message)
    }
}

enum IndexTTS {
    static func warm() async -> Bool {
        struct Health: Decodable { let loaded: Bool; let busy: Bool }
        let req = URLRequest(url: URL(string: "http://127.0.0.1:7862/health")!,
                             cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let status = try? JSONDecoder().decode(Health.self, from: data), !Task.isCancelled else { return false }
        if status.loaded || status.busy { return status.loaded }
        return await generate("你好。") != nil
    }

    static func generate(_ text: String) async -> Data? {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:7862/synthesize")!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["request_id": UUID().uuidString, "text": text])
        // The local MLX service has a single GPU slot, including while a cancelled request drains.
        for attempt in 0...8 {
            guard !Task.isCancelled, let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse else { return nil }
            if http.statusCode == 503 && attempt < 8 {
                try? await Task.sleep(nanoseconds: 300_000_000)
                continue
            }
            guard http.statusCode == 200,
              (44...OloWire.maxWave).contains(data.count), data.starts(with: Data("RIFF".utf8)),
              (try? AVAudioPlayer(data: data).duration) ?? 0 > 0 else { return nil }
            return data
        }
        return nil
    }
}
