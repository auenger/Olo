import Speech
import AVFoundation

// Gate short, on-device recognition bursts by energy. Never route standby audio to a conversation.
@MainActor
final class WakeListener {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recent: [AVAudioPCMBuffer] = []
    private var epoch = InputEpoch()
    private var start = 0.0
    private var lastSound = 0.0
    private var noise = 0.001
    private var cooldown = 0.0
    private var failures = 0
    var supported: Bool { recognizer?.supportsOnDeviceRecognition == true }
    var threshold: Double { max(0.004, min(0.04, noise * 3.5)) }

    func reset() {
        epoch.end()
        task?.cancel()
        task = nil
        request = nil
        recent.removeAll()
    }

    func consume(_ buffer: AVAudioPCMBuffer, rms: Double, phrase: String,
                 onMatch: @escaping () -> Void, onError: @escaping () -> Void) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= cooldown else { return }
        if task != nil {
            if now - start > 6 { reset() }
            guard let request else { return }
            request.append(buffer)
            if rms > threshold { lastSound = now }
            if now - lastSound > 0.65 || now - start > 4.5 {
                request.endAudio()
                self.request = nil
            }
            return
        }
        recent.append(buffer)
        if recent.count > 4 { recent.removeFirst() }
        let loud = rms > threshold
        noise += (min(0.015, rms) - noise) * (loud ? 0.004 : 0.05)
        guard loud, let recognizer else { return }
        guard recognizer.isAvailable && supported else { onError(); return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = [phrase]
        self.request = request
        start = now
        lastSound = now
        let id = epoch.begin()
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.epoch.accepts(id) else { return }
                if let result {
                    self.failures = 0
                    if WakePhrase.matches(result.bestTranscription.formattedString, phrase: phrase) {
                        self.reset()
                        onMatch()
                        return
                    }
                }
                if error != nil || result?.isFinal == true {
                    let failedImmediately = error != nil && ProcessInfo.processInfo.systemUptime - self.start < 0.35
                    self.reset()
                    if failedImmediately {
                        self.failures += 1
                        self.cooldown = ProcessInfo.processInfo.systemUptime + 1
                        if self.failures >= 3 { self.failures = 0; onError() }
                    }
                }
            }
        }
        for chunk in recent { request.append(chunk) }
        recent.removeAll()
    }
}
