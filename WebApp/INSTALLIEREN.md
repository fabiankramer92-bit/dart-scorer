# Dart Scorer Web-App aufs iPhone bringen

Die Web-App ist eine Zwischenlösung zur nativen iOS-App: manueller Dart-Scorer (X01, Cricket,
Legs/Sets, Undo, Checkout-Vorschläge, Statistik). Keine Kamera-Erkennung. Alle Daten bleiben auf
dem iPhone (im Browser-Speicher der App).

## 1. Online stellen (einmalig, kostenlos)

Das iPhone braucht eine **HTTPS-Adresse**, sonst funktionieren Installation und Offline-Betrieb nicht.

### Variante A – Netlify Drop (am einfachsten, ca. 2 Minuten)
1. Am PC <https://app.netlify.com/drop> öffnen.
2. Den Ordner **`WebApp`** (diesen Ordner) per Drag & Drop auf die Seite ziehen.
3. Netlify zeigt eine Adresse wie `https://irgendwas-123.netlify.app`.
4. Damit die Seite dauerhaft bleibt: kostenloses Netlify-Konto anlegen und die Seite „claimen“
   (ohne Konto wird sie nach kurzer Zeit wieder gelöscht).

### Variante B – GitHub Pages
1. Kostenloses GitHub-Konto, neues öffentliches Repository anlegen.
2. Inhalt des Ordners `WebApp` hochladen („Add file → Upload files“).
3. Settings → Pages → Branch `main` / Ordner `/ (root)` → Save.
4. Adresse: `https://<dein-name>.github.io/<repository>/`

Hinweis: Bei beiden Varianten ist die Seite öffentlich erreichbar. Sie enthält aber keine
persönlichen Daten – Spielstände werden nur auf deinem iPhone gespeichert.

## 2. Auf dem iPhone installieren
1. Die Adresse in **Safari** öffnen (nicht Chrome – nur Safari kann Web-Apps installieren).
2. Unten auf **Teilen** (Quadrat mit Pfeil) tippen.
3. **„Zum Home-Bildschirm“** wählen → „Hinzufügen“.
4. Die App erscheint mit Dartscheiben-Icon und startet im Vollbild. Nach dem ersten Öffnen läuft
   sie auch ohne Internet.

## Updates
Nach Änderungen an den Dateien in `sw.js` die Zeile `const VERSION = 'dart-scorer-v1'` hochzählen
(z. B. `v2`) und den Ordner neu hochladen. Die App lädt die neue Version beim nächsten Start.

## Am PC testen
```
powershell -ExecutionPolicy Bypass -File serve.ps1
```
Dann im Browser <http://localhost:8765> öffnen (Strg+C beendet den Server).

## Hinweise
- Wenn du die Website-Daten in Safari löschst, sind auch die Statistiken weg.
- Unbenutzte Web-Apps kann iOS nach längerer Zeit (Wochen) aufräumen – dabei können
  gespeicherte Daten verloren gehen.
