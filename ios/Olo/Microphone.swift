import AVFoundation
import Accelerate
import SwiftUI

// Standby buffers go only to the local wake listener. A new epoch starts after wake.
@MainActor
final class Microphone {
    private var engine: AVAudioEngine?
    private var epoch = InputEpoch()
    private let session = AVAudioSession.sharedInstance()

    private var samples = [Float]()
    private var rate = 0.0

    func start(capture: Bool, standby: ((AVAudioPCMBuffer, Double) -> Void)? = nil,
               report: @escaping (Double, Double) -> Void) throws {
        guard engine == nil else { return }
        let id = epoch.begin()
        do {
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0,
                  format.commonFormat == .pcmFormatFloat32 else { throw CaptureError.noInput }
            self.engine = engine
            rate = format.sampleRate
            let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
            input.installTap(onBus: 0, bufferSize: standby == nil ? 1024 : 4096, format: nil) { [weak self] buffer, _ in
                guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
                var rms: Float = 0
                vDSP_rmsqv(channel, vDSP_Stride(buffer.stride), &rms, vDSP_Length(buffer.frameLength))
                let sample = Double(rms)
                let count = Int(buffer.frameLength)
                let duration = Double(count) / format.sampleRate
                var copy: AVAudioPCMBuffer?
                if capture || standby != nil {
                    guard let owned = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength) else { return }
                    owned.frameLength = buffer.frameLength
                    let target = owned.floatChannelData![0]
                    if buffer.stride == 1 { target.update(from: channel, count: count) }
                    else { for i in 0..<count { target[i] = channel[i * buffer.stride] } }
                    copy = owned
                }
                let chunk = copy
                DispatchQueue.main.async {
                    guard let self, self.epoch.accepts(id) else { return }
                    if let chunk, let standby { standby(chunk, sample); return }
                    if let chunk, capture {
                        let length = min(count, max(0, Int(self.rate * 15) - self.samples.count))
                        self.samples.append(contentsOf: UnsafeBufferPointer(start: chunk.floatChannelData![0], count: length))
                    }
                    report(sample, duration)
                }
            }
            try engine.start()
        } catch {
            stop()
            throw error
        }
    }

    // Discard pre-question silence once speech is detected. Keep the onset of the first word.
    func keepOnset() {
        let keep = Int(rate * 0.65)
        if samples.count > keep { samples = Array(samples.suffix(keep)) }
    }

    func finish() -> Data? {
        let captured = samples
        stop()
        return VoicePCM.encode(captured, rate: rate)
    }

    func stop() {
        guard epoch.active else { return }
        epoch.end()
        samples = []
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private enum CaptureError: Error { case noInput }
}

// UIControl delivers cancellation even if a system gesture wins. A drag out
// ends the press permanently, including when the finger slides back in.
struct HoldControl: UIViewRepresentable {
    let controls: Interaction

    final class PressArea: UIControl {
        override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            guard bounds.contains(touch.location(in: self)) else {
                sendActions(for: .touchCancel)
                return false
            }
            return true
        }
    }

    func makeUIView(context: Context) -> UIControl {
        let button = PressArea()
        button.isAccessibilityElement = true
        button.accessibilityLabel = "按住说话，滑出取消"
        button.accessibilityTraits = .button
        button.addAction(UIAction { [weak controls] _ in controls?.beginTalk() }, for: .touchDown)
        button.addAction(UIAction { [weak controls] _ in controls?.endPress(send: true) }, for: .touchUpInside)
        button.addAction(UIAction { [weak controls] _ in controls?.endPress(send: false) },
                         for: [.touchUpOutside, .touchCancel, .touchDragExit])
        return button
    }

    func updateUIView(_ view: UIControl, context: Context) {}
    static func dismantleUIView(_ view: UIControl, coordinator: ()) {
        view.sendActions(for: .touchCancel)
    }
}
