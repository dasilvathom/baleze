import Foundation

/// Noms français et fiches RepDB des exercices Hevy, tirés d'une table vérifiée à la main.
struct HevyMatches: Equatable {
    var names: [String: String] = [:]
    var repdb: [String: String] = [:]
}

extension GymLibrary {
    /// Reprise complète. Ce qui a été modifié ou supprimé dans Balèze reste comme il est.
    mutating func merge(_ snapshot: HevySnapshot, matches: HevyMatches = HevyMatches(), now: Date = Date()) {
        merge(folders: snapshot.folders)
        merge(exercisesOf: snapshot.workouts.map(\.exercises) + snapshot.routines.map(\.exercises),
              templates: snapshot.templates, matches: matches, addCustom: true)
        merge(routines: snapshot.routines)
        merge(workouts: snapshot.workouts)
        imported = now
    }

    /// Nouvelles séances notées dans Hevy depuis la reprise.
    mutating func merge(recent: [HevyWorkout], templates: [HevyTemplate], matches: HevyMatches = HevyMatches()) {
        merge(exercisesOf: recent.filter { !deletedHevy.contains($0.id) }.map(\.exercises), templates: templates, matches: matches, addCustom: false)
        merge(workouts: recent)
    }

    /// Applique une table de noms et de correspondances plus récente aux exercices déjà là.
    mutating func apply(_ french: RepDBFrench) {
        for i in exercises.indices {
            if let h = exercises[i].hevy?.id, exercises[i].repdbID == nil { exercises[i].repdbID = french.hevy[h] }
            guard !exercises[i].edited, !exercises[i].isCustom else { continue }
            if let h = exercises[i].hevy {
                // Seulement s'il porte encore son titre anglais
                if exercises[i].name == GymTitle.exercise(h.title), let name = french.matches.names[h.id] { exercises[i].name = name }
            } else if let name = exercises[i].repdbID.flatMap({ french.names[$0] }) {
                exercises[i].name = name
            }
        }
    }

    /// Exercices de ces séances dont Balèze ne connaît pas encore les muscles.
    func unknownExercises(in recent: [HevyWorkout]) -> Set<String> {
        let known = Set(exercises.compactMap { $0.hevy?.id })
        return Set(recent.filter { !deletedHevy.contains($0.id) }.flatMap(\.exercises).map(\.exercise_template_id)).subtracting(known)
    }

    private func isNewer(_ updated: Date?, than origin: HevyOrigin?) -> Bool {
        guard let updated else { return false }
        return origin?.updated.map { updated > $0 } ?? true
    }

    private mutating func merge(folders new: [HevyFolder]) {
        for f in new.sorted(by: { $0.index < $1.index }) where !deletedHevy.contains(f.id) {
            let origin = HevyOrigin(id: f.id, title: f.title, updated: f.updated)
            if let i = folders.firstIndex(where: { $0.hevy?.id == f.id }) {
                guard !folders[i].edited, isNewer(f.updated, than: folders[i].hevy) else { continue }
                folders[i].name = f.title
                folders[i].hevy = origin
            } else {
                folders.append(RoutineFolder(name: f.title, hevy: origin))
            }
        }
    }

