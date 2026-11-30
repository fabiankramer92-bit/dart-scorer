import SwiftUI

struct SettingsView: View {
    @AppStorage("autoBooking") private var autoBooking = true

    var body: some View {
        Form {
            Section {
                Toggle("Automatische Punktebuchung", isOn: $autoBooking)
            } footer: {
                Text("Aus: Jeder erkannte Pfeil muss bestätigt werden. An: Nur unsichere Würfe landen in der Korrekturwarteschlange.")
            }
            Section("Kamera-Aufstellung") {
                Text("Das Smartphone kann frei positioniert werden. Empfehlung: Scheibe vollständig im Bild, möglichst frontal, mindestens halbe Bildhöhe, gute Beleuchtung ohne harte Schatten.")
                    .font(.footnote)
            }
            Section("Datenschutz") {
                Text("Alle Bilder werden ausschließlich auf diesem Gerät verarbeitet. Es gibt keine Cloud- oder KI-API-Verbindung.")
                    .font(.footnote)
            }
            #if INTERNAL_TOOLS
            // Nur in Debug-/Internal-Builds kompiliert – nicht Bestandteil der App-Store-Version.
            Section("Intern") {
                NavigationLink("Entwicklungs- und Testmodus") { DevModeView() }
            }
            #endif
        }
        .navigationTitle("Einstellungen")
    }
}
