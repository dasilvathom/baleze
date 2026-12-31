import Foundation

/// Repos en cours. Tout part de l'heure de fin : rien n'est perdu si l'app est fermée ou l'iPhone verrouillé.
struct Rest: Codable, Equatable {
    /// Série qui vient d'être cochée.
    var setID: UUID
    var start: Date
    var end: Date

    func left(_ now: Date) -> TimeInterval { max(end.timeIntervalSince(now), 0) }
    /// Part du repos qui reste, de 1 à 0.
    func part(_ now: Date) -> Double {
        let total = end.timeIntervalSince(start)
        return total > 0 ? min(left(now) / total, 1) : 0
    }
}

/// Chronomètre d'une série à la durée.
struct SetTimer: Codable, Equatable {
    var setID: UUID
    var start: Date
}

/// Séance en cours à la salle. Écrite dans son fichier à chaque changement.
struct LiveWorkout: Codable, Equatable {
    /// Identifiant de la future séance : l'enregistrer deux fois ne crée pas de doublon.
    var id = UUID().uuidString
    var name: String
    var detail = ""
    var note = ""
    var start: Date
    /// Dernière série cochée, pour proposer la bonne durée si la séance a été oubliée ouverte.
    var lastActivity: Date
    var routineID: String?
    /// Lancée depuis la routine : ses exercices et ses séries en gardent les identifiants.
    var followsRoutine = false
    var entries: [ExerciseEntry] = []
    var done: Set<UUID> = []
    /// Exercice affiché en grand.
    var current: UUID?
    var rest: Rest?
    var timer: SetTimer?
    /// Exercices remplacés pendant la séance, par identifiant du nouveau.
    var swaps: [UUID: Swap] = [:]

    /// Séance libre.
    init(name: String = "Séance libre", now: Date = Date()) {
        self.name = name
        start = now
        lastActivity = now
    }

    init(routine r: Routine, library: GymLibrary, now: Date = Date()) {
        self.init(name: r.name, now: now)
        detail = r.detail
        routineID = r.id
        followsRoutine = true
        entries = r.entries.map { library.filled($0, routineID: r.id) }
        current = entries.first?.id
    }

    /// Refait une séance passée.
    init(repeating w: Workout, library: GymLibrary, now: Date = Date()) {
        self.init(name: w.name, now: now)
        detail = w.detail
        routineID = library.routine(w.routineID)?.id
        entries = w.entries.map { old in
            var e = ExerciseEntry(exerciseID: old.exerciseID, note: old.note, superset: old.superset, restSeconds: old.restSeconds, sets: old.sets.map(\.copy))
            if e.restSeconds == nil { e.restSeconds = library.usualRest(e.exerciseID) }
            return library.filled(e, routineID: routineID)
        }
        entries.tidySupersets()
        current = entries.first?.id
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = try c.decode(Date.self, forKey: .start)
        id = c.read(.id) ?? UUID().uuidString
        name = c.read(.name) ?? "Séance libre"
        detail = c.read(.detail) ?? ""
        note = c.read(.note) ?? ""
        lastActivity = c.read(.lastActivity) ?? start
        routineID = c.read(.routineID)
        followsRoutine = c.read(.followsRoutine) ?? false
        entries = c.readList(.entries)
        done = Set(c.readList(.done) as [UUID])
        current = c.read(.current)
        rest = c.read(.rest)
        timer = c.read(.timer)
        swaps = c.read(.swaps) ?? [:]
    }

    // MARK: Lecture

    var setCount: Int { entries.reduce(0) { $0 + $1.sets.count } }
    var doneCount: Int { entries.reduce(0) { $0 + doneCount($1) } }
    func doneCount(_ e: ExerciseEntry) -> Int { e.sets.filter { done.contains($0.id) }.count }
    func isFinished(_ e: ExerciseEntry) -> Bool { e.sets.allSatisfy { done.contains($0.id) } }
    /// Première série à faire de cet exercice.
    func nextSet(_ e: ExerciseEntry) -> LoggedSet? { e.sets.first { !done.contains($0.id) } }

