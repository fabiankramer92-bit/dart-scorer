import Foundation

/// Punkt in Kamerakoordinaten (Pixel, Ursprung oben links).
public struct ImagePoint: Sendable, Hashable, Codable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }

    public func distance(to o: ImagePoint) -> Double {
        let dx = x - o.x, dy = y - o.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// 3×3-Matrix (zeilenweise) für projektive Transformationen.
public struct Matrix3: Sendable, Hashable, Codable {
    public var m: [Double]   // 9 Elemente, row-major

    public init(_ m: [Double]) {
        precondition(m.count == 9)
        self.m = m
    }

    public static let identity = Matrix3([1, 0, 0, 0, 1, 0, 0, 0, 1])

    public subscript(r: Int, c: Int) -> Double {
        get { m[r * 3 + c] }
        set { m[r * 3 + c] = newValue }
    }

    public static func * (a: Matrix3, b: Matrix3) -> Matrix3 {
        var out = [Double](repeating: 0, count: 9)
        for r in 0..<3 {
            for c in 0..<3 {
                var s = 0.0
                for k in 0..<3 { s += a[r, k] * b[k, c] }
                out[r * 3 + c] = s
            }
        }
        return Matrix3(out)
    }

    public var determinant: Double {
        m[0] * (m[4] * m[8] - m[5] * m[7])
            - m[1] * (m[3] * m[8] - m[5] * m[6])
            + m[2] * (m[3] * m[7] - m[4] * m[6])
    }

    public var inverse: Matrix3? {
        let det = determinant
        guard abs(det) > 1e-12 else { return nil }
        let inv = 1 / det
        return Matrix3([
            (m[4] * m[8] - m[5] * m[7]) * inv,
            (m[2] * m[7] - m[1] * m[8]) * inv,
            (m[1] * m[5] - m[2] * m[4]) * inv,
            (m[5] * m[6] - m[3] * m[8]) * inv,
            (m[0] * m[8] - m[2] * m[6]) * inv,
            (m[2] * m[3] - m[0] * m[5]) * inv,
            (m[3] * m[7] - m[4] * m[6]) * inv,
            (m[1] * m[6] - m[0] * m[7]) * inv,
            (m[0] * m[4] - m[1] * m[3]) * inv,
        ])
    }

    /// Wendet die Matrix auf (x, y, 1) an. Gibt nil zurück, wenn der Punkt auf die Fernlinie fällt.
    public func apply(x: Double, y: Double) -> (x: Double, y: Double)? {
        let w = m[6] * x + m[7] * y + m[8]
        guard abs(w) > 1e-12 else { return nil }
        return ((m[0] * x + m[1] * y + m[2]) / w, (m[3] * x + m[4] * y + m[5]) / w)
    }
}

/// Homographie-Schätzung per normalisierter DLT (Hartley) und optional RANSAC.
/// Reine Swift-Implementierung; auf iOS kann alternativ `OpenCVHomographySolver` verwendet werden.
public enum Homography {

    public enum EstimationError: Error, Sendable, Equatable {
        case notEnoughPoints
        case degenerateConfiguration
    }

    /// Schätzt H mit `dst ≈ H · src` aus mindestens 4 Korrespondenzen (Least Squares, h33 = 1).
    public static func estimate(src: [(Double, Double)], dst: [(Double, Double)]) throws -> Matrix3 {
        guard src.count == dst.count, src.count >= 4 else { throw EstimationError.notEnoughPoints }

        let (ns, ts) = normalize(src)
        let (nd, td) = normalize(dst)

        // A · h = b mit 8 Unbekannten; Normalengleichungen (AᵀA) h = Aᵀb
        var ata = [Double](repeating: 0, count: 64)
        var atb = [Double](repeating: 0, count: 8)
        for i in 0..<ns.count {
            let (x, y) = ns[i]
            let (u, v) = nd[i]
            let rows: [([Double], Double)] = [
                ([x, y, 1, 0, 0, 0, -u * x, -u * y], u),
                ([0, 0, 0, x, y, 1, -v * x, -v * y], v),
            ]
            for (a, b) in rows {
                for r in 0..<8 {
                    atb[r] += a[r] * b
                    for c in 0..<8 { ata[r * 8 + c] += a[r] * a[c] }
                }
            }
        }
        guard let h = solve(ata, atb, n: 8) else { throw EstimationError.degenerateConfiguration }
        let hn = Matrix3(h + [1])
        guard let tdInv = td.inverse else { throw EstimationError.degenerateConfiguration }
        var result = tdInv * hn * ts
        let s = result[2, 2]
        guard abs(s) > 1e-12 else { throw EstimationError.degenerateConfiguration }
        result.m = result.m.map { $0 / s }
        guard abs(result.determinant) > 1e-12 else { throw EstimationError.degenerateConfiguration }
        return result
    }

    /// RANSAC über minimale 4er-Stichproben, danach Least-Squares-Neuschätzung auf allen Inliern.
    /// Deterministisch (Seed), damit Tests reproduzierbar sind.
    public static func estimateRobust(
        src: [(Double, Double)],
        dst: [(Double, Double)],
        inlierThreshold: Double,
        iterations: Int = 200,
        seed: UInt64 = 0x5EED
    ) throws -> (h: Matrix3, inliers: [Int]) {
        guard src.count == dst.count, src.count >= 4 else { throw EstimationError.notEnoughPoints }
        if src.count == 4 {
            return (try estimate(src: src, dst: dst), Array(0..<4))
        }
        var rng = SplitMix64(seed: seed)
        var bestInliers: [Int] = []
        for _ in 0..<iterations {
            var sample = Set<Int>()
            while sample.count < 4 { sample.insert(Int(rng.next() % UInt64(src.count))) }
            let idx = Array(sample)
            guard let h = try? estimate(src: idx.map { src[$0] }, dst: idx.map { dst[$0] }) else { continue }
            let inliers = (0..<src.count).filter { i in
                guard let p = h.apply(x: src[i].0, y: src[i].1) else { return false }
                let dx = p.x - dst[i].0, dy = p.y - dst[i].1
                return (dx * dx + dy * dy).squareRoot() <= inlierThreshold
            }
            if inliers.count > bestInliers.count { bestInliers = inliers }
            if bestInliers.count == src.count { break }
        }
        guard bestInliers.count >= 4 else { throw EstimationError.degenerateConfiguration }
        let h = try estimate(src: bestInliers.map { src[$0] }, dst: bestInliers.map { dst[$0] })
        return (h, bestInliers)
    }

    // MARK: - Hilfsfunktionen

    /// Hartley-Normalisierung: Schwerpunkt auf 0, mittlerer Abstand √2.
    static func normalize(_ pts: [(Double, Double)]) -> ([(Double, Double)], Matrix3) {
        let n = Double(pts.count)
        let cx = pts.reduce(0) { $0 + $1.0 } / n
        let cy = pts.reduce(0) { $0 + $1.1 } / n
        let meanDist = pts.reduce(0) { $0 + (($1.0 - cx) * ($1.0 - cx) + ($1.1 - cy) * ($1.1 - cy)).squareRoot() } / n
        let s = meanDist > 1e-12 ? 2.0.squareRoot() / meanDist : 1
        let t = Matrix3([s, 0, -s * cx, 0, s, -s * cy, 0, 0, 1])
        return (pts.map { (($0.0 - cx) * s, ($0.1 - cy) * s) }, t)
    }

    /// Gauß-Elimination mit Spaltenpivotisierung.
    static func solve(_ aIn: [Double], _ bIn: [Double], n: Int) -> [Double]? {
        var a = aIn, b = bIn
        for col in 0..<n {
            var pivot = col
            for r in (col + 1)..<n where abs(a[r * n + col]) > abs(a[pivot * n + col]) { pivot = r }
            guard abs(a[pivot * n + col]) > 1e-12 else { return nil }
            if pivot != col {
                for c in 0..<n { a.swapAt(col * n + c, pivot * n + c) }
                b.swapAt(col, pivot)
            }
            for r in (col + 1)..<n {
                let f = a[r * n + col] / a[col * n + col]
                if f == 0 { continue }
                for c in col..<n { a[r * n + c] -= f * a[col * n + c] }
                b[r] -= f * b[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for r in stride(from: n - 1, through: 0, by: -1) {
            var s = b[r]
            for c in (r + 1)..<n { s -= a[r * n + c] * x[c] }
            x[r] = s / a[r * n + r]
        }
        return x
    }
}

/// Kleiner deterministischer Zufallsgenerator (für RANSAC).
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
