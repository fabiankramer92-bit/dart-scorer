import CoreML
import Foundation

/// Dekodiert Keypoint-Heatmaps (Ausgabe der eigenen Core-ML-Modelle).
///
/// Konvention (identisch zur Trainingspipeline `ML/heatmaps.py`):
///   Heatmap-Index u entspricht der kontinuierlichen Eingabekoordinate x = (u + 0.5) · stride.
struct HeatmapPeak: Sendable, Hashable {
    var channel: Int
    /// Position in Eingabe-Pixeln des Modells (z. B. 0…512).
    var x: Double
    var y: Double
    var score: Double
    /// Geschätzte Standardabweichung (Eingabe-Pixel) aus der Peak-Breite.
    var sigma: Double
}

enum HeatmapDecoder {

    /// - Parameters:
    ///   - array: Form [1, C, H, W] oder [C, H, W]; Float32 oder Float16; Werte bereits Sigmoid-aktiviert.
    ///   - inputSize: Kantenlänge des quadratischen Modelleingangs.
    ///   - maxPerChannel: Anzahl Peaks je Kanal (1 für Referenzpunkte, z. B. 6 für Spitzen).
    static func peaks(
        in array: MLMultiArray,
        inputSize: Int,
        threshold: Double,
        maxPerChannel: Int
    ) -> [HeatmapPeak] {
        let shape = array.shape.map(\.intValue)
        guard shape.count >= 3 else { return [] }
        let c = shape[shape.count - 3], h = shape[shape.count - 2], w = shape[shape.count - 1]
        let stride = Double(inputSize) / Double(w)

        let values = floatValues(array)
        var result: [HeatmapPeak] = []
        for ch in 0..<c {
            let base = ch * h * w
            @inline(__always) func v(_ x: Int, _ y: Int) -> Float {
                guard x >= 0, y >= 0, x < w, y < h else { return 0 }
                return values[base + y * w + x]
            }
            var local: [(Int, Int, Float)] = []
            for y in 0..<h {
                for x in 0..<w {
                    let s = v(x, y)
                    guard Double(s) >= threshold else { continue }
                    // 3×3-Non-Maximum-Suppression
                    var isMax = true
                    for dy in -1...1 where isMax {
                        for dx in -1...1 where !(dx == 0 && dy == 0) {
                            if v(x + dx, y + dy) > s { isMax = false; break }
                        }
                    }
                    if isMax { local.append((x, y, s)) }
                }
            }
            local.sort { $0.2 > $1.2 }
            for (px, py, s) in local.prefix(maxPerChannel) {
                // Subpixel: gewichteter Schwerpunkt im 5×5-Fenster, Breite als Unsicherheitsmaß
                var sw = 0.0, sx = 0.0, sy = 0.0
                for dy in -2...2 {
                    for dx in -2...2 {
                        let wv = Double(v(px + dx, py + dy))
                        sw += wv; sx += wv * Double(dx); sy += wv * Double(dy)
                    }
                }
                let mx = sw > 0 ? sx / sw : 0, my = sw > 0 ? sy / sw : 0
                var varSum = 0.0
                for dy in -2...2 {
                    for dx in -2...2 {
                        let wv = Double(v(px + dx, py + dy))
                        varSum += wv * ((Double(dx) - mx) * (Double(dx) - mx) + (Double(dy) - my) * (Double(dy) - my))
                    }
                }
                let sigmaCells = sw > 0 ? (varSum / sw / 2).squareRoot() : 1
                result.append(HeatmapPeak(
                    channel: ch,
                    x: (Double(px) + mx + 0.5) * stride,
                    y: (Double(py) + my + 0.5) * stride,
                    score: Double(s),
                    sigma: max(0.5, sigmaCells * stride / 2)   // Peak-Breite ≠ Lagefehler; konservativ halbiert
                ))
            }
        }
        return result
    }

    private static func floatValues(_ a: MLMultiArray) -> [Float] {
        let n = a.count
        switch a.dataType {
        case .float32:
            return a.withUnsafeBufferPointer(ofType: Float.self) { Array($0.prefix(n)) }
        case .float16:
            return a.withUnsafeBufferPointer(ofType: Float16.self) { $0.prefix(n).map(Float.init) }
        case .double:
            return a.withUnsafeBufferPointer(ofType: Double.self) { $0.prefix(n).map(Float.init) }
        default:
            return (0..<n).map { a[$0].floatValue }
        }
    }
}

/// Umrechnung zwischen Modelleingang (Letterbox, Vision `.scaleFit`) und Originalbild.
struct LetterboxTransform: Sendable {
    let imageWidth: Double
    let imageHeight: Double
    let inputSize: Double

    var scale: Double { inputSize / max(imageWidth, imageHeight) }
    var offsetX: Double { (inputSize - imageWidth * scale) / 2 }
    var offsetY: Double { (inputSize - imageHeight * scale) / 2 }

    func toImage(x: Double, y: Double) -> (x: Double, y: Double) {
        ((x - offsetX) / scale, (y - offsetY) / scale)
    }
}
