import CoreVideo
import Foundation
import Vision
import Calibration
import DartDetection
import DartScoring

/// Ereignisse der Erkennung an die Spiellogik. Alle Sendable – PixelBuffer verlassen die Video-Queue nie.
enum DetectionEvent: Sendable {
    case calibration(CalibrationStatus)
    /// Gate-Entscheidungen für neu erkannte Pfeile (in Wurfreihenfolge).
    case decisions([BookingGate.Decision])
    case boardCleared
    case cameraMoved
    case unavailable(String)
    case performance(PerformanceSample)
}

struct CalibrationStatus: Sendable {
    var calibration: BoardCalibration?
    var quality: CalibrationQuality?
    var referencePoints: [DetectedReferencePoint]
    var isStable: Bool
}

struct PerformanceSample: Sendable {
    var inferenceMilliseconds: Double
    var phase: String
    var thermal: AdaptiveRateController.ThermalLevel
}

/// Verbindet Kamera → Bildvergleich → (bei Bedarf) KI → Kalibrierung → Pfeilerkennung → Buchungs-Gate.
///
/// Läuft vollständig synchron auf der Video-Queue der Kamera. Zustand wird nur dort verändert
/// (deshalb `@unchecked Sendable`). Ergebnisse gehen per `AsyncStream` an den MainActor.
final class DetectionPipeline: FrameConsumer, @unchecked Sendable {

    let events: AsyncStream<DetectionEvent>
    private let continuation: AsyncStream<DetectionEvent>.Continuation

    private let engine: InferenceEngine
    private let refiner: GeometryRefiner
    private let motion = MotionDetector()
    private var rate = AdaptiveRateController()
    private var stabilizer = CalibrationStabilizer()
    private var resolver = NewDartResolver()
    private let gate: BookingGate

    private var calibration: BoardCalibration?
    private var quality: CalibrationQuality?
    private var lastThermalCheck: TimeInterval = 0
    private var paused = false
    private let lock = NSLock()

    init(engine: InferenceEngine, gatePolicy: BookingGate.Policy = .init(), refiner: GeometryRefiner = GeometryRefinerFactory.make()) {
        self.engine = engine
        self.refiner = refiner
        self.gate = BookingGate(policy: gatePolicy)
        (events, continuation) = AsyncStream.makeStream(of: DetectionEvent.self, bufferingPolicy: .bufferingNewest(32))
    }

    // MARK: Steuerung (von außen, thread-sicher)

    private var pendingCommands: [Command] = []
    private enum Command { case resetVisit, recalibrate, pause(Bool) }

    func resetVisit() { enqueue(.resetVisit) }
    func recalibrate() { enqueue(.recalibrate) }
    func setPaused(_ p: Bool) { enqueue(.pause(p)) }

    private func enqueue(_ c: Command) {
        lock.lock(); pendingCommands.append(c); lock.unlock()
    }

    private func drainCommands() {
        lock.lock(); let cmds = pendingCommands; pendingCommands.removeAll(); lock.unlock()
        for c in cmds {
            switch c {
            case .resetVisit: resolver.reset()
            case .recalibrate:
                stabilizer.reset(); calibration = nil; quality = nil; motion.reset()
            case .pause(let p): paused = p
            }
        }
    }

    // MARK: FrameConsumer (Video-Queue)

    func consume(pixelBuffer: CVPixelBuffer, time: TimeInterval) {
        drainCommands()
        guard !paused else { return }
        updateThermal(time)
        guard rate.shouldExamineFrame(at: time) else { return }

        let motionScore = motion.measure(pixelBuffer)
        var action = rate.didMeasureMotion(motionScore, at: time)
        if calibration == nil, motionScore < rate.config.motionThreshold { action = .runRecalibration }

        switch action {
        case .none:
            return
        case .runRecalibration:
            runCalibration(pixelBuffer, time: time)
        case .runInference:
            // Nach jedem Wurf auch die Kalibrierung prüfen (Kamera könnte angestoßen worden sein)
            runCalibration(pixelBuffer, time: time)
            runDartDetection(pixelBuffer)
            motion.markStable()
        }
    }

    private func handler(for buffer: CVPixelBuffer) -> VNImageRequestHandler {
        VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:])
    }

    private func size(of buffer: CVPixelBuffer) -> CGSize {
        CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
    }

    private func runCalibration(_ buffer: CVPixelBuffer, time: TimeInterval) {
        let start = CFAbsoluteTimeGetCurrent()
        let imageSize = size(of: buffer)
        do {
            var points = try engine.detectReferencePoints(handler: handler(for: buffer), imageSize: imageSize)
            points = refiner.refine(points, in: buffer)
            let cal = try Calibrator.calibrate(points: points, imageSize: ImagePoint(x: imageSize.width, y: imageSize.height))
            rate.didCalibrate(at: time)

            if stabilizer.cameraMoved(cal) {
                stabilizer.reset()
                resolver.reset()
                calibration = nil
                continuation.yield(.cameraMoved)
            }
            stabilizer.add(cal)
            if let stable = stabilizer.stable {
                calibration = stable
                quality = CalibrationQualityAssessor.assess(stable)
            }
            continuation.yield(.calibration(CalibrationStatus(
                calibration: calibration,
                quality: quality ?? CalibrationQualityAssessor.assess(cal),
                referencePoints: points,
                isStable: stabilizer.stable != nil
            )))
        } catch {
            continuation.yield(.calibration(CalibrationStatus(calibration: nil, quality: nil, referencePoints: [], isStable: false)))
        }
        report(start)
    }

    private func runDartDetection(_ buffer: CVPixelBuffer) {
        guard let cal = calibration, let q = quality else { return }
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let tips = try engine.detectTips(handler: handler(for: buffer), imageSize: size(of: buffer))
            let scorer = DetectionScorer(calibration: cal, calibrationErrorMM: max(0.3, q.reprojectionErrorMM))
            let detections = tips.compactMap(scorer.evaluate)
                // Spitzen weit außerhalb der Scheibe sind fast immer Fehldetektionen (z. B. Hand, Schatten)
                .filter { $0.boardPoint.radius < cal.geometry.doubleOuterRadius + 40 }
            switch resolver.process(detections) {
            case .newDarts(let new):
                let decisions = new.map { gate.decide($0, calibration: q.verdict) }
                continuation.yield(.decisions(decisions))
            case .boardCleared:
                continuation.yield(.boardCleared)
            case .noChange:
                break
            }
        } catch {
            continuation.yield(.unavailable(error.localizedDescription))
        }
        report(start)
    }

    private func report(_ start: CFAbsoluteTime) {
        continuation.yield(.performance(PerformanceSample(
            inferenceMilliseconds: (CFAbsoluteTimeGetCurrent() - start) * 1000,
            phase: rate.phase.rawValue,
            thermal: rate.thermal
        )))
    }

    private func updateThermal(_ time: TimeInterval) {
        guard time - lastThermalCheck > 5 else { return }
        lastThermalCheck = time
        let level: AdaptiveRateController.ThermalLevel = switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .serious
        }
        rate.updateThermal(level)
        if level == .critical {
            continuation.yield(.unavailable("Gerät ist zu warm – automatische Erkennung pausiert. Bitte manuell eintragen."))
        }
    }
}
