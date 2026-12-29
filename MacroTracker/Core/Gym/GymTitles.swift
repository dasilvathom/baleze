import Foundation

/// Découpe un titre Hevy comme « Lundi - Full body A (Pecs + Quadriceps) » : jour, nom et détail.
struct GymTitle: Equatable {
    var name: String
    var detail = ""
    /// De 1 (lundi) à 7 (dimanche).
    var day: Int?

    static let days = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    init(_ title: String) {
        let separators = CharacterSet(charactersIn: "-–—:, ").union(.whitespacesAndNewlines)
        var rest = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for (i, d) in Self.days.enumerated() where rest.lowercased().hasPrefix(d) {
            let after = rest.dropFirst(d.count)
            // « Lundigym » n'est pas un lundi
            guard after.first.map({ !$0.isLetter }) ?? true else { continue }
            day = i + 1
            rest = String(after).trimmingCharacters(in: separators)
        }
        if rest.hasSuffix(")"), let open = rest.lastIndex(of: "(") {
            detail = Self.sentence(String(rest[rest.index(after: open)...].dropLast()))
            rest = String(rest[..<open]).trimmingCharacters(in: separators)
        }
        if rest.isEmpty { (rest, detail) = (detail, "") } else { rest = Self.sentence(rest) }
        name = rest.isEmpty ? title.trimmingCharacters(in: .whitespacesAndNewlines) : rest
        if name.isEmpty { name = "Séance" }
    }

    /// « Dos + Biceps + Abdos » devient « Dos, biceps et abdos ».
    private static func sentence(_ text: String) -> String {
        let parts = text.components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard parts.count > 1, let last = parts.last else { return parts.first ?? "" }
        let small = { (s: String) in s.prefix(1).lowercased() + s.dropFirst() }
        return ([parts[0]] + parts.dropFirst().dropLast().map(small)).joined(separator: ", ") + " et " + small(last)
    }

    /// Nom d'exercice de Hevy sans majuscule à chaque mot : « Curl biceps (barre EZ) ».
    static func exercise(_ title: String) -> String {
        let kept: Set = ["EZ", "T", "V", "Y", "L", "TRX", "SZ", "RDL", "HIIT"]
        let words = title.split(separator: " ").map { word -> String in
            kept.contains(word.trimmingCharacters(in: .punctuationCharacters)) ? String(word) : word.lowercased()
        }
        let text = words.joined(separator: " ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
