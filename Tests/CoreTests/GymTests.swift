import SwiftUI
import XCTest
@testable import MacroCore

/// Faux serveur Hevy : pages, erreurs et changements en cours de lecture.
private final class FakeHevy {
    var workouts: [String] = []
    var routines: [String] = []
    var folders: [String] = []
    var templates: [String] = []
    /// Nombre annoncé par Hevy, si différent de la réalité.
    var announced: Int?
    /// Réponse forcée pour une demande, par exemple « workouts?page=2 ».
    var failures: [String: [Int]] = [:]
    var offline: String?
    var onRequest: ((String) -> Void)?
    private(set) var asked: [String] = []

    var client: HevyClient {
        var c = HevyClient(key: "cle-de-test")
        c.pause = 0
        c.fetch = { [self] in try answer($0) }
        return c
    }

    private func answer(_ request: URLRequest) throws -> (Data, Int) {
        let url = request.url!, path = url.path.replacingOccurrences(of: "/v1/", with: "")
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, Int($0.value ?? "") ?? 0) })
        let number = query["page"] ?? 1, name = query["page"] == nil ? path : "\(path)?page=\(number)"
        asked.append(name)
        XCTAssertEqual(request.value(forHTTPHeaderField: "api-key"), "cle-de-test")
        XCTAssertEqual(request.httpMethod, "GET", "la reprise ne doit jamais écrire chez Hevy")
        onRequest?(name)
        if offline == name { throw URLError(.notConnectedToInternet) }
        if var codes = failures[name], !codes.isEmpty {
            let code = codes.removeFirst()
            failures[name] = codes
            return (Data("{}".utf8), code)
        }
        if path == "workouts/count" { return (Data(#"{"workout_count":\#(announced ?? workouts.count)}"#.utf8), 200) }
        let all = ["workouts": workouts, "routines": routines, "routine_folders": folders, "exercise_templates": templates][path] ?? []
        let size = query["pageSize"] ?? 10, from = (number - 1) * size
        guard from < all.count else { return (Data(#"{"error":"Page not found"}"#.utf8), 404) }
        let page = all[from..<min(from + size, all.count)].joined(separator: ",")
        return (Data(#"{"page":\#(number),"page_count":\#((all.count + size - 1) / size),"\#(path)":[\#(page)]}"#.utf8), 200)
    }
}

final class GymTests: XCTestCase {
    private func workout(_ id: String, day: Int = 1, title: String = "Lundi (Dos + Biceps)", template: String = "T1", routine: String? = nil,
                         updated: String = "2026-03-01T10:00:00.000Z", kg: Double = 50) -> String {
        let d = String(format: "2026-03-%02d", day)
        return """
        {"id":"\(id)","title":"\(title)","description":"","routine_id":\(routine.map { "\"\($0)\"" } ?? "null"),
         "start_time":"\(d)T11:00:00+00:00","end_time":"\(d)T12:00:00+00:00","updated_at":"\(updated)",
         "exercises":[{"index":0,"title":"Développé Couché (Haltère)","notes":null,"exercise_template_id":"\(template)","superset_id":null,
           "sets":[{"index":0,"type":"warmup","weight_kg":20,"reps":10},{"index":1,"type":"normal","weight_kg":\(kg),"reps":12,"rpe":null}]}]}
        """
    }

    private let template = #"{"id":"T1","title":"Bench Press (Dumbbell)","type":"weight_reps","primary_muscle_group":"chest","secondary_muscle_groups":["triceps","shoulders"],"equipment":"dumbbell","is_custom":false}"#

    private func routine(_ id: String, title: String, folder: String = "7", updated: String = "2026-03-01T10:00:00Z", max: String = "12") -> String {
        """
        {"id":"\(id)","title":"\(title)","folder_id":\(folder),"updated_at":"\(updated)","exercises":[
          {"title":"Bench Press (Dumbbell)","notes":"Dos plat","exercise_template_id":"T1","superset_id":1,"rest_seconds":120,
           "sets":[{"type":"warmup","weight_kg":14,"reps":null,"rep_range":{"start":12,"end":null}},
                   {"type":"normal","weight_kg":22,"reps":null,"rep_range":{"start":8,"end":\(max)}},{"type":"dropset","weight_kg":18,"reps":8},{"type":"failure","weight_kg":22,"reps":6}]}]}
        """
    }

    private func server(workouts n: Int = 3) -> FakeHevy {
        let h = FakeHevy()
        h.workouts = (0..<n).map { workout("w\($0)", day: 28 - $0 % 28) }
        h.routines = [routine("r2", title: "Mercredi - Full body B (Fessiers + Épaules)"), routine("r1", title: "Lundi - Full body A (Pecs + Quadriceps)")]
        h.folders = [#"{"id":7,"index":0,"title":"Prise de muscle","updated_at":"2026-03-01T10:00:00Z"}"#]
        h.templates = [template]
        return h
    }

    private func error(_ run: () async throws -> HevySnapshot) async -> HevyError? {
        do { _ = try await run(); return nil } catch { return error as? HevyError }
    }

    // MARK: Reprise

    func testRepriseDeToutesLesPages() async throws {
        let h = server(workouts: 132)
        var last = (0, 0)
        let snapshot = try await h.client.everything { last = ($0, $1) }
        XCTAssertEqual(snapshot.workouts.count, 132)
        XCTAssertEqual(h.asked.filter { $0.hasPrefix("workouts?") }.count, 14)
        XCTAssertEqual(last.0, 14)
        XCTAssertEqual(last.1, 14)
        var library = GymLibrary()
        library.merge(snapshot)
        XCTAssertEqual(library.workouts.count, 132)
        XCTAssertEqual(library.workouts.map(\.start), library.workouts.map(\.start).sorted(by: >))
        XCTAssertNotNil(library.imported)
    }

    func testContenuRepris() async throws {
        let h = server(workouts: 1)
        h.workouts = [workout("w0", routine: "r1")]
        var l = GymLibrary()
        l.merge(try await h.client.everything(), matches: HevyMatches(repdb: ["T1": "db-bench-press"]))
        let e = try XCTUnwrap(l.exercises.first)
        XCTAssertEqual(e.name, "Développé couché (haltère)", "le nom français vient des séances")
        XCTAssertEqual([e.muscle] + e.others, [.chest, .triceps, .shoulders])
        XCTAssertEqual(e.equipment, .dumbbell)
        XCTAssertEqual(e.repdbID, "db-bench-press")
        XCTAssertEqual(l.routines.map(\.name), ["Full body A", "Full body B"], "dans l'ordre de la semaine")
        XCTAssertEqual(l.routines[0].detail, "Pecs et quadriceps")
        XCTAssertEqual(l.routines[0].days, [1])
        XCTAssertEqual(l.routines[0].hevy?.title, "Lundi - Full body A (Pecs + Quadriceps)")
        XCTAssertEqual(l.routines[0].folderID, l.folders[0].id)
        let entry = l.routines[0].entries[0]
        XCTAssertEqual(entry.note, "Dos plat")
        XCTAssertEqual(entry.restSeconds, 120)
        XCTAssertEqual(entry.superset, 1)
        XCTAssertEqual(entry.sets.map(\.type), [.warmup, .normal, .drop, .failure])
        XCTAssertEqual(entry.sets[1].repMin, 8)
        XCTAssertEqual(entry.sets[1].repMax, 12)
        XCTAssertNil(entry.sets[0].repMax)
        XCTAssertEqual(l.workouts[0].routineID, l.routines[0].id)
        XCTAssertEqual(l.workouts[0].volumeKg(warmup: true), 800)
        XCTAssertEqual(l.workouts[0].minutes, 60)
    }

    func testRepriseRefaiteSansDoublon() async throws {
        let h = server(workouts: 25)
        var l = GymLibrary()
        l.merge(try await h.client.everything())
        let first = l
        l.merge(try await h.client.everything(), now: first.imported!)
        XCTAssertEqual(l, first, "rien n'a changé dans Hevy : rien ne change dans Balèze")
        h.workouts.insert(workout("nouvelle", day: 30), at: 0)
        l.merge(try await h.client.everything())
        XCTAssertEqual(l.workouts.count, 26)
        XCTAssertEqual(Set(l.workouts.compactMap { $0.hevy?.id }).count, 26)
        XCTAssertEqual(l.routines.count, 2)
        XCTAssertEqual(l.folders.count, 1)
        XCTAssertEqual(l.exercises.count, 1)
    }

    func testRepriseGardeCeQuiEstModifieDansBaleze() async throws {
        let h = server()
        var l = GymLibrary()
        l.merge(try await h.client.everything())
        var r = l.routines[0], w = l.workouts[0], e = l.exercises[0], f = l.folders[0]
        r.name = "Ma routine"; w.name = "Ma séance"; w.entries[0].sets[1].weightKg = 60; e.name = "Couché"; f.name = "Mon dossier"
        l.save(r); l.save(w); l.save(e); l.save(f)
        let other = l.workouts[1].id
        l.deleteWorkout(other)
        l.deleteRoutine(l.routines[1].id)
        // Hevy change tout de son côté
        h.workouts = (0..<3).map { workout("w\($0)", day: 28 - $0, title: "Changé", updated: "2026-04-01T10:00:00Z", kg: 99) }
        h.routines = [routine("r1", title: "Changée", updated: "2026-04-01T10:00:00Z"), routine("r2", title: "Changée", updated: "2026-04-01T10:00:00Z")]
        h.folders = [#"{"id":7,"index":0,"title":"Changé","updated_at":"2026-04-01T10:00:00Z"}"#]
        l.merge(try await h.client.everything())
        XCTAssertEqual(l.routines.map(\.name), ["Ma routine"], "la routine supprimée ne revient pas")
        XCTAssertEqual(l.folders.map(\.name), ["Mon dossier"])
        XCTAssertEqual(l.exercises.map(\.name), ["Couché"])
        XCTAssertEqual(l.workouts.map(\.name), ["Ma séance", "Changé"], "celle qui n'a pas été modifiée suit Hevy")
        XCTAssertEqual(l.workouts[0].entries[0].sets[1].weightKg, 60)
        XCTAssertEqual(l.workouts[1].entries[0].sets[1].weightKg, 99)
        XCTAssertFalse(l.workouts.contains { $0.id == other })
    }

    func testErreurEnCoursDeReprise() async {
        let cases: [(String, [Int], HevyError)] = [
            ("workouts?page=2", [500, 500, 500], .status(500)), ("workouts?page=3", [401], .refusedKey), ("routines?page=1", [418], .status(418)),
            ("routine_folders?page=1", [403], .refusedKey), ("exercise_templates?page=1", [503, 503, 503], .status(503)),
        ]
        for (page, codes, expected) in cases {
            let h = server(workouts: 25)
            h.failures[page] = codes
            let e = await error { try await h.client.everything() }
            XCTAssertEqual(e, expected, page)
        }
        let h = server(workouts: 25)
        h.offline = "workouts?page=3"
        let e = await error { try await h.client.everything() }
        XCTAssertEqual(e, .offline)
        XCTAssertFalse((e?.errorDescription ?? "").isEmpty)
    }

    func testHevySurchargePuisReprend() async throws {
        let h = server(workouts: 25)
        h.failures["workouts?page=2"] = [429, 500]
        let s = try await h.client.everything()
        XCTAssertEqual(s.workouts.count, 25)
    }

    func testReponseIllisible() async {
        var c = HevyClient(key: "x")
        c.fetch = { _ in (Data("<html>".utf8), 200) }
        let e = await error { try await c.everything() }
        XCTAssertEqual(e, .unreadable)
    }

    func testSeanceAjouteePendantLaLecture() async throws {
        let h = server(workouts: 20)
        // Une séance arrive entre les pages 1 et 2 : la dixième est donnée deux fois
        h.onRequest = { if $0 == "workouts?page=2" { h.onRequest = nil; h.workouts.insert(self.workout("nouvelle", day: 30), at: 0) } }
        let s = try await h.client.everything()
        XCTAssertEqual(Set(s.workouts.map(\.id)).count, s.workouts.count)
        XCTAssertGreaterThanOrEqual(s.workouts.count, 20)
    }

    func testSeancesManquantesRefusees() async {
        let h = server(workouts: 12)
        h.announced = 15
        let e = await error { try await h.client.everything() }
        XCTAssertEqual(e, .incomplete)
        XCTAssertEqual(h.asked.filter { $0 == "workouts?page=1" }.count, 2, "un deuxième essai avant d'abandonner")
    }

    func testDonneesManquantes() async throws {
        let h = server(workouts: 0)
        h.workouts = [
            #"{"id":"vide","title":null,"start_time":"2026-03-02T11:00:00Z","end_time":"2026-03-02T11:30:00Z"}"#,
            #"{"id":"sans-date","title":"?","start_time":"hier","end_time":"hier"}"#,
            #"{"title":"sans identifiant","start_time":"2026-03-02T11:00:00Z","end_time":"2026-03-02T11:30:00Z"}"#,
            workout("inconnu", template: "SUPPRIME"),
        ]
        h.routines = []
        h.folders = []
        let s = try await h.client.everything()
        XCTAssertEqual(s.skipped, 2)
        var l = GymLibrary()
        l.merge(s)
        XCTAssertEqual(l.workouts.map(\.name), ["Séance", "Dos et biceps"])
        XCTAssertEqual(l.workouts[0].entries, [])
        XCTAssertEqual(l.exercises.map(\.name), ["Développé couché (haltère)"], "exercice absent de Hevy : gardé avec le nom de la séance")
        XCTAssertEqual(l.exercises[0].muscle, .other)
    }

    func testCompteHevyVide() async throws {
        let s = try await FakeHevy().client.everything()
        XCTAssertTrue(s.workouts.isEmpty && s.routines.isEmpty && s.templates.isEmpty)
    }

    func testNouvellesSeancesApresLaReprise() async throws {
        let h = server()
        var l = GymLibrary()
        l.merge(try await h.client.everything())
        l.deleteWorkout(l.workouts[2].id)
        h.workouts.insert(workout("neuve", day: 30, template: "T2"), at: 0)
        let recent = try await h.client.everything().workouts
        XCTAssertEqual(l.unknownExercises(in: recent), ["T2"])
        l.merge(recent: recent, templates: [])
        l.merge(recent: recent, templates: [])
        XCTAssertEqual(l.workouts.compactMap { $0.hevy?.id }, ["neuve", "w0", "w1"])
        XCTAssertEqual(l.exercises.count, 2)
    }

    func testExerciceDejaChoisiDansLaGrandeListe() async throws {
        var l = GymLibrary()
        l.adopt(Exercise(id: "repdb:db-bench-press", name: "Développé couché", muscle: .chest, repdbID: "db-bench-press"))
        l.merge(try await server().client.everything(), matches: HevyMatches(repdb: ["T1": "db-bench-press"]))
        XCTAssertEqual(l.exercises.map(\.id), ["repdb:db-bench-press"])
        XCTAssertEqual(l.workouts[0].entries[0].exerciseID, "repdb:db-bench-press")
    }

    // MARK: Calories

    func testUneSeanceNeCompteJamaisDeuxFois() async throws {
        let h = server()
        var l = GymLibrary()
        let s = try await h.client.everything()
        l.merge(s)
        let page = #"{"page_count":1,"workouts":[\#(h.workouts.joined(separator: ","))]}"#
        let hevy = try HevyResponse.page(from: Data(page.utf8)).sessions.map { $0.classified(["T1": .compound]) }
        func kcal(_ all: [GymSession]) -> Double { all.reduce(0) { $0 + ($1.kcal(weightKg: 70) ?? 0) } }

        // Reprises et lues dans Hevy : une fois chacune, avec les mêmes calories
        XCTAssertEqual(l.sessionChanges.apply(to: hevy).map(\.id), ["w0", "w1", "w2"])
        XCTAssertEqual(kcal(l.sessionChanges.apply(to: hevy)), kcal(hevy))
        XCTAssertEqual(l.sessionChanges.apply(to: hevy + hevy).count, 3, "une séance donnée sur deux pages")
        let byID = Dictionary(uniqueKeysWithValues: l.exercises.map { ($0.id, $0) })
        XCTAssertEqual(l.workouts[0].session(byID), GymSession(id: "w0", title: "Dos et biceps", start: hevy[0].start, end: hevy[0].end, exercises: hevy[0].exercises))

        // Modifiée : celle de Balèze remplace celle de Hevy
        var w = l.workouts[0]
        w.end = w.end.addingTimeInterval(3600)
        l.save(w)
        let changed = l.sessionChanges.apply(to: hevy)
        XCTAssertEqual(changed.count, 3)
        XCTAssertEqual(changed.first { $0.id == "w0" }?.minutes, 120)
        // Supprimée : elle ne compte plus
        l.deleteWorkout(w.id)
        XCTAssertEqual(l.sessionChanges.apply(to: hevy).map(\.id), ["w1", "w2"])
        // Créée dans Balèze : ajoutée une fois
        l.save(Workout(name: "Libre", start: w.start, end: w.end))
        XCTAssertEqual(l.sessionChanges.apply(to: hevy).count, 3)
    }

    // MARK: Fichier

    private func temporaryFile() throws -> GymFile {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return GymFile(url: dir.appendingPathComponent("seances.json"))
    }

    func testEnregistrementDesSeances() async throws {
        let file = try temporaryFile()
        XCTAssertEqual(try file.load(), GymLibrary())
        var l = GymLibrary()
        l.merge(try await server(workouts: 12).client.everything())
        l.deleteWorkout(l.workouts[3].id)
        try file.save(l)
        XCTAssertEqual(try file.load(), l)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.url.deletingLastPathComponent().path), ["seances.json"])
        try file.backup()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.url.deletingLastPathComponent().appendingPathComponent("seances.avant-reprise.json").path))
    }

    func testLectureTolerante() throws {
        let file = try temporaryFile(), dir = file.url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let json = """
        {"version":9,"futur":{"a":1},"exercises":[{"id":"e1","name":"Curl","muscle":"muscle-futur","equipment":"laser","tracking":"autre"},{"name":"sans id"}],
         "routines":[{"id":"r1","days":[1,9],"entries":[{"exerciseID":"e1","sets":[{"type":"myo","reps":8},{"weightKg":"lourd"}]}]}],
         "workouts":[{"id":"w1","start":700000000,"entries":[{"exerciseID":"e1"}]},{"id":"w2","start":"hier"}]}
        """
        try Data(json.utf8).write(to: file.url)
        let l = try file.load()
        XCTAssertEqual(l.exercises.map(\.muscle), [.other])
        XCTAssertEqual(l.exercises[0].tracking, .weightReps)
        XCTAssertEqual(l.routines[0].days, [1])
        XCTAssertEqual(l.routines[0].entries[0].sets.map(\.type), [.normal, .normal])
        XCTAssertEqual(l.workouts.map(\.id), ["w1"])
        // L'original est gardé, puisque tout n'a pas pu être lu
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("seances.illisible.json")), Data(json.utf8))
    }

    func testFichierAbime() throws {
        let file = try temporaryFile(), dir = file.url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("pas du json".utf8).write(to: file.url)
        XCTAssertEqual(try file.load(), GymLibrary())
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("seances.illisible.json")), Data("pas du json".utf8))
    }

    // MARK: Titres et statistiques

    func testTitres() {
        func t(_ s: String) -> [String] { let g = GymTitle(s); return [g.name, g.detail, g.day.map(String.init) ?? ""] }
        XCTAssertEqual(t("Vendredi - Full body C (Haut des pecs + Chaîne postérieure)"), ["Full body C", "Haut des pecs et chaîne postérieure", "5"])
        XCTAssertEqual(t("Lundi (Dos + Biceps + Abdos)"), ["Dos, biceps et abdos", "", "1"])
        XCTAssertEqual(t("Vendredi — Épaules + Dos"), ["Épaules et dos", "", "5"])
        XCTAssertEqual(t("Maison - Cardio Jambes + Abdos (300 kcal)"), ["Maison - Cardio Jambes et abdos", "300 kcal", ""])
        XCTAssertEqual(t("Tempo"), ["Tempo", "", ""])
        XCTAssertEqual(t("Lundigym"), ["Lundigym", "", ""])
        XCTAssertEqual(t("Lundi"), ["Lundi", "", "1"])
        XCTAssertEqual(t(""), ["Séance", "", ""])
        XCTAssertEqual(GymTitle.exercise("Curl Biceps (Barre EZ)"), "Curl biceps (barre EZ)")
        XCTAssertEqual(GymTitle.exercise("Rowing Barre T"), "Rowing barre T")
    }

    func testProchaineSeance() throws {
        var l = GymLibrary()
        l.folders = [RoutineFolder(id: "f", name: "Actuel")]
        l.routines = [Routine(id: "vieux", name: "Vieux", days: [3]), Routine(id: "a", name: "A", folderID: "f", days: [1]), Routine(id: "b", name: "B", folderID: "f", days: [3])]
        let wednesday = try XCTUnwrap(DateKey.date("2026-12-30"))
        XCTAssertEqual(l.nextRoutine(wednesday)?.routine.id, "b", "les dossiers passent en premier")
        XCTAssertEqual(l.nextRoutine(wednesday)?.days, 0)
        l.routines.removeFirst()
        l.workouts = [Workout(name: "B", start: wednesday, end: wednesday.addingTimeInterval(3000), routineID: "b")]
        XCTAssertEqual(l.nextRoutine(wednesday)?.routine.id, "a")
        XCTAssertEqual(l.nextRoutine(wednesday)?.days, 5)
        XCTAssertEqual(l.usualMinutes(l.routines[1]), 50)
        l.routines = [l.routines[1]]
        XCTAssertEqual(l.nextRoutine(wednesday)?.days, 7)
        l.routines = [Routine(name: "Libre")]
        XCTAssertNil(l.nextRoutine(wednesday))
    }

    func testSeriesParMuscle() throws {
        let monday = try XCTUnwrap(DateKey.date("2026-12-21")), sunday = try XCTUnwrap(DateKey.date("2026-12-27"))
        XCTAssertEqual(GymWeek.weekday(monday), 1)
        XCTAssertEqual(GymWeek.weekday(sunday), 7)
        var l = GymLibrary()
        l.exercises = [Exercise(id: "p", name: "Pompes", muscle: .chest), Exercise(id: "d1", name: "Tirage", muscle: .lats), Exercise(id: "d2", name: "Rowing", muscle: .upperBack),
                       Exercise(id: "c", name: "Tapis", muscle: .cardio)]
        func e(_ id: String, _ n: Int) -> ExerciseEntry { ExerciseEntry(exerciseID: id, sets: [LoggedSet(type: .warmup)] + Array(repeating: LoggedSet(), count: n)) }
        l.workouts = [Workout(name: "", start: sunday, end: sunday, entries: [e("p", 4), e("c", 1)]), Workout(name: "", start: monday, end: monday, entries: [e("d1", 3), e("d2", 2)]),
                      Workout(name: "", start: monday.addingTimeInterval(-86400), end: monday, entries: [e("p", 9)])]
        let sets = l.setsByMuscle(in: GymWeek.interval(sunday))
        XCTAssertEqual(sets.map(\.muscle), ["Dos", "Pecs"])
        XCTAssertEqual(sets.map(\.sets), [5, 4])
        XCTAssertEqual(l.setsByMuscle(in: GymWeek.interval(sunday, offset: -1)).map(\.sets), [9])
    }

    func testTextesDesSeries() {
        let e = ExerciseEntry(exerciseID: "x", restSeconds: 120, sets: [LoggedSet(type: .warmup, weightKg: 60, reps: 10)]
            + Array(repeating: LoggedSet(weightKg: 130, repMin: 8, repMax: 12), count: 3))
        XCTAssertEqual(GymText.plan(e, .weightReps), "3 × 8 à 12 · 130 kg · repos 2:00")
        let d = ExerciseEntry(exerciseID: "x", sets: [LoggedSet(weightKg: 57.5, reps: 12), LoggedSet(weightKg: 60, reps: 12), LoggedSet(weightKg: 60, reps: 10)])
        XCTAssertEqual(GymText.done(d, .weightReps), "57,5 kg × 12 · 60 kg × 12, 10")
        XCTAssertEqual(GymText.best(d, .weightReps), "60 kg")
        XCTAssertEqual(GymText.one(LoggedSet(seconds: 600, meters: 1300), .distanceDuration), "10:00 · 1,3 km")
        XCTAssertEqual(GymText.volume(12_234), "12,2 t")
        XCTAssertEqual(GymText.about(58), "1 h")
        XCTAssertEqual(GymText.minutes(75), "1 h 15")
        XCTAssertTrue(GymText.matches("Développé couché (haltères)", "halteres develop"))
    }

    func testSupersets() {
        var e = (0..<5).map { ExerciseEntry(exerciseID: "\($0)") }
        e.setLinked(true, 1)
        e.setLinked(true, 2)
        XCTAssertEqual(e.map(\.superset), [nil, 1, 1, 1, nil])
        e.setLinked(true, 4)
        XCTAssertEqual(e.map(\.superset), [nil, 1, 1, 1, nil], "le dernier n'a pas de suivant")
        e.setLinked(false, 2)
        XCTAssertEqual(e.map(\.superset), [nil, 1, 1, nil, nil])
        e.setLinked(true, 3)
        XCTAssertEqual(e.map(\.superset), [nil, 1, 1, 2, 2])
        e.setLinked(true, 2)
        XCTAssertEqual(e.map(\.superset), [nil, 1, 1, 1, 1])
        e.move(fromOffsets: [0], toOffset: 3)
        e.tidySupersets()
        XCTAssertEqual(e.map(\.superset), [1, 1, nil, 2, 2])
    }

    func testFourchetteDeReps() {
        var s = LoggedSet(reps: 12)
        s.high = 15
        XCTAssertEqual([s.repMin, s.repMax], [12, 15])
        XCTAssertNil(s.reps)
        s.low = 10
        XCTAssertEqual(GymText.target(s), "10 à 15")
        s.high = nil
        XCTAssertEqual(s.reps, 10)
        XCTAssertEqual(GymText.target(s), "10")
    }

    func testTableDesNomsPlusRecente() {
        var l = GymLibrary(), f = RepDBFrench()
        l.exercises = [Exercise(id: "hevy:T1", name: "Old", hevy: HevyOrigin(id: "T1", title: "Old")), Exercise(id: "repdb:x", name: "English", repdbID: "x"),
                       Exercise(id: "hevy:T2", name: "Le mien", hevy: HevyOrigin(id: "T2", title: "Le Mien"), edited: true),
                       Exercise(id: "hevy:T3", name: "Titre français de Hevy", hevy: HevyOrigin(id: "T3", title: "English"))]
        f.names = ["x": "Français"]; f.hevy = ["T1": "a", "T2": "b"]; f.hevyNames = ["T1": "Nouveau", "T2": "Nouveau", "T3": "Nouveau"]
        l.apply(f)
        XCTAssertEqual(l.exercises.map(\.name), ["Nouveau", "Français", "Le mien", "Titre français de Hevy"])
        XCTAssertEqual(l.exercises.map(\.repdbID), ["a", "x", "b", nil])
    }

    func testFichesRepDB() throws {
        let json = """
        {"exercises":[{"id":"essai","name_en":"Test Press","category":"strength","force_type":"push","equipment":"lat_pulldown_machine","is_bodyweight":false,
          "primary_muscles":["gluteus_maximus","quadriceps"],"secondary_muscles":["hamstrings","gluteus_medius"],"instructions_en":["Un.","Deux."],
          "images":{"flat":{"peak":"images/flat/b.webp","start":"images/flat/a.webp"}}},{"id":"nu","name_en":"Nu"}]}
        """
        let all = try RepDBExercise.list(from: Data(json.utf8))
        XCTAssertEqual(all[0].muscle, .quadriceps)
        XCTAssertEqual(all[0].others, [.glutes, .hamstrings])
        XCTAssertEqual(all[0].equipment, .cable)
        XCTAssertEqual(all[0].images, ["images/flat/a.webp", "images/flat/b.webp"])
        XCTAssertEqual(all[1].images, [])
        let french = try JSONDecoder().decode(RepDBFrench.self, from: Data(#"{"names":{"essai":"Essai"}}"#.utf8))
        XCTAssertEqual(all.map { Exercise($0, french: french).name }, ["Essai", "Nu"])
    }
}
