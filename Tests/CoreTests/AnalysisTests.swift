import XCTest
@testable import MacroCore

final class AnalysisTests: XCTestCase {
    override func setUp() { NSTimeZone.default = TimeZone(identifier: "Europe/Paris")! }
    override func tearDown() { NSTimeZone.resetSystemTimeZone(); NSTimeZone.default = NSTimeZone.system }

    private let today = "2026-12-29"
    private var now: Date { DateKey.date(today)! }
    private func ago(_ n: Int) -> Date { DateKey.date(DateKey.adding(-n, to: today))! }

    /// Un jour par valeur, du plus ancien à hier. nil : rien de noté.
    private func journal(_ kcal: [Double?], prot: Double = 160, phase: Phase = .cut, day: DayType = .dietSport2) -> Journal {
        var j = Journal(today: DateKey.adding(-kcal.count, to: today))
        j.setPhase(phase); j.setProfile(sex: .male, birthYear: 1990); j.setBody(weightKg: 80, heightCm: 180)
        for (i, k) in kcal.enumerated() {
            j.setDay(day)
            if let k { j.add(name: "Repas", macros: Macros(kcal: k, prot: prot, gluc: 200, lip: 65, fibr: 35)) }
            j.rollOver(to: DateKey.adding(i + 1 - kcal.count, to: today))
        }
        return j
    }
    /// Une pesée par jour, de `days` jours avant à aujourd'hui.
    private func weights(_ perWeek: Double, days: Int = 28, from kg: Double = 80) -> [WeighIn] {
        (0..<days).map { WeighIn(date: ago($0), kg: kg - perWeek * Double($0) / 7) }
    }
    private func gym(_ list: [(Int, [(String, Double, Double)])], days: [Int] = []) -> GymLibrary {
        var l = GymLibrary()
        l.exercises = [Exercise(id: "a", name: "Développé", muscle: .chest, equipment: .barbell), Exercise(id: "b", name: "Curl", muscle: .biceps, equipment: .dumbbell), Exercise(id: "c", name: "Tirage", muscle: .lats)]
        l.workouts = list.map { d, sets in
            Workout(name: "S", start: ago(d), end: ago(d).addingTimeInterval(3600), entries: sets.map { s in ExerciseEntry(exerciseID: s.0, sets: (0..<3).map { _ in LoggedSet(weightKg: s.1, reps: s.2) }) })
        }.sorted { $0.start > $1.start }
        if !days.isEmpty { l.routines = [Routine(name: "Haut", days: days)] }
        return l
    }
    private func run(_ j: Journal, _ w: [WeighIn] = [], _ l: GymLibrary = GymLibrary(), walk: [String: Int] = [:], followUp: FollowUp? = nil) -> Analysis {
        Analysis(journal: j, walk: walk, sessions: [], weighIns: w, library: l, followUp: followUp ?? noted(2200), date: now)
    }
    /// Quatre semaines déjà notées, au même niveau.
    private func noted(_ kcal: Double, days: Int = 28) -> FollowUp {
        FollowUp(jours: Dictionary(uniqueKeysWithValues: DateKey.before(today, count: days).map { ($0, DayTotal(mange: Macros(kcal: kcal))) }))
    }

