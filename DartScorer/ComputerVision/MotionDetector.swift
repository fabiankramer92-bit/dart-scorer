import CoreVideo
import Foundation

/// Günstiger Bildvergleich auf der Luma-Ebene (420f).
///
/// Das Bild wird auf ein grobes Raster (Standard 80×45) blockweise gemittelt und mit dem vorherigen
/// untersuchten Frame verglichen. Kosten: < 1 ms auf aktuellen iPhones, keine Allokationen pro Frame.
/// Ergebnis: Anteil der Rasterzellen mit Helligkeitsänderung > `cellThreshold`.
final class MotionDetector {
    let gridWidth: Int
    let gridHeight: Int
    let cellThreshold: Int
    private var previous: [UInt8]
    private var current: [UInt8]
    private var hasPrevious = false
    /// Raster des letzten STABILEN Frames (vor dem Wurf). Differenz dazu ergibt eine Region-of-Interest.
    private(set) var stableReference: [UInt8]?

    init(gridWidth: Int = 80, gridHeight: Int = 45, cellThreshold: Int = 14) {
        self.gridWidth = gridWidth
        self.gridHeight = gridHeight
        self.cellThreshold = cellThreshold
        previous = [UInt8](repeating: 0, count: gridWidth * gridHeight)
        current = previous
    }

    /// Liefert den Bewegungsanteil [0, 1] gegenüber dem vorherigen Aufruf.
    func measure(_ buffer: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPlaneCount(buffer) >= 1,
              let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return 1 }
        let w = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let h = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let luma = base.assumingMemoryBound(to: UInt8.self)

        let cellW = max(1, w / gridWidth), cellH = max(1, h / gridHeight)
        // Je Zelle 4×4 Stichproben statt aller Pixel – ausreichend für Bewegungserkennung
        let sx = max(1, cellW / 4), sy = max(1, cellH / 4)
        for gy in 0..<gridHeight {
            for gx in 0..<gridWidth {
                var sum = 0, n = 0
                var y = gy * cellH
                while y < min(h, (gy + 1) * cellH) {
                    var x = gx * cellW
                    let row = luma + y * stride
                    while x < min(w, (gx + 1) * cellW) {
                        sum += Int(row[x]); n += 1
                        x += sx
                    }
                    y += sy
                }
                current[gy * gridWidth + gx] = UInt8(n > 0 ? sum / n : 0)
            }
        }
        defer {
            swap(&previous, &current)
            hasPrevious = true
        }
        guard hasPrevious else { return 1 }
        var changed = 0
        for i in 0..<current.count where abs(Int(current[i]) - Int(previous[i])) > cellThreshold {
            changed += 1
        }
        return Double(changed) / Double(current.count)
    }

    /// Nach einer Inferenz auf einem stabilen Frame aufrufen.
    func markStable() {
        stableReference = previous
    }

    func reset() {
        hasPrevious = false
        stableReference = nil
    }
}
