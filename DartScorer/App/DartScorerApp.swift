import SwiftData
import SwiftUI

@main
struct DartScorerApp: App {
    @State private var services = AppServices()
    private let container: ModelContainer

    init() {
        do {
            container = try PersistenceController.makeContainer()
        } catch {
            fatalError("Lokale Datenbank konnte nicht geöffnet werden: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(services)
        }
        .modelContainer(container)
    }
}
