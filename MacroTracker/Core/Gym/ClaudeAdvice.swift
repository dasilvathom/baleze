import Foundation

/// Avis écrit par Claude dans `analyse.json`. L'app le lit et le montre, elle ne l'écrit jamais.
/// Pour retirer cette partie : `isOn` à faux.
struct ClaudeAdvice: Codable, Equatable {
    static let isOn = true
    static let path = "analyse.json"
    static let maxPoints = 5

    struct Item: Codable, Equatable { var titre: String; var texte: String; var etat: String? }

    var format: Int
    var date: String
    var situation: [Item]
    var courtTerme: [Item]
    var moyenTerme: [Item]

    /// Lit le fichier en entier, ou le refuse en disant pourquoi.
    static func read(_ data: Data, today: String) throws -> ClaudeAdvice {
        func refuse(_ why: String) -> FormatError { FormatError("analyse.json n'a pas été pris : \(why)") }
        guard data.count <= 100_000, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let a = try? JSONDecoder().decode(ClaudeAdvice.self, from: data) else { throw refuse("il est illisible ou incomplet.") }
        guard a.format == 1 else { throw refuse("format \(a.format) inconnu.") }
        guard let d = DateKey.date(a.date), DateKey.from(d) == a.date, a.date <= DateKey.adding(1, to: today) else { throw refuse("la date n'est pas valable.") }
        guard Set(o.keys).isSubset(of: ["format", "date", "situation", "courtTerme", "moyenTerme"]) else { throw refuse("un champ est inconnu.") }
        let all = [a.situation, a.courtTerme, a.moyenTerme]
        guard all.contains(where: { !$0.isEmpty }) else { throw refuse("il est vide.") }
        for (name, l) in zip(["situation", "courtTerme", "moyenTerme"], all) {
            guard l.count <= maxPoints else { throw refuse("plus de \(maxPoints) points dans \(name).") }
            guard ((o[name] as? [[String: Any]]) ?? []).allSatisfy({ Set($0.keys).isSubset(of: ["titre", "texte", "etat"]) }) else { throw refuse("un champ est inconnu dans \(name).") }
            guard Set(l.map(\.titre)).count == l.count else { throw refuse("deux points ont le même titre dans \(name).") }
            for i in l {
                guard !i.titre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, i.titre.count <= 80, i.texte.count <= 400 else { throw refuse("un titre est vide, ou un texte est trop long, dans \(name).") }
                guard i.etat == nil || AnalysisPoint.State(rawValue: i.etat!) != nil else { throw refuse("un état est inconnu dans \(name).") }
            }
        }
        return a
    }

    static func points(_ l: [Item]) -> [AnalysisPoint] { l.map { AnalysisPoint(title: $0.titre, text: $0.texte, state: $0.etat.flatMap(AnalysisPoint.State.init) ?? .info) } }

    /// Plus de 14 jours.
    func isOld(today: String) -> Bool { date < DateKey.adding(-14, to: today) }
}
