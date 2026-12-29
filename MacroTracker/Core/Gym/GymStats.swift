import Foundation

/// Jours de la semaine, du lundi (1) au dimanche (7).
enum GymWeek {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }

    static func weekday(_ date: Date) -> Int { (calendar.component(.weekday, from: date) + 5) % 7 + 1 }

    /// Semaine de cette date, décalée de `offset` semaines.
    static func interval(_ date: Date, offset: Int = 0) -> DateInterval {
        let day = calendar.date(byAdding: .day, value: 7 * offset, to: date) ?? date
        return calendar.dateInterval(of: .weekOfYear, for: day) ?? DateInterval(start: date, duration: 7 * 86400)
    }
}

/// Une fois où un exercice a été fait.
struct ExerciseTime: Equatable, Identifiable {
    let workoutID: String
    let date: Date
    let entry: ExerciseEntry
    var id: UUID { entry.id }
}

extension GymLibrary {
    /// Routines dans l'ordre affiché : dossier par dossier, puis celles sans dossier.
    var orderedRoutines: [Routine] {
        folders.flatMap { f in routines.filter { $0.folderID == f.id } } + looseRoutines
    }
    /// Sans dossier, ou dont le dossier n'existe plus.
    var looseRoutines: [Routine] { routines.filter { r in !folders.contains { $0.id == r.folderID } } }

    /// Prochaine routine prévue, et dans combien de jours. Celle déjà faite aujourd'hui attend la semaine suivante.
    func nextRoutine(_ now: Date = Date()) -> (routine: Routine, days: Int)? {
        let today = GymWeek.weekday(now), list = orderedRoutines
        let done = Set(workouts.filter { GymWeek.calendar.isDate($0.start, inSameDayAs: now) }.compactMap(\.routineID))
        for n in 0...7 {
            let day = (today - 1 + n) % 7 + 1
            if let r = list.first(where: { $0.days.contains(day) && !(n == 0 && done.contains($0.id)) }) { return (r, n) }
        }
        return nil
    }

    /// Durée habituelle en minutes : les cinq dernières séances de cette routine, sinon les séries et leurs repos.
    func usualMinutes(_ r: Routine) -> Int? {
        let last = workouts.filter { $0.routineID == r.id && $0.minutes > 0 }.prefix(5).map(\.minutes).sorted()
        if !last.isEmpty { return last[last.count / 2] }
        guard r.setCount > 0 else { return nil }
        let seconds = r.entries.reduce(0.0) { sum, e in
            sum + e.sets.reduce(0.0) { $0 + ($1.seconds ?? 45) + Double(e.restSeconds ?? 90) }
        }
        return Int((seconds / 60).rounded())
    }

    /// Exercice ajouté à une routine : comme dans une autre routine, sinon comme la dernière fois, sinon trois séries à remplir.
    func newEntry(_ exerciseID: String) -> ExerciseEntry {
        let known = routines.flatMap(\.entries).last { $0.exerciseID == exerciseID }, last = times(of: exerciseID).first?.entry
        let sets = known?.sets ?? last?.workingSets ?? []
        return ExerciseEntry(exerciseID: exerciseID, note: known?.note ?? "", restSeconds: known == nil ? last?.restSeconds ?? usualRest(exerciseID) : known?.restSeconds,
                             sets: sets.isEmpty ? (0..<3).map { _ in LoggedSet() } : sets.map(\.copy))
    }

    /// Séries par muscle principal, de la plus travaillée à la moins travaillée.
    func setsByMuscle(in interval: DateInterval) -> [(muscle: String, sets: Int)] {
        let muscles = Dictionary(exercises.map { ($0.id, $0.muscle) }, uniquingKeysWith: { a, _ in a })
        var count: [String: Int] = [:]
        for w in workouts where w.start >= interval.start && w.start < interval.end {
            for e in w.entries {
                let m = muscles[e.exerciseID] ?? .other
                if m != .cardio && m != .other { count[m.label, default: 0] += (settings.countsWarmup ? e.sets : e.workingSets).count }
            }
        }
        let order = Muscle.allCases.map(\.label)
        return count.filter { $0.value > 0 }.map { ($0.key, $0.value) }
            .sorted { ($1.1, order.firstIndex(of: $0.0) ?? 0) < ($0.1, order.firstIndex(of: $1.0) ?? 0) }
    }

    /// De la plus récente à la plus ancienne.
    func times(of exerciseID: String) -> [ExerciseTime] {
        workouts.flatMap { w in w.entries.filter { $0.exerciseID == exerciseID && !$0.sets.isEmpty }.map { ExerciseTime(workoutID: w.id, date: w.start, entry: $0) } }
    }

    /// Dernière fois de chaque exercice déjà fait.
    var lastTimes: [String: ExerciseTime] {
        var last: [String: ExerciseTime] = [:]
        for w in workouts {
            for e in w.entries where last[e.exerciseID] == nil && !e.sets.isEmpty { last[e.exerciseID] = ExerciseTime(workoutID: w.id, date: w.start, entry: e) }
        }
        return last
    }
}

// MARK: Textes

enum GymText {
    /// 90 s : « 1:30 ».
    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Deux décimales au plus, sans zéro inutile : 57,5 ou 1,25.
    static func number(_ v: Double) -> String { Format.value(v, digits: abs(v * 10 - (v * 10).rounded()) < 0.05 ? 1 : 2) }

