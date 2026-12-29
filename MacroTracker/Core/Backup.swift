import Foundation

/// Fichier de sauvegarde : journal, réglages, séances, routines et exercices. Aucune clé : elles restent dans le trousseau.
struct Backup: Codable {
    /// 2 : avec les totaux par jour.
    static let format = 2

    var app = "Baleze"
    var format = Backup.format
    var date: Date
    var journal: Journal
    var bibliotheque: GymLibrary
    /// Absent des sauvegardes au format 1.
    var suivi: FollowUp?

    init(date: Date, journal: Journal, library: GymLibrary, followUp: FollowUp? = nil) {
        self.date = date
        self.journal = journal
        bibliotheque = library
        suivi = followUp
    }

    var data: Data {
        get throws {
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try e.encode(self)
        }
    }

    /// Le même contenu sans mise en page, pour les envois.
    var compact: Data {
        get throws {
            let e = JSONEncoder()
            e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return try e.encode(self)
        }
    }

    /// Lit une sauvegarde en entier, ou la refuse. La lecture de l'app ignore ce qu'elle ne comprend pas :
    /// ici, le moindre élément qui serait perdu fait refuser le fichier.
    static func read(_ data: Data) throws -> Backup {
        struct Head: Decodable { let app: String; let format: Int }
        guard let head = try? JSONDecoder().decode(Head.self, from: data), head.app == "Baleze" else { throw FormatError("Ce fichier n'est pas une sauvegarde de Balèze, ou il est abîmé.") }
        guard head.format <= format else { throw FormatError("Cette sauvegarde vient d'une version plus récente de Balèze.") }
        guard let b = try? JSONDecoder().decode(Backup.self, from: data), b.bibliotheque.version <= GymLibrary.currentVersion, b.suivi?.version ?? 1 <= FollowUp.currentVersion,
              let before = try? JSONSerialization.jsonObject(with: data), let after = try? JSONSerialization.jsonObject(with: b.data), covers(before, after)
        else { throw FormatError("Cette sauvegarde est abîmée. Rien n'a été changé.") }
        return b
    }

    /// Tout ce que contient `a` se retrouve dans `b`.
    private static func covers(_ a: Any, _ b: Any) -> Bool {
        if a is NSNull { return true }
        if let a = a as? [String: Any] {
            guard let b = b as? [String: Any] else { return false }
            return a.allSatisfy { k, v in v is NSNull || (b[k].map { covers(v, $0) } ?? false) }
        }
        if let a = a as? [Any] {
            guard let b = b as? [Any], a.count == b.count else { return false }
            if zip(a, b).allSatisfy({ covers($0, $1) }) { return true }
            // Un ensemble n'a pas d'ordre
            if let x = a as? [String], let y = b as? [String] { return x.sorted() == y.sorted() }
            return false
        }
        if let a = a as? NSNumber, let b = b as? NSNumber { return a == b || abs(a.doubleValue - b.doubleValue) <= abs(a.doubleValue) * 1e-12 }
        return (a as? String) == (b as? String)
    }
}
