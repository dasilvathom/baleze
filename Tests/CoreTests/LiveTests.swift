import XCTest
@testable import MacroCore

final class LiveTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    private func set(_ kg: Double?, _ reps: Double?, _ type: SetType = .normal) -> LoggedSet { LoggedSet(type: type, weightKg: kg, reps: reps) }

    private func library() -> GymLibrary {
        var l = GymLibrary()
        l.exercises = ["a", "b", "c"].map { Exercise(id: $0, name: $0, muscle: .chest) }
        let plan = { (kg: Double?) in LoggedSet(weightKg: kg, repMin: 8, repMax: 12) }
        l.routines = [Routine(id: "r", name: "Full body", days: [1], entries: [
            ExerciseEntry(exerciseID: "a", note: "Dos à plat", restSeconds: 120, sets: [LoggedSet(type: .warmup, weightKg: 60, reps: 10), plan(130), plan(130)]),
            ExerciseEntry(exerciseID: "b", superset: 1, sets: [plan(nil), plan(nil)]),
            ExerciseEntry(exerciseID: "c", superset: 1, restSeconds: 75, sets: [plan(10), plan(10)]),
        ])]
        l.workouts = [
            Workout(id: "libre", name: "Libre", start: at(-1440), end: at(-1400), entries: [ExerciseEntry(exerciseID: "a", sets: [set(90, 10)])]),
            Workout(id: "avant", name: "Full body", start: at(-2880), end: at(-2820), routineID: "r", entries: [
                ExerciseEntry(exerciseID: "a", sets: [set(50, 10, .warmup), set(120, 12), set(120, 11)]), ExerciseEntry(exerciseID: "b", sets: [set(25, 12)]),
            ]),
        ]
        return l
    }

    // MARK: Déroulé

    func testRoutineLancee() {
        var l = library()
        l.settings.sameRoutine = true
        let live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        XCTAssertEqual(live.setCount, 7)
        XCTAssertEqual(live.entries[0].sets.map(\.weightKg), [60, 130, 130])
        XCTAssertEqual(live.entries[0].sets.map(\.reps), [nil, nil, nil], "rien n'est noté avant d'être fait")
        XCTAssertEqual(live.entries[1].sets.map(\.weightKg), [25, nil], "poids absent de la routine : celui de la dernière fois")
        // Valeurs d'avant : échauffement et séries de travail à part
        let last = l.lastTime("a", routineID: "r"), sets = live.entries[0].sets
        XCTAssertEqual(sets.map { LiveWorkout.previous($0, in: sets, last: last)?.reps }, [10, 12, 11])
        XCTAssertEqual(l.lastTime("a", routineID: "r")?.sets.count, 3)
        l.settings.sameRoutine = false
        XCTAssertEqual(l.lastTime("a", routineID: "r")?.sets.first?.weightKg, 90)
        XCTAssertNil(l.lastTime("inconnu", routineID: nil))
    }

    func testReposEtPassageAutomatique() {
        let l = library()
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        let a = live.entries[0], b = live.entries[1], c = live.entries[2]
        XCTAssertTrue(live.check(a.sets[0].id, tracking: .weightReps, now: at(1)))
        XCTAssertEqual(live.entries[0].sets[0].reps, 10, "reps proposées prises telles quelles")
        XCTAssertEqual(live.rest, Rest(setID: a.sets[0].id, start: at(1), end: at(3)))
        XCTAssertEqual(live.current, a.id)
        XCTAssertFalse(live.check(a.sets[0].id, tracking: .weightReps), "une série ne se coche qu'une fois")

        // Le repos suit l'heure de fin, même si l'app a dormi
        XCTAssertEqual(live.rest?.left(at(2)), 60)
        XCTAssertEqual(live.rest?.part(at(2)), 0.5)
        XCTAssertEqual(live.rest?.left(at(60)), 0)
        live.moveRest(by: 15, now: at(2))
        XCTAssertEqual(live.rest?.left(at(2)), 75)
        live.moveRest(by: -90, now: at(2))
        XCTAssertNil(live.rest, "plus rien à attendre")

        live.check(a.sets[1].id, tracking: .weightReps, now: at(4))
        live.clearRest(now: at(5))
        XCTAssertNotNil(live.rest)
        live.clearRest(now: at(6))
        XCTAssertNil(live.rest)
        live.check(a.sets[2].id, tracking: .weightReps, now: at(7))
        XCTAssertEqual(live.current, b.id, "exercice fini : le suivant")

        // Superset : pas de repos entre les deux, puis retour au premier
        live.check(b.sets[0].id, tracking: .weightReps, now: at(10))
        XCTAssertNil(live.rest)
        XCTAssertEqual(live.current, c.id)
        live.check(c.sets[0].id, tracking: .weightReps, now: at(11))
        XCTAssertEqual(live.current, b.id)
        XCTAssertEqual(live.rest?.left(at(11)), 75)
        live.uncheck(c.sets[0].id)
        XCTAssertNil(live.rest, "décocher annule son repos")
        XCTAssertEqual(live.current, c.id)
        live.check(c.sets[0].id, tracking: .weightReps, now: at(12))
        live.check(c.sets[1].id, tracking: .weightReps, now: at(13))
        XCTAssertEqual(live.current, b.id)
        live.check(b.sets[1].id, tracking: .weightReps, now: at(14))
        XCTAssertNil(live.rest, "tout est fait")
        XCTAssertEqual(live.doneCount, 7)
    }

    func testDegressiveSansRepos() {
        var live = LiveWorkout(now: t0)
        let e = ExerciseEntry(exerciseID: "a", restSeconds: 60, sets: [set(20, 10), set(15, 10, .drop), set(20, 10)])
        live.add(e)
        XCTAssertEqual(live.current, e.id)
        live.check(e.sets[0].id, tracking: .weightReps)
        XCTAssertNil(live.rest)
        live.check(e.sets[1].id, tracking: .weightReps)
        XCTAssertNotNil(live.rest)
    }

    func testSerieIncomplete() {
        var live = LiveWorkout(now: t0)
        let e = ExerciseEntry(exerciseID: "a", sets: [LoggedSet(), LoggedSet()])
        live.add(e)
        XCTAssertFalse(live.check(e.sets[0].id, tracking: .weightReps))
        XCTAssertFalse(live.check(e.sets[0].id, tracking: .duration))
        XCTAssertFalse(live.check(e.sets[0].id, tracking: .distanceDuration))
        XCTAssertEqual(live.doneCount, 0)
        XCTAssertTrue(live.check(e.sets[0].id, tracking: .assisted, previous: set(15, 8)))
        XCTAssertEqual(live.entries[0].sets[0].weightKg, 15)
    }

    func testChronometre() {
        var live = LiveWorkout(now: t0)
        let e = ExerciseEntry(exerciseID: "a", restSeconds: 30, sets: [LoggedSet(), LoggedSet()])
        live.add(e)
        live.startTimer(e.sets[0].id, now: at(1))
        XCTAssertTrue(live.check(e.sets[0].id, tracking: .duration, now: at(2)), "cocher arrête le chronomètre")
        XCTAssertEqual(live.entries[0].sets[0].seconds, 60)
        XCTAssertNil(live.timer)
        live.startTimer(e.sets[1].id, now: at(3))
        XCTAssertNil(live.rest)
        live.removeSet(e.sets[1].id)
        XCTAssertNil(live.timer)
    }

    func testExercicesChanges() {
        let l = library()
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        let ids = live.entries.map(\.id)
        live.check(live.entries[0].sets[0].id, tracking: .weightReps, now: t0)
        live.replace(ids[0], with: ExerciseEntry(exerciseID: "d", restSeconds: 30, sets: [LoggedSet()]))
        XCTAssertEqual(live.doneCount, 0)
        XCTAssertNil(live.rest)
        XCTAssertEqual(live.entries[0].restSeconds, 120)
        XCTAssertEqual(live.shown?.exerciseID, "d")
        live.move(ids[1], by: -1)
        XCTAssertEqual(live.entries.map(\.exerciseID), ["b", "d", "c"])
        XCTAssertNil(live.entries[0].superset, "séparés : ce n'est plus un superset")
        live.move(ids[1], by: -1)
        live.removeEntry(live.entries[1].id)
        XCTAssertEqual(live.entries.map(\.exerciseID), ["b", "c"])
        XCTAssertNotNil(live.shown)
        live.addSet(ids[1])
        XCTAssertEqual(live.entries[0].sets.count, 3)
        XCTAssertNil(live.entries[0].sets[2].reps)
    }

    func testEchauffement() {
        XCTAssertEqual(Warmup.sets(to: 100, .barbell).map(\.weightKg), [40, 60, 80])
        XCTAssertEqual(Warmup.sets(to: 40, .barbell).map(\.weightKg), [20, 25, 32.5])
        XCTAssertEqual(Warmup.sets(to: 22, .dumbbell).map(\.weightKg), [8, 14, 18])
        XCTAssertEqual(Warmup.sets(to: 20, .barbell).map(\.weightKg), [7.5, 12.5, 15])
        XCTAssertTrue(Warmup.sets(to: 2, .dumbbell).isEmpty)
        let l = library()
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        live.check(live.entries[0].sets[0].id, tracking: .weightReps)
        live.setWarmup(Warmup.sets(to: 130, .barbell), live.entries[0].id)
        XCTAssertEqual(live.entries[0].sets.map(\.type), [.warmup, .warmup, .warmup, .warmup, .normal, .normal])
        live.setWarmup([], live.entries[0].id)
        XCTAssertEqual(live.entries[0].sets.count, 3, "l'échauffement déjà coché reste")
    }

    // MARK: Fermeture de l'app

    func testRepriseApresFermeture() throws {
        let file = LiveFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/seance.json"))
        XCTAssertNil(try file.load())
        let l = library()
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        live.check(live.entries[0].sets[1].id, tracking: .weightReps, previous: set(120, 12), now: at(5))
        live.note = "Bonne forme"
        try file.save(live)
        XCTAssertEqual(try file.load(), live)
        XCTAssertEqual(try file.load()?.rest?.left(at(6)), 60, "le repos continue pendant que l'app est fermée")
        live.rest = nil
        live.startTimer(live.entries[0].sets[2].id, now: at(6))
        try file.save(live)
        XCTAssertEqual(try file.load(), live)

        // Enregistrée, mais l'app est tuée avant d'effacer le fichier : pas de deuxième séance
        var saved = l
        saved.save(live.finished(minutes: 10, end: at(10)))
        saved.save(try XCTUnwrap(file.load()).finished(minutes: 12, end: at(12)))
        XCTAssertEqual(saved.workouts.count, 3)
        try file.save(nil)
        XCTAssertNil(try file.load())

        // Fichier abîmé : mis de côté, l'app reste utilisable
        try Data("{".utf8).write(to: file.url)
        XCTAssertNil(try file.load())
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.url.deletingPathExtension().appendingPathExtension("illisible.json").path))
    }

    // MARK: Fin

    func testFinDeSeance() {
        let l = library()
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        live.check(live.entries[0].sets[0].id, tracking: .weightReps, now: at(2))
        live.check(live.entries[0].sets[1].id, tracking: .weightReps, now: at(5))
        live.check(live.entries[2].sets[0].id, tracking: .weightReps, now: at(9))
        XCTAssertEqual(live.proposedEnd(at(20)), at(20))
        XCTAssertEqual(live.proposedEnd(at(600)), at(9), "séance oubliée ouverte")
        let w = live.finished(minutes: 15, end: at(20))
        XCTAssertEqual([w.start, w.end], [t0, at(15)])
        XCTAssertEqual(w.entries.map(\.exerciseID), ["a", "c"], "seules les séries cochées sont gardées")
        XCTAssertEqual(w.entries.map(\.superset), [nil, nil])
        XCTAssertEqual(w.entries[0].sets.map(\.reps), [10, 12])
        XCTAssertNil(w.entries[0].sets[1].repMax)
        XCTAssertEqual(w.setCount(warmup: true), 3)
        XCTAssertEqual(w.setCount(warmup: false), 2)
        XCTAssertEqual(w.volumeKg(warmup: true) - w.volumeKg(warmup: false), 600)
        let long = live.finished(minutes: 45, end: at(20))
        XCTAssertEqual(long.end, at(20), "jamais dans le futur")
        XCTAssertEqual(long.minutes, 45)
    }

    func testMiseAJourDeLaRoutine() throws {
        let l = library(), r = l.routines[0]
        var live = LiveWorkout(routine: r, library: l, now: t0)
        live.entries[0].sets[1].reps = 9
        live.entries[0].note = "Fatigué"
        XCTAssertNil(live.updated(r), "des reps et une note ne changent pas la routine")
        live.entries[0].sets[1].weightKg = 135
        live.addSet(live.entries[0].id)
        live.removeEntry(live.entries[1].id)
        live.add(l.newEntry("d"))
        let new = try XCTUnwrap(live.updated(r))
        XCTAssertEqual(new.entries.map(\.exerciseID), ["a", "c", "d"])
        XCTAssertEqual(new.entries[0].sets.map(\.weightKg), [60, 135, 130, 130])
        XCTAssertEqual(new.entries[0].sets.last?.repMax, 12)
        XCTAssertEqual(new.entries[0].sets[0].reps, 10)
        XCTAssertEqual(new.entries[0].note, "Dos à plat")
        XCTAssertEqual(new.entries[2].restSeconds, 90, "repos par défaut")
        XCTAssertEqual(new.days, [1])
        XCTAssertNil(LiveWorkout(repeating: l.workouts[1], library: l).updated(r))
    }

    func testRefaireUneSeance() {
        let l = library(), old = l.workouts[1]
        let live = LiveWorkout(repeating: old, library: l, now: t0)
        XCTAssertEqual(live.routineID, "r")
        XCTAssertEqual(live.entries.map(\.restSeconds), [120, nil], "repos de la routine")
        XCTAssertEqual(live.entries[0].sets.map(\.weightKg), [50, 120, 120])
        XCTAssertEqual(live.entries[0].sets.map(\.repMin), [10, 12, 11])
        XCTAssertTrue(Set(live.entries.map(\.id)).isDisjoint(with: old.entries.map(\.id)))
        XCTAssertEqual(live.doneCount, 0)
    }

    // MARK: Records

    func testRecords() {
        let l = library()
        var live = LiveWorkout(now: t0)
        let e = ExerciseEntry(exerciseID: "a", sets: [set(200, 5, .warmup), set(120, 11), set(125, 8), set(125, 12), set(125, 12)])
        live.add(e)
        for s in e.sets { live.check(s.id, tracking: .weightReps) }
        // Déjà fait : 120 kg × 12, soit 168 kg pour une rep
        let found = live.records(e, .weightReps, best: l.best(of: "a", .weightReps))
        XCTAssertEqual(found[e.sets[2].id], .weight(125))
        XCTAssertEqual(found[e.sets[3].id], .oneRep(175))
        XCTAssertEqual(found.count, 2, "ni l'échauffement, ni une série égale au record")
        XCTAssertTrue(live.records(e, .weightReps, best: ExerciseBest()).keys.allSatisfy { $0 != e.sets[1].id }, "une première fois ne bat rien")

        var b = ExerciseBest()
        XCTAssertNil(b.add(set(nil, 10), .reps))
        XCTAssertEqual(b.add(set(nil, 11), .reps), .reps(11))
        b = ExerciseBest()
        XCTAssertNil(b.add(set(30, 8), .assisted))
        XCTAssertNil(b.add(set(35, 8), .assisted))
        XCTAssertEqual(b.add(set(25, 8), .assisted), .help(25), "moins d'aide, c'est mieux")
        b = ExerciseBest()
        XCTAssertNil(b.add(LoggedSet(seconds: 60), .duration))
        XCTAssertEqual(b.add(LoggedSet(seconds: 75), .duration), .time(75))
    }

    // MARK: Boutons de l'écran verrouillé

    func testSerieFaiteDepuisLEcranVerrouille() {
        let l = library()
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0), inApp = live
        let first = live.entries[0].sets[0].id, second = live.entries[0].sets[1].id
        XCTAssertEqual(live.ready(first, l)?.reps, 10)
        XCTAssertEqual(live.doneCount, 0, "regarder ne coche rien")
        live.apply(.check(first), l, now: at(1))
        // Même résultat que la coche de l'app
        let e = inApp.entries[0]
        inApp.check(first, tracking: .weightReps, previous: LiveWorkout.previous(e.sets[0], in: e.sets, last: l.lastTime("a", routineID: "r")), now: at(1))
        XCTAssertEqual(live, inApp)
        XCTAssertEqual(live.rest, Rest(setID: first, start: at(1), end: at(3)))
        // Double appui, ou carte en retard : la série suivante n'est pas touchée, et le repos continue
        live.apply(.check(first), l, now: at(1.1))
        XCTAssertEqual(live, inApp)
        // Repos fini pendant que l'app dormait
        live.apply(.check(second), l, now: at(4))
        XCTAssertEqual(live.done, [first, second])
        XCTAssertEqual(live.rest?.end, at(6))
        live.apply(.check(UUID()), l, now: at(4))
        XCTAssertEqual(live.doneCount, 2, "série retirée entre-temps")
    }

    func testSerieSansValeur() {
        var l = library()
        l.exercises.append(Exercise(id: "d", name: "Planche", muscle: .abdominals, tracking: .duration))
        var live = LiveWorkout(now: t0)
        live.add(ExerciseEntry(exerciseID: "d", sets: [LoggedSet(), LoggedSet(seconds: 45)]))
        live.add(ExerciseEntry(exerciseID: "c", sets: [LoggedSet(weightKg: 10)]))
        let ids = live.entries.flatMap(\.sets).map(\.id), before = live
        XCTAssertNil(live.ready(ids[0], l))
        XCTAssertEqual(live.ready(ids[1], l)?.seconds, 45)
        XCTAssertNil(live.ready(ids[2], l), "reps inconnues")
        live.apply(.check(ids[0]), l, now: at(1))
        XCTAssertEqual(live, before, "rien n'est inventé")
    }

    func testRepsChoisiesSurLEcranVerrouille() {
        func choices(_ a: Int?, _ b: Int?, _ reps: Double? = nil, last: Double? = nil) -> [Int] {
            LiveWorkout.repChoices(LoggedSet(reps: reps, repMin: a, repMax: b), last.map { set(50, $0) })
        }
        XCTAssertEqual(choices(8, 12, last: 11), [8, 10, 12])
        XCTAssertEqual(choices(10, 15), [10, 12, 15])
        XCTAssertEqual(choices(8, 10), [8, 9, 10])
        XCTAssertEqual(choices(8, 9), [8, 9], "trop étroite pour trois")
        XCTAssertEqual(choices(10, 10), [8, 10, 12])
        XCTAssertEqual(choices(5, nil), [3, 5, 7])
        XCTAssertEqual(choices(nil, nil, last: 2), [2, 4], "jamais zéro")
        XCTAssertEqual(choices(nil, nil), [])

        var l = library()
        l.exercises.append(Exercise(id: "d", name: "Planche", muscle: .abdominals, tracking: .duration))
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        let ids = live.entries[0].sets.map(\.id)
        XCTAssertEqual(live.repChoices(ids[0], l), [8, 10, 12])
        live.apply(.check(ids[1], reps: 8), l, now: at(1))
        XCTAssertEqual(live.entries[0].sets[1].reps, 8, "le bouton touché, pas les 12 reps de la dernière fois")
        XCTAssertEqual(live.entries[0].sets[1].weightKg, 130)
        XCTAssertEqual(live.rest?.setID, ids[1])
        // Double appui sur un autre nombre : la série notée ne change pas
        live.apply(.check(ids[1], reps: 12), l, now: at(1.1))
        XCTAssertEqual(live.entries[0].sets[1].reps, 8)
        let plank = ExerciseEntry(exerciseID: "d", sets: [LoggedSet(seconds: 45)])
        live.add(plank)
        XCTAssertEqual(live.repChoices(plank.sets[0].id, l), [])
    }

    func testReposDepuisLEcranVerrouille() {
        let l = library()
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        let id = live.entries[0].sets[0].id
        live.apply(.check(id), l, now: at(0))
        live.apply(.shift(id, 15), l, now: at(1))
        XCTAssertEqual(live.rest?.end, at(2.25))
        live.apply(.shift(id, -15), l, now: at(1))
        XCTAssertEqual(live.rest?.end, at(2))
        // D'un autre repos
        live.apply(.skip(UUID()), l, now: at(1)); live.apply(.shift(UUID(), 15), l, now: at(1))
        XCTAssertEqual(live.rest?.end, at(2))
        // Moins de 15 secondes : fini, jamais négatif
        var short = live
        short.apply(.shift(id, -15), l, now: at(1.9))
        XCTAssertNil(short.rest)
        // Déjà fini : +15 ne le relance pas
        short = live
        short.apply(.shift(id, 15), l, now: at(2.1))
        XCTAssertNil(short.rest)
        live.apply(.skip(id), l, now: at(1))
        XCTAssertNil(live.rest)
        XCTAssertEqual(live.doneCount, 1)
    }

    func testDerniereSerieEtSuperset() {
        let l = library()
        var live = LiveWorkout(routine: l.routines[0], library: l, now: t0)
        for s in live.entries[0].sets { live.apply(.check(s.id), l, now: at(1)) }
        let b = live.entries[1].sets, c = live.entries[2].sets
        XCTAssertEqual(live.shown?.exerciseID, "b")
        live.apply(.check(b[0].id), l, now: at(5))
        XCTAssertEqual(live.shown?.exerciseID, "c", "le superset s'enchaîne")
        XCTAssertNil(live.rest)
        live.apply(.check(c[0].id), l, now: at(6))
        XCTAssertEqual(live.rest?.setID, c[0].id)
        for s in [b[1], c[1]] { live.apply(.check(s.id), l, now: at(9)) }
        XCTAssertEqual(live.doneCount, live.setCount)
        XCTAssertNil(live.rest, "pas de repos après la dernière")
    }

    // MARK: Objectifs liés

    private func journal(_ today: String = "2026-12-29") -> Journal {
        var j = Journal(today: today)
        j.link(rest: .dietRest, gym: .dietSport)
        j.setDay(.dietRest)
        j.add(name: "Riz", macros: Macros(kcal: 100))
        return j
    }

    func testSeanceChangeLObjectif() {
        var j = journal()
        XCTAssertEqual(j.change(on: j.date)?.to, .dietSport)
        j.sessionDone(on: j.date)
        XCTAssertEqual(j.day, .dietSport)
        XCTAssertEqual(j.history[j.date]?.targets.kcal, 1900)
        XCTAssertNil(j.change(on: j.date), "déjà en séance")
        j.sessionDone(on: j.date)
        j.sessionsGone(on: j.date)
        XCTAssertEqual(j.day, .dietRest, "séance supprimée")
        // Changé à la main entre-temps
        j.sessionDone(on: j.date)
        j.setDay(.sport)
        j.sessionsGone(on: j.date)
        XCTAssertEqual(j.day, .sport)
        // Même choix refait à la main : c'est le sien, il reste
        j.setDay(.dietRest)
        j.sessionDone(on: j.date)
        j.setDay(.dietSport)
        j.sessionsGone(on: j.date)
        XCTAssertEqual(j.day, .dietSport)
    }

    func testSansPaireRienNeBouge() {
        var j = journal()
        j.setDay(.rest)
        XCTAssertNil(j.change(on: j.date))
        j.sessionDone(on: j.date)
        XCTAssertEqual(j.day, .rest)
        j.rollOver(to: "2026-12-30")
        j.startDay(planned: true)
        XCTAssertEqual(j.day, .rest)
    }

    func testObjectifDuMatin() {
        var j = journal()
        j.startDay(planned: true)
        XCTAssertEqual(j.day, .dietRest, "choisi à la main aujourd'hui")
        j.rollOver(to: "2026-12-30")
        j.startDay(planned: true)
        XCTAssertEqual(j.day, .dietSport)
        j.startDay(planned: false)
        XCTAssertEqual(j.day, .dietSport, "une seule fois par jour")
        XCTAssertNil(j.change(on: j.date))
        j.sessionsGone(on: j.date)
        XCTAssertEqual(j.day, .dietSport, "prévu dès le matin : supprimer une séance n'y change rien")
        j.rollOver(to: "2026-12-31")
        j.startDay(planned: false)
        XCTAssertEqual(j.day, .dietRest, "le lendemain sans séance prévue")
        XCTAssertEqual(j.history["2026-12-29"]?.day, .dietRest)
    }

    func testSeanceQuiPasseMinuit() {
        var j = journal()
        j.rollOver(to: "2026-12-30")
        j.startDay(planned: false)
        j.add(name: "Lait", macros: Macros(kcal: 50))
        // Commencée la veille : c'est la veille qui change, pas aujourd'hui
        j.sessionDone(on: "2026-12-29")
        XCTAssertEqual(j.day, .dietRest)
        XCTAssertEqual(j.history["2026-12-29"]?.day, .dietSport)
        XCTAssertEqual(j.history["2026-12-29"]?.targets.kcal, 1900)
        XCTAssertEqual(j.history["2026-12-29"]?.foods.count, 1)
        j.sessionsGone(on: "2026-12-29")
        XCTAssertEqual(j.history["2026-12-29"]?.targets.kcal, 1800)
        XCTAssertEqual(j.history["2026-12-29"]?.day, .dietRest)
        // Jour sans rien de noté, ou trop ancien
        XCTAssertNil(j.change(on: "2026-12-28"))
        j.sessionDone(on: "2026-11-01")
        XCTAssertEqual(j.day, .dietRest)
        XCTAssertEqual(j.history.count, 2)
    }

    func testPaires() throws {
        var j = journal()
        j.rename(.dietRest, to: "Canapé")
        XCTAssertEqual(j.change(on: j.date)?.to, .dietSport, "le lien suit l'objectif, pas son nom")
        j.link(rest: .rest, gym: .sport)
        XCTAssertEqual(j.settings.pairs.count, 2)
        // Un objectif n'est que dans une paire
        j.link(rest: .rest, gym: .dietSport)
        XCTAssertEqual(j.settings.pairs, [DayPair(rest: .rest, gym: .dietSport)])
        j.link(rest: .dietRest, gym: .dietSport, replacing: j.settings.pairs[0])
        XCTAssertEqual(j.settings.pairs, [DayPair(rest: .dietRest, gym: .dietSport)])
        j.link(rest: .rest, gym: .rest)
        XCTAssertEqual(j.settings.pairs.count, 1)
        j.setVisible(false, .dietSport)
        XCTAssertNil(j.change(on: j.date), "objectif masqué : la paire attend")
        j.setVisible(true, .dietSport)
        j.sessionDone(on: j.date)
        j.deleteDay(.dietRest)
        XCTAssertTrue(j.settings.pairs.isEmpty)
        j.sessionsGone(on: j.date)
        XCTAssertEqual(j.day, .dietSport, "l'objectif d'avant n'existe plus")
        XCTAssertEqual(try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(j)), j)
    }

    /// Le journal de la version 1.7, et celui d'ici relu par elle.
    func testFormatDuJournal() throws {
        struct Old: Decodable {
            struct Settings: Decodable { var targets: [String: Macros]; var phase: Phase }
            var date: String, day: DayType, foods: [Food], history: [String: DayRecord], settings: Settings
        }
        var j = journal()
        j.sessionDone(on: j.date)
        let data = try JSONEncoder().encode(j)
        let old = try JSONDecoder().decode(Old.self, from: data)
        XCTAssertEqual(old.day, .dietSport)
        XCTAssertEqual(old.history, j.history)

        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        root["switches"] = nil
        root["started"] = nil
        var settings = try XCTUnwrap(root["settings"] as? [String: Any])
        settings["pairs"] = nil
        root["settings"] = settings
        let read = try JSONDecoder().decode(Journal.self, from: JSONSerialization.data(withJSONObject: root))
        XCTAssertEqual(read.foods, j.foods)
        XCTAssertEqual(read.history, j.history)
        XCTAssertTrue(read.settings.pairs.isEmpty)
    }
}