    private mutating func merge(exercisesOf lists: [[HevyEntry]], templates: [HevyTemplate], matches: HevyMatches, addCustom: Bool) {
        let byID = Dictionary(templates.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Le premier titre rencontré est le plus récent. Les séances le donnent en français.
        var titles: [String: String] = [:], order: [String] = []
        for e in lists.joined() where titles[e.exercise_template_id] == nil {
            titles[e.exercise_template_id] = e.title ?? ""
            order.append(e.exercise_template_id)
        }
        if addCustom { order += templates.filter { $0.is_custom == true && titles[$0.id] == nil && !deletedHevy.contains($0.id) }.map(\.id) }

        for id in order {
            let t = byID[id], custom = t?.is_custom ?? false
            let title = titles[id].flatMap { $0.isEmpty ? nil : $0 } ?? t?.title ?? "Exercice"
            let origin = HevyOrigin(id: id, title: t?.title ?? title)
            // Le titre français de Hevy est gardé. Un exercice jamais fait n'a que son titre anglais
            let french = title == t?.title && !custom ? matches.names[id] : nil
            var e = Exercise(id: "hevy:\(id)", name: french ?? (custom ? title : GymTitle.exercise(title)), hevy: origin,
                             repdbID: matches.repdb[id], isCustom: custom)
            if let t {
                e.muscle = Muscle(rawValue: t.primary_muscle_group ?? "") ?? .other
                e.others = (t.secondary_muscle_groups ?? []).compactMap(Muscle.init)
                e.equipment = Equipment(hevy: t.equipment, title: t.title)
                e.tracking = Tracking(hevy: t.type)
            }
            if let i = exercises.firstIndex(where: { $0.hevy?.id == id }) {
                guard !exercises[i].edited else { continue }
                e.id = exercises[i].id
                if t == nil {
                    // Rien de neuf sur ses muscles : on garde ceux déjà connus
                    let old = exercises[i]
                    (e.muscle, e.others, e.equipment, e.tracking, e.isCustom) = (old.muscle, old.others, old.equipment, old.tracking, old.isCustom)
                    if old.isCustom { e.name = old.name }
                }
                e.repdbID = e.repdbID ?? exercises[i].repdbID
                exercises[i] = e
            } else if let slug = e.repdbID, let i = exercises.firstIndex(where: { $0.repdbID == slug && $0.hevy == nil }) {
                // Déjà choisi dans la grande liste : c'est le même exercice
                exercises[i].hevy = origin
            } else {
                exercises.append(e)
            }
        }
    }

    private func entries(_ list: [HevyEntry]) -> [ExerciseEntry] {
        let ids = Dictionary(exercises.compactMap { e in e.hevy.map { ($0.id, e.id) } }, uniquingKeysWith: { a, _ in a })
        return list.map { e in
            ExerciseEntry(exerciseID: ids[e.exercise_template_id] ?? "hevy:\(e.exercise_template_id)", note: e.notes ?? "", superset: e.superset_id,
                          restSeconds: e.rest_seconds.map { Int($0) }, sets: (e.sets ?? []).map(\.logged))
        }
    }

    private mutating func merge(routines new: [HevyRoutine]) {
        var added: [Routine] = []
        for r in new where !deletedHevy.contains(r.id) {
            let title = GymTitle(r.title)
            let folder = r.folderID.flatMap { id in folders.first { $0.hevy?.id == String(id) }?.id }
            var routine = Routine(name: title.name, detail: title.detail, folderID: folder, days: title.day.map { [$0] } ?? [],
                                  entries: entries(r.exercises), hevy: HevyOrigin(id: r.id, title: r.title, updated: r.updated))
            if let i = routines.firstIndex(where: { $0.hevy?.id == r.id }) {
                guard !routines[i].edited, isNewer(r.updated, than: routines[i].hevy) else { continue }
                routine.id = routines[i].id
                routines[i] = routine
            } else {
                added.append(routine)
            }
        }
        // Dans l'ordre de la semaine, celles sans jour à la fin
        routines += added.enumerated().sorted { ($0.element.days.first ?? 8, $0.offset) < ($1.element.days.first ?? 8, $1.offset) }.map(\.element)
    }

    private mutating func merge(workouts new: [HevyWorkout]) {
        var places = Dictionary(workouts.enumerated().compactMap { i, w in w.hevy.map { ($0.id, i) } }, uniquingKeysWith: { a, _ in a })
        for w in new where !deletedHevy.contains(w.id) {
            let title = GymTitle(w.title)
            var workout = Workout(name: title.name, detail: title.detail, note: w.note, start: w.start, end: w.end,
                                  routineID: routines.first { $0.hevy?.id == w.routineID && w.routineID != nil }?.id,
                                  entries: entries(w.exercises), hevy: HevyOrigin(id: w.id, title: w.title, updated: w.updated))
            if let i = places[w.id] {
                guard !workouts[i].edited, isNewer(w.updated, than: workouts[i].hevy) else { continue }
                workout.id = workouts[i].id
                workouts[i] = workout
            } else {
                // Déjà notée dans Balèze
                if workouts.contains(where: { $0.hevy == nil && GymOverlap.same($0.start, $0.end, w.start, w.end) }) { continue }
                places[w.id] = workouts.count
                workouts.append(workout)
            }
        }
        workouts.sort { $0.start > $1.start }
    }
}

// MARK: Calories

extension Workout {
    /// Même séance pour le calcul des calories, avec les identifiants Hevy qu'il connaît.
    func session(_ exercises: [String: Exercise]) -> GymSession {
        GymSession(id: hevy?.id ?? id, title: name, start: start, end: end, exercises: entries.map { e in
            let known = exercises[e.exerciseID]
            return GymExercise(templateID: known?.hevy?.id ?? e.exerciseID,
                               kind: known.map { ExerciseKind(primary: $0.muscle.rawValue, secondary: $0.others.map(\.rawValue)) },
                               sets: e.sets.map { GymSet(weightKg: $0.weightKg, reps: $0.reps, seconds: $0.seconds, meters: $0.meters) })
        })
    }
}

/// Une séance notée à la fois dans Balèze et dans Hevy.
enum GymOverlap {
    /// Vrai si les deux ont en commun plus de la moitié de la plus courte. Deux séances qui se suivent restent deux séances.
    static func same(_ a: Date, _ aEnd: Date, _ b: Date, _ bEnd: Date) -> Bool {
        let shared = min(aEnd, bEnd).timeIntervalSince(max(a, b)), shorter = min(aEnd.timeIntervalSince(a), bEnd.timeIntervalSince(b))
        return shorter > 0 ? shared > shorter / 2 : shared >= 0
    }
}

/// Ce que Balèze change aux séances lues dans Hevy avant de compter leurs calories.
struct SessionChanges: Equatable {
    /// Séances modifiées ou créées dans Balèze.
    var own: [GymSession] = []
    var deleted: Set<String> = []
    /// Parmi `own`, celles faites dans Balèze, inconnues de Hevy.
    var native: Set<String> = []
    /// Séances récentes de Balèze, pour quand Hevy ne répond pas ou n'est pas connecté.
    var known: [GymSession] = []

    /// Chaque séance une seule fois : celle de Balèze remplace celle de Hevy, qu'elle ait le même identifiant
    /// ou qu'elle ait été notée dans les deux apps au même moment.
    func apply(to hevy: [GymSession]) -> [GymSession] {
        var seen = deleted
        let mine = own.filter { native.contains($0.id) }
        return (own + hevy).filter { s in
            guard seen.insert(s.id).inserted else { return false }
            return native.contains(s.id) || !mine.contains { GymOverlap.same($0.start, $0.end, s.start, s.end) }
        }
    }
}

extension GymLibrary {
    var sessionChanges: SessionChanges { sessionChanges() }

    func sessionChanges(now: Date = Date()) -> SessionChanges {
        let byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return SessionChanges(own: workouts.filter { $0.edited || $0.hevy == nil }.map { $0.session(byID) }, deleted: deletedHevy,
                              native: Set(workouts.filter { $0.hevy == nil }.map(\.id)),
                              known: workouts.filter { $0.start > now.addingTimeInterval(-Double(Activity.days + 2) * 86400) }.map { $0.session(byID) })
    }
}
