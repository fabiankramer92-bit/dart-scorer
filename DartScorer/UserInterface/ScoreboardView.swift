import SwiftUI
import GameEngine
import Statistics

struct ScoreboardView: View {
    let state: MatchState

    var body: some View {
        let stats = StatisticsCalculator.compute(state)
        VStack(spacing: 6) {
            ForEach(state.players.indices, id: \.self) { i in
                HStack {
                    Image(systemName: i == state.currentPlayer && !state.isFinished ? "arrowtriangle.right.fill" : "circle")
                        .foregroundStyle(i == state.currentPlayer ? Color.accentColor : .clear)
                        .frame(width: 16)
                    Text(state.players[i].name).font(.headline).lineLimit(1)
                    Spacer()
                    if state.settings.setsToWinMatch > 1 {
                        Text("S \(state.setsWon[i])").font(.caption.monospaced())
                    }
                    Text("L \(state.legsWonInSet[i])").font(.caption.monospaced())
                    Text(String(format: "Ø %.1f", stats[i].threeDartAverage))
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                    Text(mainValue(i))
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        .frame(minWidth: 80, alignment: .trailing)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(i == state.currentPlayer ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
            }
            if case .cricket = state.settings.mode { CricketGrid(state: state) }
        }
    }

    private func mainValue(_ i: Int) -> String {
        switch state.settings.mode {
        case .x01: "\(state.legStates[i].remaining)"
        case .cricket: "\(state.legStates[i].cricketPoints)"
        }
    }
}

struct CricketGrid: View {
    let state: MatchState

    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 2) {
            GridRow {
                Text("")
                ForEach(state.players.indices, id: \.self) { Text(state.players[$0].name).font(.caption2).lineLimit(1) }
            }
            ForEach(Cricket.targets, id: \.self) { n in
                GridRow {
                    Text(n == 25 ? "Bull" : "\(n)").font(.caption.bold())
                    ForEach(state.players.indices, id: \.self) { p in
                        Text(symbol(state.legStates[p].marks[n, default: 0])).font(.body.monospaced())
                    }
                }
            }
        }
    }

    private func symbol(_ marks: Int) -> String {
        switch marks {
        case 0: "·"
        case 1: "/"
        case 2: "X"
        default: "Ⓧ"
        }
    }
}
