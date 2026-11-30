import SwiftData
import SwiftUI
import GameEngine

struct NewGameView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PlayerRecord.createdAt) private var knownPlayers: [PlayerRecord]

    enum ModeChoice: String, CaseIterable, Identifiable {
        case x301 = "301", x501 = "501", x701 = "701", cricket = "Cricket"
        var id: String { rawValue }
    }

    @State private var playerNames: [String] = ["Spieler 1", "Spieler 2"]
    @State private var mode: ModeChoice = .x501
    @State private var inRule: InRule = .straight
    @State private var outRule: OutRule = .double
    @State private var legs = 3
    @State private var sets = 1
    @State private var useCamera = true
    @State private var session: GameSession?
    @State private var error: String?

    var body: some View {
        Form {
            Section("Spieler") {
                ForEach(playerNames.indices, id: \.self) { i in
                    TextField("Name", text: $playerNames[i])
                }
                .onDelete { playerNames.remove(atOffsets: $0) }
                if playerNames.count < 8 {
                    Button("Spieler hinzufügen", systemImage: "plus") { playerNames.append("Spieler \(playerNames.count + 1)") }
                }
                if !knownPlayers.isEmpty {
                    Menu("Bekannten Spieler einfügen") {
                        ForEach(knownPlayers) { p in Button(p.name) { playerNames.append(p.name) } }
                    }
                }
            }
            Section("Modus") {
                Picker("Spiel", selection: $mode) {
                    ForEach(ModeChoice.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if mode != .cricket {
                    Picker("Start", selection: $inRule) {
                        Text("Straight In").tag(InRule.straight)
                        Text("Double In").tag(InRule.double)
                        Text("Master In").tag(InRule.master)
                    }
                    Picker("Finish", selection: $outRule) {
                        Text("Double Out").tag(OutRule.double)
                        Text("Master Out").tag(OutRule.master)
                        Text("Straight Out").tag(OutRule.straight)
                    }
                }
                Stepper("Legs pro Set (first to): \(legs)", value: $legs, in: 1...11)
                Stepper("Sets (first to): \(sets)", value: $sets, in: 1...7)
            }
            Section {
                Toggle("Automatische Erkennung per Kamera", isOn: $useCamera)
            } footer: {
                Text("Ohne Kamera wird manuell eingetragen. Die Erkennung läuft vollständig auf dem Gerät.")
            }
            Button("Spiel starten") { start() }
                .buttonStyle(.borderedProminent)
                .disabled(playerNames.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.isEmpty)
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Neues Spiel")
        .fullScreenCover(item: Binding(get: { session.map(SessionBox.init) }, set: { session = $0?.session })) { box in
            GameView(session: box.session, useCamera: useCamera)
        }
    }

    private func start() {
        let names = playerNames.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let players = names.map { name -> Player in
            if let existing = knownPlayers.first(where: { $0.name == name }) { return existing.player }
            let rec = PlayerRecord(name: name)
            context.insert(rec)
            return rec.player
        }
        let gameMode: GameMode = switch mode {
        case .x301: .x01(X01Settings(startScore: 301, inRule: inRule, outRule: outRule))
        case .x501: .x01(X01Settings(startScore: 501, inRule: inRule, outRule: outRule))
        case .x701: .x01(X01Settings(startScore: 701, inRule: inRule, outRule: outRule))
        case .cricket: .cricket
        }
        do {
            session = try GameSession(players: players, settings: MatchSettings(mode: gameMode, legsToWinSet: legs, setsToWinMatch: sets), context: context)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Identifiable-Hülle für `fullScreenCover(item:)`.
struct SessionBox: Identifiable {
    let session: GameSession
    var id: ObjectIdentifier { ObjectIdentifier(session) }
}
