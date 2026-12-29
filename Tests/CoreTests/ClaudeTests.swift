import XCTest
@testable import MacroCore

/// Faux GitHub : un dépôt en mémoire.
private final class FakeGitHub: @unchecked Sendable {
    var files: [String: (Data, Int)] = [:]
    var isPrivate = true, push = true, offline = false, refused = false, fullName = "bob/essai"
    var log: [URLRequest] = []
    /// Appelé avant chaque écriture, pour changer le dépôt entre la lecture et l'envoi.
    var beforeWrite: (() -> Void)?
    private var count = 0

    func put(_ path: String, _ text: String) { count += 1; files[path] = (Data(text.utf8), count) }
    func text(_ path: String) -> String { files[path].map { String(decoding: $0.0, as: UTF8.self) } ?? "" }
    var writes: [String] { log.filter { $0.httpMethod == "PUT" }.map { String($0.url!.path.components(separatedBy: "/contents/")[1]) } }

    func answer(_ r: URLRequest) throws -> (Data, Int) {
        log.append(r)
        if offline { throw URLError(.notConnectedToInternet) }
        if refused || r.value(forHTTPHeaderField: "Authorization") != "Bearer cle-secrete" { return (Data(), 401) }
        func json(_ o: Any) -> Data { try! JSONSerialization.data(withJSONObject: o) }
        let path = r.url!.path
        guard let range = path.range(of: "/contents/") else { return (json(["private": isPrivate, "full_name": fullName, "permissions": ["push": push]]), 200) }
        let name = String(path[range.upperBound...])
        if r.httpMethod == "PUT" {
            beforeWrite?(); beforeWrite = nil
            let body = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
            let sha = body["sha"] as? String
            if let old = files[name] { guard sha == "\(old.1)" else { return (Data(), sha == nil ? 422 : 409) } }
            count += 1
            files[name] = (Data(base64Encoded: body["content"] as! String)!, count)
            return (json(["content": ["sha": "\(count)"]]), 201)
        }
        guard let f = files[name] else { return files.isEmpty ? (json(["message": "This repository is empty."]), emptyCode) : (Data(), 404) }
        return (json(["content": f.0.base64EncodedString(options: .lineLength64Characters), "encoding": "base64", "sha": "\(f.1)"]), 200)
    }
    var emptyCode = 404
}

@MainActor
final class ClaudeTests: XCTestCase {
    private var hub = FakeGitHub()
    private var library = GymLibrary()
    private var state = RepoState()
    private let start = Date(timeIntervalSince1970: 1_798_000_000)

    override func setUp() async throws {
        hub = FakeGitHub()
        library = GymLibrary()
        library.exercises = [Exercise(id: "hevy:A", name: "Développé couché", muscle: .chest, equipment: .barbell), Exercise(id: "hevy:B", name: "Rowing", muscle: .lats)]
        library.folders = [RoutineFolder(id: "f", name: "Salle")]
        library.routines = [
            Routine(id: "r1", name: "Haut", folderID: "f", days: [1], entries: [ExerciseEntry(exerciseID: "hevy:A", restSeconds: 90, sets: [LoggedSet(type: .warmup, weightKg: 20, reps: 10), LoggedSet(weightKg: 40, repMin: 8, repMax: 12)])],
                    hevy: HevyOrigin(id: "h1", title: "Haut")),
            Routine(id: "r2", name: "Bas", entries: [ExerciseEntry(exerciseID: "hevy:B", sets: [LoggedSet(weightKg: 60, reps: 10)])]),
        ]
        library.workouts = [workout("w1", start)]
        state = RepoState()
        state.connect("bob/essai")
    }

    private func workout(_ id: String, _ date: Date) -> Workout {
        Workout(id: id, name: "Haut", start: date, end: date.addingTimeInterval(3600), routineID: "r1", entries: [ExerciseEntry(exerciseID: "hevy:A", sets: [LoggedSet(weightKg: 40, reps: 12)])])
    }

    private func sync(_ choice: ConflictChoice? = nil, applies: Bool = true) async throws {
        let sync = RepoSync(client: RepoClient(repo: "bob/essai", key: "cle-secrete", fetch: { [hub] in try hub.answer($0) }), library: { self.library },
                            apply: { if applies { self.library.take($0) }; return applies }, knows: { id in self.library.exercise(id) != nil || id == "repdb:x" })
        var s = state
        defer { state = s }
        try await sync.run(&s, choice: choice)
    }

    private func edit(_ change: (inout RoutineFile) -> Void) {
        var f = try! JSONDecoder().decode(RoutineFile.self, from: hub.files["routines.json"]!.0)
        change(&f)
        hub.put("routines.json", String(decoding: f.data, as: UTF8.self))
    }

