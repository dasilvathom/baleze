import XCTest
@testable import MacroCore

/// Faux GitHub : un dépôt en mémoire.
private final class FakeGitHub: @unchecked Sendable {
    var files: [String: (Data, Int)] = [:]
    var isPrivate = true, push = true, offline = false, refused = false, fullName = "bob/essai"
    var log: [URLRequest] = []
    /// Anciennes versions de la sauvegarde, de la plus récente à la plus ancienne.
    var saved: [(id: String, date: String, data: Data)] = []
    /// L'écriture est faite, mais la réponse se perd.
    var losesAnswer = false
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
        let path = r.url!.path, isRaw = r.value(forHTTPHeaderField: "Accept")!.contains("raw")
        if path.hasSuffix("/commits") { return (json(saved.map { ["sha": $0.id, "commit": ["committer": ["date": $0.date]]] }), files.isEmpty ? 409 : 200) }
        if let ref = r.url!.query?.components(separatedBy: "ref=").last { return saved.first { $0.id == ref }.map { ($0.data, 200) } ?? (Data(), 404) }
        guard let range = path.range(of: "/contents/") else { return (json(["private": isPrivate, "full_name": fullName, "permissions": ["push": push]]), 200) }
        let name = String(path[range.upperBound...])
        if r.httpMethod == "PUT" {
            beforeWrite?(); beforeWrite = nil
            let body = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
            let sha = body["sha"] as? String
            if let old = files[name] { guard sha == "\(old.1)" else { return (Data(), sha == nil ? 422 : 409) } }
            count += 1
            files[name] = (Data(base64Encoded: body["content"] as! String)!, count)
            if name == RepoBackup.path { saved.insert((String(format: "%040x", count), "2026-12-\(String(format: "%02d", min(28, 10 + saved.count / 2)))T10:00:00Z", files[name]!.0), at: 0) }
            if losesAnswer { losesAnswer = false; throw URLError(.networkConnectionLost) }
            return (json(["content": ["sha": "\(count)"]]), 201)
        }
        guard let f = files[name] else { return files.isEmpty ? (json(["message": "This repository is empty."]), emptyCode) : (Data(), 404) }
        if isRaw { return (f.0, 200) }
        // Comme GitHub, au-delà de 1 Mo
        if f.0.count > 1_000_000 { return (json(["content": "", "encoding": "none", "sha": "\(f.1)"]), 200) }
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

    /// Ce que l'app écrit, elle sait le relire : une routine en cours de saisie ne bloque pas les envois suivants.
    func testRoutineEnCoursDeSaisie() async throws {
        try await sync()
        // 8 à 12 devient 15 à 20, avec une pause après le premier nombre
        library.routines[0].entries[0].sets[1].low = 15
        try await sync()
        XCTAssertTrue(hub.text("routines.json").contains("\"repsMin\" : 12"))
        try await sync()
        library.routines[0].entries[0].sets[1].high = 20
        try await sync()
        XCTAssertTrue(hub.text("routines.json").contains("\"repsMax\" : 20"))

        // Refusé avant l'envoi : le dépôt reste lisible, et corriger sur l'iPhone suffit
        let good = hub.text("routines.json")
        library.routines[0].entries[0].restSeconds = 3615
        await fails("repos")
        XCTAssertEqual(hub.text("routines.json"), good)
        library.routines[0].entries[0].restSeconds = 120
        try await sync()
        XCTAssertTrue(hub.text("routines.json").contains("\"reposSecondes\" : 120"))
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

        for bad in [text.replacingOccurrences(of: "\"start\"", with: "\"debut\""), text.replacingOccurrences(of: "\"exerciseID\":\"hevy:B\"", with: "\"exerciseID\":3"), String(text.dropLast(40)), "", "{}",
                    text.replacingOccurrences(of: "\"Baleze\"", with: "\"Autre\""), text.replacingOccurrences(of: "\"format\":2", with: "\"format\":9")] {
            XCTAssertNotEqual(bad, text)
            XCTAssertThrowsError(try Backup.read(Data(bad.utf8)))
        }
    }

