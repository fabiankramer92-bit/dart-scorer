import Foundation

/// Ergebnis der geometrischen Bewertung eines Punktes auf der Scheibe.
public struct ScoredPoint: Sendable, Hashable, Codable {
    public var point: BoardPoint
    public var segment: Segment
    /// Abstand (mm) zum nächstgelegenen Draht (Ring oder Segmentgrenze).
    /// Kleine Werte = Grenzfall → geringere geometrische Sicherheit.
    public var distanceToNearestWire: Double
    /// Das Segment, das jenseits des nächstgelegenen Drahts läge (für Korrekturvorschläge).
    public var alternativeSegment: Segment

    public var points: Int { segment.points }
}

/// Reine Punkteberechnung: Dartscheiben-Koordinaten → Segment. Keine Kenntnis von Kamera oder Spiel.
public struct ScoreCalculator: Sendable {
    public let geometry: BoardGeometry

    public init(geometry: BoardGeometry = .standard) {
        self.geometry = geometry
    }

    public func segment(at p: BoardPoint) -> Segment {
        segment(radius: p.radius, angle: p.clockwiseAngleFromTop)
    }

    public func score(_ p: BoardPoint) -> ScoredPoint {
        let r = p.radius
        let angle = p.clockwiseAngleFromTop
        let seg = segment(radius: r, angle: angle)

        // Abstand zu Ringdrähten
        var best = Double.infinity
        var bestRadius = r
        for ring in geometry.ringRadii {
            let d = abs(r - ring)
            if d < best { best = d; bestRadius = ring }
        }
        var alternative = segment(radius: bestRadius + (r < bestRadius ? 0.01 : -0.01), angle: angle)

        // Abstand zu Segmentdrähten (nur außerhalb des Bull-Bereichs relevant)
        if r > geometry.outerBullRadius && r <= geometry.doubleOuterRadius {
            for wire in BoardGeometry.wireAngles {
                let delta = Self.angularDifference(angle, wire)
                // Drähte sind Strahlen vom Zentrum, keine Geraden: der gegenüberliegende Draht zählt nicht.
                guard delta < 90 else { continue }
                let d = sin(delta * .pi / 180) * r
                if d < best {
                    best = d
                    let otherSide = wire + (Self.signedAngularDifference(angle, wire) > 0 ? -0.5 : 0.5)
                    alternative = segment(radius: r, angle: otherSide)
                }
            }
        }
        return ScoredPoint(point: p, segment: seg, distanceToNearestWire: best, alternativeSegment: alternative)
    }

    func segment(radius r: Double, angle: Double) -> Segment {
        if r <= geometry.innerBullRadius { return .bull }
        if r <= geometry.outerBullRadius { return .outerBull }
        if r > geometry.doubleOuterRadius { return .miss }

        let number = Self.number(atAngle: angle)
        if r >= geometry.doubleInnerRadius { return .double(number) }
        if r >= geometry.tripleInnerRadius && r <= geometry.tripleOuterRadius { return .triple(number) }
        return .single(number)
    }

    static func number(atAngle angle: Double) -> Int {
        var a = (angle + BoardGeometry.segmentWidthDegrees / 2).truncatingRemainder(dividingBy: 360)
        if a < 0 { a += 360 }
        let idx = Int(a / BoardGeometry.segmentWidthDegrees) % 20
        return BoardGeometry.segmentOrder[idx]
    }

    /// Betrag der Winkeldifferenz in Grad, Bereich [0, 180].
    static func angularDifference(_ a: Double, _ b: Double) -> Double {
        abs(signedAngularDifference(a, b))
    }

    /// Vorzeichenbehaftete Differenz a − b in Grad, Bereich (−180, 180].
    static func signedAngularDifference(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }
}