    private func fails(_ part: String, file: StaticString = #filePath, line: UInt = #line) async {
        do { try await sync(); XCTFail("aurait dû échouer", file: file, line: line) } catch {
            XCTAssertTrue(error.localizedDescription.contains(part), error.localizedDescription, file: file, line: line)
        }
    }

    // MARK: Branchement

    func testDepotVide() async throws {
        for code in [404, 409] {
            hub = FakeGitHub(); hub.emptyCode = code; state = RepoState()
            let before = library
            try await sync()
            XCTAssertEqual(Set(hub.files.keys), ["README.md", "routines.json", "exercices.json", "seances/2026-12.json"])
            XCTAssertEqual(library, before)
            XCTAssertNotNil(state.lastDone)
            // Rien de nouveau : rien n'est renvoyé
            hub.log = []
            try await sync()
            XCTAssertEqual(hub.writes, [])
        }
    }

    func testDepotPublicRefuse() async throws {
        hub.isPrivate = false
        await fails("public")
        XCTAssertEqual(hub.log.count, 1, "aucune lecture ni écriture après le contrôle")
        // Devenu public plus tard
        hub.isPrivate = true
        try await sync()
        hub.isPrivate = false
        hub.log = []
        library.workouts.insert(workout("w2", start.addingTimeInterval(86400)), at: 0)
        await fails("public")
        XCTAssertEqual(hub.writes, [])
    }

    func testCleEtDepotRefuses() async {
        hub.refused = true
        await fails("refuse cette clé")
        hub.refused = false; hub.push = false
        await fails("ne permet pas d'écrire")
        hub.push = true; hub.fullName = "autre/essai"
        await fails("changé de nom")
        XCTAssertEqual(hub.writes, [])
        XCTAssertEqual(RepoClient.name(" https://github.com/bob/essai.git "), "bob/essai")
        for bad in ["essai", "a/b/c", "a/", "a/..", "a/b?x=1", "bob/essai suite", ""] { XCTAssertNil(RepoClient.name(bad), bad) }
    }