    func testEquilibre() {
        let walk = Dictionary(uniqueKeysWithValues: DateKey.before(today, count: 30).map { ($0, 0) })
        func steady(_ kcal: Double = 2205, since n: Int = 20) -> Journal {
            var j = journal(Array(repeating: nil, count: n - 4) + [kcal, kcal, kcal, kcal], phase: .maintain)
            j.setSteps(enabled: true)
            return j
        }
        func all(_ a: Analysis) -> String { (a.now + a.short + a.medium).map { $0.title + $0.text }.joined(separator: "\n") }
        // Stable : 0,2 kg par semaine au plus à 80 kg
        var a = run(steady(), weights(0.15), walk: walk)
        XCTAssertEqual(point(a.now, "Poids")?.state, .good)
        XCTAssertEqual(a.medium.first?.title, "Passe en Prise de masse")
        XCTAssertTrue(a.medium[0].text.contains("vise environ 2\u{202F}650 kcal"), a.medium[0].text)
        XCTAssertFalse(all(a).lowercased().contains("sèche"))
        a = run(steady(since: 10), weights(-0.15), walk: walk)
        XCTAssertEqual(a.medium.first?.text, "Encore 4 jours pour confirmer que ton poids est stable.")
        // Première semaine, ou calories remontées : pas de conclusion
        XCTAssertEqual(point(run(steady(since: 5), weights(0.5)).now, "Poids")?.state, .info)
        a = run(steady(), weights(0.5), followUp: noted(1800))
        XCTAssertEqual(a.medium.first?.title, "Garde tes calories encore une semaine")
        // Monte ou baisse
        a = run(steady(), weights(0.5))
        XCTAssertEqual(point(a.now, "Poids")?.state, .watch)
        XCTAssertEqual(a.medium.first?.title, "Baisse ton objectif d'environ 150 kcal")
        XCTAssertEqual(run(steady(), weights(-0.3)).medium.first?.title, "Monte ton objectif d'environ 150 kcal", "0,3 kg par semaine")
        XCTAssertEqual(run(steady(), weights(-0.21)).medium.first?.title, "Monte ton objectif d'environ 150 kcal", "231 kcal, ramenés à 150")
        // Jamais sous le métabolisme de base
        var low = steady()
        low.setBody(weightKg: 150, heightCm: 180)
        XCTAssertEqual(run(low, weights(0.5)).medium.first?.title, "Marche un peu plus chaque jour")
        // Écart avec l'objectif, dans les deux sens
        XCTAssertNotNil(point(run(steady(2320)).short, "Reviens vers"))
        XCTAssertNotNil(point(run(steady(2090)).short, "Mange jusqu'à ton objectif"))
        XCTAssertNil(point(run(steady(2300)).short, "Reviens vers"))
    }

    func testFinDeSeche() {
        let walk = Dictionary(uniqueKeysWithValues: DateKey.before(today, count: 30).map { ($0, 0) })
        var j = journal([2100, 2400, 2550, 2550, 2300, 2400])
        j.setSteps(enabled: true)
        // Poids en légère hausse : trop peu de jours notés, ou calories remontées depuis une semaine
        for f in [FollowUp(), noted(1800)] {
            let a = run(j, weights(0.1), walk: walk, followUp: f)
            XCTAssertEqual(point(a.now, "Poids")?.state, .info)
            XCTAssertEqual(point(a.now, "Calories")?.state, .good, "encore sous la dépense de 2 450")
            XCTAssertEqual(a.medium.first?.title, "Garde tes calories encore 2 à 3 semaines")
            XCTAssertTrue(point(a.medium, "Prépare la prise de masse")!.text.hasPrefix("D'abord 1 à 2 semaines en Équilibre, autour de 2\u{202F}450 kcal."), a.medium[1].text)
            XCTAssertTrue(point(a.medium, "Prépare la prise de masse")!.text.contains("vise environ 2\u{202F}650"), a.medium[1].text)
            for p in a.now + a.short + a.medium { XCTAssertFalse(p.title.hasPrefix("Baisse") || p.title.hasPrefix("Reviens vers") || p.title.hasPrefix("Reprends"), p.title) }
        }
        // Sans les pas, pas de chiffre inventé
        j.setSteps(enabled: false)
        XCTAssertNil(point(run(j, weights(0.1), followUp: FollowUp()).medium, "Prépare"))
        // Au-dessus de la dépense : à corriger
        var high = journal([3000, 3000, 3000, 3000]); high.setSteps(enabled: true)
        XCTAssertNotNil(point(run(high, weights(0.1), walk: walk, followUp: FollowUp()).short, "Reviens vers"))
        // Assez de recul et des calories stables : le conseil habituel revient
        XCTAssertTrue(run(journal([2200, 2200, 2200, 2200]), weights(0.1)).medium.first!.title.hasPrefix("Baisse ton objectif"))
        // Le poids baisse bien : rien ne change
        XCTAssertEqual(point(run(j, weights(-0.6), followUp: FollowUp()).now, "Poids")?.state, .good)
    }

    private func point(_ l: [AnalysisPoint], _ start: String) -> AnalysisPoint? { l.first { $0.title.hasPrefix(start) } }

