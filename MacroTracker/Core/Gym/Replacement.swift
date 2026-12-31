import Foundation

/// Ce qui rapproche deux exercices, plus fin que le muscle affiché. Tiré de RepDB.
struct Movement: Codable, Equatable {
    var category: String
    /// Pousser, tirer, tenir.
    var force: String
    /// Une articulation (« isolation ») ou plusieurs (« compound »).
    var mechanic: String
    /// Muscles principaux, avec les trois parties de l'épaule séparées.
    var targets: Set<String>
    /// Machine précise, par exemple « leg_press ».
    var station: String
    var oneSide: Bool
    var advanced: Bool
    /// Variantes d'un même exercice, par exemple toutes les fentes.
    var family = ""
}

/// Exercice proposé quand la machine est prise.
struct Replacement: Equatable, Identifiable {
    let exercise: Exercise
    /// nil : aucun poids à proposer.
    var kg: Double?
    /// nil : jamais fait. Le poids n'est alors qu'un ordre de grandeur, corrigé après la première série.
    var last: Date?
    var id: String { exercise.id }
    var isTrial: Bool { last == nil }
}

/// Remplacement fait pendant la séance, gardé avec elle.
struct Swap: Codable, Equatable {
    /// Exercice de départ, le même après plusieurs remplacements de suite.
    var origin: UUID
    /// Plus petit changement de poids possible.
    var step: Double
    /// Poids à essayer, par série. Vide : poids sûr, ou déjà corrigé.
    var trial: [UUID: Double] = [:]
}

struct ReplacementFinder {
    let library: GymLibrary
    let lastTimes: [String: ExerciseTime]
    let movement: (Exercise) -> Movement?
    var now = Date()

    /// Au-delà, le dernier poids est corrigé par les progrès faits depuis sur le même muscle.
    static let recent = 45.0 * 86400
    private static let near = 21.0 * 86400

    // MARK: Choix

    /// Les meilleurs remplaçants. `all` : ses exercices et ceux de la grande liste.
    func list(for entry: ExerciseEntry, in live: LiveWorkout, among all: [Exercise], count: Int = 4) -> [Replacement] {
        guard let base = library.exercise(entry.exerciseID) else { return [] }
        let used = Set(live.entries.map(\.exerciseID)), usedSheets = Set(live.entries.compactMap { library.exercise($0.exerciseID)?.repdbID })
        var scored: [(exercise: Exercise, score: Double)] = []
        for e in all where !used.contains(e.id) {
            if let sheet = e.repdbID, usedSheets.contains(sheet) { continue }
            if let s = score(e, for: base) { scored.append((e, s)) }
        }
        scored.sort { a, b in
            a.score == b.score ? a.exercise.name.localizedStandardCompare(b.exercise.name) == .orderedAscending : a.score > b.score
        }
        let ranked = scored.map(\.exercise)
        // Deux au plus avec le même matériel : s'il est pris aussi, il reste un choix. Et pas quatre variantes du même mouvement
        var kept: [Exercise] = []
        var families: [String: Int] = [:]
        for e in ranked where kept.count < count && kept.filter({ $0.equipment == e.equipment }).count < 2 {
            let family = movement(e)?.family ?? ""
            if lastTimes[e.id] == nil, families[family, default: 0] > 1 { continue }
            if !family.isEmpty { families[family, default: 0] += 1 }
            kept.append(e)
        }
        for e in ranked where kept.count < count && !kept.contains(where: { $0.id == e.id }) { kept.append(e) }
        return kept.map { replacement($0, for: entry, in: live) }
    }

    private func score(_ e: Exercise, for base: Exercise) -> Double? {
        let known = lastTimes[e.id]
        guard e.muscle != .other, e.muscle != .cardio || base.muscle == .cardio, compatible(e.tracking, base.tracking) else { return nil }
        // Du matériel rare ou à apporter : seulement s'il s'en est déjà servi
        if known == nil, [.other, .band, .suspension].contains(e.equipment) { return nil }
        var s = 0.0
        if let a = movement(base), let b = movement(e) {
            let common = a.targets.intersection(b.targets)
            guard a.category == b.category, !common.isEmpty else { return nil }
            s += 3 * Double(common.count) / Double(a.targets.union(b.targets).count)
            if a.force == b.force { s += 1 }
            if a.mechanic == b.mechanic { s += 1.5 }
            if a.station == b.station, [.machine, .cable].contains(base.equipment) { s -= 1.5 }
            if b.advanced, known == nil { s -= 1 }
            if ["sled", "glute_ham_developer"].contains(b.station), known == nil { return nil }
        } else {
            guard e.muscle == base.muscle else { return nil }
            let near = !Set(base.others).isDisjoint(with: e.others) || (base.others.isEmpty && e.others.isEmpty)
            // Une seule fiche connue : « épaules » peut vouloir dire l'avant ou l'arrière
            guard near || movement(base) == nil else { return nil }
            s += near ? 3 : 2
        }
        // À la maison, un exercice sans poids n'appelle pas une machine
        if e.tracking != base.tracking { s -= base.tracking.hasWeight ? 3 : 4 }
        if e.equipment == .kettlebell, known == nil { s -= 1.5 }
        if let known { s += now.timeIntervalSince(known.date) <= Self.recent ? 2.5 : 1.5 }
        return s
    }