    var shown: ExerciseEntry? { entries.first { $0.id == current } ?? entries.first { !isFinished($0) } ?? entries.first }

    /// Exercices enchaînés avec celui-ci, lui compris.
    func group(_ i: Int) -> Range<Int> {
        guard entries.indices.contains(i), let g = entries[i].superset else { return i..<(i + 1) }
        var low = i, high = i + 1
        while low > 0, entries[low - 1].superset == g { low -= 1 }
        while high < entries.count, entries[high].superset == g { high += 1 }
        return low..<high
    }

    /// Même rang la dernière fois, échauffement et séries de travail à part.
    static func previous(_ set: LoggedSet, in sets: [LoggedSet], last: ExerciseEntry?) -> LoggedSet? {
        guard let last else { return nil }
        let warm = set.type == .warmup
        let rank = sets.prefix { $0.id != set.id }.filter { ($0.type == .warmup) == warm }.count
        let old = last.sets.filter { ($0.type == .warmup) == warm }
        return old.indices.contains(rank) ? old[rank] : nil
    }

    /// Reps proposées en gris, prises si la série est cochée sans rien taper.
    static func proposedReps(_ s: LoggedSet, _ previous: LoggedSet?) -> Double? {
        previous?.reps ?? s.repMax.map(Double.init) ?? s.repMin.map(Double.init)
    }

    /// Valeurs d'avant qui servent à préremplir. Après un remplacement, le poids a été recalculé : les anciennes reps n'iraient plus avec.
    func usable(_ previous: LoggedSet?, _ entryID: UUID) -> LoggedSet? {
        guard swaps[entryID] != nil, var p = previous else { return previous }
        p.reps = nil
        return p
    }

    /// Reps à choisir sur l'écran verrouillé : bas, milieu et haut de la fourchette (8 à 12 : 8, 10, 12).
    /// Sans fourchette : le nombre prévu ou celui de la dernière fois, et 2 de moins ou de plus.
    static func repChoices(_ s: LoggedSet, _ previous: LoggedSet?) -> [Int] {
        if let a = s.repMin, let b = s.repMax, a > 0, a < b { return b - a == 1 ? [a, b] : [a, (a + b) / 2, b] }
        guard let n = s.reps ?? (s.repMin ?? s.repMax).map(Double.init) ?? previous?.reps, n > 0 else { return [] }
        return [Int(n) - 2, Int(n), Int(n) + 2].filter { $0 > 0 }
    }

    // MARK: Séries

    private func place(_ setID: UUID) -> (Int, Int)? {
        for (i, e) in entries.enumerated() { if let j = e.sets.firstIndex(where: { $0.id == setID }) { return (i, j) } }
        return nil
    }

    /// Coche une série, lance le repos et passe à la suite. Faux s'il manque les reps ou la durée.
    @discardableResult
    mutating func check(_ setID: UUID, tracking t: Tracking, previous: LoggedSet? = nil, reps: Int? = nil, now: Date = Date()) -> Bool {
        guard let (i, j) = place(setID), !done.contains(setID) else { return false }
        if timer?.setID == setID { stopTimer(now: now) }
        var s = entries[i].sets[j]
        let previous = usable(previous, entries[i].id)
        if t.hasReps { s.reps = reps.map(Double.init) ?? s.reps ?? Self.proposedReps(s, previous) }
        if t.hasWeight, s.weightKg == nil { s.weightKg = previous?.weightKg }
        let enough: Bool
        switch t {
        case .weightReps, .reps, .weighted, .assisted: enough = (s.reps ?? 0) > 0
        case .duration, .weightDuration: enough = (s.seconds ?? 0) > 0
        case .distanceDuration: enough = (s.seconds ?? 0) > 0 || (s.meters ?? 0) > 0
        case .weightDistance: enough = (s.meters ?? 0) > 0
        }
        guard enough else { return false }
        entries[i].sets[j] = s
        done.insert(setID)
        lastActivity = now
        settleTrial(i, s)
        advance(from: i, setID, now)
        return true
    }