    func testSemaineDeFetes() {
        // Objectif de 2 205 kcal, trois jours bien au-dessus
        let a = run(journal([2200, 2250, 3000, 2900, 2600, 2210, 2180]))
        let c = point(a.now, "Calories")!
        XCTAssertTrue(c.text.contains("hors le 24, le 25 et le 26 décembre"), c.text)
        XCTAssertTrue(c.text.hasPrefix("2\u{202F}210 kcal"), "la moyenne est celle des jours habituels : \(c.text)")
        XCTAssertEqual(a.short.first?.title, "Reprends tes journées habituelles")
        XCTAssertNil(point(a.short, "Reviens vers"))
        // Presque toute la semaine au-dessus : ce n'est plus une exception
        let b = run(journal([2900, 2800, 2900, 2900, 2800, 2210, 2180]))
        XCTAssertEqual(b.short.first?.title, "Reviens vers 2\u{202F}205 kcal par jour")
        XCTAssertFalse(point(b.now, "Calories")!.text.contains("hors"))
    }

    func testAujourdhuiNestPasJuge() {
        var j = journal([2200, 2200, 2200, 2200])
        let before = run(j)
        j.add(name: "Petit déjeuner", macros: Macros(kcal: 300, prot: 5))
        XCTAssertEqual(run(j), before)
        // Ni un jour exclu
        var k = journal([5000, 2200, 2200, 2200])
        k.setExcluded(true, "2026-12-25")
        XCTAssertEqual(run(k).now.first?.text, before.now.first!.text.replacingOccurrences(of: "sur 4 jours", with: "sur 3 jours"))
    }

    func testAucunAliment() {
        let a = run(journal([nil, nil, nil]), weights(-0.6), gym([(2, [("a", 50, 8)])]))
        XCTAssertEqual(point(a.now, "Alimentation")?.text, "Aucun jour terminé noté sur les 7 derniers.")
        XCTAssertNotNil(point(a.short, "Note tes repas"))
        XCTAssertNil(point(a.now, "Protéines"))
        XCTAssertEqual(point(run(journal([2200, nil, 2200])).now, "Alimentation")?.text, "2 jours notés sur 7 : trop peu pour conclure.")
        XCTAssertFalse(run(Journal(today: today)).short.isEmpty, "app neuve")
    }

    func testDepense() {
        let walk = Dictionary(uniqueKeysWithValues: DateKey.before(today, count: 7).map { ($0, 0) })
        var j = journal([2200, 2200, 2200, 2200])
        XCTAssertTrue(point(run(j).now, "Calories")!.text.contains("Dépense inconnue"))
        j.setSteps(enabled: true)
        // 80 kg, 180 cm, 36 ans : 1 750 au repos, 2 450 assis
        XCTAssertTrue(point(run(j, walk: walk).now, "Calories")!.text.contains("Déficit moyen de 250 kcal, sur 4 jours."))
    }

    func testPoidsEnSeche() {
        let ok = journal([2200, 2200, 2200, 2200])
        XCTAssertEqual(point(run(ok, weights(-0.6)).now, "Poids")?.state, .good)
        XCTAssertEqual(run(ok, weights(-0.6)).medium.first?.title, "Garde le même objectif de calories")
        let slow = run(ok, weights(-0.1))
        XCTAssertEqual(point(slow.now, "Poids")?.state, .watch)
        XCTAssertEqual(slow.medium.first?.title, "Baisse ton objectif d'environ 300 kcal", "plafonné")
        XCTAssertTrue(slow.medium.first!.text.contains("1\u{202F}905"))
        XCTAssertEqual(run(ok, weights(-1.5)).medium.first?.title, "Monte ton objectif d'environ 300 kcal")
        // Objectif pas tenu : on ne le change pas
        XCTAssertTrue(run(journal([2450, 2450, 2450]), weights(-0.1)).medium.first!.title.hasPrefix("Vise"))
        // Une pesée inhabituelle ne change pas la conclusion
        XCTAssertEqual(point(run(ok, weights(-0.6) + [WeighIn(date: ago(0), kg: 82)]).now, "Poids")?.state, .good)
    }

    func testPeuDePesees() {
        for w in [[], weights(-2, days: 3)] {
            let a = run(journal([2200, 2200, 2200]), w)
            XCTAssertTrue(point(a.now, "Poids")!.text.contains("trop peu"))
            XCTAssertNotNil(point(a.short, "Pèse-toi"))
            XCTAssertFalse(a.medium.contains { $0.title.contains("objectif") })
        }
        XCTAssertNil(WeightPace(WeightPace.daily(weights(-1, days: 4)), days: 14, until: today), "quatre jours de suite ne font pas une tendance")
    }