    // MARK: Sauvegarde dans le dépôt

    private var journal = Journal(today: "2026-12-29")
    private var backups: RepoBackup { RepoBackup(client: RepoClient(repo: "bob/essai", key: "cle-secrete", fetch: { [hub] in try hub.answer($0) })) }

    private func backUp(_ date: TimeInterval = 0) async throws {
        var b = state.backup
        defer { state.backup = b }
        try await backups.send(Backup(date: start.addingTimeInterval(date), journal: journal, library: library), &b)
    }

    func testSauvegardeAutomatique() async throws {
        journal.setSteps(enabled: true)
        try await backUp()
        XCTAssertEqual(hub.writes, [RepoBackup.path])
        XCTAssertEqual(try Backup.read(hub.files[RepoBackup.path]!.0).bibliotheque, library)
        XCTAssertFalse(hub.text(RepoBackup.path).contains("cle-secrete"))
        // Même contenu : aucun appel, même avec une autre date
        hub.log = []
        try await backUp(60)
        XCTAssertEqual(hub.log.count, 0)
        // Un changement part, et le dépôt garde l'ancienne
        library.routines[0].name = "Dos"
        try await backUp(120)
        XCTAssertEqual(hub.saved.count, 2)
        XCTAssertEqual(state.backup.date, start.addingTimeInterval(120))
        // Coupée
        state.backup.isOff = true; library.routines[0].name = "Bras"; hub.log = []
        try await backUp()
        XCTAssertEqual(hub.log.count, 0)
        XCTAssertEqual(try JSONDecoder().decode(RepoState.self, from: JSONEncoder().encode(state)), state)
    }

    func testSauvegardeHorsLigneEtDepotPublic() async throws {
        hub.offline = true
        do { try await backUp(); XCTFail("hors ligne") } catch { XCTAssertEqual(error as? RepoError, .offline) }
        XCTAssertNotNil(state.backup.trying, "à rattraper")
        hub.offline = false; hub.isPrivate = false; hub.log = []
        do { try await backUp(); XCTFail("public") } catch { XCTAssertEqual(error as? RepoError, .isPublic) }
        XCTAssertEqual(hub.log.count, 1)
        hub.isPrivate = true
        // Réponse perdue : la sauvegarde est reconnue, même si l'app a changé depuis
        hub.losesAnswer = true
        do { try await backUp(); XCTFail("réponse perdue") } catch {}
        library.routines[0].name = "Dos"
        try await backUp()
        XCTAssertFalse(state.backup.waits)
        XCTAssertTrue(hub.text(RepoBackup.path).contains("Dos"))
        XCTAssertNil(state.backup.trying)
    }

    func testUneBonneSauvegardeNEstJamaisEcrasee() async throws {
        try await backUp()
        let good = hub.text(RepoBackup.path), full = library, known = state
        // App neuve
        state = RepoState(); state.connect("bob/essai"); library = GymLibrary()
        for _ in 0..<2 { try await backUp(); XCTAssertTrue(state.backup.waits); XCTAssertEqual(hub.text(RepoBackup.path), good) }
        // App vidée, avec un état encore là
        state = known
        try await backUp()
        XCTAssertTrue(state.backup.waits)
        XCTAssertEqual(hub.text(RepoBackup.path), good)
        // Restaurée : la même sauvegarde n'est pas renvoyée, puis la suite part
        let v = try await backups.versions()
        library = try await backups.read(v[0]).bibliotheque
        XCTAssertEqual(library, full)
        state.backup.mayReplace = true
        try await backUp()
        XCTAssertEqual(hub.saved.count, 1)
        XCTAssertFalse(state.backup.waits)
        library.routines[0].name = "Dos"
        try await backUp()
        XCTAssertEqual(hub.saved.count, 2)
        // Changée par quelqu'un d'autre
        hub.put(RepoBackup.path, good)
        library.routines[0].name = "Bras"
        try await backUp()
        XCTAssertTrue(state.backup.waits)
        XCTAssertEqual(hub.text(RepoBackup.path), good)
        // Réponse : remplacer
        state.backup.mayReplace = true
        try await backUp()
        XCTAssertTrue(hub.text(RepoBackup.path).contains("Bras"))
        XCTAssertFalse(state.backup.mayReplace || state.backup.waits)
    }

