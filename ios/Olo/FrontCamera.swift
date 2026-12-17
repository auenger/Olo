import AVFoundation
import Vision

// Session configuration, start/stop and synchronous Vision work share one serial queue.
final class FrontCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "Olo.frontCamera", qos: .userInitiated)
    private var session: AVCaptureSession?
    private var direction = Landscape.left
    private var epoch = 0
    private weak var currentOutput: AVCaptureVideoDataOutput?
    private var observers: [NSObjectProtocol] = []
    private var lastFrame = 0.0
    private var interval = TrackingInterval.balanced.seconds
    private weak var device: AVCaptureDevice?

    func setInterval(_ value: Double) {
        queue.async {
            self.interval = value
            self.limitCaptureRate()
        }
    }

    private func limitCaptureRate() {
        guard let device, let range = device.activeFormat.videoSupportedFrameRateRanges
            .min(by: { $0.minFrameRate < $1.minFrameRate }),
              (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        let fps = min(range.maxFrameRate, max(range.minFrameRate, min(10, 2 / interval)))
        let duration = CMTime(seconds: 1 / fps, preferredTimescale: 60000)
        let bounded = CMTimeMinimum(range.maxFrameDuration, CMTimeMaximum(range.minFrameDuration, duration))
        device.activeVideoMinFrameDuration = range.minFrameDuration
        device.activeVideoMaxFrameDuration = bounded
        device.activeVideoMinFrameDuration = bounded
    }
    private var deliver: ((Result<[CGRect], InputHealth.Failure>, Double, Int) -> Void)?

    func start(_ direction: Landscape, epoch: Int, result: @escaping (Result<[CGRect], InputHealth.Failure>, Double, Int) -> Void) {
        queue.async {
            self.direction = direction
            self.epoch = epoch
            self.lastFrame = 0
            self.deliver = result
            let session = AVCaptureSession()
            session.automaticallyConfiguresApplicationAudioSession = false
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                return self.fail()
            }
            session.addInput(input)
            if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
            guard session.canAddOutput(output) else { return self.fail() }
            session.addOutput(output)
            guard let connection = output.connection(with: .video),
                  connection.isVideoMirroringSupported, connection.isVideoRotationAngleSupported(0) else {
                return self.fail()
            }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
            connection.videoRotationAngle = 0
            output.setSampleBufferDelegate(self, queue: self.queue)
            self.device = device
            self.limitCaptureRate()
            self.currentOutput = output
            self.session = session
            let events = [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification]
            self.observers = events.map { [weak self] name in
                NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self, weak session] _ in
                    guard let self else { return }
                    self.queue.async { [weak session] in
                        guard let session, self.session === session else { return }
                        self.fail(name == AVCaptureSession.wasInterruptedNotification ? .interruption : .runtime)
                    }
                }
            }
            session.startRunning()
            if !session.isRunning { self.fail() }
        }
    }

    func rotate(_ direction: Landscape, epoch: Int) {
        queue.async {
            self.direction = direction
            self.epoch = epoch
        }
    }

    func stop() {
        queue.async {
            self.deliver = nil
            self.observers.forEach { NotificationCenter.default.removeObserver($0) }
            self.observers = []
            self.currentOutput?.setSampleBufferDelegate(nil, queue: nil)
            self.device = nil
            self.currentOutput = nil
            self.session?.stopRunning()
            self.session = nil
        }
    }

    private func fail(_ reason: InputHealth.Failure = .setup) {
        deliver?(.failure(reason), 0, epoch)
        deliver = nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        // Map capture PTS into uptime, so an old queued frame cannot be
        // relabelled with the current rotation just because Vision was busy.
        guard let clock = session?.synchronizationClock else { return }
        let age = CMTimeSubtract(CMClockGetTime(clock), CMSampleBufferGetPresentationTimeStamp(sampleBuffer)).seconds
        guard age.isFinite, age < 0.65 else { return }
        let now = ProcessInfo.processInfo.systemUptime - max(0, age)
        guard output === currentOutput, now - lastFrame >= interval - 0.002, let deliver,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = now
        autoreleasepool {
            let request = VNDetectFaceRectanglesRequest()
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: direction.orientation())
            do {
                try handler.perform([request])
                deliver(.success(request.results?.map(\.boundingBox) ?? []), now, epoch)
            } catch {
                fail(.vision)
            }
        }
    }
}
