import Foundation

/// Objectif « Auto » : calories et macros calculées d'après la dépense du jour.
enum AutoGoal {
    // Tous les réglages de la règle sont ici.
    /// Part de la dépense à manger : léger déficit en sèche, petit surplus en prise de masse pour limiter le gras.
    static func share(_ p: Phase) -> Double {
        switch p {
        case .cut: return 0.85
        case .maintain: return 1
        case .bulk: return 1.08
        }
    }
    /// Grammes par kg.
    static func protein(_ p: Phase) -> Double {
        switch p {
        case .cut: return 2.1
        case .maintain: return 2
        case .bulk: return 1.8
        }
    }
    static func fat(_ p: Phase) -> Double {
        switch p {
        case .cut: return 0.85
        case .maintain, .bulk: return 1
        }
    }
    /// Lipides par kg en dessous desquels on ne descend pas pour laisser de la place aux glucides.
    static let leastFat = 0.6
    static let fiber = 35.0
    /// Heures où l'on marche : la moyenne des pas est répartie dessus.
    static let awake = 7.0...23.0
    /// Une séance prévue et pas faite ne compte plus à partir de cette heure.
    static let givesUpAt = 21.0
    /// En dessous, l'objectif affiché ne bouge pas.
    static let step = 25.0

    /// Même convention que les autres objectifs : 4, 4 et 9 kcal par g, fibres non comptées à part.
    static func targets(spent: Double, _ b: AutoBody) -> Macros {
        let wanted = spent * share(b.phase)
        // Jamais sous le métabolisme de base, même après l'arrondi
        let kcal = wanted <= b.basal ? (b.basal / 5).rounded(.up) * 5 : max((wanted / 5).rounded() * 5, (b.basal / 5).rounded(.up) * 5)
        let prot = (protein(b.phase) * b.kg).rounded()
        var lip = (fat(b.phase) * b.kg).rounded()
        if kcal < 4 * prot + 9 * lip { lip = min(lip, max(((kcal - 4 * prot) / 9).rounded(.down), (leastFat * b.kg).rounded())) }
        return Macros(kcal: kcal, prot: prot, gluc: max(((kcal - 4 * prot - 9 * lip) / 4).rounded(), 0), lip: lip, fibr: fiber)
    }

    /// Part de la journée de marche qui reste.
    static func left(_ now: Date) -> Double {
        min(max((awake.upperBound - hour(now)) / (awake.upperBound - awake.lowerBound), 0), 1)
    }

    static func hour(_ now: Date) -> Double {
        let c = GymWeek.calendar.dateComponents([.hour, .minute], from: now)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }
}

/// Mesures du jour, gardées avec lui : changer de poids ou de période ne touche pas aux jours passés.
struct AutoBody: Codable, Equatable {
    var kg: Double
    var cm: Double
    var basal: Double
    var phase: Phase

    /// nil si une mesure manque.
    init?(_ s: AppSettings, today: String) {
        guard let kg = s.weightKg, let cm = s.heightCm,
              let basal = DailyEnergy.basal(weightKg: kg, heightCm: cm, birthYear: s.birthYear, sex: s.sex, today: today) else { return nil }
        self.kg = kg; self.cm = cm; self.basal = basal; phase = s.phase
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kg = try c.decode(Double.self, forKey: .kg)
        cm = try c.decode(Double.self, forKey: .cm)
        basal = try c.decode(Double.self, forKey: .basal)
        phase = c.read(.phase) ?? .cut
    }
}

/// Objectif Auto d'un jour et la dépense dont il vient.
struct AutoDay: Codable, Equatable {
    var body: AutoBody
    var walk: Double
    var sport: Double
    /// La séance comptée est prévue, pas encore faite.
    var isPlanned = false
    /// Repris de la veille en attendant les données du jour.
    var isGuess = false
    var targets: Macros

    var spent: Double { body.basal * DailyEnergy.seatedLevel + walk + sport }

    init(_ body: AutoBody, walk: Double, sport: Double, isPlanned: Bool = false) {
        self.body = body; self.walk = walk; self.sport = sport; self.isPlanned = isPlanned
        targets = Macros()
        targets = AutoGoal.targets(spent: spent, body)
    }

    /// Jour en cours. `steps` : pas déjà faits, sans ceux des séances. `usual` : pas d'une journée moyenne.
    /// `planned` : dépense de la séance prévue, comptée seulement si aucune n'est faite.
    init(_ body: AutoBody, now: Date, steps: Int, usual: Double?, done: [Double], planned: Double?, isTraining: Bool = false) {
        let expected = Double(max(steps, 0)) + (usual ?? 0) * AutoGoal.left(now)
        let waits = done.isEmpty && planned != nil && (isTraining || AutoGoal.hour(now) < AutoGoal.givesUpAt)
        self.init(body, walk: StepCalories(steps: Int(expected.rounded()), weightKg: body.kg, heightCm: body.cm)?.kcal ?? 0,
                  sport: waits ? planned ?? 0 : done.reduce(0, +), isPlanned: waits)
    }

    /// Faux si la différence est trop petite pour changer l'objectif affiché.
    func replaces(_ old: AutoDay?) -> Bool {
        guard let old, !old.isGuess, old.body.phase == body.phase, old.isPlanned == isPlanned, isPlanned || abs(old.sport - sport) < 1 else { return true }
        return abs(old.targets.kcal - targets.kcal) >= AutoGoal.step
    }
}

/// Choix « Auto » et ses derniers jours. Facultatif dans le journal : une version plus ancienne de l'app l'ignore.
struct AutoState: Codable, Equatable {
    var isOn = true
    var days: [String: AutoDay] = [:]
}

extension GymLibrary {
    /// Dépense attendue de la séance prévue aujourd'hui : moyenne des 3 dernières fois de cette routine, sinon des 5 dernières séances.
    func plannedKcal(now: Date, weightKg: Double?) -> Double? {
        guard let next = nextRoutine(now), next.days == 0 else { return nil }
        let start = GymWeek.calendar.startOfDay(for: now), before = workouts.filter { $0.start < start }.sorted { $0.start > $1.start }
        let same = before.filter { $0.routineID == next.routine.id }.prefix(3), used = same.isEmpty ? before.prefix(5) : same
        let byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let all = used.compactMap { $0.session(byID).kcal(weightKg: weightKg) }
        return all.isEmpty ? nil : all.reduce(0, +) / Double(all.count)
    }
}