    private mutating func advance(from i: Int, _ setID: UUID, _ now: Date) {
        rest = nil
        let g = group(i)
        // Le suivant du superset d'abord, puis on revient au premier
        let round = (i + 1..<g.upperBound).map { $0 } + (g.lowerBound...i).map { $0 }
        if let j = round.first(where: { !isFinished(entries[$0]) }) {
            current = entries[j].id
            if j > i { return }
            // Une dégressive s'enchaîne sans repos
            if j == i, nextSet(entries[i])?.type == .drop { return }
        } else {
            let after = (g.upperBound..<entries.count).map { $0 } + (0..<g.lowerBound).map { $0 }
            guard let j = after.first(where: { !isFinished(entries[$0]) }) else { return }
            current = entries[j].id
        }
        // Le repos d'un superset est souvent noté sur un seul de ses exercices
        let seconds = entries[i].restSeconds ?? entries[g].compactMap(\.restSeconds).max() ?? 0
        if seconds > 0 { rest = Rest(setID: setID, start: now, end: now.addingTimeInterval(Double(seconds))) }
    }

    mutating func uncheck(_ setID: UUID) {
        done.remove(setID)
        if rest?.setID == setID { rest = nil }
        if let (i, _) = place(setID) { current = entries[i].id }
    }

    mutating func addSet(_ entryID: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }) else { return }
        var s = entries[i].sets.last?.copy ?? LoggedSet()
        if s.type == .warmup { s.type = .normal }
        s.reps = nil
        entries[i].sets.append(s)
    }

    mutating func removeSet(_ setID: UUID) {
        guard let (i, j) = place(setID) else { return }
        forget([entries[i].sets[j]])
        entries[i].sets.remove(at: j)
    }

    mutating func forget(_ sets: [LoggedSet]) {
        let ids = Set(sets.map(\.id))
        done.subtract(ids)
        if let r = rest, ids.contains(r.setID) { rest = nil }
        if let t = timer, ids.contains(t.setID) { timer = nil }
    }

    // MARK: Repos et chronomètre

    mutating func moveRest(by seconds: Double, now: Date = Date()) {
        guard var r = rest else { return }
        r.end = r.end.addingTimeInterval(seconds)
        rest = r.end > now ? r : nil
    }

    /// Repos fini pendant que l'app était fermée.
    mutating func clearRest(now: Date = Date()) { if let r = rest, r.end <= now { rest = nil } }

    mutating func startTimer(_ setID: UUID, now: Date = Date()) {
        stopTimer(now: now)
        timer = SetTimer(setID: setID, start: now)
        rest = nil
    }

    mutating func stopTimer(now: Date = Date()) {
        guard let t = timer else { return }
        timer = nil
        if let (i, j) = place(t.setID) { entries[i].sets[j].seconds = max(now.timeIntervalSince(t.start), 1).rounded() }
    }

    // MARK: Exercices

    mutating func add(_ e: ExerciseEntry) {
        entries.append(e)
        if entries.count == 1 || entries.dropLast().allSatisfy(isFinished) { current = e.id }
    }

    /// Même place, même superset, même repos : seules les séries déjà cochées de l'ancien exercice seraient fausses, elles partent avec lui.
    mutating func replace(_ entryID: UUID, with new: ExerciseEntry) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }) else { return }
        forget(entries[i].sets)
        var e = new
        e.superset = entries[i].superset
        e.restSeconds = entries[i].restSeconds ?? new.restSeconds
        entries[i] = e
        if current == entryID { current = e.id }
    }

    mutating func removeEntry(_ entryID: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }) else { return }
        forget(entries[i].sets)
        entries.remove(at: i)
        entries.tidySupersets()
        if current == entryID { current = (entries.dropFirst(i).first { !isFinished($0) } ?? entries.first { !isFinished($0) } ?? entries.last)?.id }
    }

    mutating func move(_ entryID: UUID, by offset: Int) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }), entries.indices.contains(i + offset) else { return }
        entries.swapAt(i, i + offset)
        entries.tidySupersets()
    }

    /// Remplace l'échauffement pas encore fait.
    mutating func setWarmup(_ sets: [LoggedSet], _ entryID: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }) else { return }
        entries[i].sets.removeAll { $0.type == .warmup && !done.contains($0.id) }
        let at = entries[i].sets.prefix { $0.type == .warmup }.count
        entries[i].sets.insert(contentsOf: sets, at: at)
    }

    // MARK: Fin

    /// Durée proposée. Une séance laissée ouverte s'arrête à sa dernière série.
    func proposedEnd(_ now: Date = Date()) -> Date {
        now.timeIntervalSince(lastActivity) > 45 * 60 && lastActivity > start ? lastActivity : now
    }

    /// Séance à enregistrer : seulement les séries cochées.
    func finished(minutes: Int, end: Date) -> Workout {
        let length = Double(max(minutes, 1)) * 60
        // Une durée allongée avance le début : la séance ne finit jamais dans le futur
        let last = Swift.min(start.addingTimeInterval(length), end), first = last.addingTimeInterval(-length)
        var list = entries.map { e -> ExerciseEntry in
            var x = e
            x.id = UUID()
            x.sets = e.sets.filter { done.contains($0.id) }.map { s in
                var y = s.copy
                (y.repMin, y.repMax) = (nil, nil)
                return y
            }
            return x
        }.filter { !$0.sets.isEmpty }
        list.tidySupersets()
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Workout(id: id, name: title.isEmpty ? "Séance libre" : title, detail: detail, note: note, start: first, end: last, routineID: routineID, entries: list)
    }

    /// La routine avec les exercices, séries, poids et repos de cette séance. nil si rien n'a changé.
    /// Les reps visées restent celles de la routine, et les notes restent dans la séance.
    func updated(_ r: Routine) -> Routine? {
        guard followsRoutine, r.id == routineID else { return nil }
        var new = r
        new.entries = entries.filter { !isLeftover($0) }.map { e in
            let old = r.entries.first { $0.id == e.id && $0.exerciseID == e.exerciseID }
            var x = e
            x.note = old?.note ?? e.note
            x.sets = e.sets.map { s in
                guard var o = old?.sets.first(where: { $0.id == s.id }) else {
                    var added = s
                    if let like = old?.sets.last(where: { $0.type != .warmup }), s.type != .warmup {
                        (added.repMin, added.repMax, added.reps) = (like.repMin, like.repMax, like.reps)
                    } else if s.repMin != nil {
                        added.reps = nil
                    }
                    return added
                }
                o.type = s.type
                if o.weightKg != nil, let w = s.weightKg { o.weightKg = w }
                return o
            }
            // Remplacé en cours de route : il reprend aussi les séries faites avant avec l'ancien
            if let from = swaps[e.id].flatMap({ s in r.entries.first { $0.id == s.origin } }), let like = x.sets.last {
                while x.sets.count < from.sets.count { x.sets.append(like.copy) }
            }
            return x
        }
        return new.entries == r.entries ? nil : new
    }
}

