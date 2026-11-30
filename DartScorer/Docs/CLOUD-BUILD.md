# iOS-App ohne Mac bauen und installieren (kostenlos)

## 1. Bauen: GitHub Actions
- Workflow: `.github/workflows/ios.yml` (im Repository-Hauptordner).
- Läuft bei jedem Push auf `main` (Änderungen in `DartScorer/`) oder manuell über
  GitHub → Actions → „iOS Build“ → „Run workflow“.
- Schritte: Kern-Tests → Xcode-Projekt erzeugen (XcodeGen) → App-Tests im Simulator →
  Build für iPhone ohne Signatur (Konfiguration *Internal*, inkl. Testmodus) → `DartScorer.ipa`.
- Download: Actions → erfolgreicher Lauf → unten „Artifacts“ → `DartScorer-ipa` (ZIP mit der .ipa).
- Kosten: öffentliche Repositories unbegrenzt kostenlos; private nur ~200 macOS-Minuten/Monat gratis.

## 2. Installieren unter Windows: Sideloadly (oder AltStore)
Voraussetzungen (einmalig):
1. **iTunes** und **iCloud** in der Version von apple.com installieren (nicht Microsoft Store).
2. Auf dem iPhone: Einstellungen → Datenschutz & Sicherheit → **Entwicklermodus** einschalten (Neustart).
3. Eine Apple-ID – empfohlen: eine **separat angelegte** Apple-ID nur dafür.

Installation:
1. Sideloadly von <https://sideloadly.io> installieren.
2. iPhone per USB verbinden, „Diesem Computer vertrauen“ bestätigen.
3. `DartScorer.ipa` in Sideloadly ziehen, Apple-ID eintragen, **Start**.
4. Auf dem iPhone: Einstellungen → Allgemein → VPN & Geräteverwaltung → Entwickler-App vertrauen.

Einschränkungen der kostenlosen Apple-ID:
- App läuft **7 Tage**, dann erneut mit Sideloadly aufspielen (Daten bleiben erhalten, wenn dieselbe
  Apple-ID/Bundle-ID verwendet wird).
- Max. 3 selbst installierte Apps gleichzeitig.

Alternative **AltStore** (<https://altstore.io>, AltServer für Windows): kann die 7-Tage-Signatur
automatisch im WLAN erneuern, solange AltServer auf dem PC läuft.

## 3. Ohne trainierte Modelle
Die App startet als manueller Scorer; die Kamera-Erkennung meldet „Modell fehlt“, bis die
`.mlpackage`-Dateien unter `AIModels/Models/` liegen (siehe `ML/README.md`).
