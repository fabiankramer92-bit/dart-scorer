import Foundation

/// Getroffenes Feld.
public enum Segment: Sendable, Hashable, Codable, CustomStringConvertible {
    case miss
    case single(Int)
    case double(Int)
    case triple(Int)
    case outerBull   // 25
    case bull        // 50 (zählt als Double)

    public var points: Int {
        switch self {
        case .miss: 0
        case .single(let n): n
        case .double(let n): 2 * n
        case .triple(let n): 3 * n
        case .outerBull: 25
        case .bull: 50
        }
    }

    public var multiplier: Int {
        switch self {
        case .miss: 0
        case .single, .outerBull: 1
        case .double, .bull: 2
        case .triple: 3
        }
    }

    /// Basiszahl (1–20, 25 für Bull-Bereich, 0 für Miss). Wird z. B. für Cricket benötigt.
    public var number: Int {
        switch self {
        case .miss: 0
        case .single(let n), .double(let n), .triple(let n): n
        case .outerBull, .bull: 25
        }
    }

    public var isDouble: Bool { multiplier == 2 }

    public var description: String {
        switch self {
        case .miss: "Miss"
        case .single(let n): "S\(n)"
        case .double(let n): "D\(n)"
        case .triple(let n): "T\(n)"
        case .outerBull: "25"
        case .bull: "Bull"
        }
    }

    /// Validiert manuell eingegebene Segmente.
    public var isValid: Bool {
        switch self {
        case .miss, .outerBull, .bull: true
        case .single(let n), .double(let n), .triple(let n): (1...20).contains(n)
        }
    }

    /// Alle 62 gültigen Segmente (für Checkout-Suche und UI).
    public static let all: [Segment] = {
        var result: [Segment] = [.miss]
        for n in 1...20 {
            result += [.single(n), .double(n), .triple(n)]
        }
        result += [.outerBull, .bull]
        return result
    }()
}
