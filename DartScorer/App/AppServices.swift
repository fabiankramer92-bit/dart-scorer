import Foundation
import Observation
import UIKit
import DartDetection

/// Zentrale, lazy initialisierte Dienste (Kamera, Modelle, Pipeline).
@MainActor
@Observable
final class AppServices {
    enum DetectionAvailability: Equatable {
        case notStarted
        case ready
        case unavailable(String)
    }

    private(set) var availability: DetectionAvailability = .notStarted
    @ObservationIgnored private(set) var camera: CameraService?
    @ObservationIgnored private(set) var pipeline: DetectionPipeline?
    @ObservationIgnored private(set) var inference: InferenceEngine?

    /// Einstellungen (persistiert in UserDefaults)
    var autoBookingEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "autoBooking") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoBooking") }
    }

    /// Lädt Modelle und startet die Kamera. Bei fehlenden Modellen bleibt die App im manuellen Modus.
    func startDetection() async {
        if case .ready = availability { camera?.start(); return }
        do {
            let models = try await Task.detached(priority: .userInitiated) { try ModelCatalog() }.value
            let engine = InferenceEngine(models: models)
            var policy = BookingGate.Policy()
            if !autoBookingEnabled {
                // Auto-Buchung aus: jede Erkennung geht in die Korrekturwarteschlange
                policy.thresholdGood = 2
                policy.thresholdAcceptable = 2
            }
            let pipeline = DetectionPipeline(engine: engine, gatePolicy: policy)
            let camera = CameraService()
            try await camera.configure(consumer: pipeline)
            camera.start()
            UIApplication.shared.isIdleTimerDisabled = true   // Display bleibt während des Spiels an
            self.inference = engine
            self.pipeline = pipeline
            self.camera = camera
            availability = .ready
        } catch {
            availability = .unavailable((error as? LocalizedError)?.errorDescription ?? String(describing: error))
        }
    }

    func stopDetection() {
        camera?.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Für den Testmodus: Modelle ohne Kamera laden.
    func loadInferenceOnly() async throws -> InferenceEngine {
        if let inference { return inference }
        let models = try await Task.detached(priority: .userInitiated) { try ModelCatalog() }.value
        let engine = InferenceEngine(models: models)
        inference = engine
        return engine
    }
}
