import Foundation

/// Punkt in standardisierten Dartscheiben-Koordinaten.
/// Einheit: Millimeter. Ursprung: Bull-Mittelpunkt. +x nach rechts, +y nach oben (Richtung 20).
public struct BoardPoint: Sendable, Hashable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public var radius: Double { (x * x + y * y).squareRoot() }

    /// Winkel in Grad, im Uhrzeigersinn ab der 12-Uhr-Position (Mitte der 20), Bereich [0, 360).
    public var clockwiseAngleFromTop: Double {
        var deg = atan2(x, y) * 180 / .pi
        if deg < 0 { deg += 360 }
        return deg
    }

    public func distance(to other: BoardPoint) -> Double {
        let dx = x - other.x, dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Punkt aus Polarkoordinaten (Winkel im Uhrzeigersinn ab oben, Grad).
    public static func polar(radius: Double, clockwiseAngleFromTop deg: Double) -> BoardPoint {
        let rad = deg * .pi / 180
        return BoardPoint(x: radius * sin(rad), y: radius * cos(rad))
    }
}

/// Abmessungen einer Steeldart-Scheibe nach WDF/PDC-Regelwerk (Innenkante Draht, mm).
public struct BoardGeometry: Sendable, Hashable, Codable {
    public var innerBullRadius: Double
    public var outerBullRadius: Double
    public var tripleInnerRadius: Double
    public var tripleOuterRadius: Double
    public var doubleInnerRadius: Double
    public var doubleOuterRadius: Double

    public init(
        innerBullRadius: Double,
        outerBullRadius: Double,
        tripleInnerRadius: Double,
        tripleOuterRadius: Double,
        doubleInnerRadius: Double,
        doubleOuterRadius: Double
    ) {
        self.innerBullRadius = innerBullRadius
        self.outerBullRadius = outerBullRadius
        self.tripleInnerRadius = tripleInnerRadius
        self.tripleOuterRadius = tripleOuterRadius
        self.doubleInnerRadius = doubleInnerRadius
        self.doubleOuterRadius = doubleOuterRadius
    }

    /// Standardmaße (Bull Ø 12,7 mm, Single-Bull Ø 31,8 mm, Triple 99–107 mm, Double 162–170 mm).
    public static let standard = BoardGeometry(
        innerBullRadius: 6.35,
        outerBullRadius: 15.9,
        tripleInnerRadius: 99.0,
        tripleOuterRadius: 107.0,
        doubleInnerRadius: 162.0,
        doubleOuterRadius: 170.0
    )

    /// Segmentwerte im Uhrzeigersinn, beginnend bei 12 Uhr.
    public static let segmentOrder: [Int] = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5]

    public static let segmentWidthDegrees: Double = 18

    /// Winkel (im Uhrzeigersinn ab oben) der Segmentmitte eines Zahlenfelds.
    public static func centerAngle(of number: Int) -> Double? {
        guard let idx = segmentOrder.firstIndex(of: number) else { return nil }
        return Double(idx) * segmentWidthDegrees
    }

    /// Winkel der 20 Segmentdrähte. Draht `i` liegt zwischen `segmentOrder[i-1]` und `segmentOrder[i]`.
    public static var wireAngles: [Double] {
        (0..<20).map { Double($0) * segmentWidthDegrees - segmentWidthDegrees / 2 }
    }

    /// Alle Ringradien (Drahtpositionen), aufsteigend.
    public var ringRadii: [Double] {
        [innerBullRadius, outerBullRadius, tripleInnerRadius, tripleOuterRadius, doubleInnerRadius, doubleOuterRadius]
    }
}
