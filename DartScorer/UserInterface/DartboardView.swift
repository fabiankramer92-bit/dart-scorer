import SwiftUI
import DartScoring

/// Gezeichnete Dartscheibe (maßstabsgetreu). Antippen liefert Scheibenkoordinaten + Segment.
/// Wird für manuelle Eingabe, Korrekturen und Markierungen im Testmodus verwendet.
struct DartboardView: View {
    var highlights: [Highlight] = []
    var onTap: ((BoardPoint, Segment) -> Void)?

    struct Highlight: Identifiable {
        let id = UUID()
        let point: BoardPoint
        let color: Color
    }

    private let geometry = BoardGeometry.standard
    private let calc = ScoreCalculator()
    /// Sichtbarer Radius in mm (inkl. Zahlenring)
    private let viewRadius = 200.0

    init(highlights: [Highlight] = [], onTap: ((BoardPoint, Segment) -> Void)? = nil) {
        self.highlights = highlights
        self.onTap = onTap
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let scale = size / 2 / viewRadius
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            Canvas { ctx, _ in
                drawBoard(ctx, center: center, scale: scale)
                for h in highlights {
                    let p = toView(h.point, center: center, scale: scale)
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(h.color), lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                let bp = BoardPoint(x: (value.location.x - center.x) / scale, y: -(value.location.y - center.y) / scale)
                onTap?(bp, calc.segment(at: bp))
            })
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func toView(_ p: BoardPoint, center: CGPoint, scale: Double) -> CGPoint {
        CGPoint(x: center.x + p.x * scale, y: center.y - p.y * scale)
    }

    private func drawBoard(_ ctx: GraphicsContext, center: CGPoint, scale: Double) {
        ctx.fill(Path(ellipseIn: rect(center, viewRadius * scale)), with: .color(.black))
        let rings: [(Double, Double, Bool)] = [   // innen, außen, istMultiplikatorRing
            (geometry.outerBullRadius, geometry.tripleInnerRadius, false),
            (geometry.tripleInnerRadius, geometry.tripleOuterRadius, true),
            (geometry.tripleOuterRadius, geometry.doubleInnerRadius, false),
            (geometry.doubleInnerRadius, geometry.doubleOuterRadius, true),
        ]
        for (i, number) in BoardGeometry.segmentOrder.enumerated() {
            let startDeg = Double(i) * 18 - 9
            let even = i % 2 == 0
            for (rIn, rOut, multi) in rings {
                let color: Color = multi ? (even ? .red : .green) : (even ? .black : Color(white: 0.92))
                ctx.fill(sector(center, rIn * scale, rOut * scale, startDeg, startDeg + 18), with: .color(color))
            }
            let label = BoardPoint.polar(radius: 185, clockwiseAngleFromTop: Double(i) * 18)
            ctx.draw(Text("\(number)").font(.system(size: max(9, 14 * scale), weight: .bold)).foregroundStyle(.white),
                     at: toView(label, center: center, scale: scale))
        }
        ctx.fill(Path(ellipseIn: rect(center, geometry.outerBullRadius * scale)), with: .color(.green))
        ctx.fill(Path(ellipseIn: rect(center, geometry.innerBullRadius * scale)), with: .color(.red))
    }

    private func rect(_ c: CGPoint, _ r: Double) -> CGRect {
        CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
    }

    /// Kreisringsektor; Winkel im Uhrzeigersinn ab oben.
    private func sector(_ c: CGPoint, _ rIn: Double, _ rOut: Double, _ a0: Double, _ a1: Double) -> Path {
        // SwiftUI-Winkel: 0° = rechts, im Uhrzeigersinn (y nach unten) → ab-oben-Winkel − 90°
        let s = Angle.degrees(a0 - 90), e = Angle.degrees(a1 - 90)
        var p = Path()
        p.addArc(center: c, radius: rOut, startAngle: s, endAngle: e, clockwise: false)
        p.addArc(center: c, radius: rIn, startAngle: e, endAngle: s, clockwise: true)
        p.closeSubpath()
        return p
    }
}
