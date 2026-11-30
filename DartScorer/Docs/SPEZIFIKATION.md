# Dart Scorer iOS – Technische Spezifikation

Stand: 30.11.2026 · Version 0.1 (Code-Stand, nicht kompiliert)

---

## 0. Machbarkeitsprüfung der Entwicklungsumgebung (verbindliche Einschränkung)

Der Auftrag verlangt, vor der Umsetzung zu prüfen, ob die Umgebung native Swift-Projekte, eigene
Core-ML-Modelle, AVFoundation und native Bibliotheken unterstützt.

**Ergebnis:** Diese Umsetzung entstand auf einem **Windows-Rechner ohne Xcode, ohne Swift-Toolchain
und ohne Python**. iOS-Apps können nur mit Xcode auf macOS gebaut und signiert werden. Folglich:

- Es wurde **keine** lauffähige iOS-App erzeugt oder getestet, und es wird auch keine als fertig ausgegeben.
- Geliefert wird gemäß Auftrag der Ersatzumfang: vollständiger SwiftUI-Frontend-Prototyp, nativer
  Swift-Quellcode aller Komponenten, diese Spezifikation und ein Xcode-Projekt (über XcodeGen generierbar).
- **Nachtrag 30.11.2026:** Das plattformunabhängige `Core`-Paket wurde mit Swift 6.4.3 unter Windows
  kompiliert; alle 37 Tests bestehen (1 Fehler in der Drahtabstandsberechnung wurde dabei gefunden
  und behoben). Der iOS-Teil (Kamera, Vision/Core ML, SwiftUI, SwiftData) ist weiterhin **nicht
  kompiliert** – das geht nur mit Xcode auf macOS.

Die Bezeichnung „AnyCraft“ aus dem Auftrag ist hier nicht verfügbar; die Prüfung bezieht sich auf die
tatsächlich genutzte Umgebung.

---

## 1. DeepDarts als Ausgangspunkt

| Kriterium | Befund | Konsequenz |
|---|---|---|
| Trainingsdaten | ~16 000 Bilder: d1 ≈ 15 000 (frontal, ein Smartphone), d2 = 830 (verschiedene Winkel). IEEE DataPort (DOI 10.21227/05e7-xs69), Login nötig; Seite widersprüchlich bzgl. Abo. Alternativ Google-Drive-Link der Autoren. | Nutzbar als **Vortraining**. Für freie Kamerapositionen reichen sie nicht → eigene Aufnahmen nötig. |
| Lizenz Daten | Laut DataPort Creative Commons Attribution (CC BY 4.0). | Nutzung inkl. kommerziell mit Quellenangabe möglich (In-App-Credits + Doku). Vor Release juristisch bestätigen. |
| Lizenz Code | Repository `wmcnally/deep-darts` hat **keine Lizenzdatei**. | Code darf **nicht** übernommen werden. Es wurde kein DeepDarts-Code verwendet; nur die Idee „Kalibrierpunkte als Keypoints + Homographie“ (wissenschaftliche Methode). |
| Architektur | TensorFlow 2.3 + `yolov4==2.0.3` (YOLOv4-Variante, vermutlich YOLOv4-tiny – im README nicht genannt, im Code nicht geprüft), Keypoints als kleine Boxen; 4 Kalibrierpunkte am Double-Ring (5|20, 13|6, 17|3, 8|11) + Pfeilspitzen; Homographie → Punkte. | Prinzip übernommen, Implementierung neu. |
| Genauigkeit | Paper: 94,7 % (d1-Test), 84,0 % (d2-Test), Metrik: korrekte Gesamtpunktzahl pro Bild. | d2 (verschiedene Winkel) ist der realistische Vergleich für eine frei positionierbare Kamera: **84 % reicht nicht für Auto-Buchung ohne Korrekturweg.** |
| Split-Methode | In README/Abstract nicht dokumentiert. | Eigener gruppierter Split (Abschnitt 5.3). |
| Core-ML-Konvertierung | TF 2.3/YOLOv4-Pipeline ist veraltet; Konvertierung über tf→coremltools möglich, aber fragil; Box-basierte Keypoints verlieren Subpixel-Präzision. | **Eigenes Modell** (Abschnitt 5). |
| iPhone-Performance | YOLOv4-tiny 800 px wäre auf ANE machbar (~10–20 ms), aber Präzision begrenzt. | Zweistufig: grob 512 px + Refiner 96 px in Originalauflösung. |

