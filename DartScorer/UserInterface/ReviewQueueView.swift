import SwiftUI
import DartScoring
import DartDetection

/// Korrekturwarteschlange: unsichere Würfe bestätigen, ändern oder verwerfen.
struct ReviewQueueView: View {
    @Bindable var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var editing: DartDetectionResult?

    var body: some View {
        NavigationStack {
            List {
                if session.reviewQueue.entries.isEmpty {
                    ContentUnavailableView("Keine offenen Würfe", systemImage: "checkmark.circle")
                }
                ForEach(session.reviewQueue.entries) { entry in
                    switch entry {
                    case .needsReview(let d):
                        ReviewRow(detection: d,
                                  onAccept: { session.resolveReview(id: d.id, segment: d.segment) },
                                  onAlternative: { session.resolveReview(id: d.id, segment: d.alternativeSegment) },
                                  onEdit: { editing = d },
                                  onReject: { session.rejectReview(id: d.id) })
                    case .heldBack(let t, _):
                        Label("\(t.segment.description) – wartet auf vorherige Korrektur", systemImage: "hourglass")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Korrekturen")
            .toolbar { Button("Fertig") { dismiss() } }
            .sheet(item: $editing) { d in
                NavigationStack {
                    DartboardView(highlights: [.init(point: d.boardPoint, color: .orange)]) { _, seg in
                        session.resolveReview(id: d.id, segment: seg)
                        editing = nil
                    }
                    .padding()
                    .navigationTitle("Richtiges Feld antippen")
                }
            }
        }
    }
}

private struct ReviewRow: View {
    let detection: DartDetectionResult
    let onAccept: () -> Void
    let onAlternative: () -> Void
    let onEdit: () -> Void
    let onReject: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(detection.segment.description).font(.title2.bold())
                Spacer()
                Text(String(format: "%.0f %%", detection.confidence * 100))
                    .font(.caption.monospaced())
                    .foregroundStyle(detection.confidence > 0.7 ? .yellow : .red)
            }
            Text(String(format: "%.1f mm vom Draht · Modell %.0f %% · Geometrie %.0f %%",
                        detection.distanceToNearestWireMM, detection.modelConfidence * 100, detection.geometricConfidence * 100))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("\(detection.segment.description) ✓", action: onAccept).buttonStyle(.borderedProminent)
                if detection.alternativeSegment != detection.segment {
                    Button(detection.alternativeSegment.description, action: onAlternative).buttonStyle(.bordered)
                }
                Button("Anderes", action: onEdit).buttonStyle(.bordered)
                Spacer()
                Button(role: .destructive, action: onReject) { Image(systemName: "trash") }
            }
        }
        .padding(.vertical, 4)
    }
}