    func testPriseDeMasse() {
        let ok = journal([2750, 2750, 2750, 2750], phase: .bulk, day: .muscleSport)
        XCTAssertEqual(point(run(ok, weights(0.3)).now, "Poids")?.state, .good)
        XCTAssertTrue(run(ok, weights(0)).medium.first!.title.hasPrefix("Monte ton objectif"))
        XCTAssertTrue(run(ok, weights(1)).medium.first!.title.hasPrefix("Baisse ton objectif"))
        XCTAssertFalse(point(run(ok).now, "Protéines")!.text.contains("sèche"))
        XCTAssertNotNil(point(run(journal([2500, 2500, 2500], phase: .bulk, day: .muscleSport)).short, "Mange jusqu'à ton objectif"))
    }

    func testJamaisSousLeMetabolismeDeBase() {
        var j = journal([1700, 1700, 1700])
        j.setTarget(1800, .kcal, for: .dietSport2)
        j = { var k = Journal(today: "2026-12-25"); k.setPhase(.cut); k.setProfile(sex: .male, birthYear: 1990); k.setBody(weightKg: 80, heightCm: 180); k.setTarget(1800, .kcal, for: .dietSport2); k.setDay(.dietSport2)
            for i in 1...4 { k.add(name: "R", macros: Macros(kcal: 1800, prot: 160)); k.rollOver(to: DateKey.adding(i, to: "2026-12-25")) }; return k }()
        XCTAssertEqual(run(j, weights(0)).medium.first?.title, "Marche un peu plus chaque jour")
        // Poids déjà bas pour la taille
        var thin = journal([2200, 2200, 2200]); thin.setBody(weightKg: 60, heightCm: 180)
        XCTAssertEqual(run(thin, weights(0, from: 60)).medium.first?.title, "Passe en Équilibre")
    }

    func testSeances() {
        let none = run(journal([2200, 2200, 2200]), [], gym([(40, [("a", 50, 8)])], days: [1, 3, 5]))
        XCTAssertEqual(point(none.now, "Séances")?.text, "Aucune séance notée sur 4 semaines.")
        XCTAssertNotNil(point(none.short, "Fais une première séance"))
        XCTAssertNil(point(none.now, "Progression"))

        let l = gym([2, 9, 16, 23].map { d in (d, [("a", 60 - Double(d), 8), ("b", 12, 10), ("c", d == 23 ? 80 : 60, 8)]) }, days: [1, 3, 5])
        XCTAssertEqual(l.trends(now: now, bodyKg: 80).map(\.trend), [.up, .flat, .down])
        let a = run(journal([2200, 2200, 2200]), [], l)
        XCTAssertEqual(point(a.now, "Séances")?.text, "1 jour par semaine sur 4 semaines, pour 3 prévus.")
        XCTAssertNotNil(point(a.medium, "Reviens à 3 séances"))
        XCTAssertEqual(point(a.now, "Progression")?.text, "Sur 3 exercices suivis : 1 en hausse, 1 stable et 1 en baisse.")
        XCTAssertTrue(point(a.medium, "Ajoute des séries")!.text.contains("12 à 20"))
        XCTAssertTrue(gym([(2, [("a", 50, 8)]), (9, [("a", 50, 8)])]).trends(now: now, bodyKg: nil).isEmpty, "deux fois ne suffisent pas")
        XCTAssertEqual(gym([(2, [("b", 12, 13)]), (9, [("b", 12, 12)]), (16, [("b", 12, 12)])]).trends(now: now, bodyKg: nil).first?.trend, .up, "une rep de plus est un progrès")
        for part in [a.now, a.short, a.medium] { XCTAssertLessThanOrEqual(part.count, 5); XCTAssertEqual(Set(part.map(\.title)).count, part.count) }
    }

