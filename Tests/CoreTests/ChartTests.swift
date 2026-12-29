import XCTest
@testable import MacroCore

final class ChartTests: XCTestCase {
    override func setUp() { NSTimeZone.default = TimeZone(identifier: "Europe/Paris")! }
    override func tearDown() { NSTimeZone.resetSystemTimeZone(); NSTimeZone.default = NSTimeZone.system }

    private func day(_ text: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Paris")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: text)!
    }
    private func set(_ kg: Double?, _ reps: Double?, _ type: SetType = .normal) -> LoggedSet { LoggedSet(type: type, weightKg: kg, reps: reps) }
    private func workout(_ date: String, _ sets: [LoggedSet], _ id: String = "a", minutes: Double = 60) -> Workout {
        Workout(name: date, start: day(date), end: day(date).addingTimeInterval(minutes * 60), entries: [ExerciseEntry(exerciseID: id, sets: sets)])
    }
    private func library(_ list: [Workout]) -> GymLibrary {
        var l = GymLibrary()
        l.exercises = [Exercise(id: "a", name: "a", muscle: .chest), Exercise(id: "b", name: "b", muscle: .lats), Exercise(id: "c", name: "c", muscle: .cardio, tracking: .distanceDuration)]
        l.workouts = list.sorted { $0.start > $1.start }
        return l
    }

    func testUneRepEstimee() {
        XCTAssertEqual(ExerciseBest.oneRep(150, 10), 200)
        XCTAssertEqual(ExerciseBest.oneRep(100, 1), 100)
        XCTAssertNil(ExerciseBest.oneRep(100, 13), "trop de reps pour estimer")
        XCTAssertNil(ExerciseBest.oneRep(0, 5))
        XCTAssertNil(ExerciseBest.oneRep(100, 0))
    }

    func testCourbes() {
        let l = library([workout("2026-01-05 18:00", [set(200, 5, .warmup), set(100, 10), set(110, 6)]), workout("2026-03-02 18:00", [set(120, 3)]), workout("2026-03-04 18:00", [set(nil, nil)])])
        XCTAssertEqual(l.points("a", .weight).map(\.value), [110, 120], "ni échauffement, ni séance vide")
        XCTAssertEqual(l.points("a", .oneRep).map { $0.value.rounded() }, [133, 132])
        XCTAssertEqual(l.points("a", .volume).map(\.value), [1660, 360])
        XCTAssertEqual(l.points("a", .weight, since: day("2026-02-01 00:00")).count, 1)
        XCTAssertTrue(l.points("b", .weight).isEmpty)
        for t in Tracking.allCases { XCTAssertFalse(ExerciseMetric.list(t).isEmpty) }
        XCTAssertEqual(ExerciseMetric.help.value([set(30, 8), set(20, 6), set(10, 0)]), 20)
        XCTAssertEqual(ExerciseMetric.distance.value([LoggedSet(meters: 500), LoggedSet(meters: 700)]), 1200)
        XCTAssertEqual(ExerciseMetric.time.value([LoggedSet(seconds: 60), LoggedSet(seconds: 45)]), 60)
        XCTAssertEqual(ExerciseMetric.reps.value([set(nil, 12)]), 12)
    }

    func testRecords() {
        let l = library([workout("2025-06-02 18:00", [set(100, 10), set(130, 2, .warmup)]), workout("2026-01-05 18:00", [set(100, 10), set(90, 8), set(120, 3)]), workout("2026-02-02 18:00", [set(120, 3), set(80, 15)])])
        XCTAssertEqual(l.records("a", .weightReps), [
            ExerciseRecord(metric: .weight, value: 120, date: day("2026-01-05 18:00")),
            ExerciseRecord(metric: .oneRep, value: 100 * (1 + 10.0 / 30), date: day("2025-06-02 18:00")),
        ], "de toujours, à la date de la première fois")
        XCTAssertEqual(l.repRecords("a"), [
            RepRecord(reps: 3, kg: 120, date: day("2026-01-05 18:00")), RepRecord(reps: 10, kg: 100, date: day("2025-06-02 18:00")), RepRecord(reps: 15, kg: 80, date: day("2026-02-02 18:00")),
        ], "90 kg × 8 est battu par 100 kg × 10")
        let helped = library([workout("2026-01-05 18:00", [set(30, 8)]), workout("2026-01-07 18:00", [set(20, 8)])])
        XCTAssertEqual(helped.records("a", .assisted).first?.value, 20)
        XCTAssertTrue(l.records("b", .weightReps).isEmpty)
    }

