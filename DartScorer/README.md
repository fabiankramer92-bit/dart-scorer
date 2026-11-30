# Dart Scorer (iOS, Swift 6 / SwiftUI)

Native iPhone-App zum Zählen von Steeldart-Spielen mit vollständig lokaler Pfeilerkennung
(AVFoundation + Vision + Core ML, optional OpenCV, SwiftData). Keine Cloud, keine externe KI-API.

> **Wichtig:** Das Kernpaket `Core/` ist kompiliert und getestet (37/37 Tests, Swift 6.4.3 unter
> Windows). Der iOS-Teil ist **nicht kompiliert** (benötigt Xcode auf macOS). Die KI-Modelle sind
> **nicht trainiert**.
>
> Windows-Hinweis: Bei sehr langen Ordnerpfaden scheitert `swift build`. Dann `Core/` in einen
> kurzen Pfad kopieren (z. B. `%TEMP%\dcore`) und dort `swift test` ausführen. Details und Status:
> [Docs/SPEZIFIKATION.md](Docs/SPEZIFIKATION.md).

## Struktur

| Ordner | Inhalt |
|---|---|
| `Core/` | Swift Package „DartCore“: DartScoring, Calibration, DartDetection, GameEngine, Statistics + Tests (plattformunabhängig) |
| `App/` | Einstiegspunkt, Dienste |
| `Camera/` | AVCaptureSession, Videoausgabe, Vorschau |
| `ComputerVision/` | Bildvergleich, Heatmap-Dekodierung, OpenCV-Brücke |
| `AIModels/` | Laden der Core-ML-Modelle, Inferenz über Vision |
| `DartDetection/` | Echtzeit-Pipeline, Standbild-Analyse |
| `GameEngine/` | Spielsitzung (verbindet Engine, Erkennung, Datenbank) |
| `Statistics/` | Aggregierte Spielerstatistik |
| `Persistence/` | SwiftData-Modelle |
| `UserInterface/` | SwiftUI-Oberfläche, `DeveloperMode/` (nur interne Builds) |
| `Tests/` | App-Integrationstests |
| `ML/` | Trainings-/Testpipeline (PyTorch → Core ML) |
| `Docs/` | Technische Spezifikation |

## Schnellstart (macOS)

```bash
cd Core && swift test && cd ..
brew install xcodegen && xcodegen generate
open DartScorer.xcodeproj
```

Ohne Modelle läuft die App als manueller Scorer. Modelle erzeugen: siehe [ML/README.md](ML/README.md).

## Quellenangabe

Vortraining mit dem DeepDarts-Datensatz (CC BY 4.0): W. McNally, P. Walters, K. Vats, A. Wong,
J. McPhee, „DeepDarts: Modeling Keypoints as Objects for Automatic Scorekeeping in Darts using a
Single Camera“, CVSports 2021. DOI 10.21227/05e7-xs69. Es wird kein DeepDarts-Code verwendet.
