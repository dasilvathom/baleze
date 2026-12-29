#if DEBUG
import Foundation

/// Données d'essai pour le simulateur. Aucune vraie séance ici : ce dépôt est public.
/// - « -essai » : données gardées dans des fichiers à part
/// - « -essai-neuf » : repart en plus de fichiers vides
/// - « -essai-seances » : avec « -essai-neuf », 4 routines et 34 séances comme celles reprises de Hevy
/// - « -seances-130 » : 130 séances sur dix mois, avec des charges qui progressent
/// - « -sans-internet » : RepDB et GitHub ne répondent pas
enum DemoGym {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let file = GymFile(url: URL.applicationSupportDirectory.appendingPathComponent("seances-essai.json"))
    static let live = LiveFile(url: URL.applicationSupportDirectory.appendingPathComponent("seance-essai-en-cours.json"))
    static let journal = URL.applicationSupportDirectory.appendingPathComponent("journal-essai.json")
    static let health = URL.applicationSupportDirectory.appendingPathComponent("sante-essai.json")
    static let follow = URL.applicationSupportDirectory.appendingPathComponent("suivi-essai.json")
    static let isOn = arguments.contains("-essai")
    /// « -analyse-essai » : une semaine d'aliments avec deux jours de fête, des pas et des pesées.
    static let hasFood = isOn && arguments.contains("-analyse-essai")

    static var walk: [String: Int] { Dictionary(uniqueKeysWithValues: DateKey.before(DateKey.from(Date()), count: 30).enumerated().map { ($1, 6000 + $0 % 5 * 900) }) }
    static var weighIns: [WeighIn] { (0..<28).map { WeighIn(date: Date().addingTimeInterval(-Double($0) * 86400), kg: 78 + Double($0) * 0.075 + ($0 % 2 == 0 ? 0.2 : -0.2)) } }