    func testTousLesRecords() {
        func types(_ date: String, _ sets: [(String, LoggedSet)]) -> Workout {
            Workout(name: date, start: day(date), end: day(date).addingTimeInterval(3600), entries: sets.map { ExerciseEntry(exerciseID: $0.0, sets: [$0.1]) })
        }
        var l = library([
            types("2026-01-05 18:00", [("a", set(100, 10)), ("c", LoggedSet(seconds: 600, meters: 2000)), ("d", set(30, 8)), ("e", set(nil, 12))]),
            types("2026-01-12 18:00", [("a", set(100, 10)), ("d", set(20, 8)), ("f", LoggedSet(seconds: 90))]),
            types("2026-01-19 18:00", [("a", set(90, 5)), ("a", set(110, 1)), ("b", set(60, 5, .warmup)), ("g", set(10, 6))]),
        ])
        l.exercises += [Exercise(id: "d", name: "d", tracking: .assisted), Exercise(id: "e", name: "e", tracking: .reps), Exercise(id: "f", name: "f", tracking: .duration),
                        Exercise(id: "g", name: "g", tracking: .weighted), Exercise(id: "h", name: "h")]
        /// Les deux écrans disent toujours la même chose.
        func check(_ l: GymLibrary, _ note: String) {
            let all = l.allRecords()
            for e in l.exercises { XCTAssertEqual(all.first { $0.id == e.id }?.records ?? [], l.records(e.id, e.tracking), "\(note), \(e.id)") }
        }
        check(l, "au départ")
        XCTAssertEqual(l.allRecords().map(\.id), ["a", "g", "d", "f", "c", "e"], "du plus récent au plus ancien, puis par nom ; ni échauffement seul, ni exercice jamais fait")
        XCTAssertEqual(l.allRecords().map(\.main.metric), [.weight, .weight, .help, .time, .distance, .reps])
        XCTAssertEqual(l.allRecords().map(\.main.value), [110, 10, 20, 90, 2000, 12])

        // Séance supprimée : 100 kg faits deux fois, la première date compte
        l.workouts.removeFirst()
        check(l, "séance supprimée")
        XCTAssertEqual(l.allRecords().first { $0.id == "a" }?.main, ExerciseRecord(metric: .weight, value: 100, date: day("2026-01-05 18:00")))
        XCTAssertFalse(l.allRecords().contains { $0.id == "g" })
        // Séance modifiée
        l.workouts[1].entries[0].sets[0].weightKg = 80
        check(l, "séance modifiée")
        XCTAssertEqual(l.allRecords().first { $0.id == "a" }?.main.date, day("2026-01-12 18:00"))
        l.settings.countsWarmup = true
        check(l, "échauffement compté")
        XCTAssertTrue(GymLibrary().allRecords().isEmpty)
    }

