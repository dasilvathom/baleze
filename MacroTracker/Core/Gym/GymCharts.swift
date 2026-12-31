import Foundation

/// Valeur suivie sur la fiche d'un exercice, une par séance.
enum ExerciseMetric: String, CaseIterable, Identifiable {
    case weight, oneRep, volume, reps, totalReps, help, time, totalTime, distance
    var id: String { rawValue }

    var label: String {
        switch self {
        case .weight: return "Poids maximum"
        case .oneRep: return "1 rep estimée"
        case .volume: return "Volume"
        case .reps: return "Reps maximum"
        case .totalReps: return "Reps en tout"
        case .help: return "Aide la plus faible"
        case .time: return "Durée maximum"
        case .totalTime: return "Durée en tout"
        case .distance: return "Distance"
        }
    }

    var short: String {
        switch self {
        case .weight: return "Poids"
        case .oneRep: return "1 rep"
        case .volume: return "Volume"
        case .reps: return "Reps"
        case .totalReps: return "Total"
        case .help: return "Aide"
        case .time: return "Durée"
        case .totalTime: return "Total"
        case .distance: return "Distance"
        }
    }

    /// Une aide plus faible est meilleure.
    var lowerIsBetter: Bool { self == .help }

    func text(_ v: Double) -> String {
        switch self {
        case .weight, .help: return GymText.kg(v)
        case .oneRep: return GymText.kg((v * 2).rounded() / 2)
        case .volume: return GymText.volume(v)
        case .reps, .totalReps: return "\(Format.value(v)) reps"
        case .time, .totalTime: return GymText.clock(v)
        case .distance: return GymText.distance(v)
        }
    }

    static func list(_ t: Tracking) -> [ExerciseMetric] {
        switch t {
        case .weightReps: return [.weight, .oneRep, .volume]
        case .weighted: return [.weight, .oneRep, .volume, .reps]
        case .reps: return [.reps, .totalReps]
        case .assisted: return [.help, .reps]
        case .duration: return [.time, .totalTime]
        case .weightDuration: return [.weight, .time]
        case .distanceDuration: return [.distance, .totalTime]
        case .weightDistance: return [.weight, .distance]
        }
    }

    /// Valeur de ces séries. nil si aucune ne la donne.
    func value(_ sets: [LoggedSet]) -> Double? {
        let all: [Double]
        switch self {
        case .weight: all = sets.compactMap { ($0.reps ?? 1) > 0 ? $0.weightKg : nil }
        case .oneRep: all = sets.compactMap { ExerciseBest.oneRep($0.weightKg ?? 0, $0.reps ?? 0) }
        case .volume: all = [sets.reduce(0) { $0 + max($1.weightKg ?? 0, 0) * max($1.reps ?? 0, 0) }]
        case .reps: all = sets.compactMap(\.reps)
        case .totalReps: all = [sets.compactMap(\.reps).reduce(0, +)]
        case .help: return sets.compactMap { ($0.reps ?? 0) > 0 ? $0.weightKg : nil }.min()
        case .time: all = sets.compactMap(\.seconds)
        case .totalTime: all = [sets.compactMap(\.seconds).reduce(0, +)]
        case .distance: all = [sets.compactMap(\.meters).reduce(0, +)]
        }
        return all.max().flatMap { $0 > 0 ? $0 : nil }
    }
}

struct ChartPoint: Equatable, Identifiable {
    let date: Date
    let value: Double
    var id: Date { date }
}

/// Record de toujours, avec le jour où il a été fait pour la première fois.
struct ExerciseRecord: Equatable, Identifiable {
    let metric: ExerciseMetric
    let value: Double
    let date: Date
    var id: String { metric.rawValue }
}

/// Records d'un exercice, le principal en premier.
struct ExerciseBests: Equatable, Identifiable {
    let exercise: Exercise
    let records: [ExerciseRecord]
    var main: ExerciseRecord { records[0] }
    var id: String { exercise.id }
}

struct RepRecord: Equatable, Identifiable {
    let reps: Int
    let kg: Double
    let date: Date
    var id: Int { reps }
}

