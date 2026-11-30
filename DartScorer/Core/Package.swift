// swift-tools-version: 6.0
//
// DartCore – plattformunabhängiger Kern der Dart-Scorer-App.
// Enthält ausschließlich reine Swift-Logik (keine UIKit/AVFoundation/CoreML-Abhängigkeit),
// damit Punkteberechnung, Spiel-Engine, Kalibrierungsmathematik und Buchungslogik
// mit `swift test` auf macOS, Linux und Windows getestet werden können.

import PackageDescription

let package = Package(
    name: "DartCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DartScoring", targets: ["DartScoring"]),
        .library(name: "Calibration", targets: ["Calibration"]),
        .library(name: "DartDetection", targets: ["DartDetection"]),
        .library(name: "GameEngine", targets: ["GameEngine"]),
        .library(name: "Statistics", targets: ["Statistics"]),
    ],
    targets: [
        // Geometrie der Dartscheibe + Segment-/Punkteberechnung. Keine Abhängigkeiten.
        .target(name: "DartScoring"),
        // Homographie, Referenzpunkte auf dem Double-Ring, Qualitätsprüfung.
        .target(name: "Calibration", dependencies: ["DartScoring"]),
        // Erkennungsergebnisse, Neu-Pfeil-Zuordnung, Buchungs-Gate, adaptive Frequenz.
        // Kennt KEINE Spielregeln.
        .target(name: "DartDetection", dependencies: ["DartScoring", "Calibration"]),
        // Spielverwaltung. Kennt KEINE Kamera; akzeptiert nur `ConfirmedThrow`.
        .target(name: "GameEngine", dependencies: ["DartScoring"]),
        // Spieler- und Erkennungsstatistiken.
        .target(name: "Statistics", dependencies: ["GameEngine", "DartDetection"]),

        .testTarget(name: "DartScoringTests", dependencies: ["DartScoring"]),
        .testTarget(name: "CalibrationTests", dependencies: ["Calibration", "DartScoring"]),
        .testTarget(name: "DartDetectionTests", dependencies: ["DartDetection", "Calibration", "DartScoring"]),
        .testTarget(name: "GameEngineTests", dependencies: ["GameEngine", "DartScoring"]),
        .testTarget(name: "StatisticsTests", dependencies: ["Statistics", "GameEngine", "DartDetection", "DartScoring"]),
    ],
    swiftLanguageModes: [.v6]
)