extension GymLibrary {
    /// Dernière fois de cet exercice, dans toutes les séances ou seulement dans celles de la même routine.
    func lastTime(_ exerciseID: String, routineID: String?) -> ExerciseEntry? {
        for w in workouts where !settings.sameRoutine || (routineID != nil && w.routineID == routineID) {
            if let e = w.entries.first(where: { $0.exerciseID == exerciseID && !$0.sets.isEmpty }) { return e }
        }
        return nil
    }

    /// Exercice prêt à faire : reps à remplir, poids de la routine ou à défaut de la dernière fois.
    func filled(_ e: ExerciseEntry, routineID: String?) -> ExerciseEntry {
        let last = lastTime(e.exerciseID, routineID: routineID)
        var x = e
        x.sets = e.sets.map { s in
            var y = s
            if y.repMin == nil, let r = y.reps { y.repMin = Int(r) }
            y.reps = nil
            if y.weightKg == nil { y.weightKg = LiveWorkout.previous(s, in: e.sets, last: last)?.weightKg }
            return y
        }
        return x
    }

    /// Repos noté dans une routine pour cet exercice, sinon celui par défaut.
    func usualRest(_ exerciseID: String) -> Int? {
        if let known = routines.flatMap(\.entries).last(where: { $0.exerciseID == exerciseID }) { return known.restSeconds }
        return settings.restSeconds > 0 ? settings.restSeconds : nil
    }
}

