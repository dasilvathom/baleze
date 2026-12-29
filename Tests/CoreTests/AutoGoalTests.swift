import XCTest
@testable import MacroCore

final class AutoGoalTests: XCTestCase {
    private let day = "2026-12-29"
    private func at(_ h: Int, _ m: Int = 0, _ key: String = "2026-12-29") -> Date { GymWeek.calendar.date(bySettingHour: h, minute: m, second: 0, of: DateKey.date(key)!)! }

    private func journal(_ phase: Phase = .cut, today: String = "2026-12-29") -> Journal {
        var j = Journal(today: today)
        j.setBody(weightKg: 78, heightCm: 178); j.setProfile(sex: .male, birthYear: 1990); j.setPhase(phase); j.setSteps(enabled: true)
        return j
    }
    private func body(_ p: Phase = .cut) -> AutoBody { AutoBody(journal(p).settings, today: day)! }

    func testMacros() {
        // Base 1717,5, assis 2404,5
        let b = body()
        XCTAssertEqual(b.basal, 1717.5)
        let cut = AutoGoal.targets(spent: 2700, b)
        XCTAssertEqual(cut, Macros(kcal: 2295, prot: 164, gluc: 261, lip: 66, fibr: 35))
        XCTAssertEqual(4 * cut.prot + 4 * cut.gluc + 9 * cut.lip, cut.kcal, accuracy: 2)
        let bulk = AutoGoal.targets(spent: 2700, body(.bulk))
        XCTAssertEqual(bulk, Macros(kcal: 2915, prot: 140, gluc: 413, lip: 78, fibr: 35))
        // Mêmes règles de calcul que les objectifs d'origine
        for d in [DayType.dietSport2, .dietRest2] { let t = d.defaultTargets; XCTAssertEqual(4 * t.prot + 4 * t.gluc + 9 * t.lip, t.kcal) }
    }

    func testPlancherEtGlucides() {
        var b = body()
        XCTAssertEqual(AutoGoal.targets(spent: 1800, b).kcal, 1720, "jamais sous 1717,5")
        XCTAssertEqual(AutoGoal.targets(spent: 1718 / 0.85, b).kcal, 1720, "l'arrondi non plus")
        b.basal = 900
        let t = AutoGoal.targets(spent: 1300, b)
        XCTAssertEqual(t.kcal, 1105)
        XCTAssertEqual(t.lip, 49, "les lipides baissent avant que les glucides soient négatifs")
        XCTAssertEqual(t.gluc, 2)
        let low = AutoGoal.targets(spent: 1000, b)
        XCTAssertEqual(low.lip, 47)
        XCTAssertEqual(low.gluc, 0)
    }

    func testPasDansLaJournee() {
        let b = body()
        func walk(_ steps: Int, _ usual: Double?, _ h: Int) -> Double { AutoDay(b, now: at(h), steps: steps, usual: usual, done: [], planned: nil).walk }
        func kcal(_ n: Int) -> Double { StepCalories(steps: n, weightKg: 78, heightCm: 178)!.kcal }
        XCTAssertEqual(walk(0, 8000, 5), kcal(8000), "le matin, une journée moyenne")
        XCTAssertEqual(walk(0, 8000, 7), kcal(8000))
        XCTAssertEqual(walk(3000, 8000, 15), kcal(7000))
        XCTAssertEqual(walk(9000, 8000, 23), kcal(9000), "le soir, les vrais pas")
        XCTAssertEqual(walk(1200, nil, 8), kcal(1200), "sans historique")
        XCTAssertEqual(walk(0, nil, 8), 0)
    }

