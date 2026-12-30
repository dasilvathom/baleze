import Foundation

struct AppSettings: Codable, Equatable {
    var targets: [String: Macros] = [:]
    /// Noms choisis pour les types de jour, tels que saisis.
    var dayNames: [String: String] = [:]
    var presets: [Preset] = Preset.defaults
    var hiddenDays: Set<String> = []
    /// Types de jour supprimés. Leur identifiant reste lisible pour les jours passés.
    var deletedDays: Set<String> = []
    var stepsEnabled = false
    var weightKg: Double?
    var heightCm: Double?
    /// Valeur corrigée à la main : celle de Santé ne la remplace plus.
    var weightIsManual = false
    var heightIsManual = false
    /// Demandés seulement pour la dépense de base.
    var sex: Sex?
    var birthYear: Int?
    var phase = Phase.cut
    /// Jour du dernier changement de période. nil : jamais changée, ou avant cette version.
    var phaseSince: String?
    /// Objectifs liés deux par deux : jour de repos et jour de séance.
    var pairs: [DayPair] = []

    init() {}

    // Lecture tolérante : un réglage ajouté dans une version future ne fait pas perdre les autres.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        targets = try c.decodeIfPresent([String: Macros].self, forKey: .targets) ?? [:]
        dayNames = try c.decodeIfPresent([String: String].self, forKey: .dayNames) ?? [:]
        presets = try c.decodeIfPresent([Preset].self, forKey: .presets) ?? Preset.defaults
        hiddenDays = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenDays) ?? []
        deletedDays = try c.decodeIfPresent(Set<String>.self, forKey: .deletedDays) ?? []
        stepsEnabled = try c.decodeIfPresent(Bool.self, forKey: .stepsEnabled) ?? false
        weightKg = try c.decodeIfPresent(Double.self, forKey: .weightKg)
        heightCm = try c.decodeIfPresent(Double.self, forKey: .heightCm)
        weightIsManual = try c.decodeIfPresent(Bool.self, forKey: .weightIsManual) ?? false
        heightIsManual = try c.decodeIfPresent(Bool.self, forKey: .heightIsManual) ?? false
        sex = try c.decodeIfPresent(Sex.self, forKey: .sex)
        birthYear = try c.decodeIfPresent(Int.self, forKey: .birthYear)
        // Une période inconnue ne fait pas perdre le reste
        phase = c.read(.phase) ?? .cut
        phaseSince = c.read(.phaseSince)
        pairs = (c.readList(.pairs) as [DayPair]).filter { $0.rest != $0.gym }
    }

    func targets(for day: DayType) -> Macros { targets[day.rawValue] ?? day.defaultTargets }
    /// Nom affiché : celui choisi, ou celui d'origine si le champ est vide.
    func label(for day: DayType) -> String {
        let name = (dayNames[day.rawValue] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? day.defaultLabel : name
    }
    func isVisible(_ day: DayType) -> Bool { !hiddenDays.contains(day.rawValue) }
    /// Types de jour qui n'ont pas été supprimés.
    var days: [DayType] { DayType.allCases.filter { !deletedDays.contains($0.rawValue) } }
    var visibleDays: [DayType] { days.filter(isVisible) }
    /// Paire de cet objectif. Une paire dont un objectif est masqué ne fait rien.
    func pair(of d: DayType) -> DayPair? { pairs.first { $0.has(d) && isVisible($0.rest) && isVisible($0.gym) } }
}

struct DayPair: Codable, Equatable, Identifiable {
    var rest: DayType
    var gym: DayType
    var id: String { rest.rawValue }
    func has(_ d: DayType) -> Bool { rest == d || gym == d }
}

/// Journée passée à l'objectif de séance, et de quoi revenir en arrière.
struct DaySwitch: Codable, Equatable {
    var from: DayType
    var to: DayType
    /// Objectifs d'avant, pour un jour passé.
    var targets: Macros
}