    func testRoutines() {
        var l = gym([(2, [("a", 40, 12), ("b", 12, 11)])])
        func entry(_ id: String, _ kg: Double) -> ExerciseEntry { ExerciseEntry(exerciseID: id, sets: (0..<3).map { _ in LoggedSet(weightKg: kg, repMin: 8, repMax: 12) }) }
        l.routines = [Routine(name: "Haut", days: [1, 3], entries: [entry("a", 40), entry("b", 12)]), Routine(name: "Corps entier", days: [1, 3])]
        XCTAssertEqual(l.raises().map(\.to), [42.5], "comme le conseil de poids de fin de séance")
        let a = run(journal([2200, 2200, 2200]), [], l)
        XCTAssertTrue(point(a.short, "Change la charge")!.text.contains("Développé 40 → 42,5 kg"))
        XCTAssertEqual(point(a.short, "Garde une seule routine")?.text, "Lundi : Haut et Corps entier. Pareil mercredi. Retire le jour de celles que tu ne fais plus.")
        l.routines[0].entries[0] = entry("a", 42.5)
        XCTAssertTrue(l.raises().isEmpty, "déjà monté dans la routine")

        var j = journal([2200, 2200, 2200])
        j.link(rest: .dietRest2, gym: .dietSport2)
        XCTAssertEqual(point(run(j, [], l).short, "Les jours sans séance")?.text, "Le 26 et le 28 décembre : objectif de séance, mais aucune séance notée.")
    }

    func testSuivi() throws {
        var j = journal([2200, nil, 2300], day: .dietSport2)
        j.setSteps(enabled: true)
        var f = FollowUp()
        f.update(j, walk: ["2026-12-28": 8000, "2026-12-10": 5000, today: 900], sessions: [], weighIns: [WeighIn(date: ago(1), kg: 80), WeighIn(date: ago(1), kg: 81), WeighIn(date: ago(0), kg: 79)])
        XCTAssertEqual(f.jours.keys.sorted(), ["2026-12-10", "2026-12-26", "2026-12-28"], "ni aujourd'hui, ni jour vide")
        XCTAssertEqual(f.jours["2026-12-28"]?.poids, 80.5)
        XCTAssertEqual(f.jours["2026-12-28"]?.mange?.kcal, 2300)
        XCTAssertNotNil(f.jours["2026-12-28"]?.depense)
        XCTAssertNil(f.jours["2026-12-26"]?.depense)
        // Plus tard, le journal a oublié ces jours : le suivi les garde
        let before = f.jours["2026-12-28"]
        j.rollOver(to: "2027-01-20")
        f.update(j, walk: [:], sessions: nil, weighIns: [])
        XCTAssertEqual(f.jours["2026-12-28"], before)
        XCTAssertEqual(FollowUpFile.all(f).keys.sorted(), ["suivi/2026-12.json"])
        XCTAssertFalse(String(decoding: FollowUpFile.all(f).values.first!, as: UTF8.self).contains("Repas"), "sans le détail des aliments")
        // Aliment supprimé d'un jour encore dans le journal
        var g = FollowUp()
        g.update(journal([2200]), walk: [:], sessions: nil, weighIns: [])
        XCTAssertEqual(g.jours.count, 1)
        g.update(journal([nil]), walk: [:], sessions: nil, weighIns: [])
        XCTAssertTrue(g.jours.isEmpty)
        j.rollOver(to: "2027-07-20")
        f.update(j, walk: [:], sessions: nil, weighIns: [])
        XCTAssertTrue(f.jours.isEmpty, "180 jours au plus")

        // Dans la sauvegarde, et les anciennes sans lui se lisent toujours
        let b = Backup(date: now, journal: j, library: GymLibrary(), followUp: g)
        XCTAssertEqual(try Backup.read(b.data).suivi, g)
        let old = String(decoding: try Backup(date: now, journal: j, library: GymLibrary()).data, as: UTF8.self).replacingOccurrences(of: "\"format\" : 2", with: "\"format\" : 1")
        XCTAssertNil(try Backup.read(Data(old.utf8)).suivi)
    }