**Entscheidung:** Eigene Modelle (PyTorch → Core ML), DeepDarts-Daten (CC BY 4.0) zum Vortraining,
eigene Daten für Generalisierung. Bewusst **kein Ultralytics-YOLO** (AGPL-3.0 wäre für eine
Closed-Source-App problematisch).

---

## 2. Architektur

```
┌──────────────────────── iOS-App (Target „DartScorer“) ────────────────────────┐
│ App/            DartScorerApp, AppServices (DI, Start/Stop Kamera+KI)          │
│ UserInterface/  SwiftUI: Spiel, Scoreboard, Eingabe, Korrekturen, Statistik    │
│   DeveloperMode/  #if INTERNAL_TOOLS – nicht im Release-Build                  │
│ GameEngine/     GameSession (@MainActor): verbindet Engine ↔ Erkennung ↔ DB    │
│ Statistics/     StatisticsService (Aggregation über SwiftData)                 │
│ Persistence/    SwiftData-Modelle, rein lokal (cloudKitDatabase: .none)        │
│ Camera/         AVCaptureSession + AVCaptureVideoDataOutput, Preview           │
│ ComputerVision/ MotionDetector, HeatmapDecoder, OpenCV-Brücke (optional)       │
│ AIModels/       ModelCatalog (Core ML), InferenceEngine (Vision)               │
│ DartDetection/  DetectionPipeline (Video-Queue), StillImageAnalyzer            │
└──────────────────────────────┬─────────────────────────────────────────────────┘
                               │ importiert
┌──────────────── Core/ (Swift Package „DartCore“, plattformunabhängig) ─────────┐
│ DartScoring    Geometrie, Segment, ScoreCalculator, ConfirmedThrow             │
│ Calibration    Homographie (DLT+RANSAC), Referenzpunkte, Qualität, Stabilizer  │
│ DartDetection  Erkennungsergebnis, NewDartResolver, BookingGate, ReviewQueue,  │
│                AdaptiveRateController                                          │
│ GameEngine     MatchEngine (X01, Cricket, Legs/Sets, Undo), CheckoutCalculator │
│ Statistics     PlayerStatistics, DetectionAccuracy                             │
└────────────────────────────────────────────────────────────────────────────────┘
```

**Strikte Trennung (Auftrag):**
- `GameEngine` hängt nur von `DartScoring` ab – sie kennt weder Kamera noch Erkennung.
- `DartDetection` kennt keine Spielregeln.
- `MatchEngine.record(_:)` akzeptiert **nur `ConfirmedThrow`**. Ein `DartDetectionResult` kann
  nicht direkt gebucht werden – es muss durch `BookingGate` oder eine Nutzerkorrektur laufen.
  Das ist auf Typebene erzwungen.

**Event Sourcing:** Der Spielstand ist eine reine Funktion der Ereignisliste (`MatchEvent`).
Undo, nachträgliche Korrektur und Wiederherstellung nach App-Neustart sind dadurch exakt.

---

## 3. Automatische Kalibrierung

1. Keypoint-Modell liefert bis zu 20 Referenzpunkte: Schnittpunkte der Segmentdrähte mit der
   Außenkante des Double-Rings (ID i bei `i·18° − 9°`). DeepDarts-Punkte = IDs 0, 5, 10, 15.