/// Tout ce que l'app enregistre : le journal du jour, les 7 derniers jours et les réglages.
struct Journal: Codable, Equatable {
    static let historyDays = 7

    private(set) var date: String
    private(set) var day: DayType = .dietSport
    private(set) var foods: [Food] = []
    private(set) var history: [String: DayRecord] = [:]
    private(set) var settings = AppSettings()
    /// Jours changés par une séance. Facultatifs : un journal écrit par une version plus ancienne reste lisible, et l'inverse aussi.
    private(set) var switches: [String: DaySwitch]?
    /// Dernier jour dont l'objectif du matin a été choisi.
    private(set) var started: String?
    /// Objectif Auto. Facultatif, comme `switches`.
    private(set) var auto: AutoState?

    init(today: String) { date = today }

    /// Auto choisi. Sans ses mesures, le dernier objectif choisi reste en place.
    var isAuto: Bool { auto?.isOn == true }
    /// Calcul du jour, si Auto est choisi et possible.
    var autoDay: AutoDay? { isAuto ? auto?.days[date] : nil }
    var targets: Macros { autoDay?.targets ?? settings.targets(for: day) }
    var totals: Macros { foods.reduce(Macros()) { $0 + $1.macros } }

    // MARK: Changement de jour

    /// À appeler à l'ouverture et au retour dans l'app. Le jour précédent est déjà dans l'historique.
    @discardableResult
    mutating func rollOver(to today: String) -> Bool {
        guard today != date else { return false }
        sync()
        // Jour déjà ouvert, quand la date a reculé (voyage, horloge changée) ou revient ensuite
        let known = history[today]
        if var guess = autoDay, auto?.days[today] == nil {
            guess.isGuess = true
            auto?.days[today] = guess
        }
        date = today
        foods = known?.foods ?? []
        if let d = known?.day, settings.isVisible(d) { (day, started) = (d, today) }
        sync()
        return true
    }

    private mutating func sync() {
        history[date] = foods.isEmpty ? nil : DayRecord(day: day, foods: foods, targets: targets)
        let start = DateKey.adding(-Self.historyDays, to: date)
        history = history.filter { $0.key >= start }
        if let s = switches { switches = s.filter { $0.key >= start } }
        if let a = auto { auto?.days = a.days.filter { $0.key >= start } }
    }

    // MARK: Journal du jour

    /// Choix à la main : une séance supprimée ensuite n'y touche plus.
    mutating func setDay(_ newDay: DayType) {
        day = newDay
        auto?.isOn = false
        auto?.days[date] = nil
        switches?[date] = nil
        started = date
        sync()
    }

    // MARK: Auto

    /// Reste choisi les jours suivants, jusqu'à `setDay`.
    mutating func setAuto() {
        auto = AutoState(days: auto?.days ?? [:])
        switches?[date] = nil
        started = date
        sync()
    }

    /// Nouveau calcul du jour. nil si une mesure manque.
    mutating func updateAuto(_ new: AutoDay?) {
        guard isAuto, new?.replaces(auto?.days[date]) ?? true else { return }
        auto?.days[date] = new
        sync()
    }

    /// Fige les jours finis avec leur vraie dépense, et les mesures et la période qu'ils avaient.
    mutating func settleAuto(walk: [String: Int], sessions: [GymSession]?) {
        for (key, d) in auto?.days ?? [:] where key < date {
            guard let steps = walk[key], let walked = StepCalories(steps: steps, weightKg: d.body.kg, heightCm: d.body.cm)?.kcal else { continue }
            let sport = (sessions ?? []).filter { DateKey.from($0.start) == key }.reduce(0) { $0 + ($1.kcal(weightKg: d.body.kg) ?? 0) }
            let real = AutoDay(d.body, walk: walked, sport: sport)
            auto?.days[key] = real
            history[key]?.targets = real.targets
        }
    }

    mutating func add(name: String, macros: Macros) {
        foods.append(Food(name: name, macros: macros))
        sync()
    }

