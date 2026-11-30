import Foundation

/// How much effort an adult has to spend before earning a temporary unlock pass.
enum FrictionLevel: Int, Codable, CaseIterable, Identifiable {
    case breathing = 1
    case intentPrompt = 2
    case hardPuzzle = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .breathing: return "15-second breathing"
        case .intentPrompt: return "Intent prompt"
        case .hardPuzzle: return "Logic puzzle"
        }
    }

    var detail: String {
        switch self {
        case .breathing:
            return "Breathe for 15 seconds right on the shield, then unlock."
        case .intentPrompt:
            return "Write down why you are opening the app before unlocking."
        case .hardPuzzle:
            return "Solve three mental-math problems in a row before unlocking."
        }
    }

    var symbolName: String {
        switch self {
        case .breathing: return "wind"
        case .intentPrompt: return "text.bubble"
        case .hardPuzzle: return "function"
        }
    }

    /// Shield extensions cannot show text fields, so harder challenges run in the main app.
    var requiresMainApp: Bool { self != .breathing }

    var requiresFullAccess: Bool { self != .breathing }
}

/// A single mental-math question used by `FrictionLevel.hardPuzzle`.
struct MathPuzzle: Equatable {
    let multiplicand: Int
    let multiplier: Int
    let addend: Int
    let subtrahend: Int

    static let requiredStreak = 3

    var question: String {
        "\(multiplicand) × \(multiplier) + \(addend) − \(subtrahend)"
    }

    var answer: Int {
        multiplicand * multiplier + addend - subtrahend
    }

    func isCorrect(_ input: String) -> Bool {
        Int(input.trimmingCharacters(in: .whitespacesAndNewlines)) == answer
    }

    static func random<G: RandomNumberGenerator>(using generator: inout G) -> MathPuzzle {
        MathPuzzle(
            multiplicand: Int.random(in: 12...29, using: &generator),
            multiplier: Int.random(in: 3...9, using: &generator),
            addend: Int.random(in: 11...99, using: &generator),
            // Capped so the answer is always positive: the number pad has no minus key.
            subtrahend: Int.random(in: 11...39, using: &generator)
        )
    }

    static func random() -> MathPuzzle {
        var generator = SystemRandomNumberGenerator()
        return random(using: &generator)
    }
}

/// Validation for `FrictionLevel.intentPrompt`.
enum IntentValidator {
    static let minimumWords = 4
    static let minimumCharacters = 15

    static func isMeaningful(_ text: String) -> Bool {
        let words = text.split(whereSeparator: { $0.isWhitespace })
        let characters = words.reduce(0) { $0 + $1.count }
        return words.count >= minimumWords
            && characters >= minimumCharacters
            && Set(words.map { $0.lowercased() }).count >= 3
    }
}
