import CoreVideo
import Foundation
import Calibration

/// Abstraktion über die geometrische Verfeinerung. Standard: reine Swift-Implementierung (Core-Paket).
/// Mit OpenCV: Subpixel-Verfeinerung der Referenzpunkte + MAGSAC-Homographie.
protocol GeometryRefiner: Sendable {
    func refine(_ points: [DetectedReferencePoint], in buffer: CVPixelBuffer) -> [DetectedReferencePoint]
}

struct PassthroughRefiner: GeometryRefiner {
    func refine(_ points: [DetectedReferencePoint], in buffer: CVPixelBuffer) -> [DetectedReferencePoint] { points }
}

#if OPENCV
struct OpenCVRefiner: GeometryRefiner {
    func refine(_ points: [DetectedReferencePoint], in buffer: CVPixelBuffer) -> [DetectedReferencePoint] {
        let flat = points.flatMap { [NSNumber(value: $0.image.x), NSNumber(value: $0.image.y)] }
        let refined = OpenCVBridge.refineCorners(flat, pixelBuffer: buffer, windowSize: 7)
        guard refined.count == flat.count else { return points }
        return points.enumerated().map { i, p in
            var q = p
            let nx = refined[2 * i].doubleValue, ny = refined[2 * i + 1].doubleValue
            // Nur übernehmen, wenn die Verfeinerung nahe bleibt (Schutz vor Sprüngen auf falsche Kanten)
            if hypot(nx - p.image.x, ny - p.image.y) < 6 { q.image = ImagePoint(x: nx, y: ny) }
            return q
        }
    }
}
#endif

enum GeometryRefinerFactory {
    static func make() -> GeometryRefiner {
        #if OPENCV
        OpenCVRefiner()
        #else
        PassthroughRefiner()
        #endif
    }
}