    mutating func remove(_ id: UUID) {
        foods.removeAll { $0.id == id }
        sync()
    }

    mutating func clearDay() { foods = []; sync() }

    // MARK: Objectifs liés

    /// Une fois par jour : objectif de séance si une routine est prévue, sinon de repos. Sans paire, rien ne bouge.
    mutating func startDay(planned: Bool) {
        guard started != date else { return }
        started = date
        if !isAuto, let p = settings.pair(of: day) { day = planned ? p.gym : p.rest }
        sync()
    }

    /// Ce jour suit Auto : les paires ne s'y appliquent pas.
    func isAuto(on key: String) -> Bool { key == date ? isAuto : auto?.days[key] != nil }

    private func objective(on key: String) -> DayType? { key == date ? day : history[key]?.day }

    /// Changement qu'une séance de ce jour ferait. nil si rien ne bouge.
    func change(on key: String) -> DaySwitch? {
        guard !isAuto(on: key), let d = objective(on: key), let p = settings.pair(of: d), p.rest == d else { return nil }
        return DaySwitch(from: d, to: p.gym, targets: key == date ? targets : history[key]?.targets ?? settings.targets(for: d))
    }

    mutating func sessionDone(on key: String) {
        guard let c = change(on: key) else { return }
        switches = (switches ?? [:]).merging([key: c]) { $1 }
        put(c.to, settings.targets(for: c.to), on: key)
    }

    /// Plus aucune séance ce jour-là : retour à l'objectif d'avant.
    mutating func sessionsGone(on key: String) {
        guard let s = switches?[key] else { return }
        switches?[key] = nil
        guard !isAuto(on: key), objective(on: key) == s.to, !settings.deletedDays.contains(s.from.rawValue) else { return }
        put(s.from, s.targets, on: key)
    }

    private mutating func put(_ d: DayType, _ t: Macros, on key: String) {
        if key == date {
            day = d
        } else {
            history[key]?.day = d
            history[key]?.targets = t
        }
        sync()
    }

    /// Lie deux objectifs. Chacun n'est que dans une paire.
    mutating func link(rest: DayType, gym: DayType, replacing old: DayPair? = nil) {
        guard rest != gym else { return }
        let new = DayPair(rest: rest, gym: gym), at = settings.pairs.firstIndex { $0 == old }
        if let at { settings.pairs[at] = new } else { settings.pairs.append(new) }
        settings.pairs.removeAll { $0 != new && ($0.has(rest) || $0.has(gym)) }
    }

    mutating func unlink(_ p: DayPair) { settings.pairs.removeAll { $0 == p } }

    // MARK: Réglages

    mutating func setTarget(_ value: Double, _ key: MacroKey, for d: DayType) {
        var t = settings.targets(for: d)
        t[key] = value
        settings.targets[d.rawValue] = t
        sync()
    }

    mutating func rename(_ d: DayType, to name: String) { settings.dayNames[d.rawValue] = name }

    /// Supprime un type de jour, sauf le dernier. Les jours passés gardent leurs objectifs.
    mutating func deleteDay(_ d: DayType) {
        guard settings.days.contains(where: { $0 != d }) else { return }
        settings.deletedDays.insert(d.rawValue)
        settings.pairs.removeAll { $0.has(d) }
        // Il ne restait que des types masqués : on en réaffiche un
        if settings.visibleDays.isEmpty, let first = settings.days.first { settings.hiddenDays.remove(first.rawValue) }
        if day == d, let first = settings.visibleDays.first { day = first; sync() }
    }

    /// Affiche ou masque un type de jour. Il en reste toujours au moins un.
    mutating func setVisible(_ visible: Bool, _ d: DayType) {
        if visible {
            settings.hiddenDays.remove(d.rawValue)
        } else if settings.visibleDays.contains(where: { $0 != d }) {
            settings.hiddenDays.insert(d.rawValue)
        }
        if !settings.isVisible(day), let first = settings.visibleDays.first { day = first; sync() }
    }