    func testGrosseSauvegarde() async throws {
        library.workouts = (0..<4000).map { workout("w\($0)", start.addingTimeInterval(Double(-$0) * 86400)) }
        try await backUp()
        XCTAssertGreaterThan(hub.files[RepoBackup.path]!.0.count, 1_000_000)
        // Lecture par le contenu brut, puis reconnue comme identique
        state = RepoState(); state.connect("bob/essai")
        try await backUp()
        XCTAssertFalse(state.backup.waits)
        XCTAssertEqual(hub.saved.count, 1)
        let all = try await backups.versions()
        let read = try await backups.read(all[0])
        XCTAssertEqual(read.bibliotheque.workouts.count, 4000)
    }

    func testVersionsEtFichierAbime() async throws {
        let none = try await backups.versions()
        XCTAssertEqual(none, [])
        for i in 0..<9 { library.routines[0].name = "Nom \(i)"; try await backUp() }
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let v = try await backups.versions(utc)
        XCTAssertEqual(v.count, 6, "les trois dernières, puis une par jour")
        hub.saved[0].data = hub.saved[0].data.prefix(500)
        do { _ = try await backups.read(v[0]); XCTFail("abîmée") } catch { XCTAssertTrue(error is FormatError) }
    }

    // MARK: Santé

    func testSante() {
        var hevy = workout("h", start.addingTimeInterval(-86400))
        hevy.hevy = HevyOrigin(id: "x")
        library.workouts.append(hevy)
        var sent: [String: String] = [:], weight = 70.0
        func plan() -> HealthPlan { HealthPlan(library, sent: sent, kcal: { w, kg in Double(w.setCount(warmup: true)) * (kg ?? 0) }, weightKg: weight) }
        func done(_ p: HealthPlan) { p.delete.forEach { sent[$0] = nil }; p.save.forEach { sent[$0.id] = $0.signature } }
        XCTAssertEqual(plan().save.map(\.id), ["w1"], "jamais celles reprises de Hevy")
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

    // MARK: Nouvelle analyse

    func testAdresseDeLaTache() {
        let good = "https://api.anthropic.com/v1/claude_code/routines/trig_abc123/fire"
        XCTAssertEqual(AnalysisCall.address(" \(good)\n")?.absoluteString, good)
        for bad in ["http://api.anthropic.com/v1/claude_code/routines/trig_a/fire", "https://api.anthropic.com.exemple.fr/v1/claude_code/routines/trig_a/fire", "https://exemple.fr/v1/claude_code/routines/trig_a/fire",
                    "https://api.anthropic.com@exemple.fr/v1/claude_code/routines/trig_a/fire", "https://a:b@api.anthropic.com/v1/claude_code/routines/trig_a/fire", "https://api.anthropic.com:8443/v1/claude_code/routines/trig_a/fire",
                    good + "?a=b", good + "#a", good + "/", "https://api.anthropic.com/v1/claude_code/routines/trig_a/../b/fire", "https://api.anthropic.com/v1/messages", "trig_a", ""] {
            XCTAssertNil(AnalysisCall.address(bad), bad)
        }
        XCTAssertEqual(AnalysisCall.key(" sk-ant-oat01-a_b-c "), "sk-ant-oat01-a_b-c")
        for bad in ["", "essai", "sk-ant-a b", "sk-ant-a\nX: y"] { XCTAssertNil(AnalysisCall.key(bad)) }
    }

    func testAppelDeLaTache() async {
        let url = AnalysisCall.address("https://api.anthropic.com/v1/claude_code/routines/trig_a/fire")!, now = Date(timeIntervalSince1970: 1_800_000_000)
        var sent: [URLRequest] = []
        func result(_ answer: @escaping () throws -> (Int, String?)) async -> CallError? {
            do { try await AnalysisCall(url: url, key: "sk-ant-essai", fetch: { sent.append($0); return try answer() }).fire(now: now); return nil } catch { return error as? CallError }
        }
        let ok = await result { (200, nil) }
        XCTAssertNil(ok)
        XCTAssertEqual(sent[0].httpMethod, "POST")
        XCTAssertNil(sent[0].httpBody, "aucune donnée personnelle")
        XCTAssertEqual(sent[0].value(forHTTPHeaderField: "Authorization"), "Bearer sk-ant-essai")
        XCTAssertEqual(sent[0].value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
        // 302 : la redirection n'est pas suivie, c'est une erreur
        for (code, e) in [(302, CallError.down), (400, .paused), (401, .refusedKey), (403, .refusedKey), (404, .notFound), (500, .down), (503, .down)] {
            let found = await result { (code, nil) }
            XCTAssertEqual(found, e, "\(code)")
        }
        let later = await result { (429, "600") }, dated = await result { (429, "Fri, 15 Jan 2027 08:10:00 GMT") }
        XCTAssertEqual(later, .tooMany(now.addingTimeInterval(600)))
        XCTAssertEqual(dated, .tooMany(now.addingTimeInterval(600)))
        sent = []
        let late = await result { throw URLError(.timedOut) }, cut = await result { throw URLError(.networkConnectionLost) }, off = await result { throw URLError(.notConnectedToInternet) }
        XCTAssertEqual([late, cut, off], [.unsure, .unsure, .offline])
        XCTAssertEqual(sent.count, 3, "un seul essai à chaque fois")
        for e in [CallError.badAddress, .badKey, .refusedKey, .unsure, .down] { XCTAssertFalse(e.localizedDescription.contains("sk-ant-essai")) }
    }

    func testAvisDemande() throws {
        func file(_ t: String) -> Data { Data(#"{"format":1,"date":"2026-12-29","situation":[{"titre":"\#(t)","texte":"","etat":"info"}],"courtTerme":[],"moyenTerme":[]}"#.utf8) }
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var i = AdviceInbox(repo: "a/b")
        XCTAssertFalse(i.receive(file("Ancien"), today: "2026-12-29"))
        XCTAssertTrue(i.ask(t0))
        XCTAssertFalse(i.ask(t0.addingTimeInterval(1)), "double appui")
        // App fermée puis rouverte
        i = try JSONDecoder().decode(AdviceInbox.self, from: JSONEncoder().encode(i))
        XCTAssertTrue(i.waits(t0.addingTimeInterval(1199)))
        XCTAssertFalse(i.ask(t0.addingTimeInterval(1199)))
        // Le même avis n'est pas la réponse attendue
        XCTAssertFalse(i.receive(file("Ancien"), today: "2026-12-29"))
        XCTAssertTrue(i.waits(t0))
        XCTAssertTrue(i.receive(file("Neuf"), today: "2026-12-29"))
        XCTAssertNil(i.asked)
        // 20 minutes sans rien : on peut redemander
        XCTAssertTrue(i.ask(t0))
        XCTAssertFalse(i.waits(t0.addingTimeInterval(1200)))
        XCTAssertTrue(i.ask(t0.addingTimeInterval(1200)))
        // Premier avis du dépôt, mais demandé : annoncé
        var first = AdviceInbox(repo: "a/b")
        _ = first.ask(t0)
        XCTAssertTrue(first.receive(file("Neuf"), today: "2026-12-29"))
        XCTAssertEqual(AdviceInbox.next(after: t0, waits: true), t0.addingTimeInterval(120))
        // Fichier d'une version d'avant
        let old = try JSONDecoder().decode(AdviceInbox.self, from: Data(#"{"repo":"a/b","started":true,"isNew":false}"#.utf8))
        XCTAssertNil(old.asked)
    }
}