    static func distance(_ meters: Double) -> String { meters >= 1000 ? "\(number(meters / 1000)) km" : "\(Format.value(meters)) m" }

    static func kg(_ v: Double) -> String { "\(number(v)) kg" }

    /// 12 234 kg : « 12,2 t ».
    static func volume(_ kg: Double) -> String { kg >= 1000 ? "\(Format.value(kg / 1000)) t" : "\(Format.value(kg, digits: 0)) kg" }

    static func minutes(_ m: Int) -> String {
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(String(format: "%02d", m % 60))"
    }

    /// Durée habituelle, à 5 minutes près : « 55 min », « 1 h ».
    static func about(_ m: Int) -> String { minutes(max(5, Int((Double(m) / 5).rounded()) * 5)) }

    /// « 8 à 12 », ou le nombre de reps prévu.
    static func target(_ s: LoggedSet) -> String? {
        switch (s.repMin, s.repMax) {
        case let (a?, b?): return a == b ? "\(a)" : "\(a) à \(b)"
        case let (a?, nil): return "\(a)"
        case let (nil, b?): return "\(b)"
        default: return s.reps.map { Format.value($0) }
        }
    }

    /// Ligne d'un exercice de routine : « 3 × 8 à 12 · 130 kg · repos 2:00 ». L'échauffement n'est pas compté dans les séries.
    static func plan(_ e: ExerciseEntry, _ t: Tracking) -> String {
        let sets = e.workingSets.isEmpty ? e.sets : e.workingSets
        guard let first = sets.first else { return "Aucune série" }
        var parts: [String] = []
        let amount = t.hasReps ? target(first) : t.hasDuration ? first.seconds.map(clock) : nil
        parts.append(amount.map { "\(sets.count) × \($0)" } ?? "\(sets.count) série\(sets.count > 1 ? "s" : "")")
        if t.hasWeight, let w = weights(sets) { parts.append(w) }
        if t.hasDistance, let m = first.meters, m > 0 { parts.append(distance(m)) }
        if let r = e.restSeconds, r > 0 { parts.append("repos \(clock(Double(r)))") }
        return parts.joined(separator: " · ")
    }

    private static func weights(_ sets: [LoggedSet]) -> String? {
        let all = sets.compactMap(\.weightKg).filter { $0 > 0 }
        guard let low = all.min(), let high = all.max() else { return nil }
        return low == high ? kg(low) : "\(number(low)) à \(kg(high))"
    }

    /// Ligne d'une fois passée : « 120 kg × 12, 12, 12 », « 55 kg × 12 · 60 kg × 10 ».
    static func done(_ e: ExerciseEntry, _ t: Tracking) -> String {
        let sets = e.workingSets.isEmpty ? e.sets : e.workingSets
        guard t.hasReps else { return sets.map { one($0, t) }.joined(separator: ", ") }
        var groups: [(Double?, [String])] = []
        for s in sets {
            let w = t.hasWeight ? s.weightKg : nil, r = s.reps.map { Format.value($0) } ?? "–"
            if let last = groups.last, last.0 == w { groups[groups.count - 1].1.append(r) } else { groups.append((w, [r])) }
        }
        return groups.map { w, r in
            let list = r.joined(separator: ", ")
            return (w ?? 0) > 0 ? "\(kg(w ?? 0)) × \(list)" : "\(list) reps"
        }.joined(separator: " · ")
    }

    /// Une série : « 120 kg × 12 », « 15 reps », « 10:00 · 1,3 km ».
    static func one(_ s: LoggedSet, _ t: Tracking) -> String {
        var parts: [String] = []
        let reps = t.hasReps ? s.reps.map { Format.value($0) } : nil
        let weight = t.hasWeight ? s.weightKg.flatMap { $0 > 0 ? kg($0) : nil } : nil
        switch (weight, reps) {
        case let (w?, r?): parts.append("\(w) × \(r)")
        case let (w?, nil): parts.append(w)
        case let (nil, r?): parts.append("\(r) reps")
        default: break
        }
        if t.hasDuration, let d = s.seconds { parts.append(clock(d)) }
        if t.hasDistance, let m = s.meters, m > 0 { parts.append(distance(m)) }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }

    /// À droite d'un exercice : son dernier poids, sinon ses reps ou sa durée.
    static func best(_ e: ExerciseEntry, _ t: Tracking) -> String? {
        let sets = e.workingSets.isEmpty ? e.sets : e.workingSets
        if t.hasWeight, let w = sets.compactMap(\.weightKg).max(), w > 0 { return kg(w) }
        if t.hasReps, let r = sets.compactMap(\.reps).max() { return "\(Format.value(r)) reps" }
        if t.hasDuration, let d = sets.compactMap(\.seconds).max() { return clock(d) }
        return nil
    }

    /// Recherche sans tenir compte des accents ni des majuscules : chaque mot doit s'y trouver.
    static func matches(_ text: String, _ query: String) -> Bool {
        let fold = { (s: String) in s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")) }
        let t = fold(text)
        return fold(query).split(separator: " ").allSatisfy { t.contains($0) }
    }
}