    mutating func addPreset(_ p: Preset) { settings.presets.append(p) }
    mutating func updatePreset(_ p: Preset) {
        if let i = settings.presets.firstIndex(where: { $0.id == p.id }) { settings.presets[i] = p }
    }
    mutating func deletePreset(_ id: UUID) { settings.presets.removeAll { $0.id == id } }
    mutating func movePreset(_ id: UUID, by offset: Int) {
        guard let i = settings.presets.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard settings.presets.indices.contains(j) else { return }
        settings.presets.swapAt(i, j)
    }
    mutating func resetPresets() { settings.presets = Preset.defaults }

    mutating func setSteps(enabled: Bool) { settings.stepsEnabled = enabled }

    /// Saisie à la main. Une valeur différente de celle de Santé est gardée, même si Santé change ensuite.
    mutating func setBody(weightKg: Double?, heightCm: Double?, health: BodyMeasures = BodyMeasures()) {
        settings.weightKg = weightKg
        settings.heightCm = heightCm
        settings.weightIsManual = health.weightKg != nil && health.weightKg != weightKg
        settings.heightIsManual = health.heightCm != nil && health.heightCm != heightCm
    }

    mutating func setPhase(_ phase: Phase) {
        guard phase != settings.phase else { return }
        settings.phase = phase
        settings.phaseSince = date
    }

    mutating func setProfile(sex: Sex?, birthYear: Int?) {
        settings.sex = sex
        settings.birthYear = birthYear
    }

    /// Reprend le poids et la taille de Santé, sauf ceux corrigés à la main. Une valeur absente ne change rien.
    mutating func applyHealth(_ m: BodyMeasures) {
        if let w = m.weightKg, !settings.weightIsManual { settings.weightKg = w }
        if let h = m.heightCm, !settings.heightIsManual { settings.heightCm = h }
    }

    // MARK: Moyennes

    /// Jours passés, du plus récent au plus ancien. Aujourd'hui n'est pas fini, il fausserait la moyenne.
    var pastDays: [String] {
        let start = DateKey.adding(-Self.historyDays, to: date)
        return history.keys.filter { $0 >= start && $0 < date && !(history[$0]?.foods.isEmpty ?? true) }.sorted(by: >)
    }

    /// Les 7 jours avant aujourd'hui, du plus récent au plus ancien, même sans aucun aliment noté.
    var lastDays: [String] { DateKey.before(date, count: Self.historyDays) }

    mutating func setExcluded(_ excluded: Bool, _ key: String) { history[key]?.excluded = excluded }

    struct Average: Equatable {
        var days: Int
        var eaten: Macros
        var targets: Macros
    }

    /// Moyenne par jour sur les jours comptés, ou nil si aucun ne l'est.
    var average: Average? {
        let records = pastDays.compactMap { history[$0] }.filter { !$0.excluded }
        guard !records.isEmpty else { return nil }
        let n = Double(records.count)
        var eaten = Macros(), targets = Macros()
        for k in MacroKey.allCases {
            eaten[k] = records.reduce(0) { $0 + $1.totals[k] } / n
            targets[k] = records.reduce(0) { $0 + $1.targets[k] } / n
        }
        return Average(days: records.count, eaten: eaten, targets: targets)
    }
}

/// Lit et écrit le journal. Un fichier abîmé est copié à côté avant d'être remplacé.
struct JournalFile {
    let url: URL

    /// nil sans journal. Erreur si le fichier existe et ne peut pas être ouvert : il ne faut alors rien écrire par-dessus.
    func load() throws -> Journal? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        if let saved = try? JSONDecoder().decode(Journal.self, from: data) { return saved }
        try data.write(to: url.deletingPathExtension().appendingPathExtension("illisible.json"), options: .atomic)
        return nil
    }

    func save(_ journal: Journal) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(journal).write(to: url, options: .atomic)
    }
}