    func testSemainesDuLundi() {
        // Dimanche 23:30, lundi 00:00, et la nuit du changement d'heure du 29 mars
        let l = library([workout("2026-03-22 23:30", [set(50, 10)]), workout("2026-03-23 00:00", [set(50, 10)]), workout("2026-03-29 23:00", [set(50, 10)]), workout("2026-03-30 00:10", [set(50, 10)])])
        let b = l.buckets(.week, count: 4, now: day("2026-04-01 12:00"))
        XCTAssertEqual(b.map(\.sessions), [0, 1, 2, 1])
        XCTAssertEqual(b.map { GymWeek.weekday($0.interval.start) }, [1, 1, 1, 1])
        XCTAssertEqual(b[2].interval.duration, 7 * 86400 - 3600, "semaine d'une heure de moins")
        XCTAssertEqual(b[2].muscles, [.chest: 2])
        XCTAssertEqual(b[2].minutes, 120)
        for (x, y) in zip(b, b.dropFirst()) { XCTAssertEqual(x.interval.end, y.interval.start) }
        // Changement d'année
        XCTAssertEqual(l.buckets(.week, count: 2, now: day("2027-01-02 12:00")).map { DateKey.from($0.interval.start) }, ["2026-12-21", "2026-12-28"])
        XCTAssertEqual(l.setsByMuscle(in: GymWeek.interval(day("2026-03-25 12:00"))).map(\.sets), [2])
    }

    func testMois() {
        let l = library([workout("2026-01-31 23:59", [set(50, 10)]), workout("2026-02-01 00:00", [set(50, 10)]), workout("2026-03-31 20:00", [set(50, 10)])])
        let b = l.buckets(.month, count: 14, now: day("2026-03-31 21:00"))
        XCTAssertEqual(b.suffix(3).map(\.sessions), [1, 1, 1], "le 31 mars moins un mois tombe bien en février")
        XCTAssertEqual(DateKey.from(b[0].interval.start), "2025-02-01")
        XCTAssertEqual(b.count, Set(b.map(\.id)).count)
    }

    func testBilanDuMois() {
        let l = library([
            workout("2026-02-03 18:00", [set(100, 10), set(60, 5, .warmup)]), workout("2026-02-20 18:00", [set(100, 10)], minutes: 30),
            workout("2026-03-03 18:00", [set(110, 10)]), workout("2026-03-10 18:00", [set(110, 11)]), workout("2026-03-10 20:00", [set(40, 10)], "b"),
        ])
        let now = l.review(now: day("2026-03-10 21:00"))
        XCTAssertTrue(now.isRunning)
        XCTAssertEqual(now.month.sessions, 3)
        XCTAssertEqual(now.before.sessions, 1, "février jusqu'au 10 seulement")
        XCTAssertEqual(now.records, [.init(exerciseID: "a", record: .weight(110))], "une première fois n'est pas un record")
        let past = l.review(offset: -1, now: day("2026-03-10 21:00"))
        XCTAssertEqual(past.month.sessions, 2)
        XCTAssertEqual(past.month.minutes, 90)
        XCTAssertEqual(past.month.volumeKg, 2000)
        XCTAssertEqual(past.month.sets, 2)
        XCTAssertEqual(past.before.sessions, 0)
        XCTAssertTrue(past.records.isEmpty)
        // 31 mars : tout février, sans déborder
        XCTAssertEqual(l.review(now: day("2026-03-31 21:00")).before.sessions, 2)
        XCTAssertEqual(GymLibrary().review(now: day("2026-03-31 21:00")).month.sessions, 0)
    }

    // MARK: Conseil de poids

    private func advise(_ x: Exercise, planned: Double?, _ made: [(Double?, Double)], count: Int? = nil, max: Int? = 12) -> (LiveWorkout, Routine, [WeightAdvice]) {
        var l = GymLibrary()
        l.exercises = [x]
        let plan = LoggedSet(type: .warmup, weightKg: 10, reps: 10)
        let r = Routine(id: "r", name: "R", entries: [ExerciseEntry(exerciseID: x.id, sets: [plan] + (0..<(count ?? made.count)).map { _ in LoggedSet(weightKg: planned, repMin: 8, repMax: max) })])
        l.routines = [r]
        var live = LiveWorkout(routine: r, library: l, now: day("2026-03-10 18:00"))
        for (i, m) in made.enumerated() {
            live.entries[0].sets[i + 1].weightKg = m.0
            live.entries[0].sets[i + 1].reps = m.1
            live.check(live.entries[0].sets[i + 1].id, tracking: x.tracking)
        }
        return (live, r, live.advice(r, [x.id: x]))
    }

