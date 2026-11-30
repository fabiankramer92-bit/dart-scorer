import AVFoundation
import Foundation

/// Kontinuierlicher Kamerazugriff über `AVCaptureVideoDataOutput`.
///
/// Designentscheidungen:
/// - 420f (YpCbCr Full Range): Luma-Ebene direkt für den Bildvergleich nutzbar, Vision akzeptiert das Format.
/// - `alwaysDiscardsLateVideoFrames = true`: Solange eine Inferenz läuft, werden neue Frames verworfen.
///   Das begrenzt Last und Speicher automatisch (kein Rückstau).
/// - Alle Frames werden synchron auf `videoQueue` an den `FrameConsumer` übergeben. PixelBuffer verlassen
///   diese Queue nie (Swift-6-Concurrency: keine nicht-Sendable-Typen über Actor-Grenzen).
/// - 1080p statt 4K: genügt für ±1 mm bei normal großer Scheibe im Bild, spart Akku/Wärme.
final class CameraService: NSObject, @unchecked Sendable {

    enum CameraError: Error {
        case notAuthorized
        case noCamera
        case configurationFailed
    }

    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "camera.session")
    let videoQueue = DispatchQueue(label: "camera.video", qos: .userInitiated)
    private var device: AVCaptureDevice?
    private var consumer: FrameConsumer?

    static func requestAuthorization() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func configure(consumer: FrameConsumer) async throws {
        guard await Self.requestAuthorization() else { throw CameraError.notAuthorized }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            sessionQueue.async {
                do {
                    try self.configureSession(consumer: consumer)
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private func configureSession(consumer: FrameConsumer) throws {
        self.consumer = consumer
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .hd1920x1080

        // Weitwinkel bevorzugt; Ultraweitwinkel nur, wenn der Nutzer sehr nah steht (nicht automatisch).
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraError.noCamera
        }
        self.device = device
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.configurationFailed }
        session.addInput(input)

        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(output) else { throw CameraError.configurationFailed }
        session.addOutput(output)

        try device.lockForConfiguration()
        // 30 fps maximal; die eigentliche Verarbeitungsrate regelt AdaptiveRateController.
        device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isLowLightBoostSupported { device.automaticallyEnablesLowLightBoostWhenAvailable = true }
        device.unlockForConfiguration()
    }

    func start() {
        sessionQueue.async { if !self.session.isRunning { self.session.startRunning() } }
    }

    func stop() {
        sessionQueue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    /// Fixiert Fokus/Belichtung, sobald kalibriert wurde – verhindert Pumpen, das der Bildvergleich als Bewegung sähe.
    func lockFocusAndExposure() {
        sessionQueue.async {
            guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }
            if d.isFocusModeSupported(.locked) { d.focusMode = .locked }
            if d.isExposureModeSupported(.locked) { d.exposureMode = .locked }
            if d.isWhiteBalanceModeSupported(.locked) { d.whiteBalanceMode = .locked }
            d.unlockForConfiguration()
        }
    }

    func unlockFocusAndExposure() {
        sessionQueue.async {
            guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }
            if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
            if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { d.whiteBalanceMode = .continuousAutoWhiteBalance }
            d.unlockForConfiguration()
        }
    }
}

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        consumer?.consume(pixelBuffer: buffer, time: time)
    }
}

/// Empfängt Frames synchron auf der Video-Queue.
protocol FrameConsumer: AnyObject, Sendable {
    func consume(pixelBuffer: CVPixelBuffer, time: TimeInterval)
}
