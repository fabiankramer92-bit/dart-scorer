#if INTERNAL_TOOLS
import SwiftUI
import DartScoring
import Calibration
import DartDetection

/// Ein Testbild: KI-Ergebnis anzeigen, Spitzen manuell markieren, Fehler dokumentieren.
struct DevSampleDetailView: View {
    @Bindable var sample: DetectionSampleRecord
    @State private var pendingMark: ImagePoint?
    @State private var showPredictions = true
    @State private var showReference = true

    private var calibration: BoardCalibration? {
        try? Calibrator.calibrate(points: sample.referencePoints, imageSize: ImagePoint(x: sample.imageWidth, y: sample.imageHeight))
    }

    var body: some View {
        List {
            Section {
                imageCanvas
                    .listRowInsets(EdgeInsets())
                Toggle("KI-Ergebnisse anzeigen", isOn: $showPredictions)
                Toggle("Referenzpunkte anzeigen", isOn: $showReference)
            } footer: {
                Text("Auf die tatsächliche Pfeilspitze tippen, um sie zu markieren. Grün = KI sicher, Orange = KI unsicher, Blau = Wahrheit.")
            }

            Section("KI-Erkennung") {
                if sample.predictions.isEmpty { Text("Keine Pfeile erkannt").foregroundStyle(.secondary) }
                ForEach(sample.predictions) { p in
                    HStack {
                        Text(p.segment.description).bold()
                        Spacer()
                        Text(String(format: "%.0f %% · %@", p.confidence * 100, p.status.rawValue)).font(.caption.monospaced())
                    }
                }
            }

            Section("Markierte Wahrheit") {
                ForEach(sample.truth) { t in
                    Text(t.segment.description + (t.board.map { String(format: "  (%.0f, %.0f) mm", $0.x, $0.y) } ?? ""))
                }
                .onDelete { idx in var t = sample.truth; t.remove(atOffsets: idx); sample.truth = t }
            }

            Section("Vergleich") {
                let c = sample.comparisons()
                ForEach(Array(c.comparisons.enumerated()), id: \.offset) { _, comp in
                    HStack {
                        Image(systemName: comp.segmentCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(comp.segmentCorrect ? .green : .red)
                        Text("Wahr \(comp.truthSegment.description) · KI \(comp.predicted?.segment.description ?? "–")")
                        Spacer()
                        if let e = comp.positionErrorMM { Text(String(format: "%.1f mm", e)).font(.caption.monospaced()) }
                    }
                }
                if c.falsePositives > 0 { Text("\(c.falsePositives) Fehldetektion(en)").foregroundStyle(.orange) }
            }

            Section("Fehlerdokumentation") {
                ForEach(ErrorCategory.allCases) { cat in
                    Toggle(cat.rawValue, isOn: Binding(
                        get: { sample.errorCategories.contains(cat.rawValue) },
                        set: { on in
                            if on { sample.errorCategories.append(cat.rawValue) }
                            else { sample.errorCategories.removeAll { $0 == cat.rawValue } }
                        }))
                }
                TextField("Notizen", text: $sample.notes, axis: .vertical)
                TextField("Session-Tag", text: $sample.sessionTag)
                TextField("Scheiben-Tag", text: $sample.boardTag)
            }
        }
        .navigationTitle("Testbild")
        .sheet(item: Binding(get: { pendingMark.map(PendingMark.init) }, set: { pendingMark = $0?.point })) { m in
            SegmentPickerSheet(suggested: suggestedSegment(for: m.point)) { seg in
                var t = sample.truth
                t.append(TruthMark(image: m.point, board: calibration?.boardPoint(for: m.point), segment: seg))
                sample.truth = t
                pendingMark = nil
            }
            .presentationDetents([.medium])
        }
    }

    private func suggestedSegment(for p: ImagePoint) -> Segment? {
        guard let bp = calibration?.boardPoint(for: p) else { return nil }
        return ScoreCalculator().segment(at: bp)
    }

    private var imageCanvas: some View {
        GeometryReader { geo in
            let iw = sample.imageWidth, ih = sample.imageHeight
            let scale = min(geo.size.width / iw, geo.size.height / ih)
            let ox = (geo.size.width - iw * scale) / 2, oy = (geo.size.height - ih * scale) / 2
            ZStack(alignment: .topLeading) {
                if let ui = UIImage(data: sample.imageData) {
                    Image(uiImage: ui).resizable().scaledToFit().frame(width: geo.size.width, height: geo.size.height)
                }
                Canvas { ctx, _ in
                    func v(_ p: ImagePoint) -> CGPoint { CGPoint(x: ox + p.x * scale, y: oy + p.y * scale) }
                    func circle(_ p: ImagePoint, _ r: CGFloat, _ c: Color) {
                        let q = v(p)
                        ctx.stroke(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r)), with: .color(c), lineWidth: 2)
                    }
                    if showReference { for r in sample.referencePoints { circle(r.image, 4, .cyan) } }
                    if showReference, let cal = calibration {
                        // Abgebildeten Double- und Triple-Ring einzeichnen (Kalibrierkontrolle)
                        for radius in [cal.geometry.doubleOuterRadius, cal.geometry.tripleOuterRadius] {
                            var path = Path()
                            for (k, a) in stride(from: 0.0, through: 360.0, by: 4).enumerated() {
                                guard let ip = cal.imagePoint(for: .polar(radius: radius, clockwiseAngleFromTop: a)) else { continue }
                                k == 0 ? path.move(to: v(ip)) : path.addLine(to: v(ip))
                            }
                            ctx.stroke(path, with: .color(.cyan.opacity(0.6)), lineWidth: 1)
                        }
                    }
                    if showPredictions {
                        for p in sample.predictions { circle(p.imagePoint, 7, p.status == .autoConfirmed ? .green : .orange) }
                    }
                    for t in sample.truth { circle(t.image, 5, .blue) }
                }
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                let x = (value.location.x - ox) / scale, y = (value.location.y - oy) / scale
                guard x >= 0, y >= 0, x <= iw, y <= ih else { return }
                pendingMark = ImagePoint(x: x, y: y)
            })
        }
        .aspectRatio(sample.imageWidth / max(1, sample.imageHeight), contentMode: .fit)
    }
}

private struct PendingMark: Identifiable {
    let point: ImagePoint
    var id: String { "\(point.x),\(point.y)" }
}

/// Auswahl des tatsächlichen Felds (Vorschlag aus der Kalibrierung).
private struct SegmentPickerSheet: View {
    let suggested: Segment?
    let onPick: (Segment) -> Void

    var body: some View {
        VStack(spacing: 12) {
            if let s = suggested {
                Button("Vorschlag übernehmen: \(s.description)") { onPick(s) }.buttonStyle(.borderedProminent)
            }
            ManualEntryPad(onSegment: onPick, onBoard: {})
        }
        .padding()
    }
}
#endif
