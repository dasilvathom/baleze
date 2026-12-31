import XCTest
@testable import MacroCore

final class ReplacementTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86400) }

    private func exercise(_ id: String, _ equipment: Equipment, _ muscle: Muscle = .quadriceps, _ tracking: Tracking = .weightReps) -> Exercise {
        Exercise(id: id, name: id, muscle: muscle, equipment: equipment, tracking: tracking, repdbID: id)
    }
    private func movement(_ station: String, _ targets: Set<String> = ["quadriceps"], mechanic: String = "compound", oneSide: Bool = false) -> Movement {
        Movement(category: "strength", force: "push", mechanic: mechanic, targets: targets, station: station, oneSide: oneSide, advanced: false)
    }
    private func workout(_ days: Double, _ list: [(String, Double, Double)]) -> Workout {
        Workout(id: "w\(days)", name: "w", start: ago(days), end: ago(days), entries: list.map { ExerciseEntry(exerciseID: $0.0, sets: [LoggedSet(weightKg: $0.1, reps: $0.2)]) })
    }

    private lazy var movements: [String: Movement] = [
        "presse": movement("leg_press"), "squat": movement("dumbbell"), "hack": movement("hack_squat"), "extension": movement("leg_extension", mechanic: "isolation"),
        "fentes": movement("dumbbell", oneSide: true), "gobelet": movement("kettlebell"), "ballon": movement("bosu_ball"), "curl": movement("leg_curl", ["hamstrings"]),
    ]

    private func setUpLibrary() -> (GymLibrary, LiveWorkout, [Exercise]) {
        var l = GymLibrary()
        l.exercises = [exercise("presse", .machine), exercise("squat", .dumbbell), exercise("extension", .machine)]
        l.workouts = [workout(2, [("presse", 150, 12), ("extension", 60, 12)]), workout(100, [("squat", 28, 20), ("presse", 100, 12)])]
        let plan = { LoggedSet(weightKg: 150, repMin: 8, repMax: 12) }
        l.routines = [Routine(id: "r", name: "Bas", entries: [ExerciseEntry(exerciseID: "presse", restSeconds: 120, sets: [plan(), plan(), plan()]),
                                                            ExerciseEntry(exerciseID: "extension", sets: [plan()])])]
        let live = LiveWorkout(routine: l.routines[0], library: l, now: now)
        return (l, live, l.exercises + [exercise("hack", .machine), exercise("fentes", .dumbbell), exercise("gobelet", .kettlebell), exercise("ballon", .other), exercise("curl", .machine, .hamstrings)])
    }

    private func finder(_ l: GymLibrary) -> ReplacementFinder {
        ReplacementFinder(library: l, lastTimes: l.lastTimes, movement: { self.movements[$0.repdbID ?? ""] }, now: now)
    }

    func testListe() {
        let (l, live, all) = setUpLibrary()
        let list = finder(l).list(for: live.entries[0], in: live, among: all)
        XCTAssertEqual(list.first?.id, "squat", "déjà fait : en premier")
        XCTAssertEqual(Set(list.map(\.id)), ["squat", "hack", "fentes", "gobelet"], "ni un autre muscle, ni un exercice déjà prévu, ni du matériel rare")
        // 28 × 20 il y a 100 jours, et la presse a progressé de moitié depuis
        XCTAssertEqual(list[0].kg, 50)
        XCTAssertFalse(list[0].isTrial)
        let hack = list.first { $0.id == "hack" }
        XCTAssertEqual(hack?.kg, 52.5)
        XCTAssertEqual(hack?.isTrial, true)
        XCTAssertEqual(list.first { $0.id == "fentes" }?.kg, 12)
        XCTAssertEqual(finder(l).replacement(l.exercises[2], for: live.entries[0], in: live).kg, 60, "récent, mêmes reps : le même poids")
    }

    func testSansFicheRepDB() {
        let (l, live, all) = setUpLibrary()
        let f = ReplacementFinder(library: l, lastTimes: l.lastTimes, movement: { _ in nil }, now: now)
        let ids = f.list(for: live.entries[0], in: live, among: all).map(\.id)
        XCTAssertEqual(ids.first, "squat")
        XCTAssertFalse(ids.contains("curl"))
    }

    func testRemplacementEnCours() throws {
        let (l, start, all) = setUpLibrary()
        var live = start
        let presse = live.entries[0]
        live.check(presse.sets[0].id, tracking: .weightReps, now: now)
        let hack = finder(l).list(for: live.entries[0], in: live, among: all).first { $0.id == "hack" }!
        live.swap(presse.id, for: hack)
        XCTAssertEqual(live.entries.map(\.exerciseID), ["presse", "hack", "extension"])
        XCTAssertEqual(live.entries.map(\.sets.count), [1, 2, 1])
        XCTAssertEqual(live.doneCount, 1, "la série faite est gardée")
        XCTAssertNotNil(live.rest)
        XCTAssertEqual(live.shown?.exerciseID, "hack")
        XCTAssertEqual(live.entries[1].restSeconds, 120)
        XCTAssertEqual(live.entries[1].sets.map(\.repMax), [12, 12])
        XCTAssertEqual(try JSONDecoder().decode(LiveWorkout.self, from: JSONEncoder().encode(live)), live)
        XCTAssertFalse(live.advice(l.routines[0], ["presse": all[0]]).contains { $0.exerciseID == "presse" }, "une seule série : pas de conseil")

        // 52,5 × 20 : trop léger, la suivante monte
        live.check(live.entries[1].sets[0].id, tracking: .weightReps, reps: 20, now: now)
        XCTAssertEqual(live.entries[1].sets.map(\.weightKg), [52.5, 62.5])
        live.check(live.entries[1].sets[1].id, tracking: .weightReps, reps: 20, now: now)

        let r = try XCTUnwrap(live.updated(l.routines[0]))
        XCTAssertEqual(r.entries.map(\.exerciseID), ["hack", "extension"])
        XCTAssertEqual(r.entries[0].sets.count, 3)
        XCTAssertEqual(live.finished(minutes: 30, end: now).entries.map(\.exerciseID), ["presse", "hack"])
    }

    func testAnciennesRepsIgnorees() {
        let (l, start, all) = setUpLibrary()
        var live = start
        live.swap(live.entries[0].id, for: finder(l).replacement(all[1], for: live.entries[0], in: live))
        XCTAssertEqual(live.entries.count, 2)
        let id = live.entries[0].sets[0].id
        XCTAssertTrue(live.check(id, l, now: now))
        XCTAssertEqual(live.entries[0].sets[0].reps, 12, "les reps prévues, pas les 20 d'il y a trois mois")
        // Remplacé une deuxième fois : la routine ne garde que le dernier
        live.swap(live.entries[0].id, for: finder(l).replacement(all[3], for: live.entries[0], in: live))
        XCTAssertEqual(live.updated(l.routines[0])?.entries.map(\.exerciseID), ["hack", "extension"])
    }

    func testSeriesInegales() {
        let (l, start, all) = setUpLibrary()
        var live = start
        live.entries[0].sets = [LoggedSet(weightKg: 75, repMin: 20), LoggedSet(weightKg: 150, repMin: 12)]
        let r = finder(l).replacement(all[3], for: live.entries[0], in: live)
        XCTAssertEqual(r.kg, 52.5, "calculé sur la série la plus lourde")
        live.swap(live.entries[0].id, for: r)
        XCTAssertEqual(live.entries[0].sets.map(\.weightKg), [25, 52.5])
        // Poids choisi à la main et reps tenues : la suite garde le même écart
        live.entries[0].sets[0].weightKg = 30
        live.check(live.entries[0].sets[0].id, l, reps: 20, now: now)
        XCTAssertEqual(live.entries[0].sets[1].weightKg, 62.5)
    }

    func testPoidsChangeALaMain() {
        let (l, start, all) = setUpLibrary()
        var live = start
        live.swap(live.entries[0].id, for: finder(l).replacement(all[3], for: live.entries[0], in: live))
        for j in 0..<2 { live.entries[0].sets[j].weightKg = 70 }
        live.check(live.entries[0].sets[0].id, l, now: now)
        XCTAssertEqual(live.entries[0].sets.map(\.weightKg), [70, 70, 70], "seule la série pas touchée suit")
    }

    func testRoutineSansRemplacement() {
        var (l, _, _) = setUpLibrary()
        for i in 0..<2 { l.routines[0].entries[i].superset = 0 }
        XCTAssertNil(LiveWorkout(routine: l.routines[0], library: l, now: now).updated(l.routines[0]), "rien n'a changé")
    }

    func testPlusTard() {
        let (_, start, _) = setUpLibrary()
        var live = start
        let a = live.entries[0], b = live.entries[1]
        live.postpone(a.id)
        XCTAssertEqual(live.current, b.id)
        live.check(b.sets[0].id, tracking: .weightReps, now: now)
        XCTAssertEqual(live.current, a.id, "il revient après les autres")
        XCTAssertNil(live.later(than: a.id))
    }
}
