import Foundation
import AVFoundation

@main struct WakeCheck {
    @MainActor static func main() throws {
        precondition(WakePhrase.matches("小欧，小鸥。", phrase: WakePhrase.standard))
        precondition(WakePhrase.matches("Hello Olo.", phrase: "hello olo"))
        precondition(!WakePhrase.matches("小欧", phrase: WakePhrase.standard))
        precondition(!WakePhrase.matches("小欧小欧", phrase: "  "))
        var window = ConversationWindow()
        for delay in FollowUpDelay.allCases {
            for _ in 0..<4 {
                window.sent(handsFree: true, chat: true, delay: delay)
                precondition(window.takeNext(finished: true, delay: delay) == (delay != .off))
                precondition(!window.takeNext(finished: true, delay: delay))
            }
            if delay == .off { continue }
            let timeout = Double(delay.rawValue)
            var quiet = UtteranceGate(threshold: 0.005, silenceLimit: timeout)
            for n in 0..<Int(timeout) {
                precondition(quiet.step(rms: 0.01, time: Double(n), duration: 0.04) == .listen)
            }
            precondition(quiet.step(rms: 0, time: timeout, duration: 0.04) == .cancel)
            var late = UtteranceGate(threshold: 0.005, silenceLimit: timeout)
            _ = late.step(rms: 0, time: 0, duration: 0.04)
            _ = late.step(rms: 0.02, time: timeout - 0.25, duration: 0.10)
            _ = late.step(rms: 0.02, time: timeout - 0.15, duration: 0.10)
            precondition(late.step(rms: 0, time: timeout, duration: 0.04) == .listen)
            precondition(late.step(rms: 0, time: timeout + 1, duration: 0.04) == .send)
        }
        for (automatic, chat, success) in [(false,true,true), (true,false,true), (true,true,false)] {
            window.sent(handsFree: automatic, chat: chat, delay: .normal)
            precondition(!window.takeNext(finished: success, delay: .normal))
        }
        window.sent(handsFree: true, chat: true, delay: .normal)
        window.cancel()
        precondition(!window.takeNext(finished: true, delay: .normal))
        print("PASS: continuous turns, silence, isolated sounds, cancel, errors and manual mode")
        var silence = UtteranceGate(threshold: 0.005)
        _ = silence.step(rms: 0.012, time: 0, duration: 0.05)
        precondition(silence.step(rms: 0, time: 5.1, duration: 0.05) == .cancel)
        var speech = UtteranceGate(threshold: 0.005)
        for n in 0...10 {
            precondition(speech.step(rms: 0.02, time: Double(n)/20, duration: 0.05) == .listen)
        }
        precondition(speech.step(rms: 0, time: 1.2, duration: 0.05) == .listen)
        precondition(speech.step(rms: 0, time: 1.5, duration: 0.05) == .send)
        print("Wake phrase + end of speech checks OK")
        guard CommandLine.arguments.count == 2 else { return }
        let detector = WakeListener()
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
        var matched = false
        while !matched && file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048)!
            try file.read(into: buffer)
            let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            let rms = sqrt(samples.reduce(0.0) { $0 + Double($1 * $1) } / Double(samples.count))
            detector.consume(buffer, rms: rms, phrase: WakePhrase.standard, onMatch: { matched = true }, onError: { exit(2) })
            RunLoop.main.run(until: Date().addingTimeInterval(Double(samples.count)/file.processingFormat.sampleRate))
        }
        for _ in 0..<20 where !matched { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        detector.reset()
        print("Synthetic wake matched:", matched)
        if !matched { exit(1) }
    }
}
