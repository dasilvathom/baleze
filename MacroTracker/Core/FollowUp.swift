import Foundation

/// Total d'un jour terminé, sans le détail des aliments.
struct DayTotal: Codable, Equatable {
    /// Aliments notés. nil : rien de noté ce jour-là.
    var mange: Macros?
    /// Objectif suivi et ses valeurs, ce jour-là.
    var objectif: String?
    var cibles: Macros?
    /// Jour retiré des moyennes.
    var exclu: Bool?
    /// Pas, sans ceux faits pendant les séances.
    var pas: Int?
    var depense: Int?
    /// Moyenne des pesées du jour.
    var poids: Double?

    var isEmpty: Bool { self == DayTotal() }
}

/// Totaux des derniers mois : le journal ne garde que 7 jours. Dans son propre fichier, sans toucher au journal.
struct FollowUp: Codable, Equatable {
    static let currentVersion = 1
    static let maxDays = 180

    var version = FollowUp.currentVersion
    var jours: [String: DayTotal] = [:]

    /// Ajoute ce que l'app sait des jours terminés. Les 7 jours du journal font foi ; plus loin, rien de connu n'est effacé.
    mutating func update(_ journal: Journal, walk: [String: Int], sessions: [GymSession]?, weighIns: [WeighIn]) {
        let today = journal.date, week = Set(journal.lastDays)
        let weights = WeightPace.daily(weighIns)
        for key in week.union(walk.keys).union(weights.keys) where key < today {
            var d = jours[key] ?? DayTotal()
            if week.contains(key) {
                let r = journal.history[key].flatMap { $0.foods.isEmpty ? nil : $0 }
                d.mange = r?.totals
                d.objectif = r.map { journal.auto?.days[key] != nil ? "Auto" : journal.settings.label(for: $0.day) }
                d.cibles = r?.targets
                d.exclu = r?.excluded == true ? true : nil
            }
            if let n = walk[key] { d.pas = n }
            if let kg = weights[key] { d.poids = (kg * 100).rounded() / 100 }
            // Au-delà, le poids d'aujourd'hui fausserait une dépense déjà connue
            if week.contains(key) || d.depense == nil, let s = journal.spent(on: key, walk: walk, sessions: sessions) { d.depense = Int(s.rounded()) }
            jours[key] = d.isEmpty ? nil : d
        }
        let start = DateKey.adding(-Self.maxDays, to: today)
        jours = jours.filter { $0.key >= start && $0.key < today }
    }
}

/// `suivi/AAAA-MM.json`, écrit par l'app pour Claude.
struct FollowUpFile: Encodable {
    var format = 1
    var mois: String
    var jours: [String: DayTotal]

    static func all(_ f: FollowUp) -> [String: Data] {
        Dictionary(grouping: f.jours) { String($0.key.prefix(7)) }.reduce(into: [:]) { files, m in
            files["suivi/\(m.key).json"] = ClaudeText.json(FollowUpFile(mois: m.key, jours: Dictionary(uniqueKeysWithValues: m.value.map { ($0.key, $0.value) })))
        }
    }
}

extension Journal {
    /// Pas et séances de ce jour. nil si le poids ou la taille manque.
    func expense(on key: String, walk: [String: Int], sessions: [GymSession]?) -> DayExpense? {
        DayExpense(walkSteps: settings.stepsEnabled ? walk[key] : nil, sessions: sessions?.filter { DateKey.from($0.start) == key },
                   weightKg: settings.weightKg, heightCm: settings.heightCm)
    }

    /// Dépense totale du jour, base comprise. nil si une mesure ou les pas de ce jour manquent : elle serait trop basse.
    func spent(on key: String, walk: [String: Int], sessions: [GymSession]?) -> Double? {
        guard let e = expense(on: key, walk: walk, sessions: sessions), e.walk != nil,
              let basal = DailyEnergy.basal(weightKg: settings.weightKg, heightCm: settings.heightCm, birthYear: settings.birthYear, sex: settings.sex, today: date)
        else { return nil }
        return DailyEnergy.day(basal: basal, e)
    }
}

/// Kilos par semaine, d'après la droite qui passe au plus près de tous les jours pesés.
struct WeightPace: Equatable {
    let perWeek: Double
    let average: Double

    /// Poids moyen de chaque jour pesé.
    static func daily(_ all: [WeighIn]) -> [String: Double] {
        Dictionary(grouping: all.filter { StepCalories.weightRange.contains($0.kg) }) { DateKey.from($0.date) }.mapValues { d in d.reduce(0) { $0 + $1.kg } / Double(d.count) }
    }

    /// Jours pesés sur la période, aujourd'hui compris.
    static func count(_ byDay: [String: Double], days: Int, until today: String) -> Int {
        let start = DateKey.adding(1 - days, to: today)
        return byDay.keys.filter { $0 >= start && $0 <= today }.count
    }

    /// nil avec moins de 4 jours pesés, ou s'ils couvrent moins de la moitié de la période.
    init?(_ byDay: [String: Double], days: Int, until today: String) {
        let points = (0..<days).compactMap { i in byDay[DateKey.adding(i + 1 - days, to: today)].map { (x: Double(i), y: $0) } }
        guard points.count >= 4, let first = points.first, let last = points.last, last.x - first.x >= Double(days / 2) else { return nil }
        let n = Double(points.count), mx = points.reduce(0) { $0 + $1.x } / n, my = points.reduce(0) { $0 + $1.y } / n
        average = my
        perWeek = 7 * points.reduce(0) { $0 + ($1.x - mx) * ($1.y - my) } / points.reduce(0) { $0 + ($1.x - mx) * ($1.x - mx) }
    }
}