    private func compatible(_ a: Tracking, _ b: Tracking) -> Bool { a == b || (a.hasReps && b.hasReps) }

    // MARK: Poids

    func replacement(_ e: Exercise, for entry: ExerciseEntry, in live: LiveWorkout) -> Replacement {
        let last = lastTimes[e.id], reps = Self.target(entry, live)
        var kg: Double?
        if let last {
            kg = known(e, last, reps: reps)
        } else if e.tracking == .weightReps, let base = library.exercise(entry.exerciseID), base.tracking == .weightReps {
            kg = guess(e, from: base, entry, reps: reps)
        }
        return Replacement(exercise: e, kg: kg, last: last?.date)
    }

    /// Reps visées par la série la plus lourde qui reste. Le haut de la fourchette : le poids reste prudent.
    static func target(_ entry: ExerciseEntry, _ live: LiveWorkout) -> Double {
        let left = entry.workingSets.filter { !live.done.contains($0.id) }, top = left.compactMap(\.weightKg).max()
        return left.filter { top == nil || $0.weightKg == top }.compactMap { ($0.repMax ?? $0.repMin).map(Double.init) ?? $0.reps }.max() ?? 10
    }

    /// Force estimée, avec la formule d'Epley. Elle sert ici à comparer des séries, pas à annoncer un record.
    static func strength(_ kg: Double, _ reps: Double) -> Double { kg * (1 + min(max(reps, 1), 30) / 30) }
    static func weight(_ strength: Double, _ reps: Double) -> Double { strength / (1 + min(max(reps, 1), 30) / 30) }

    private func best(_ e: ExerciseEntry) -> Double? {
        e.workingSets.compactMap { s in
            guard let kg = s.weightKg, kg > 0, let r = s.reps, r > 0 else { return nil }
            return Self.strength(kg, r)
        }.max()
    }

    private func known(_ e: Exercise, _ last: ExerciseTime, reps: Double) -> Double? {
        // Lest et aide s'ajoutent au poids du corps : aucun calcul, le dernier poids
        guard e.tracking == .weightReps else { return e.tracking.hasWeight ? last.entry.workingSets.compactMap(\.weightKg).max() : nil }
        guard var s = best(last.entry) else { return nil }
        if now.timeIntervalSince(last.date) > Self.recent { s *= progress(e, since: last.date) }
        return Self.round(Self.weight(s, reps), Self.step(e))
    }

    /// Progrès des autres exercices du même muscle depuis cette date. 1 s'il n'y a rien à comparer.
    private func progress(_ e: Exercise, since date: Date) -> Double {
        var all: [Double] = []
        for x in library.exercises where x.id != e.id && x.muscle == e.muscle && x.tracking == .weightReps {
            guard let t = lastTimes[x.id], now.timeIntervalSince(t.date) <= Self.near, let new = best(t.entry) else { continue }
            let then = library.times(of: x.id).filter { abs($0.date.timeIntervalSince(date)) <= Self.near }
                .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
            if let old = then.flatMap({ best($0.entry) }) { all.append(new / old) }
        }
        guard !all.isEmpty else { return 1 }
        all.sort()
        let middle = all.count / 2
        return min(max(all.count % 2 == 1 ? all[middle] : (all[middle - 1] + all[middle]) / 2, 0.7), 1.5)
    }

    /// Jamais fait : poids de l'exercice de base, ramené au matériel, puis baissé de 30 % : trop léger se corrige sans risque.
    private func guess(_ e: Exercise, from base: Exercise, _ entry: ExerciseEntry, reps: Double) -> Double? {
        let planned = entry.workingSets.compactMap { s in s.weightKg.map { Self.strength($0, (s.repMax ?? s.repMin).map(Double.init) ?? s.reps ?? reps) } }.max()
        guard let s = planned ?? lastTimes[base.id].flatMap({ best($0.entry) }), s > 0 else { return nil }
        let a = movement(base), b = movement(e)
        let same = e.equipment == base.equipment && (a?.station == "leg_press") == (b?.station == "leg_press")
        var part = 0.7 * (same ? 1 : Self.scale(e, b, from: false) / Self.scale(base, a, from: true))
        if b?.oneSide == true, a?.oneSide != true { part *= 0.6 }
        if b?.mechanic == "isolation", a?.mechanic == "compound" { part *= 0.5 }
        return Self.round(Self.weight(s * part, reps), Self.step(e))
    }

