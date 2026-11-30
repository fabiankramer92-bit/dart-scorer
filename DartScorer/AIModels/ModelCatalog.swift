import CoreML
import Foundation
import Vision

/// Die drei spezialisierten Core-ML-Modelle. Alle laufen vollständig lokal (Neural Engine bevorzugt).
///
/// | Modell            | Aufgabe                                  | Eingang       | Ausgang                         |
/// |-------------------|------------------------------------------|---------------|---------------------------------|
/// | BoardKeypoints    | 20 Draht/Double-Schnittpunkte + Bull     | 512×512 RGB   | heatmaps [1, 21, 128, 128]      |
/// | DartDetector      | Pfeilspitzen (grob)                      | 512×512 RGB   | heatmaps [1, 1, 128, 128]       |
/// | TipRefiner        | Spitze subpixelgenau im Ausschnitt       | 96×96 RGB     | heatmap  [1, 1, 48, 48]         |
///
/// „Neue vs. bestehende Pfeile“ wird geometrisch (NewDartResolver) und per Bildvergleich gelöst;
/// ein optionales viertes Modell (ChangeClassifier) ist in der Spezifikation beschrieben.
enum ModelKind: String, CaseIterable, Sendable {
    case boardKeypoints = "BoardKeypoints"
    case dartDetector = "DartDetector"
    case tipRefiner = "TipRefiner"

    var inputSize: Int {
        switch self {
        case .boardKeypoints, .dartDetector: 512
        case .tipRefiner: 96
        }
    }

    var outputName: String { self == .tipRefiner ? "heatmap" : "heatmaps" }
}

enum ModelLoadError: Error, LocalizedError {
    case missing(ModelKind)

    var errorDescription: String? {
        switch self {
        case .missing(let k):
            "Das KI-Modell „\(k.rawValue)“ ist nicht im App-Bundle enthalten. "
                + "Bitte mit ML/export_coreml.py erzeugen und unter AIModels/Models/ ablegen. "
                + "Bis dahin steht nur die manuelle Eingabe zur Verfügung."
        }
    }
}

/// Lädt die Modelle einmalig. Thread-sicher durch unveränderliche Felder nach `init`.
final class ModelCatalog: @unchecked Sendable {
    let keypoints: VNCoreMLModel
    let detector: VNCoreMLModel
    let refiner: VNCoreMLModel

    init(bundle: Bundle = .main) throws {
        let config = MLModelConfiguration()
        config.computeUnits = .all          // ANE > GPU > CPU, Core ML wählt
        config.allowLowPrecisionAccumulationOnGPU = true

        func load(_ kind: ModelKind) throws -> VNCoreMLModel {
            // Xcode kompiliert .mlpackage zu .mlmodelc
            guard let url = bundle.url(forResource: kind.rawValue, withExtension: "mlmodelc") else {
                throw ModelLoadError.missing(kind)
            }
            let model = try MLModel(contentsOf: url, configuration: config)
            return try VNCoreMLModel(for: model)
        }
        keypoints = try load(.boardKeypoints)
        detector = try load(.dartDetector)
        refiner = try load(.tipRefiner)
    }
}
