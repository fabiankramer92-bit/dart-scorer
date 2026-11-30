import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            NavigationStack { NewGameView() }
                .tabItem { Label("Spiel", systemImage: "target") }
            NavigationStack { StatisticsView() }
                .tabItem { Label("Statistik", systemImage: "chart.bar") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Einstellungen", systemImage: "gear") }
        }
    }
}