/// Une semaine ou un mois.
struct GymBucket: Equatable, Identifiable {
    let interval: DateInterval
    var sessions = 0
    var minutes = 0
    var volumeKg = 0.0
    var sets = 0
    var muscles: [Muscle: Int] = [:]
    var id: Date { interval.start }

    /// Séries par nom de muscle, de la plus travaillée à la moins travaillée, sans le cardio.
    var byName: [(muscle: String, sets: Int)] {
        var count: [String: Int] = [:]
        for (m, n) in muscles where m != .cardio && m != .other { count[m.label, default: 0] += n }
        let order = Muscle.allCases.map(\.label)
        return count.filter { $0.value > 0 }.map { ($0.key, $0.value) }
            .sorted { ($1.1, order.firstIndex(of: $0.0) ?? 0) < ($0.1, order.firstIndex(of: $1.0) ?? 0) }
    }
}

enum GymStep: String, CaseIterable, Identifiable {
    case week = "Semaines", month = "Mois"
    var id: String { rawValue }
    fileprivate var component: Calendar.Component { self == .week ? .weekOfYear : .month }

    func interval(_ date: Date, offset: Int = 0) -> DateInterval {
        let c = GymWeek.calendar, now = c.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 7 * 86400)
        // Depuis le premier jour : le 31 moins un mois ne saute pas un mois court
        guard offset != 0, let day = c.date(byAdding: component, value: offset, to: now.start) else { return now }
        return c.dateInterval(of: component, for: day) ?? now
    }
}

struct MonthReview: Equatable {
    let month: GymBucket
    let before: GymBucket
    /// Mois en cours : comparé au mois d'avant jusqu'au même jour.
    let isRunning: Bool
    let records: [MonthRecord]

    struct MonthRecord: Equatable, Identifiable {
        let exerciseID: String
        let record: GymRecord
        var id: String { exerciseID }
    }
}

extension GymLibrary {
    private func working(_ e: ExerciseEntry) -> [LoggedSet] { e.workingSets.isEmpty && settings.countsWarmup ? e.sets : e.workingSets }

    /// Une valeur par séance, de la plus ancienne à la plus récente.
    func points(_ exerciseID: String, _ metric: ExerciseMetric, since: Date? = nil) -> [ChartPoint] {
        workouts.reversed().compactMap { w in
            guard since.map({ w.start >= $0 }) ?? true else { return nil }
            let sets = w.entries.filter { $0.exerciseID == exerciseID }.flatMap { metric == .volume && settings.countsWarmup ? $0.sets : working($0) }
            return metric.value(sets).map { ChartPoint(date: w.start, value: $0) }
        }
    }

    /// Records de toujours, sans l'échauffement.
    func records(_ exerciseID: String, _ t: Tracking) -> [ExerciseRecord] {
        ExerciseMetric.list(t).filter { ![.volume, .totalReps, .totalTime].contains($0) || (t == .distanceDuration && $0 == .totalTime) }.compactMap { m in
            points(exerciseID, m).reduce(nil as ChartPoint?) { best, p in
                guard let best else { return p }
                return (m.lowerIsBetter ? p.value < best.value : p.value > best.value) ? p : best
            }.map { ExerciseRecord(metric: m, value: $0.value, date: $0.date) }
        }
    }

    /// Tous les exercices qui ont un record, du record principal le plus récent au plus ancien.
    /// Les séances sont d'abord triées par exercice, puis `records` fait le même calcul que la fiche.
    func allRecords() -> [ExerciseBests] {
        var by: [String: [Workout]] = [:]
        for w in workouts {
            for (id, entries) in Dictionary(grouping: w.entries, by: \.exerciseID) {
                var one = w
                one.entries = entries
                by[id, default: []].append(one)
            }
        }
        return exercises.compactMap { e -> ExerciseBests? in
            guard let mine = by[e.id] else { return nil }
            var l = GymLibrary()
            l.settings = settings
            l.workouts = mine
            let found = l.records(e.id, e.tracking)
            return found.isEmpty ? nil : ExerciseBests(exercise: e, records: found)
        }
        .sorted { $0.main.date == $1.main.date ? $0.exercise.name.localizedStandardCompare($1.exercise.name) == .orderedAscending : $0.main.date > $1.main.date }
    }