    func testLaCleNEstNullePart() async throws {
        try await sync()
        for f in hub.files.values { XCTAssertFalse(String(decoding: f.0, as: UTF8.self).contains("cle-secrete")) }
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(state), as: UTF8.self).contains("cle-secrete"))
        for r in hub.log { XCTAssertFalse(r.url!.absoluteString.contains("cle-secrete")) }
    }

    // MARK: Routines

    func testChangementDeClaude() async throws {
        try await sync()
        let set = library.routines[0].entries[0].sets[1].id
        edit {
            $0.routines[0].exercices[0].series[1].kg = 42.5
            $0.routines.append(.init(id: "neuve", nom: "Neuve", jours: [3], exercices: [.init(exercice: "repdb:x", series: [.init(type: "normale", repsMin: 8, repsMax: 12)])]))
        }
        try await sync()
        XCTAssertEqual(library.routine("r1")?.entries[0].sets[1].weightKg, 42.5)
        XCTAssertEqual(library.routine("r1")?.entries[0].sets[1].id, set, "la même série")
        XCTAssertEqual(library.routine("r1")?.hevy?.id, "h1")
        XCTAssertEqual(library.routine("neuve")?.days, [3])
        XCTAssertEqual(library.routines.count, 3)
        XCTAssertEqual(state.versions.first?.routines.count, 2, "version d'avant gardée")
        XCTAssertEqual(state.versions.first?.routines[0].entries[0].sets[1].weightKg, 40)
    }

    func testChangementDansLApp() async throws {
        try await sync()
        library.routines[1].name = "Jambes"
        library.deleteRoutine("r1")
        try await sync()
        XCTAssertTrue(hub.text("routines.json").contains("Jambes"))
        XCTAssertFalse(hub.text("routines.json").contains("\"r1\""))
        XCTAssertTrue(state.versions.isEmpty)
    }

    func testChaqueCoteUneRoutineDifferente() async throws {
        try await sync()
        library.routines[1].name = "Jambes"
        edit { $0.routines[0].nom = "Haut du corps" }
        try await sync()
        XCTAssertEqual(library.routines.map(\.name), ["Haut du corps", "Jambes"])
        XCTAssertTrue(hub.text("routines.json").contains("Jambes") && hub.text("routines.json").contains("Haut du corps"))
        XCTAssertTrue(state.conflicts.isEmpty)
    }

    func testConflit() async throws {
        try await sync()
        for choice in [ConflictChoice.mine, .theirs] {
            library.routines[0].name = "Téléphone"
            edit { $0.routines[0].nom = "Claude"; $0.routines[1].nom = "Autre \(choice)" }
            let here = library, there = hub.text("routines.json")
            hub.log = []
            try await sync()
            XCTAssertEqual(state.conflicts, ["Téléphone"])
            XCTAssertEqual(library, here, "rien n'est remplacé sans réponse")
            XCTAssertEqual(hub.text("routines.json"), there)
            try await sync(choice)
            XCTAssertTrue(state.conflicts.isEmpty)
            XCTAssertEqual(library.routines.map(\.name), [choice == .mine ? "Téléphone" : "Claude", "Autre \(choice)"])
            XCTAssertTrue(RoutineFile(library).says(try JSONDecoder().decode(RoutineFile.self, from: hub.files["routines.json"]!.0)))
            library.routines[0].name = "Haut"
            try await sync()
        }
    }

    func testDepotChangePendantLEnvoi() async throws {
        try await sync()
        library.routines[1].name = "Jambes"
        hub.beforeWrite = { self.edit { $0.routines[0].nom = "Entre-temps" } }
        try await sync()
        XCTAssertEqual(library.routines.map(\.name), ["Entre-temps", "Jambes"])
        XCTAssertTrue(hub.text("routines.json").contains("Entre-temps") && hub.text("routines.json").contains("Jambes"))
    }

    func testSuppressions() async throws {
        try await sync()
        // Absente : ce n'est pas une suppression
        edit { $0.routines.removeLast() }
        try await sync()
        XCTAssertEqual(library.routines.count, 2)
        XCTAssertTrue(hub.text("routines.json").contains("\"r2\""))
        // Liste vide : refusée
        edit { $0.routines = [] }
        await fails("plus aucune routine")
        XCTAssertEqual(library.routines.count, 2)
        library.routines[0].name = "Haut"
        hub.files["routines.json"] = nil
        try await sync()
        XCTAssertEqual(library.routines.count, 2)
        // Marquée
        edit { $0.routines[1].supprimee = true }
        try await sync()
        XCTAssertEqual(library.routines.map(\.id), ["r1"])
        XCTAssertFalse(hub.text("routines.json").contains("supprimee"))
        // Marquée d'un côté, modifiée de l'autre
        library.routines[0].name = "Changée"
        edit { $0.routines[0].supprimee = true }
        try await sync()
        XCTAssertEqual(state.conflicts, ["Changée"])
        XCTAssertEqual(library.routines.count, 1)
    }

    func testFichierInvalide() async throws {
        try await sync()
        let good = hub.text("routines.json"), before = library
        let bad: [(String, String)] = [
            ("", "vide"), (String(good.prefix(good.count / 2)), "coupé"), ("[]", "mauvais type"),
            (good.replacingOccurrences(of: "\"format\" : 1", with: "\"format\" : 2"), "format 2"),
            (good.replacingOccurrences(of: "hevy:B", with: "hevy:ZZ"), "hevy:ZZ"),
            (good.replacingOccurrences(of: "\"normale\"", with: "\"normal\""), "« normal »"),
            (good.replacingOccurrences(of: "\"r2\"", with: "\"r1\""), "deux routines"),
            (good.replacingOccurrences(of: "\"repsMin\"", with: "\"repMin\""), "repMin"),
            (good.replacingOccurrences(of: "\"repsMin\" : 8", with: "\"repsMin\" : 15"), "repsMax"),
            (good.replacingOccurrences(of: "\"kg\" : 60", with: "\"kg\" : -5"), "impossible"),
            (good.replacingOccurrences(of: "\"kg\" : 60", with: "\"kg\" : \"60\""), "mauvais type"),
        ]
        for (text, reason) in bad {
            XCTAssertNotEqual(text, good, reason)
            hub.put("routines.json", text)
            library.workouts.insert(workout("n\(reason)", start.addingTimeInterval(7200)), at: 0)
            await fails(reason)
            XCTAssertEqual(library.routines, before.routines)
            XCTAssertEqual(hub.text("routines.json"), text, "le fichier n'est pas écrasé")
            XCTAssertTrue(hub.text("seances/2026-12.json").contains("n\(reason)"), "les séances partent quand même")
        }
    }

    func testEnregistrementImpossible() async throws {
        try await sync()
        edit { $0.routines[0].nom = "Claude" }
        do { try await sync(applies: false); XCTFail() } catch {}
        XCTAssertTrue(hub.text("routines.json").contains("Claude"))
    }

    // MARK: Séances

    func testSeancesEtRattrapage() async throws {
        try await sync()
        hub.offline = true
        library.workouts.insert(workout("w2", start.addingTimeInterval(20 * 86400)), at: 0)
        library.workouts[1].note = "Corrigée"
        await fails("Connexion")
        hub.offline = false
        hub.log = []
        try await sync()
        XCTAssertEqual(hub.writes, ["seances/2026-12.json", "seances/2027-01.json"])
        XCTAssertTrue(hub.text("seances/2026-12.json").contains("Corrigée"))
        // Dernière séance du mois supprimée
        library.deleteWorkout("w2")
        hub.log = []
        try await sync()
        XCTAssertEqual(hub.writes, ["seances/2027-01.json"])
        XCTAssertFalse(hub.text("seances/2027-01.json").contains("w2"))
        // Le fichier a bougé dans le dépôt
        hub.put("seances/2026-12.json", "{}")
        library.workouts[0].note = "Encore"
        try await sync()
        XCTAssertTrue(hub.text("seances/2026-12.json").contains("Encore"))
    }

    func testDebrancher() async throws {
        try await sync()
        edit { $0.routines[0].nom = "Claude" }
        try await sync()
        let l = library, files = hub.files.count
        state.disconnect()
        XCTAssertNil(state.repo)
        XCTAssertNil(state.base)
        XCTAssertEqual(state.versions.count, 1)
        XCTAssertEqual(library, l)
        XCTAssertEqual(hub.files.count, files)
        // Rebranché : rien n'est doublé
        try await sync()
        XCTAssertEqual(library, l)
    }

    func testReadmeSansRepDB() {
        XCTAssertFalse(ClaudeText.readme.lowercased().contains("repdb"))
        let example = ClaudeText.readme.components(separatedBy: "```json\n")[1].components(separatedBy: "```")[0]
        XCTAssertNoThrow(try RoutineFile.read(Data(example.utf8), knows: { _ in true }), "l'exemple du README est valable")
    }

    // MARK: Sauvegarde

    func testSauvegarde() throws {
        var journal = Journal(today: "2026-12-29")
        for d in DayType.allCases.prefix(3) { journal.deleteDay(d) }
        journal.setSteps(enabled: true)
        let data = try Backup(date: start, journal: journal, library: library).data
        let read = try Backup.read(data)
        XCTAssertEqual(read.journal, journal)
        XCTAssertEqual(read.bibliotheque, library)
        let text = String(decoding: data, as: UTF8.self)
        for word in ["cle-secrete", "Bearer", "api-key", "token"] { XCTAssertFalse(text.contains(word)) }

        for bad in [text.replacingOccurrences(of: "\"start\"", with: "\"debut\""), text.replacingOccurrences(of: "\"exerciseID\" : \"hevy:B\"", with: "\"exerciseID\" : 3"), String(text.dropLast(40)), "", "{}",
                    text.replacingOccurrences(of: "\"Baleze\"", with: "\"Autre\""), text.replacingOccurrences(of: "\"format\" : 1", with: "\"format\" : 9")] {
            XCTAssertNotEqual(bad, text)
            XCTAssertThrowsError(try Backup.read(Data(bad.utf8)))
        }
    }

    // MARK: Santé

    func testSante() {
        var hevy = workout("h", start.addingTimeInterval(-86400))
        hevy.hevy = HevyOrigin(id: "x")
        library.workouts.append(hevy)
        var sent: [String: String] = [:], weight = 70.0
        func plan() -> HealthPlan { HealthPlan(library, sent: sent, kcal: { w, kg in Double(w.setCount(warmup: true)) * (kg ?? 0) }, weightKg: weight) }
        func done(_ p: HealthPlan) { p.delete.forEach { sent[$0] = nil }; p.save.forEach { sent[$0.id] = $0.signature } }
        XCTAssertEqual(plan().save.map(\.id), ["w1"], "jamais celles de Hevy")
        done(plan())
        XCTAssertEqual(plan(), HealthPlan(GymLibrary(), sent: [:], kcal: { _, _ in nil }, weightKg: nil), "pas de doublon")
        library.workouts[0].note = "Sans effet sur Santé"
        XCTAssertTrue(plan().save.isEmpty)
        weight = 71
        XCTAssertTrue(plan().save.isEmpty, "une pesée ne renvoie rien")
        library.workouts[0].end.addTimeInterval(600)
        XCTAssertEqual(plan().delete, ["w1"])
        XCTAssertEqual(plan().save.count, 1)
        done(plan())
        library.deleteWorkout("w1")
        XCTAssertEqual(plan().delete, ["w1"])
        XCTAssertTrue(plan().save.isEmpty)
    }
}
