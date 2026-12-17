import AVFoundation

enum VoicePCM {
    static func encode(_ samples: [Float], rate: Double) -> Data? {
        guard rate > 0, samples.count >= Int(rate / 5), samples.count <= Int(rate * 15),
              let source = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: source, to: target),
              let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(samples.count)),
              let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 240000) else { return nil }
        input.frameLength = input.frameCapacity
        input.floatChannelData![0].update(from: samples, count: samples.count)
        var supplied = false
        let status = converter.convert(to: output, error: nil) { _, state in
            if supplied { state.pointee = .endOfStream; return nil }
            supplied = true
            state.pointee = .haveData
            return input
        }
        guard status != .error, output.frameLength > 0 else { return nil }
        return Data(bytes: output.int16ChannelData![0], count: Int(output.frameLength) * 2)
    }
}
