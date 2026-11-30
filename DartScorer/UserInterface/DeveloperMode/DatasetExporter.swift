#if INTERNAL_TOOLS
import Foundation
import Calibration

/// Exportiert markierte Testbilder im Format der Trainingspipeline (`ML/README.md`, „labels.jsonl“).
/// Damit fließen echte Fehlerfälle aus dem Praxistest direkt ins nächste Training.
enum DatasetExporter {

    struct Label: Codable {
        let image: String
        let width: Double
        let height: Double
        let session: String
        let board: String
        /// [[id, x, y], …] – Referenzpunkte (ID 0…19 gemäß ReferencePointID)
        let keypoints: [[Double]]
        /// [[x, y], …] – markierte Pfeilspitzen (Pixel)
        let tips: [[Double]]
        let source: String
    }

    @MainActor
    static func export(_ samples: [DetectionSampleRecord]) throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("dartscorer-dataset-\(Int(Date().timeIntervalSince1970))")
        let images = root.appendingPathComponent("images")
        try fm.createDirectory(at: images, withIntermediateDirectories: true)

        var lines: [String] = []
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        for s in samples where !s.truth.isEmpty {
            let name = "\(s.id.uuidString).jpg"
            try s.imageData.write(to: images.appendingPathComponent(name))
            let label = Label(
                image: "images/\(name)",
                width: s.imageWidth,
                height: s.imageHeight,
                session: s.sessionTag,
                board: s.boardTag,
                keypoints: s.referencePoints.map { [Double($0.id.rawValue), $0.image.x, $0.image.y] },
                tips: s.truth.map { [$0.image.x, $0.image.y] },
                source: "app-devmode"
            )
            lines.append(String(decoding: try enc.encode(label), as: UTF8.self))
        }
        try lines.joined(separator: "\n").write(to: root.appendingPathComponent("labels.jsonl"), atomically: true, encoding: .utf8)

        // Ordner als ZIP bereitstellen (NSFileCoordinator erzeugt beim .forUploading-Lesen ein Archiv)
        var zipURL: URL?
        var coordError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: root, options: .forUploading, error: &coordError) { tmpZip in
            let dest = fm.temporaryDirectory.appendingPathComponent(root.lastPathComponent + ".zip")
            try? fm.removeItem(at: dest)
            do { try fm.copyItem(at: tmpZip, to: dest); zipURL = dest } catch { copyError = error }
        }
        if let coordError { throw coordError }
        if let copyError { throw copyError }
        return zipURL ?? root
    }
}
#endif
