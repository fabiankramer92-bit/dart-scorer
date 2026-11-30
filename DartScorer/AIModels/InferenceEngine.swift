import CoreML
import Foundation
import Vision
import Calibration
import DartDetection

/// Führt die Core-ML-Modelle über Vision aus. Synchron; wird auf der Video-Queue
/// (Live-Betrieb) bzw. auf einem Hintergrund-Task (Testmodus, Standbilder) aufgerufen.
final class InferenceEngine: @unchecked Sendable {
    private let models: ModelCatalog

    struct Thresholds: Sendable {
        var keypoint = 0.30
        var coarseTip = 0.25
        var maxTips = 6
        var refinerCropPixels = 96.0   // Ausschnittgröße im Originalbild
    }
    var thresholds = Thresholds()

    init(models: ModelCatalog) {
        self.models = models
    }

    // MARK: Referenzpunkte

    func detectReferencePoints(handler: VNImageRequestHandler, imageSize: CGSize) throws -> [DetectedReferencePoint] {
        guard let heatmaps = try run(models.keypoints, handler: handler, output: ModelKind.boardKeypoints.outputName) else { return [] }
        let peaks = HeatmapDecoder.peaks(in: heatmaps, inputSize: ModelKind.boardKeypoints.inputSize, threshold: thresholds.keypoint, maxPerChannel: 1)
        let lb = LetterboxTransform(imageWidth: imageSize.width, imageHeight: imageSize.height, inputSize: Double(ModelKind.boardKeypoints.inputSize))
        return peaks.compactMap { p in
            // Kanal 0…19 = Referenzpunkte, Kanal 20 = Bull (nur Plausibilitätsprüfung)
            guard let id = ReferencePointID(p.channel) else { return nil }
            let img = lb.toImage(x: p.x, y: p.y)
            return DetectedReferencePoint(id: id, image: ImagePoint(x: img.x, y: img.y), confidence: p.score)
        }
    }

    // MARK: Pfeilspitzen

    func detectTips(handler: VNImageRequestHandler, imageSize: CGSize) throws -> [TipCandidate] {
        guard let heatmaps = try run(models.detector, handler: handler, output: ModelKind.dartDetector.outputName) else { return [] }
        let peaks = HeatmapDecoder.peaks(in: heatmaps, inputSize: ModelKind.dartDetector.inputSize, threshold: thresholds.coarseTip, maxPerChannel: thresholds.maxTips)
            .filter { $0.channel == 0 }
        let lb = LetterboxTransform(imageWidth: imageSize.width, imageHeight: imageSize.height, inputSize: Double(ModelKind.dartDetector.inputSize))
        let coarse = peaks.map { p -> (ImagePoint, Double) in
            let img = lb.toImage(x: p.x, y: p.y)
            return (ImagePoint(x: img.x, y: img.y), p.score)
        }
        return try refine(coarse, handler: handler, imageSize: imageSize)
    }

    /// Zweite Stufe: je Kandidat ein hochaufgelöster Ausschnitt (Vision `regionOfInterest`).
    private func refine(_ coarse: [(ImagePoint, Double)], handler: VNImageRequestHandler, imageSize: CGSize) throws -> [TipCandidate] {
        guard !coarse.isEmpty else { return [] }
        let W = imageSize.width, H = imageSize.height
        let s = thresholds.refinerCropPixels

        var requests: [(VNCoreMLRequest, CGRect, Double)] = []   // Request, ROI in Pixeln (oben-links), coarse score
        for (p, score) in coarse {
            var roiPx = CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)
            roiPx = roiPx.intersection(CGRect(x: 0, y: 0, width: W, height: H))
            guard roiPx.width > 8, roiPx.height > 8 else { continue }
            let req = VNCoreMLRequest(model: models.refiner)
            req.imageCropAndScaleOption = .scaleFill
            // Vision: normalisiert, Ursprung unten links
            req.regionOfInterest = CGRect(
                x: roiPx.minX / W,
                y: 1 - roiPx.maxY / H,
                width: roiPx.width / W,
                height: roiPx.height / H
            )
            requests.append((req, roiPx, score))
        }
        try handler.perform(requests.map(\.0))

        let n = ModelKind.tipRefiner.inputSize
        return requests.compactMap { req, roi, coarseScore in
            guard let obs = req.results?.first as? VNCoreMLFeatureValueObservation,
                  let arr = obs.featureValue.multiArrayValue,
                  let peak = HeatmapDecoder.peaks(in: arr, inputSize: n, threshold: 0.1, maxPerChannel: 1).first
            else { return nil }
            let sx = roi.width / Double(n), sy = roi.height / Double(n)
            return TipCandidate(
                image: ImagePoint(x: roi.minX + peak.x * sx, y: roi.minY + peak.y * sy),
                confidence: (coarseScore * peak.score).squareRoot(),   // geometrisches Mittel beider Stufen
                sigmaPixels: peak.sigma * max(sx, sy)
            )
        }
    }

    // MARK: Hilfsfunktion

    private func run(_ model: VNCoreMLModel, handler: VNImageRequestHandler, output: String) throws -> MLMultiArray? {
        let req = VNCoreMLRequest(model: model)
        req.imageCropAndScaleOption = .scaleFit   // Letterbox – identisch zum Training
        try handler.perform([req])
        let obs = req.results?.compactMap { $0 as? VNCoreMLFeatureValueObservation } ?? []
        return (obs.first { $0.featureName == output } ?? obs.first)?.featureValue.multiArrayValue
    }
}
