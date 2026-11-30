import SwiftData
import SwiftUI
import Statistics

struct StatisticsView: View {
    @Environment(\.modelContext) private var context
    @State private var rows: [StatisticsService.Row] = []
    @State private var detection: (auto: Int, corrected: Int, manual: Int) = (0, 0, 0)
    @State private var selected: StatisticsService.Row?

    var body: some View {
        List {
            Section("Spieler") {
                if rows.isEmpty { Text("Noch keine Spiele gespeichert.").foregroundStyle(.secondary) }
                ForEach(rows) { r in
                    Button { selected = r } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(r.name).font(.headline)
                                Text("\(r.matchesWon)/\(r.matchesPlayed) Spiele gewonnen").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(String(format: "Ø %.1f", r.stats.threeDartAverage)).font(.title3.monospacedDigit())
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Section("Automatische Erkennung") {
                let total = max(1, detection.auto + detection.corrected)
                LabeledContent("Automatisch gebucht", value: "\(detection.auto)")
                LabeledContent("Korrigiert/bestätigt", value: "\(detection.corrected)")
                LabeledContent("Manuell eingegeben", value: "\(detection.manual)")
                LabeledContent("Auto-Quote", value: String(format: "%.0f %%", Double(detection.auto) / Double(total) * 100))
            }
        }
        .navigationTitle("Statistik")
        .task { reload() }
        .refreshable { reload() }
        .sheet(item: $selected) { r in PlayerDetailView(row: r) }
    }

    private func reload() {
        let service = StatisticsService(context: context)
        rows = (try? service.overview()) ?? []
        detection = (try? service.detectionOverview()) ?? (0, 0, 0)
    }
}

private struct PlayerDetailView: View {
    let row: StatisticsService.Row

    var body: some View {
        NavigationStack {
            List {
                Section("X01") {
                    LabeledContent("3-Dart-Average", value: String(format: "%.2f", row.stats.threeDartAverage))
                    LabeledContent("First-9-Average", value: String(format: "%.2f", row.stats.first9Average))
                    LabeledContent("Checkout-Quote", value: String(format: "%.1f %% (%d/%d)", row.stats.checkoutPercentage, row.stats.checkoutsHit, row.stats.checkoutAttempts))
                    LabeledContent("Höchstes Finish", value: "\(row.stats.highestCheckout)")
                    LabeledContent("Höchste Aufnahme", value: "\(row.stats.highestVisit)")
                    LabeledContent("100+ / 140+ / 180", value: "\(row.stats.scores100Plus) / \(row.stats.scores140Plus) / \(row.stats.scores180)")
                    LabeledContent("Busts", value: "\(row.stats.busts)")
                    LabeledContent("Legs gewonnen", value: "\(row.stats.legsWon)")
                }
                Section("Cricket") {
                    LabeledContent("Marks pro Runde", value: String(format: "%.2f", row.stats.marksPerRound))
                }
                Section("Trefferbild") {
                    DartboardView(highlights: row.stats.boardPoints.suffix(300).map { .init(point: $0, color: .yellow.opacity(0.7)) })
                        .frame(height: 320)
                }
            }
            .navigationTitle(row.name)
        }
    }
}