2. Optional OpenCV `cornerSubPix` zur Subpixel-Verfeinerung.
3. Homographie Bild → Scheibe (mm) per normalisierter DLT; bei > 4 Punkten RANSAC
   (Inlier-Schwelle 4 mm) → einzelne verdeckte/falsche Punkte werden verworfen.
4. `CalibrationStabilizer`: 5 aufeinanderfolgende konsistente Kalibrierungen (≤ 3 px Abweichung)
   ergeben eine stabile Kalibrierung. Größere Abweichung später ⇒ „Kamera bewegt“ ⇒ Neukalibrierung.
5. `CalibrationQualityAssessor` prüft:

| Prüfung | Schwelle „unzureichend“ | Hinweis an Nutzer |
|---|---|---|
| Reprojektionsfehler RMS | > 3 mm | Smartphone ruhig aufstellen |
| Mittlere Keypoint-Confidence | < 0,55 | Beleuchtung verbessern |
| Abdeckung | < 3 Quadranten | freie Sicht auf Double-Ring |
| Scheibendurchmesser / kürzere Bildseite | < 0,35 | näher heran |
| Achsverhältnis der Double-Ellipse | < 0,45 | frontaler ausrichten |
| Scheibe im Bild | Rand < 2 % | weiter weg |
| Auflösung am Double-Ring | > 1,5 mm/px | näher heran |

Ergebnis `good` / `acceptable` / `insufficient`. Bei `insufficient` wird **nie** automatisch gebucht
und die App zeigt den konkreten Repositionierungshinweis. Es gibt **keine** feste Montageposition.

---

## 4. Echtzeitverarbeitung

- `AVCaptureVideoDataOutput`, 1080p, 30 fps, Format 420f, `alwaysDiscardsLateVideoFrames = true`.
- Alle Frames werden synchron auf der Video-Queue verarbeitet; PixelBuffer verlassen sie nie
  (Swift-6-Concurrency-konform). Ergebnisse gehen per `AsyncStream` an den MainActor.
- **Adaptive Frequenz** (`AdaptiveRateController`):
  - Leerlauf: Bildvergleich 5 Hz, keine Inferenz
  - Bewegung: Bildvergleich 15 Hz, keine Inferenz
  - Nach 3 stabilen Frames: **genau eine** Inferenz (Board + Pfeile)
  - Alle 20 s im Leerlauf: Kalibrierungs-Check
  - Thermik: Faktor 1 / 1,5 / 3 / 6; bei `critical` Erkennung aus, manuelle Eingabe
- Bildvergleich: 80×45-Raster auf der Luma-Ebene mit Stichproben, < 1 ms, allokationsfrei.
- Fokus/Belichtung werden nach erfolgreicher Kalibrierung fixiert (verhindert „Pumpen“, das als
  Bewegung erkannt würde). Display bleibt während des Spiels an.

Erwartete Last pro Wurf (Schätzung, nicht gemessen): Board ~5–8 ms, Pfeile ~5–8 ms, Refiner 3 × ~1 ms
auf A16+ (ANE). Bei ~1 Wurf alle 3–5 s ist die Durchschnittslast gering.

---

## 5. KI-Modelle

### 5.1 Modelle
| Modell | Aufgabe | Architektur |
|---|---|---|
| BoardKeypoints | 20 Referenzpunkte + Bull | MobileNetV3-Large + leichtes FPN, Heatmaps Stride 4 |
| DartDetector | grobe Spitzenposition | gleiche Architektur, 1 Kanal |
| TipRefiner | Subpixel-Spitze im 96-px-Ausschnitt in **Originalauflösung** | kleines U-Net, Stride 2 |
| Neu vs. bestehend | geometrisch: `NewDartResolver` (Matching in mm, Verdeckungstoleranz, max. 3/Aufnahme) + Bildvergleich | optional später: ChangeClassifier (Siamese-Netz auf Vorher/Nachher-Ausschnitt), falls Praxistests Bedarf zeigen |