/// Réglages de l'onglet Séances.
struct GymSettings: Codable, Equatable {
    var sound = true
    var vibration = true
    /// Repos d'un exercice ajouté. 0 : aucun.
    var restSeconds = 90
    /// Compte l'échauffement dans les séries et le volume.
    var countsWarmup = false
    /// « Avant » : seulement les séances de la même routine.
    var sameRoutine = false
    /// Propose la charge suivante en fin de séance.
    var suggestsWeight = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sound = c.read(.sound) ?? true
        vibration = c.read(.vibration) ?? true
        restSeconds = c.read(.restSeconds) ?? 90
        countsWarmup = c.read(.countsWarmup) ?? false
        sameRoutine = c.read(.sameRoutine) ?? false
        suggestsWeight = c.read(.suggestsWeight) ?? true
    }
}

// MARK: Échauffement

enum Warmup {
    /// Trois séries qui montent vers le poids de travail : 40 % × 10, 60 % × 6, 80 % × 3.
    static func sets(to weight: Double, _ equipment: Equipment) -> [LoggedSet] {
        let step = equipment == .dumbbell ? 2.0 : equipment == .kettlebell ? 4 : 2.5
        // Une barre vide pèse déjà 20 kg
        let least = equipment == .barbell && weight > 20 ? 20.0 : step
        var list: [LoggedSet] = []
        for (part, reps) in [(0.4, 10), (0.6, 6), (0.8, 3)] {
            let kg = max((weight * part / step).rounded() * step, least)
            if kg < weight, kg > list.last?.weightKg ?? 0 { list.append(LoggedSet(type: .warmup, weightKg: kg, repMin: reps)) }
        }
        return list
    }
}

// MARK: Records

enum GymRecord: Equatable {
    case weight(Double), oneRep(Double), reps(Double), help(Double), time(Double), distance(Double)

    var label: String {
        switch self {
        case .weight(let v): return "Record de poids : \(GymText.kg(v))"
        case .oneRep(let v): return "Record, 1 rep estimée : \(GymText.kg((v * 2).rounded() / 2))"
        case .reps(let v): return "Record : \(Format.value(v)) reps"
        case .help(let v): return "Record, aide la plus faible : \(GymText.kg(v))"
        case .time(let v): return "Record de durée : \(GymText.clock(v))"
        case .distance(let v): return "Record de distance : \(GymText.distance(v))"
        }
    }
}

/// Meilleures valeurs d'un exercice. L'échauffement n'en fait jamais partie.
struct ExerciseBest: Equatable {
    var weight: Double?
    var oneRep: Double?
    var reps: Double?
    var help: Double?
    var time: Double?
    var distance: Double?

    /// Formule d'Epley, fiable jusqu'à une douzaine de reps.
    static func oneRep(_ kg: Double, _ reps: Double) -> Double? {
        guard kg > 0, (1...12).contains(reps) else { return nil }
        return reps == 1 ? kg : kg * (1 + reps / 30)
    }

    /// Prend cette série en compte et dit ce qu'elle bat. Une première fois ne bat rien.
    @discardableResult
    mutating func add(_ s: LoggedSet, _ t: Tracking) -> GymRecord? {
        guard s.type != .warmup else { return nil }
        let kg = s.weightKg ?? 0, r = s.reps ?? 0
        var beaten: GymRecord?
        func beat(_ old: inout Double?, _ v: Double, _ record: GymRecord) {
            guard v > 0 else { return }
            if let o = old, v > o + 0.001 { beaten = beaten ?? record }
            old = max(old ?? 0, v)
        }
        switch t {
        case .weightReps, .weighted:
            guard r > 0 else { return nil }
            if kg > 0 {
                beat(&weight, kg, .weight(kg))
                if let one = Self.oneRep(kg, r) { beat(&oneRep, one, .oneRep(one)) }
            } else {
                beat(&reps, r, .reps(r))
            }
        case .reps: beat(&reps, r, .reps(r))
        case .assisted:
            // Moins d'aide, c'est mieux. Sans aide notée, seules les reps comptent
            guard r > 0 else { return nil }
            if kg > 0 {
                if let o = help, kg < o - 0.001 { beaten = .help(kg) }
                help = min(help ?? kg, kg)
            } else {
                beat(&reps, r, .reps(r))
            }
        case .duration: beat(&time, s.seconds ?? 0, .time(s.seconds ?? 0))
        case .distanceDuration: beat(&distance, s.meters ?? 0, .distance(s.meters ?? 0))
        case .weightDuration, .weightDistance: beat(&weight, kg, .weight(kg))
        }
        return beaten
    }
}

