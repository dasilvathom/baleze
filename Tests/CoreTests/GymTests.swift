import SwiftUI
import XCTest
@testable import MacroCore

final class GymTests: XCTestCase {
    /// Bibliothèque reprise de Hevy avant le retrait du lien, telle qu'elle est enregistrée.
    private func old(_ n: Int = 3) -> String {
        let workouts = (0..<n).map { i in
            #"{"id":"W\#(i)","hevy":{"id":"w\#(i)","title":"Lundi (Dos + Biceps)","updated":700000000},"name":"Dos et biceps","detail":"","note":"","edited":false,"routineID":"R1","start":\#(790000000 - i * 86400),"end":\#(790003600 - i * 86400),"#
                + #""entries":[{"id":"00000000-0000-0000-0000-0000000000\#(10 + i)","exerciseID":"hevy:T1","note":"","sets":[{"id":"00000000-0000-0000-0000-0000000001\#(10 + i)","type":"normal","weightKg":50,"reps":12}]}]}"#
        }.joined(separator: ",")
        return #"""
        {"version":1,"imported":820260940.2,"deletedHevy":["parti"],"settings":{},"folders":[{"id":"F","name":"Salle","edited":false,"hevy":{"id":"7","title":"Salle"}}],
         "exercises":[{"id":"hevy:T1","name":"Développé couché (haltère)","muscle":"chest","others":["triceps","shoulders"],"equipment":"dumbbell","tracking":"weight_reps","repdbID":"db-bench-press","isCustom":false,"edited":false,"hevy":{"id":"T1","title":"Bench Press (Dumbbell)"}}],
         "routines":[{"id":"R1","name":"Full body A","detail":"","folderID":"F","days":[1],"edited":false,"hevy":{"id":"r1","title":"Lundi - Full body A"},"entries":[{"id":"00000000-0000-0000-0000-000000000001","exerciseID":"hevy:T1","note":"Dos plat","superset":1,"restSeconds":120,"sets":[]}]}],
         "workouts":[\#(workouts)]}
        """#
    }

    private func library(_ n: Int = 3) throws -> GymLibrary { try JSONDecoder().decode(GymLibrary.self, from: Data(old(n).utf8)) }

    // MARK: Séances reprises de Hevy

    func testSeancesReprisesConservees() throws {
        let l = try library(12)
        XCTAssertEqual(l.workouts.map { $0.hevy?.id }, (0..<12).map { "w\($0)" })
        XCTAssertEqual(l.workouts[0].entries[0].exerciseID, "hevy:T1")
        XCTAssertEqual(l.exercises[0].hevy, HevyOrigin(id: "T1", title: "Bench Press (Dumbbell)"))
        XCTAssertEqual([l.exercises[0].muscle] + l.exercises[0].others, [.chest, .triceps, .shoulders])
        XCTAssertEqual(l.routines[0].hevy?.id, "r1")
        XCTAssertEqual([l.routines[0].entries[0].note, l.folders[0].name], ["Dos plat", "Salle"])
        XCTAssertEqual(try JSONDecoder().decode(GymLibrary.self, from: JSONEncoder().encode(l)), l)
    }

    // MARK: Calories

    func testSeancesRecentes() throws {
        var l = try library()
        let now = l.workouts[0].end
        // Les identifiants repris servent au calcul, comme avant
        let first = GymSession(id: "w0", title: "Dos et biceps", start: l.workouts[0].start, end: now,
                               exercises: [GymExercise(templateID: "T1", kind: .compound, sets: [GymSet(weightKg: 50, reps: 12)])])
        XCTAssertEqual(l.recentSessions(now: now).map(\.id), ["w0", "w1", "w2"])
        XCTAssertEqual(l.recentSessions(now: now)[0], first)
        // Modifiée, supprimée, ajoutée : les dépenses suivent
        var w = l.workouts[0]
        w.end = w.end.addingTimeInterval(3600)
        l.save(w)
        XCTAssertEqual(l.recentSessions(now: now).map(\.minutes), [120, 60, 60])
        l.deleteWorkout(w.id)
        XCTAssertEqual(l.recentSessions(now: now).map(\.id), ["w1", "w2"])
        l.save(Workout(id: "libre", name: "Libre", start: w.start, end: w.end))
        XCTAssertEqual(l.recentSessions(now: now).map(\.id), ["libre", "w1", "w2"])
        XCTAssertEqual(l.recentSessions(now: now.addingTimeInterval(100 * 86400)), [])
    }

    // MARK: Fichier

    private func temporaryFile() throws -> GymFile {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return GymFile(url: dir.appendingPathComponent("seances.json"))
    }

    func testEnregistrementDesSeances() throws {
        let file = try temporaryFile()
        XCTAssertEqual(try file.load(), GymLibrary())
        var l = try library(12)
        l.deleteWorkout(l.workouts[3].id)
        try file.save(l)
        XCTAssertEqual(try file.load(), l)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.url.deletingLastPathComponent().path), ["seances.json"])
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
        l.exercises = [Exercise(id: "hevy:T1", name: "Curl (haltère)", hevy: HevyOrigin(id: "T1", title: "Curl (Haltère)")), Exercise(id: "repdb:x", name: "English", repdbID: "x"),
                       Exercise(id: "repdb:y", name: "Le mien", repdbID: "y", edited: true)]
        f.names = ["x": "Français", "y": "Autre", "a": "Curl (haltères)"]; f.hevy = ["T1": "a"]
        l.apply(f)
        XCTAssertEqual(l.exercises.map(\.name), ["Curl (haltère)", "Français", "Le mien"], "un exercice repris garde son nom")
        XCTAssertEqual(l.exercises.map(\.repdbID), ["a", "x", "y"])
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