    /// Poids le plus lourd pour chaque nombre de reps. Un poids déjà battu avec plus de reps n'y est pas.
    func repRecords(_ exerciseID: String) -> [RepRecord] {
        var best: [Int: RepRecord] = [:]
        for w in workouts.reversed() {
            for s in w.entries.filter({ $0.exerciseID == exerciseID }).flatMap(\.workingSets) {
                guard let kg = s.weightKg, kg > 0, let r = s.reps, r >= 1, r <= 100 else { continue }
                if kg > best[Int(r)]?.kg ?? 0 { best[Int(r)] = RepRecord(reps: Int(r), kg: kg, date: w.start) }
            }
        }
        var top = 0.0
        return best.values.sorted { $0.reps > $1.reps }.filter { r in
            defer { top = max(top, r.kg) }
            return r.kg > top
        }.reversed()
    }

    // MARK: Semaines et mois

    func bucket(_ interval: DateInterval) -> GymBucket {
        let muscles = Dictionary(exercises.map { ($0.id, $0.muscle) }, uniquingKeysWith: { a, _ in a })
        var b = GymBucket(interval: interval)
        // Un intervalle contient sa fin : une séance commencée pile à minuit compte dans le suivant
        for w in workouts where w.start >= interval.start && w.start < interval.end { add(w, muscles, to: &b) }
        return b
    }

    private func add(_ w: Workout, _ muscles: [String: Muscle], to b: inout GymBucket) {
        b.sessions += 1
        b.minutes += max(w.minutes, 0)
        b.volumeKg += w.volumeKg(warmup: settings.countsWarmup)
        for e in w.entries {
            let n = (settings.countsWarmup ? e.sets : e.workingSets).count
            b.sets += n
            b.muscles[muscles[e.exerciseID] ?? .other, default: 0] += n
        }
    }

    /// Les `count` dernières semaines ou les derniers mois, celle ou celui en cours compris, vides aussi.
    func buckets(_ step: GymStep, count: Int, now: Date = Date()) -> [GymBucket] {
        let muscles = Dictionary(exercises.map { ($0.id, $0.muscle) }, uniquingKeysWith: { a, _ in a })
        var list = (0..<count).reversed().map { GymBucket(interval: step.interval(now, offset: -$0)) }
        for w in workouts {
            if let i = list.lastIndex(where: { w.start >= $0.interval.start }), w.start < list[i].interval.end { add(w, muscles, to: &list[i]) }
        }
        return list
    }

    /// Bilan d'un mois. `offset` : 0 pour le mois en cours, -1 pour le précédent.
    func review(offset: Int = 0, now: Date = Date()) -> MonthReview {
        let month = GymStep.month.interval(now, offset: offset), before = GymStep.month.interval(now, offset: offset - 1)
        let running = offset == 0, c = GymWeek.calendar
        var compared = before
        // Le même jour du mois d'avant, compris. Le 31 se compare à un mois court en entier
        if running, let same = c.date(byAdding: .month, value: -1, to: now), let day = c.dateInterval(of: .day, for: same) {
            compared = DateInterval(start: before.start, end: min(day.end, before.end))
        }
        return MonthReview(month: bucket(month), before: bucket(compared), isRunning: running, records: recordsBeaten(in: month))
    }

    /// Meilleur record battu par exercice pendant cette période.
    private func recordsBeaten(in interval: DateInterval) -> [MonthReview.MonthRecord] {
        let kinds = Dictionary(exercises.map { ($0.id, $0.tracking) }, uniquingKeysWith: { a, _ in a })
        var best: [String: ExerciseBest] = [:], found: [String: GymRecord] = [:], order: [String] = []
        for w in workouts.reversed() where w.start < interval.end {
            for e in w.entries {
                for s in e.sets {
                    guard let r = best[e.exerciseID, default: ExerciseBest()].add(s, kinds[e.exerciseID] ?? .weightReps), w.start >= interval.start else { continue }
                    if found[e.exerciseID] == nil { order.append(e.exerciseID) }
                    // Un vrai poids passe avant une estimation
                    if case .oneRep = r, let old = found[e.exerciseID], case .weight = old { continue }
                    found[e.exerciseID] = r
                }
            }
        }
        return order.compactMap { id in found[id].map { MonthReview.MonthRecord(exerciseID: id, record: $0) } }
    }
}