extension GymLibrary {
    func best(of exerciseID: String, _ t: Tracking) -> ExerciseBest {
        var b = ExerciseBest()
        for w in workouts { for e in w.entries where e.exerciseID == exerciseID { for s in e.sets { b.add(s, t) } } }
        return b
    }
}

extension LiveWorkout {
    /// Records battus par les séries cochées de cet exercice.
    func records(_ e: ExerciseEntry, _ t: Tracking, best: ExerciseBest) -> [UUID: GymRecord] {
        var b = best, found: [UUID: GymRecord] = [:]
        for x in entries where x.exerciseID == e.exerciseID {
            for s in x.sets where done.contains(s.id) { if let r = b.add(s, t), x.id == e.id { found[s.id] = r } }
        }
        return found
    }
}

// MARK: Écran verrouillé

extension LiveWorkout {
    /// Coche une série avec les reps choisies, sinon avec ce que l'écran de séance proposerait.
    @discardableResult
    mutating func check(_ setID: UUID, _ library: GymLibrary, reps: Int? = nil, now: Date = Date()) -> Bool {
        guard let (_, tracking, previous) = context(setID, library) else { return false }
        return check(setID, tracking: tracking, previous: previous, reps: reps, now: now)
    }

    /// Reps proposées en boutons pour cette série. Vide si l'exercice ne se compte pas en reps.
    func repChoices(_ setID: UUID, _ library: GymLibrary) -> [Int] {
        guard let (s, tracking, previous) = context(setID, library), tracking.hasReps else { return [] }
        return Self.repChoices(s, previous)
    }

    private func context(_ setID: UUID, _ library: GymLibrary) -> (LoggedSet, Tracking, LoggedSet?)? {
        guard let e = entries.first(where: { $0.sets.contains { $0.id == setID } }), let s = e.sets.first(where: { $0.id == setID }) else { return nil }
        return (s, library.exercise(e.exerciseID)?.tracking ?? .weightReps, Self.previous(s, in: e.sets, last: library.lastTime(e.exerciseID, routineID: routineID)))
    }

    /// Série telle qu'elle serait notée. nil s'il manque une valeur : il faut alors ouvrir l'app.
    func ready(_ setID: UUID, _ library: GymLibrary) -> LoggedSet? {
        var l = self
        return l.check(setID, library) ? l.entries.flatMap(\.sets).first { $0.id == setID } : nil
    }

    mutating func apply(_ action: LiveAction, _ library: GymLibrary, now: Date = Date()) {
        clearRest(now: now)
        switch action {
        case .check(let id, let reps): check(id, library, reps: reps, now: now)
        case .shift(let id, let seconds): if rest?.setID == id { moveRest(by: seconds, now: now) }
        case .skip(let id): if rest?.setID == id { rest = nil }
        }
    }
}

// MARK: Fichier

/// Séance en cours, dans un petit fichier à elle.
struct LiveFile {
    let url: URL
    static var standard: LiveFile { LiveFile(url: URL.applicationSupportDirectory.appendingPathComponent("seance-en-cours.json")) }

    /// Erreur seulement si le fichier existe et ne peut pas être ouvert, par exemple iPhone jamais déverrouillé.
    func load() throws -> LiveWorkout? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        if let live = try? JSONDecoder().decode(LiveWorkout.self, from: data) { return live }
        try data.write(to: url.deletingPathExtension().appendingPathExtension("illisible.json"), options: .atomic)
        return nil
    }

    func save(_ live: LiveWorkout?) throws {
        guard let live else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(live).write(to: url, options: .atomic)
    }
}