### 5.2 Confidence
`confidence = Modell-Confidence × geometrische Sicherheit`.
Geometrische Sicherheit = Φ(Abstand zum nächsten Draht / σ), σ aus Refiner-Peakbreite (px → mm über
lokale Homographie-Skalierung) und Kalibrierfehler. Ein Pfeil 0,3 mm neben dem Triple-Draht erhält
so automatisch niedrige Sicherheit, auch wenn das Modell sich „sicher“ ist.

### 5.3 Daten & Split
- Label-Format `labels.jsonl` (Bild, Session, Scheibe, Referenzpunkte, Spitzen).
- DeepDarts-Import + Export aus dem App-Testmodus (gleiches Format).
- Split nach `(board, session)` mit Leckprüfung, plus `test_unseen_board`.
- Augmentation: zufällige Perspektive/Rotation/Skalierung (freie Kamera), Licht, Unschärfe, Rauschen.

### 5.4 Abnahmekriterien (Vorschlag)
| Metrik (auf `test_unseen_board`) | Ziel |
|---|---|
| Feld korrekt je Pfeil | ≥ 97 % |
| Falsche **Auto**-Buchungen | ≤ 0,5 % der Auto-Buchungen |
| Auto-Buchungsquote | ≥ 85 % (Rest → Korrekturwarteschlange) |
| Kalibrierung erfolgreich bei zulässiger Position | ≥ 98 % |
| Inferenz Board+Pfeile, iPhone 13 | ≤ 40 ms |

---

## 6. Buchungslogik

```
Spitze → DetectionScorer → DartDetectionResult{Koordinaten, Segment, Punkte, Confidence, Status}
       → BookingGate:
            Kalibrierung insufficient          → needsReview
            confidence ≥ 0,90 (good) bzw. 0,96 (acceptable)
              UND Drahtabstand ≥ 0,8 mm         → autoConfirmed → ConfirmedThrow
            sonst                              → needsReview
       → ReviewQueue (erhält Wurfreihenfolge; sichere Würfe NACH einem unsicheren werden
         zurückgehalten, bis dieser geklärt ist)
       → MatchEngine.record(ConfirmedThrow)
```
Korrekturoptionen: bestätigen, Alternativfeld (jenseits des nächsten Drahts) mit einem Tipp,
beliebiges Feld auf der Scheibe antippen, verwerfen. Nachträgliche Korrektur gebuchter Würfe über
`MatchEngine.correct` (Replay).

Leere Scheibe (Pfeile gezogen) ⇒ Aufnahme endet; nicht gesehene Pfeile zählen als Miss.

---

## 7. Entwicklungs-/Testmodus

Nur mit Compile-Flag `INTERNAL_TOOLS` (Konfigurationen Debug und Internal), im Release-Build
nicht enthalten. Funktionen:
- Import aus der Fotobibliothek (PhotosPicker), Analyse mit derselben Kette wie live.
- Overlay: Referenzpunkte, projizierter Double-/Triple-Ring, KI-Spitzen (grün/orange), Wahrheit (blau).
- Spitzen per Tipp markieren; Feldvorschlag aus der Kalibrierung.
- Vergleich KI ↔ Wahrheit je Pfeil, Fehlerkategorien, Notizen, Session-/Scheiben-Tag.
- Genauigkeitsstatistik: Feldgenauigkeit, PCS, Lagefehler Ø/P95, Miss/FP, Auto-Buchungsquote,
  Anteil falscher Auto-Buchungen.
- Export als ZIP im Trainingsformat → Fehlerfälle fließen ins nächste Training.

---

## 8. OpenCV-Integration (optional)