    func testSeance() {
        let b = body()
        func d(_ h: Int, _ done: [Double], _ planned: Double?, training: Bool = false) -> AutoDay { AutoDay(b, now: at(h), steps: 0, usual: nil, done: done, planned: planned, isTraining: training) }
        XCTAssertEqual(d(8, [], nil).sport, 0, "repos")
        XCTAssertEqual(d(8, [], 300).sport, 300)
        XCTAssertTrue(d(8, [], 300).isPlanned)
        XCTAssertEqual(d(12, [350], 300).sport, 350, "la prévue et la faite ne s'ajoutent pas")
        XCTAssertFalse(d(12, [350], 300).isPlanned)
        XCTAssertEqual(d(19, [350, 120], nil).sport, 470)
        XCTAssertEqual(d(20, [], 300).sport, 300)
        XCTAssertEqual(d(21, [], 300).sport, 0, "pas faite")
        XCTAssertEqual(d(21, [], 300, training: true).sport, 300, "en train de la faire")
        XCTAssertGreaterThan(d(8, [], 300).targets.kcal, d(8, [], nil).targets.kcal)
    }

    func testSeancePrevue() {
        func w(_ id: String, _ key: String, _ routine: String?, _ minutes: Double) -> Workout { Workout(id: id, name: id, start: at(18, 0, key), end: at(18, 0, key).addingTimeInterval(minutes * 60), routineID: routine, entries: []) }
        var l = GymLibrary()
        // Mardi
        l.routines = [Routine(id: "a", name: "A", days: [2])]
        XCTAssertNil(l.plannedKcal(now: at(8), weightKg: 78), "aucune séance connue")
        l.workouts = [w("5", "2026-12-27", "b", 120), w("4", "2026-12-22", "a", 60), w("3", "2026-12-15", "a", 70), w("2", "2026-12-08", "a", 80), w("1", "2026-12-01", "a", 200)]
        func kcal(_ i: Int) -> Double { l.workouts[i].session([:]).kcal(weightKg: 78)! }
        XCTAssertEqual(l.plannedKcal(now: at(8), weightKg: 78)!, (kcal(1) + kcal(2) + kcal(3)) / 3, accuracy: 0.001)
        l.routines[0].id = "neuve"
        XCTAssertEqual(l.plannedKcal(now: at(8), weightKg: 78)!, (0..<5).map(kcal).reduce(0, +) / 5, accuracy: 0.001)
        l.routines[0].days = [3]
        XCTAssertNil(l.plannedKcal(now: at(8), weightKg: 78), "rien de prévu aujourd'hui")
    }

    func testChoixEtSeuil() {
        var j = journal()
        j.link(rest: .dietRest2, gym: .dietSport2)
        j.setDay(.dietRest2)
        j.setAuto()
        XCTAssertEqual(j.targets.kcal, 2025, "avant le calcul, le dernier objectif choisi")
        let b = body(), first = AutoDay(b, walk: 200, sport: 0)
        j.updateAuto(first)
        XCTAssertEqual(j.targets, first.targets)
        // Paires au repos
        XCTAssertNil(j.change(on: day))
        j.sessionDone(on: day)
        XCTAssertEqual(j.day, .dietRest2)
        // Petite différence : rien ne bouge. Les petites différences finissent par compter
        j.updateAuto(AutoDay(b, walk: 220, sport: 0))
        XCTAssertEqual(j.targets, first.targets)
        j.updateAuto(AutoDay(b, walk: 235, sport: 0))
        XCTAssertEqual(j.targets, AutoDay(b, walk: 235, sport: 0).targets)
        // Une séance compte toujours
        j.updateAuto(AutoDay(b, walk: 235, sport: 10))
        XCTAssertEqual(j.autoDay?.sport, 10)
        // Mesure retirée : retour au dernier objectif choisi, Auto reste choisi
        j.updateAuto(nil)
        XCTAssertTrue(j.isAuto)
        XCTAssertEqual(j.targets.kcal, 2025)
        XCTAssertNil(AutoBody(AppSettings(), today: day))
        // Quitter Auto remet les paires
        j.updateAuto(first)
        j.setDay(.dietRest2)
        XCTAssertFalse(j.isAuto)
        XCTAssertEqual(j.targets.kcal, 2025)
        XCTAssertEqual(j.change(on: day)?.to, .dietSport2)
    }