    /// Poids affiché pour un même effort : un haltère se note seul, une presse porte bien plus qu'une barre.
    /// Dans le doute, la valeur qui donne le poids le plus léger : elle change selon le sens.
    private static func scale(_ e: Exercise, _ m: Movement?, from: Bool) -> Double {
        if m?.station == "leg_press" { return from ? 2 : 1 }
        switch e.equipment {
        case .dumbbell, .kettlebell, .plate: return from ? 0.5 : 0.4
        case .cable: return 0.7
        default: return 1
        }
    }

    static func step(_ e: Exercise) -> Double { e.equipment == .dumbbell ? 2 : e.equipment == .kettlebell ? 4 : 2.5 }

    /// Vers le bas, et jamais moins qu'une marche.
    static func round(_ kg: Double, _ step: Double) -> Double { max((kg / step + 0.001).rounded(.down) * step, step) }
}

extension LiveWorkout {
    /// Remplace ce qui reste à faire. Les séries cochées restent à l'ancien exercice, juste au-dessus.
    mutating func swap(_ entryID: UUID, for r: Replacement) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }), !isFinished(entries[i]) else { return }
        let old = entries[i], made = old.sets.filter { done.contains($0.id) }, left = old.sets.filter { !done.contains($0.id) }
        let t = r.exercise.tracking
        let top = left.filter { $0.type != .warmup }.compactMap(\.weightKg).max() ?? 0, step = ReplacementFinder.step(r.exercise)
        var work = left.filter { $0.type != .warmup }.map { s -> LoggedSet in
            var x = LoggedSet(type: s.type, weightKg: t.hasWeight ? r.kg : nil)
            // Séries prévues plus légères que les autres : elles le restent
            if t == .weightReps, let kg = r.kg, let w = s.weightKg, w > 0, w < top { x.weightKg = ReplacementFinder.round(kg * w / top, step) }
            if t.hasReps { (x.repMin, x.repMax) = (s.repMin ?? s.reps.map { Int($0) }, s.repMax) }
            if t.hasDuration { x.seconds = s.seconds }
            if t.hasDistance { x.meters = s.meters }
            return x
        }
        if left.contains(where: { $0.type == .warmup }), t == .weightReps, let kg = r.kg { work = Warmup.sets(to: kg, r.exercise.equipment) + work }
        if work.isEmpty { work = [LoggedSet(weightKg: t.hasWeight ? r.kg : nil)] }
        let new = ExerciseEntry(exerciseID: r.exercise.id, superset: old.superset, restSeconds: old.restSeconds, sets: work)
        var swap = Swap(origin: swaps[old.id]?.origin ?? old.id, step: step)
        // L'aide et le lest ne se corrigent pas avec les reps
        if r.isTrial, t == .weightReps { for s in new.workingSets { swap.trial[s.id] = s.weightKg } }
        swaps[new.id] = swap
        forget(left)
        if made.isEmpty {
            swaps[old.id] = nil
            entries[i] = new
        } else {
            entries[i].sets = made
            entries.insert(new, at: i + 1)
        }
        current = new.id
    }

    /// Après la première série d'un poids à essayer : les suivantes suivent les reps vraiment faites.
    mutating func settleTrial(_ i: Int, _ made: LoggedSet) {
        guard made.type != .warmup, let s = swaps[entries[i].id], let planned = s.trial[made.id] else { return }
        swaps[entries[i].id]?.trial = [:]
        guard let kg = made.weightKg, kg > 0, let reps = made.reps, let low = made.repMin ?? made.repMax else { return }
        let high = made.repMax ?? low
        // Dans la fourchette, le poids choisi pour cette série convient
        let right = reps >= Double(low) && reps <= Double(high) ? kg : ReplacementFinder.weight(ReplacementFinder.strength(kg, reps), Double(high))
        guard right != planned else { return }
        for j in entries[i].sets.indices where !done.contains(entries[i].sets[j].id) {
            // Un poids déjà changé à la main n'est plus touché
            guard let old = s.trial[entries[i].sets[j].id], entries[i].sets[j].weightKg == old else { continue }
            entries[i].sets[j].weightKg = ReplacementFinder.round(old * right / planned, s.step)
        }
    }

    /// Un autre exercice à faire avant celui-ci, qui reviendra après les autres.
    func later(than entryID: UUID) -> UUID? {
        guard let i = entries.firstIndex(where: { $0.id == entryID }) else { return nil }
        let g = group(i)
        return (Array(entries[g.upperBound...]) + Array(entries[..<g.lowerBound])).first { !isFinished($0) }?.id
    }

    mutating func postpone(_ entryID: UUID) {
        if let next = later(than: entryID) { current = next }
    }

    /// Séries de l'ancien exercice faites avant son remplacement.
    func isLeftover(_ e: ExerciseEntry) -> Bool {
        let root = swaps[e.id]?.origin ?? e.id
        return entries.last { (swaps[$0.id]?.origin ?? $0.id) == root }?.id != e.id
    }
}