Die Kernmathematik (Homographie, RANSAC) ist bewusst in reinem Swift implementiert und testbar.
OpenCV bringt Zusatznutzen bei Subpixel-Verfeinerung (`cornerSubPix`), MAGSAC und Ellipsen-Fit.
Einbindung:
1. `opencv2.xcframework` (offizielles iOS-Release, Apache-2.0) nach `Vendor/` legen und im Target linken.
2. `OPENCV` zu `SWIFT_ACTIVE_COMPILATION_CONDITIONS` hinzufügen, `ComputerVision/OpenCV/OpenCVBridge.mm`
   in die Sources aufnehmen (in `project.yml` derzeit ausgeschlossen).
3. App-Größe steigt um ca. 20–40 MB; deshalb nur einbinden, wenn die Praxistests einen Gewinn zeigen.

---

## 9. Umsetzungsschritte und Status

| # | Schritt | Lieferumfang im Code | Ausführbares Zwischenergebnis | Status |
|---|---|---|---|---|
| 1 | Architektur & Machbarkeit | diese Spezifikation, Paketstruktur | – | ✅ geschrieben |
| 2 | Native Grundanwendung | App/, UserInterface/, project.yml | App im Simulator | ✅ gebaut per GitHub Actions (macOS), 3/3 App-Tests im Simulator bestanden; auf echtem iPhone noch nicht geprüft |
| 3 | Spiel-Engine | Core/GameEngine + Tests | `swift test` im Ordner Core | ✅ kompiliert, 37/37 Kern-Tests bestanden (Windows, Swift 6.4.3) |
| 4 | Kamera & Kalibrierung | Camera/, Core/Calibration + Tests | Kalibrier-Overlay auf Gerät (benötigt Modell) | ⚠️ Code fertig, Modell fehlt |
| 5 | KI-Modell & Inferenz | ML/, AIModels/ | `evaluate.py`-Report, `.mlpackage` | ❌ Training benötigt Daten + GPU |
| 6 | Pfeilerkennung | DartDetection/, Core/DartDetection + Tests | Live-Erkennung auf Gerät | ⚠️ Code fertig, Modell fehlt |
| 7 | Punktebuchung | BookingGate, ReviewQueue, GameSession | Spiel mit Auto-Buchung | ⚠️ Code fertig |
| 8 | Korrektur & Statistik | ReviewQueueView, Statistics | – | ⚠️ Code fertig |
| 9 | Performance-/Praxistests | Testmodus, Abnahmekriterien 5.4 | Messprotokoll | ❌ erfordert Gerät + Modelle |
| 10 | Xcode-Projekt | project.yml (XcodeGen) | `xcodegen generate` | ✅ wird im Cloud-Build generiert; unsignierte IPA als Artefakt (siehe CLOUD-BUILD.md) |

Die App ist ohne Modelle bereits als **manueller Dart-Scorer** voll nutzbar (Eingabefeld, Scheibe
antippen, X01/Cricket, Legs/Sets, Undo, Statistik, Persistenz). Die Kamera-Erkennung aktiviert sich
automatisch, sobald die drei `.mlpackage`-Dateien unter `AIModels/Models/` liegen.

---

## 10. Inbetriebnahme auf dem Mac

```bash
brew install xcodegen
cd DartScorer
(cd Core && swift test)            # Kernlogik testen
xcodegen generate
open DartScorer.xcodeproj           # Team eintragen, auf iPhone ausführen
```

## 11. Offene Risiken

1. **Datenmenge für freie Positionierung** – größter Aufwand; ohne eigene Aufnahmen aus vielen Winkeln
   wird die Genauigkeit eher bei DeepDarts-d2-Niveau (84 %) als beim Ziel liegen.
2. **Verdeckung** durch steckende Pfeile bei seitlicher Kamera – mildert der Resolver, löst sie aber
   nicht vollständig; seitliche Positionen erhöhen die Korrekturquote.
3. **Pfeile außerhalb der Scheibe / Bouncer** werden nicht gesehen – Behandlung über „Aufnahme beenden“
   bzw. leere Scheibe.
4. Ungetesteter Code: Compile-Fehler sind beim ersten Build zu erwarten und zu beheben.