    func testMinuitEtJourFige() {
        var j = journal()
        j.setAuto()
        j.updateAuto(AutoDay(body(), walk: 200, sport: 300, isPlanned: true))
        j.add(name: "Repas", macros: Macros(kcal: 2000, prot: 150, gluc: 200, lip: 60, fibr: 20))
        let before = j.targets
        j.rollOver(to: "2026-12-30")
        XCTAssertTrue(j.isAuto)
        XCTAssertEqual(j.targets, before, "en attendant les pas du matin")
        XCTAssertEqual(j.autoDay?.isGuess, true)
        XCTAssertEqual(j.history[day]?.targets, before)
        // Un changement de poids et de période ne touche pas la veille
        j.setPhase(.bulk); j.setBody(weightKg: 90, heightCm: 178)
        j.updateAuto(AutoDay(AutoBody(j.settings, today: j.date)!, walk: 200, sport: 0))
        XCTAssertEqual(j.autoDay?.isGuess, false)
        XCTAssertEqual(j.targets.prot, 162)
        // Vraie dépense de la veille : la séance prévue n'a pas eu lieu
        j.settleAuto(walk: [day: 10000], sessions: [])
        let real = AutoDay(body(), walk: StepCalories(steps: 10000, weightKg: 78, heightCm: 178)!.kcal, sport: 0)
        XCTAssertEqual(j.history[day]?.targets, real.targets)
        let once = j
        j.settleAuto(walk: [day: 10000], sessions: [])
        XCTAssertEqual(j, once)
        j.settleAuto(walk: [:], sessions: nil)
        XCTAssertEqual(j, once, "pas illisibles : rien ne bouge")
        // Suivi, puis oubli après 7 jours
        var f = FollowUp()
        f.update(j, walk: [day: 10000], sessions: [], weighIns: [])
        XCTAssertEqual(f.jours[day]?.objectif, "Auto")
        XCTAssertEqual(f.jours[day]?.cibles, real.targets)
        j.setDay(.sport)
        XCTAssertEqual(j.history[day]?.targets, real.targets, "quitter Auto ne change pas les jours passés")
        j.rollOver(to: "2027-01-09")
        XCTAssertEqual(j.auto?.days, [:])
    }

    func testAncienJournal() throws {
        var j = journal()
        let old = try JSONEncoder().encode(j)
        XCTAssertNil(try JSONDecoder().decode(Journal.self, from: old).auto)
        j.setAuto(); j.updateAuto(AutoDay(body(), walk: 1, sport: 0))
        let data = try JSONEncoder().encode(j)
        XCTAssertEqual(try JSONDecoder().decode(Journal.self, from: data), j)
        // La version installée ne connaît pas `auto` : le jour choisi reste un des siens
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(raw["day"] as? String, DayType.dietSport.rawValue)
        let b = try JSONDecoder().decode(Backup.self, from: JSONEncoder().encode(Backup(date: Date(timeIntervalSince1970: 0), journal: j, library: GymLibrary())))
        XCTAssertEqual(b.journal.auto, j.auto)
    }

    func testAutoEnEquilibre() throws {
        let b = body(.maintain), rest = AutoDay(b, walk: 200, sport: 0), gym = AutoDay(b, walk: 200, sport: 300)
        XCTAssertEqual(rest.targets.kcal, rest.spent, accuracy: 2.5)
        XCTAssertEqual(gym.targets.kcal, gym.spent, accuracy: 2.5)
        XCTAssertEqual(gym.targets.prot, 156)
        XCTAssertEqual(gym.targets.lip, 78)
        // Une période inconnue ne fait pas perdre le jour
        let text = String(decoding: try JSONEncoder().encode(rest), as: UTF8.self).replacingOccurrences(of: "maintain", with: "autre")
        let read = try JSONDecoder().decode(AutoDay.self, from: Data(text.utf8))
        XCTAssertEqual(read.body.phase, .cut)
        XCTAssertEqual(read.targets, rest.targets)
        // Changer de période change le jour, pas les jours passés
        XCTAssertTrue(rest.replaces(AutoDay(body(.cut), walk: 200, sport: 0)))
    }
}