    func testAvisRecu() {
        /// Même forme que ceux de Claude, avec un contenu inventé.
        func file(_ title: String, _ date: String = "2026-12-29") -> Data {
            Data("""
            {
              "format": 1,
              "date": "\(date)",
              "situation": [
                {
                  "titre": "Calories proches de « l'objectif »",
                  "texte": "2 220 kcal par jour, à 15 kcal près. Très régulier.",
                  "etat": "bien"
                }
              ],
              "courtTerme": [
                {
                  "titre": "\(title)",
                  "texte": "Passe de 55 à 57,5 kg dès lundi.",
                  "etat": "attention"
                }
              ],
              "moyenTerme": []
            }

            """.utf8)
        }
        var i = AdviceInbox(repo: "bob/essai")
        XCTAssertFalse(i.receive(file("Un"), today: today), "déjà là au branchement : pas une nouvelle")
        XCTAssertFalse(i.isNew)
        XCTAssertEqual(i.headline, "Un")
        XCTAssertFalse(i.receive(file("Un"), today: today))
        XCTAssertTrue(i.receive(file("Deux"), today: today), "réécrit le même jour")
        XCTAssertTrue(i.isNew)
        XCTAssertFalse(i.receive(file("Deux"), today: today), "une seule fois")
        XCTAssertTrue(i.isNew, "la pastille reste jusqu'à lecture")
        i.isNew = false
        // Refusé : l'avis d'avant reste, puis revient sans prévenir
        XCTAssertFalse(i.receive(Data("{".utf8), today: today))
        XCTAssertEqual(i.headline, "Deux")
        XCTAssertNotNil(i.problem)
        XCTAssertFalse(i.receive(file("Deux"), today: today))
        XCTAssertNil(i.problem)
        // Retiré du dépôt, puis remis
        XCTAssertFalse(i.receive(nil, today: today))
        XCTAssertNil(i.advice)
        XCTAssertFalse(i.receive(file("Deux"), today: today))
        XCTAssertEqual(i.headline, "Deux")
        // Aucun avis au branchement : le premier est une nouvelle
        var j = AdviceInbox(repo: "bob/essai")
        XCTAssertFalse(j.receive(nil, today: today))
        XCTAssertTrue(j.receive(file("Un"), today: today))
    }

    func testPassageEnArrierePlan() {
        func next(_ day: String, _ h: Int, _ m: Int = 0) -> String {
            let c = GymWeek.calendar, d = c.date(bySettingHour: h, minute: m, second: 0, of: DateKey.date(day)!)!
            let n = AdviceInbox.next(after: d), p = c.dateComponents([.day, .hour, .minute], from: n)
            return "\(p.day!) \(p.hour!):\(p.minute!)"
        }
        // Le 3 janvier 2027 est un dimanche
        XCTAssertEqual(next("2026-12-29", 10), "29 16:0")
        XCTAssertEqual(next("2027-01-03", 10), "3 16:0")
        XCTAssertEqual(next("2027-01-03", 15), "3 19:50", "pas après l'avis du dimanche")
        XCTAssertEqual(next("2027-01-03", 19, 50), "3 20:20")
        XCTAssertEqual(next("2027-01-03", 23), "3 23:30")
        XCTAssertEqual(next("2027-01-04", 8), "4 14:0")
    }

    func testAvisDeClaude() throws {
        func read(_ t: String) throws -> ClaudeAdvice { try ClaudeAdvice.read(Data(t.utf8), today: today) }
        let example = ClaudeText.readme.components(separatedBy: "```json\n")[2].components(separatedBy: "```")[0]
        let a = try read(example)
        XCTAssertEqual(ClaudeAdvice.points(a.situation).first?.state, .good)
        XCTAssertFalse(a.isOld(today: "2027-01-12"))
        XCTAssertTrue(a.isOld(today: "2027-01-13"))
        let item = #"{ "titre": "Poids""#
        for bad in ["", "{}", String(example.dropLast(20)), example.replacingOccurrences(of: "\"format\": 1", with: "\"format\": 2"), example.replacingOccurrences(of: "2026-12-29", with: "2026-02-30"),
                    example.replacingOccurrences(of: "2026-12-29", with: "2027-03-01"), example.replacingOccurrences(of: "\"bien\"", with: "\"super\""), example.replacingOccurrences(of: item, with: #"{ "titre": " ""#),
                    example.replacingOccurrences(of: item, with: #"{ "note": 1, "titre": "Poids""#), example.replacingOccurrences(of: "moyenTerme", with: "longTerme"),
                    example.replacingOccurrences(of: "Pourquoi.", with: String(repeating: "a", count: 401))] {
            XCTAssertNotEqual(bad, example)
            XCTAssertThrowsError(try read(bad), bad)
        }
        let many = (0..<6).map { "{ \"titre\": \"\($0)\", \"texte\": \"\" }" }.joined(separator: ",")
        XCTAssertThrowsError(try read("{\"format\":1,\"date\":\"2026-12-29\",\"situation\":[\(many)],\"courtTerme\":[],\"moyenTerme\":[]}"))
    }
}
