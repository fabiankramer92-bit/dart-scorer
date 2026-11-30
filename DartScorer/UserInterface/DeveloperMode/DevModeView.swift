#if INTERNAL_TOOLS
import PhotosUI
import SwiftData
import SwiftUI
import Statistics

/// Interner Test- und Entwicklungsmodus. Nur in Debug-/Internal-Builds enthalten.
struct DevModeView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppServices.self) private var services
    @Query(sort: \DetectionSampleRecord.createdAt, order: .reverse) private var samples: [DetectionSampleRecord]

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var sessionTag = "session-" + Date.now.formatted(.iso8601.year().month().day())
    @State private var boardTag = "board-1"
    @State private var importing = false
    @State private var message: String?
    @State private var exportURL: URL?

    var body: some View {
        List {
            Section {
                TextField("Session-Tag (Spielsituation)", text: $sessionTag)
                TextField("Scheiben-Tag", text: $boardTag)
                PhotosPicker(selection: $pickerItems, maxSelectionCount: 50, matching: .images) {
                    Label("Bilder aus Fotobibliothek importieren", systemImage: "photo.on.rectangle")
                }
                if importing { ProgressView("Analysiere …") }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            } footer: {
                Text("Session- und Scheiben-Tag bestimmen den Datensatz-Split: Bilder derselben Session landen nie gleichzeitig in Training und Test.")
            }

            Section("Genauigkeit (\(samples.count) Bilder)") {
                let report = DetectionAccuracyCalculator.report(images: samples.filter { !$0.truth.isEmpty }.map { $0.comparisons() })
                LabeledContent("Pfeile markiert", value: "\(report.samples)")
                LabeledContent("Feld korrekt", value: pct(report.segmentAccuracy))
                LabeledContent("Bilder komplett korrekt (PCS)", value: pct(report.percentCorrectScore))
                LabeledContent("Nicht erkannt / Fehldetektion", value: "\(report.missedDarts) / \(report.falsePositives)")
                LabeledContent("Lagefehler Ø / P95", value: String(format: "%.1f / %.1f mm", report.meanErrorMM, report.p95ErrorMM))
                LabeledContent("Auto-Buchungsquote", value: pct(report.autoConfirmRate))
                LabeledContent("Falsche Auto-Buchungen", value: pct(report.autoConfirmedWrongRate))
                    .foregroundStyle(report.autoConfirmedWrongRate > 0.01 ? .red : .primary)
                errorCategoryCounts
            }

            Section("Bilder") {
                ForEach(samples) { s in
                    NavigationLink {
                        DevSampleDetailView(sample: s)
                    } label: {
                        HStack {
                            if let img = UIImage(data: s.imageData) {
                                Image(uiImage: img).resizable().scaledToFill().frame(width: 56, height: 56).clipped()
                            }
                            VStack(alignment: .leading) {
                                Text("\(s.predictions.count) erkannt · \(s.truth.count) markiert").font(.subheadline)
                                Text("\(s.sessionTag) · \(s.boardTag)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { idx in idx.map { samples[$0] }.forEach(context.delete) }
            }

            Section("Export") {
                Button("Datensatz exportieren (Bilder + Labels)") { export() }
                if let exportURL { ShareLink(item: exportURL) }
            }
        }
        .navigationTitle("Testmodus")
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await importItems(items) }
        }
    }

    private var errorCategoryCounts: some View {
        let counts = Dictionary(samples.flatMap(\.errorCategories).map { ($0, 1) }, uniquingKeysWith: +)
        return ForEach(counts.sorted { $0.value > $1.value }, id: \.key) { k, v in
            LabeledContent(k, value: "\(v)").font(.caption)
        }
    }

    private func pct(_ v: Double) -> String { String(format: "%.1f %%", v * 100) }

    private func importItems(_ items: [PhotosPickerItem]) async {
        importing = true
        defer { importing = false; pickerItems = [] }
        let analyzer: StillImageAnalyzer?
        do {
            analyzer = StillImageAnalyzer(engine: try await services.loadInferenceOnly())
        } catch {
            analyzer = nil
            message = "Modelle fehlen – Bilder werden nur zum Markieren importiert. (\(error.localizedDescription))"
        }
        var ok = 0
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let ui = UIImage(data: data), let cg = ui.normalizedCGImage() else { continue }
            let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.92) ?? data
            let record = DetectionSampleRecord(imageData: jpeg, imageWidth: Double(cg.width), imageHeight: Double(cg.height),
                                               sessionTag: sessionTag, boardTag: boardTag)
            if let analyzer {
                let result = await Task.detached { try? analyzer.analyze(cg) }.value
                if let result {
                    record.predictions = result.detections
                    record.referencePoints = result.referencePoints
                    if let err = result.calibrationError { record.notes = "Kalibrierung: \(err)" }
                }
            }
            context.insert(record)
            ok += 1
        }
        try? context.save()
        message = "\(ok) Bild(er) importiert."
    }

    private func export() {
        do {
            exportURL = try DatasetExporter.export(samples)
        } catch {
            message = "Export fehlgeschlagen: \(error.localizedDescription)"
        }
    }
}

extension UIImage {
    /// Liefert ein CGImage mit angewandter EXIF-Orientierung (Pixelkoordinaten = Anzeige).
    func normalizedCGImage() -> CGImage? {
        if imageOrientation == .up, let cg = cgImage { return cg }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(at: .zero) }.cgImage
    }
}
#endif
