import Foundation

/// Steuert die Verarbeitungsfrequenz, um Dauerlast zu vermeiden.
///
/// Zustände:
/// - `idle`:     keine Bewegung → nur günstiger Bildvergleich mit niedriger Rate, KEINE Inferenz.
/// - `motion`:   Bewegung (Wurf/Hand im Bild) → Bildvergleich mit höherer Rate, KEINE Inferenz.
/// - `settling`: Bewegung vorbei → warten, bis das Bild N Frames stabil ist.
/// - `infer`:    genau EINE Inferenz auf dem stabilen Frame, danach zurück zu `idle`.
///
/// Zusätzlich wird bei thermischer Last die Rate reduziert.
public struct AdaptiveRateController: Sendable {

    public enum Phase: String, Sendable, Equatable {
        case idle, motion, settling
    }

    public enum ThermalLevel: Int, Sendable, Comparable {
        case nominal, fair, serious, critical
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Config: Sendable, Equatable {
        public var idleCheckInterval: TimeInterval = 1.0 / 5      // 5 Hz Bildvergleich im Leerlauf
        public var motionCheckInterval: TimeInterval = 1.0 / 15   // 15 Hz während Bewegung
        public var motionThreshold: Double = 0.012                // Anteil geänderter Pixel
        public var stableFramesRequired: Int = 3
        public var periodicRecalibrationInterval: TimeInterval = 20
        public init() {}
    }

    public private(set) var phase: Phase = .idle
    public private(set) var thermal: ThermalLevel = .nominal
    public let config: Config
    private var stableCount = 0
    private var lastCheck: TimeInterval = -.infinity
    private var lastCalibration: TimeInterval = -.infinity

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func updateThermal(_ level: ThermalLevel) { thermal = level }

    private var thermalFactor: Double {
        switch thermal {
        case .nominal: 1
        case .fair: 1.5
        case .serious: 3
        case .critical: 6
        }
    }

    /// Soll dieser Frame überhaupt angeschaut werden? (Frames dazwischen werden sofort verworfen.)
    public mutating func shouldExamineFrame(at time: TimeInterval) -> Bool {
        let base = phase == .idle ? config.idleCheckInterval : config.motionCheckInterval
        guard time - lastCheck >= base * thermalFactor else { return false }
        lastCheck = time
        return true
    }

    public enum Action: Sendable, Equatable {
        case none
        case runInference
        case runRecalibration
    }

    /// Nach dem Bildvergleich aufrufen. `motionScore` = Anteil veränderter Pixel ggü. Referenzframe.
    public mutating func didMeasureMotion(_ motionScore: Double, at time: TimeInterval) -> Action {
        if thermal == .critical { return .none }   // Schutz: nur noch manuelle Eingabe
        let moving = motionScore >= config.motionThreshold
        switch phase {
        case .idle:
            if moving {
                phase = .motion
                stableCount = 0
            } else if time - lastCalibration >= config.periodicRecalibrationInterval {
                lastCalibration = time
                return .runRecalibration
            }
        case .motion:
            if !moving { phase = .settling; stableCount = 1 }
        case .settling:
            if moving {
                phase = .motion
                stableCount = 0
            } else {
                stableCount += 1
                if stableCount >= config.stableFramesRequired {
                    phase = .idle
                    stableCount = 0
                    return .runInference
                }
            }
        }
        return .none
    }

    /// Nach erfolgreicher (Neu-)Kalibrierung aufrufen.
    public mutating func didCalibrate(at time: TimeInterval) { lastCalibration = time }
}