    func testConseilDePoids() throws {
        let press = Exercise(id: "a", name: "a", muscle: .shoulders, equipment: .dumbbell)
        let (live, r, list) = advise(press, planned: 16, [(16, 12), (16, 13), (16, 12)])
        XCTAssertEqual(list.map(\.to), [18])
        let new = live.applying(list, to: r, ["a": press])
        XCTAssertEqual(new.entries[0].sets.map(\.weightKg), [10, 18, 18, 18], "l'échauffement ne bouge pas")
        XCTAssertEqual(new.entries[0].sets[1].repMax, 12)
        XCTAssertEqual(live.applying([], to: r, ["a": press]), r, "rien sans accord")

        XCTAssertEqual(advise(press, planned: 16, [(16, 12), (16, 11)]).2.map(\.to), [nil], "une série en dessous")
        XCTAssertEqual(advise(press, planned: 16, [(16, 12)], count: 3).2.map(\.to), [nil], "séries non faites")
        XCTAssertTrue(advise(press, planned: 16, [(16, 12)], max: nil).2.isEmpty, "pas de fourchette")
        XCTAssertTrue(advise(press, planned: 20, [(16, 12)]).2.isEmpty, "plus léger que la routine")
        XCTAssertEqual(advise(press, planned: nil, [(16, 12)]).2.map(\.to), [18])
        var other = live
        other.followsRoutine = false
        XCTAssertTrue(other.advice(r, ["a": press]).isEmpty)
    }

    func testMarchesSelonLeMateriel() {
        func step(_ m: Muscle, _ e: Equipment, _ t: Tracking = .weightReps) -> Double { WeightAdvice.step(Exercise(id: "", name: "", muscle: m, equipment: e, tracking: t)) }
        XCTAssertEqual([step(.chest, .barbell), step(.glutes, .barbell), step(.chest, .dumbbell), step(.lats, .cable), step(.quadriceps, .machine), step(.glutes, .kettlebell)], [2.5, 5, 2, 2.5, 5, 4])
        let dips = Exercise(id: "a", name: "a", muscle: .triceps, equipment: .machine, tracking: .assisted)
        XCTAssertEqual(advise(dips, planned: 20, [(20, 12), (20, 12)]).2.map(\.to), [15], "assisté : moins d'aide")
        XCTAssertEqual(advise(dips, planned: 3, [(3, 12)]).2.map(\.to), [0])
        XCTAssertEqual(advise(Exercise(id: "a", name: "a", equipment: .bodyweight, tracking: .weighted), planned: nil, [(nil, 12)]).2.map(\.to), [2.5])
        XCTAssertTrue(advise(Exercise(id: "a", name: "a", tracking: .reps), planned: nil, [(nil, 12)]).2.isEmpty)
    }

    func testRapideAvecBeaucoupDeSeances() {
        let start = day("2025-01-06 18:00")
        var list: [Workout] = []
        for i in 0..<260 {
            let date = start.addingTimeInterval(Double(i) * 2 * 86400)
            list.append(Workout(name: "\(i)", start: date, end: date.addingTimeInterval(3600), entries: (0..<8).map { n in ExerciseEntry(exerciseID: ["a", "b"][n % 2], sets: (0..<4).map { _ in set(50, 10) }) }))
        }
        let l = library(list), t = Date()
        _ = l.review(now: start.addingTimeInterval(500 * 86400)); _ = l.buckets(.month, count: 12); _ = l.buckets(.week, count: 12); _ = l.records("a", .weightReps); _ = l.repRecords("a"); _ = l.allRecords()
        XCTAssertLessThan(Date().timeIntervalSince(t), 0.25)
    }
}
