import SwiftUI
import DartScoring

/// Schnelle manuelle Eingabe: Multiplikator wählen, dann Zahl.
struct ManualEntryPad: View {
    let onSegment: (Segment) -> Void
    let onBoard: () -> Void

    @State private var multiplier = 1

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Multiplikator", selection: $multiplier) {
                    Text("Single").tag(1)
                    Text("Double").tag(2)
                    Text("Triple").tag(3)
                }
                .pickerStyle(.segmented)
                Button("Scheibe", systemImage: "scope", action: onBoard)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
            }
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(1...20, id: \.self) { n in
                    Button("\(n)") { tap(n) }
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .buttonStyle(.plain)
            .font(.title3.monospacedDigit())
            HStack(spacing: 6) {
                padButton("Miss") { onSegment(.miss) }
                padButton("25") { onSegment(.outerBull) }
                padButton("Bull") { onSegment(.bull) }
            }
        }
    }

    private func tap(_ n: Int) {
        let seg: Segment = switch multiplier {
        case 2: .double(n)
        case 3: .triple(n)
        default: .single(n)
        }
        onSegment(seg)
        multiplier = 1
    }

    private func padButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
            .buttonStyle(.plain)
    }
}