// MARK: Conseil de poids

/// Charge pour la prochaine séance. Rien ne change sans l'accord de l'utilisateur.
struct WeightAdvice: Equatable, Identifiable {
    let entryID: UUID
    let exerciseID: String
    let reps: [Double]
    let from: Double
    /// Charge suivante, ou nil si le haut de la fourchette n'est pas atteint partout.
    let to: Double?
    let assisted: Bool
    var id: UUID { entryID }

    /// Plus petite marche courante avec ce matériel.
    static func step(_ e: Exercise) -> Double {
        if e.tracking == .weighted { return 2.5 }
        switch e.equipment {
        case .dumbbell: return 2
        case .kettlebell: return 4
        case .machine: return 5
        case .barbell: return [.quadriceps, .glutes, .hamstrings].contains(e.muscle) ? 5 : 2.5
        default: return e.tracking == .assisted ? 5 : 2.5
        }
    }

    static func next(_ kg: Double, _ e: Exercise) -> Double {
        e.tracking == .assisted ? max(kg - step(e), 0) : kg + step(e)
    }
}

extension LiveWorkout {
    /// Exercices de la routine dont toutes les séries normales ont une fourchette de reps.
    func advice(_ r: Routine, _ exercises: [String: Exercise]) -> [WeightAdvice] {
        guard followsRoutine, r.id == routineID else { return [] }
        return entries.compactMap { e in
            guard !isLeftover(e), let x = exercises[e.exerciseID], [.weightReps, .weighted, .assisted].contains(x.tracking),
                  let old = r.entries.first(where: { $0.id == e.id && $0.exerciseID == e.exerciseID }) else { return nil }
            let sets = e.sets.filter { $0.type == .normal }, made = sets.filter { done.contains($0.id) }
            guard !made.isEmpty, sets.allSatisfy({ $0.repMax != nil }) else { return nil }
            let assisted = x.tracking == .assisted, weights = made.map { $0.weightKg ?? 0 }
            guard let from = assisted ? weights.min() : weights.max(), from > 0 || x.tracking == .weighted else { return nil }
            let reached = made.count == sets.count && made.allSatisfy { ($0.reps ?? 0) >= Double($0.repMax ?? .max) }
            let to = reached ? WeightAdvice.next(from, x) : nil
            // Séance faite plus léger que prévu : la routine demande déjà au moins autant
            let planned = old.sets.filter { $0.type == .normal }.compactMap(\.weightKg)
            if let to, let p = assisted ? planned.min() : planned.max(), assisted ? p <= to : p >= to { return nil }
            return WeightAdvice(entryID: e.id, exerciseID: e.exerciseID, reps: made.compactMap(\.reps), from: from, to: to, assisted: assisted)
        }
    }

    /// La routine avec les charges acceptées. Chaque série normale avance d'une marche, l'échauffement ne bouge pas.
    func applying(_ accepted: [WeightAdvice], to r: Routine, _ exercises: [String: Exercise]) -> Routine {
        var new = r
        for a in accepted where a.to != nil {
            guard let x = exercises[a.exerciseID], let i = new.entries.firstIndex(where: { $0.id == a.entryID }),
                  let made = entries.first(where: { $0.id == a.entryID })?.sets else { continue }
            for j in new.entries[i].sets.indices where new.entries[i].sets[j].type == .normal {
                let kg = made.first { $0.id == new.entries[i].sets[j].id }?.weightKg ?? a.from
                new.entries[i].sets[j].weightKg = WeightAdvice.next(kg, x)
            }
        }
        return new
    }
}