    private static func writeFood() {
        let today = DateKey.from(Date()), eaten: [Double] = [2180, 2240, 2950, 2700, 2190, 2230, 2160]
        var j = Journal(today: DateKey.adding(-7, to: today))
        j.setPhase(.cut); j.setProfile(sex: .male, birthYear: 1990); j.setBody(weightKg: 78, heightCm: 178); j.setSteps(enabled: true)
        for (i, k) in eaten.enumerated() {
            j.setDay(.dietSport2)
            j.add(name: "Repas", macros: Macros(kcal: k, prot: 158, gluc: 225, lip: 68 + max(k - 2300, 0) / 9, fibr: 24))
            j.rollOver(to: DateKey.adding(i - 6, to: today))
        }
        try? FileManager.default.createDirectory(at: journal.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(j).write(to: journal, options: .atomic)
    }

    static func install() {
        guard isOn else { return }
        if arguments.contains("-essai-neuf") { UserDefaults.standard.removeObject(forKey: "dossiers-ouverts-essai") }
        DemoGitHub.install(arguments)
        if arguments.contains("-essai-neuf") { for url in [file.url, live.url, journal, health, follow] { try? FileManager.default.removeItem(at: url) } }
        if hasFood && arguments.contains("-essai-neuf") { writeFood() }
        if arguments.contains("-essai-neuf"), many || arguments.contains("-essai-seances") { try? file.save(library) }
        if arguments.contains("-essai-neuf") { UserDefaults.standard.removeObject(forKey: "avis-notifies-essai") }
    }

    private static let many = arguments.contains("-seances-130")

    private static func exercise(_ id: String, _ name: String, _ title: String, _ muscle: Muscle, _ others: [Muscle], _ equipment: Equipment, _ tracking: Tracking = .weightReps) -> Exercise {
        Exercise(id: "hevy:\(id)", name: name, muscle: muscle, others: others, equipment: equipment, tracking: tracking, hevy: HevyOrigin(id: id, title: title), isCustom: id == "essai-perso")
    }

    private static let exercises = [
        exercise("D57C2EC7", "Relevé de bassin (barre)", "Hip Thrust (Barbell)", .glutes, [.hamstrings], .barbell),
        exercise("0EB695C9", "Presse à cuisses horizontale (machine)", "Leg Press Horizontal (Machine)", .quadriceps, [.glutes, .hamstrings], .machine),
        exercise("3601968B", "Développé couché (haltères)", "Bench Press (Dumbbell)", .chest, [.triceps, .shoulders], .dumbbell),
        exercise("6A6C31A5", "Tirage poitrine (poulie)", "Lat Pulldown (Cable)", .lats, [.biceps, .upperBack], .cable),
        exercise("422B08F1", "Élévation latérale (haltères)", "Lateral Raise (Dumbbell)", .shoulders, [], .dumbbell),
        exercise("01A35BF9", "Curl biceps (barre EZ)", "EZ Bar Biceps Curl", .biceps, [.forearms], .barbell),
        exercise("93A552C6", "Extension triceps (poulie)", "Triceps Pushdown", .triceps, [], .machine),
        exercise("11A123F3", "Leg curl assis (machine)", "Seated Leg Curl (Machine)", .hamstrings, [], .machine),
        exercise("C6C9B8A0", "Planche", "Plank", .abdominals, [], .bodyweight, .duration),
        exercise("392887AA", "Pompes", "Push Up", .chest, [.triceps, .shoulders, .abdominals], .bodyweight, .reps),
        exercise("243710DE", "Tapis de course", "Treadmill", .cardio, [], .machine, .distanceDuration),
        exercise("essai-perso", "Mon exercice", "Mon exercice", .abdominals, [], .other, .reps),
    ]

    private static let plans: [(id: String, name: String, detail: String, day: Int?, folder: String?, minutes: Double, list: [(Int, Double, Int)])] = [
        ("r1", "Haut du corps", "Pecs et dos", 1, "salle", 57, [(10, 0, 0), (2, 22, 12), (3, 55, 12), (4, 8, 15), (5, 25, 12), (6, 20, 12)]),
        ("r2", "Bas du corps", "Fessiers et quadriceps", 3, "salle", 62, [(0, 120, 12), (1, 150, 10), (7, 60, 12), (8, 0, 0)]),
        ("r3", "Corps entier", "", 5, "salle", 49, [(0, 110, 12), (2, 20, 12), (3, 50, 12), (11, 0, 20)]),
        ("r4", "Cardio maison", "Jambes et abdos", nil, "maison", 21, [(9, 0, 15), (8, 0, 0)]),
    ]

    private static func set(_ x: (Int, Double, Int), planned: Bool, _ n: Int, _ share: Double) -> LoggedSet {
        let warmup = n == 0 && x.1 > 100
        var s = LoggedSet(type: warmup ? .warmup : .normal)
        switch exercises[x.0].tracking {
        case .duration: s.seconds = 60
        case .distanceDuration: s.seconds = 600; s.meters = 1000
        default:
            if x.1 > 0 { s.weightKg = ((warmup ? x.1 / 2 : x.1) * share * 2).rounded() / 2 }
            if planned { s.repMin = x.2 - 4; s.repMax = x.2 } else { s.reps = Double(x.2 - max(n - 2, 0)) }
        }
        return s
    }

    /// `share` : part des charges d'aujourd'hui, pour les séances d'il y a quelques mois.
    private static func entries(_ p: Int, planned: Bool, _ share: Double = 1) -> [ExerciseEntry] {
        plans[p].list.enumerated().map { i, x in
            ExerciseEntry(exerciseID: exercises[x.0].id, note: i == 1 ? "Garde le dos à plat." : "", superset: p == 0 && i >= 4 ? 0 : nil, restSeconds: planned ? (x.1 > 50 ? 120 : 75) : nil,
                          sets: (0..<(x.0 == 10 ? 1 : x.1 > 100 ? 4 : 3)).map { set(x, planned: planned, $0, share) })
        }
    }

    private static var library: GymLibrary {
        var l = GymLibrary()
        l.exercises = exercises
        l.folders = [RoutineFolder(id: "salle", name: "Salle"), RoutineFolder(id: "maison", name: "Maison")]
        l.routines = plans.indices.map { p in
            Routine(id: plans[p].id, name: plans[p].name, detail: plans[p].detail, folderID: plans[p].folder, days: plans[p].day.map { [$0] } ?? [],
                    entries: entries(p, planned: true), hevy: HevyOrigin(id: plans[p].id))
        }
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        l.workouts = (0..<(many ? 130 : 34)).map { i in
            let p = i % 4, day = calendar.date(byAdding: .day, value: -(i * 2), to: today)!
            // Celle du jour vient de finir, pour ne jamais être dans le futur
            let start = i == 0 ? max(today, Date().addingTimeInterval(-3600)) : day.addingTimeInterval(18 * 3600)
            let end = i == 0 ? min(start.addingTimeInterval(plans[p].minutes * 60), Date()) : start.addingTimeInterval(plans[p].minutes * 60)
            return Workout(name: plans[p].name, detail: plans[p].detail, note: i == 0 ? "Bonne séance" : "", start: start, end: end, routineID: plans[p].id,
                           entries: entries(p, planned: false, many ? 1 - Double(i) / 260 + Double(i % 3) * 0.04 : 1), hevy: HevyOrigin(id: "w\(i)"))
        }
        return l
    }
}
#endif
