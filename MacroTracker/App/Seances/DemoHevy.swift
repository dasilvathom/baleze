#if DEBUG
import Foundation

/// Faux compte Hevy pour essayer l'app dans le simulateur. Aucune vraie séance ici : ce dépôt est public.
/// - « -hevy-essai » : compte déjà connecté, séances gardées dans un fichier à part
/// - « -hevy-neuf » : repart en plus d'un fichier vide
/// - « -sans-internet » : ni Hevy ni RepDB ne répondent
/// - « -seances-130 » : 130 séances sur dix mois, avec des charges qui progressent
/// - « -hevy-panne » : la troisième page ne répond pas
enum DemoHevy {
    private static let arguments = ProcessInfo.processInfo.arguments
    private static let key = "essai"
    static let file = GymFile(url: URL.applicationSupportDirectory.appendingPathComponent("seances-essai.json"))
    static let live = LiveFile(url: URL.applicationSupportDirectory.appendingPathComponent("seance-essai-en-cours.json"))
    static let journal = URL.applicationSupportDirectory.appendingPathComponent("journal-essai.json")
    static let health = URL.applicationSupportDirectory.appendingPathComponent("sante-essai.json")
    static let follow = URL.applicationSupportDirectory.appendingPathComponent("suivi-essai.json")
    static let isOn = arguments.contains("-hevy-essai")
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
        guard isOn else {
            if HevyKey.read() == key { HevyKey.delete() }
            return
        }
        _ = HevyKey.save(key)
        HevyClient.network = { try answer($0) }
        if arguments.contains("-hevy-neuf") { UserDefaults.standard.removeObject(forKey: "dossiers-ouverts-essai") }
        DemoGitHub.install(arguments)
        if arguments.contains("-hevy-neuf") { for url in [file.url, live.url, journal, health, follow] { try? FileManager.default.removeItem(at: url) } }
        if hasFood && arguments.contains("-hevy-neuf") { writeFood() }
        if arguments.contains("-hevy-neuf") { UserDefaults.standard.removeObject(forKey: "avis-notifies-essai") }
    }

    /// Identifiant Hevy, nom français, nom anglais, muscle, autres muscles, matériel, type.
    private static let templates: [(String, String, String, String, [String], String, String)] = [
        ("D57C2EC7", "Relevé De Bassin (Barre)", "Hip Thrust (Barbell)", "glutes", ["hamstrings"], "barbell", "weight_reps"),
        ("0EB695C9", "Presse À Cuisses Horizontale (Machine)", "Leg Press Horizontal (Machine)", "quadriceps", ["glutes", "hamstrings"], "machine", "weight_reps"),
        ("3601968B", "Développé Couché (Haltères)", "Bench Press (Dumbbell)", "chest", ["triceps", "shoulders"], "dumbbell", "weight_reps"),
        ("6A6C31A5", "Tirage Poitrine (Poulie)", "Lat Pulldown (Cable)", "lats", ["biceps", "upper_back"], "machine", "weight_reps"),
        ("422B08F1", "Élévation Latérale (Haltères)", "Lateral Raise (Dumbbell)", "shoulders", [], "dumbbell", "weight_reps"),
        ("01A35BF9", "Curl Biceps (Barre EZ)", "EZ Bar Biceps Curl", "biceps", ["forearms"], "barbell", "weight_reps"),
        ("93A552C6", "Extension Triceps (Poulie)", "Triceps Pushdown", "triceps", [], "machine", "weight_reps"),
        ("11A123F3", "Leg Curl Assis (Machine)", "Seated Leg Curl (Machine)", "hamstrings", [], "machine", "weight_reps"),
        ("C6C9B8A0", "Planche", "Plank", "abdominals", [], "none", "duration"),
        ("392887AA", "Pompes", "Push Up", "chest", ["triceps", "shoulders", "abdominals"], "none", "bodyweight_reps"),
        ("243710DE", "Tapis De Course", "Treadmill", "cardio", [], "machine", "distance_duration"),
        ("essai-perso", "Mon exercice", "Mon exercice", "abdominals", [], "other", "reps_only"),
    ]

    private static let plans: [(id: String, title: String, folder: Int?, start: Double, list: [(Int, Double, Int)])] = [
        ("r1", "Lundi - Haut du corps (Pecs + Dos)", 1, 57, [(10, 0, 0), (2, 22, 12), (3, 55, 12), (4, 8, 15), (5, 25, 12), (6, 20, 12)]),
        ("r2", "Mercredi - Bas du corps (Fessiers + Quadriceps)", 1, 62, [(0, 120, 12), (1, 150, 10), (7, 60, 12), (8, 0, 0)]),
        ("r3", "Vendredi - Corps entier", 1, 49, [(0, 110, 12), (2, 20, 12), (3, 50, 12), (11, 0, 20)]),
        ("r4", "Cardio maison (Jambes + Abdos)", 2, 21, [(9, 0, 15), (8, 0, 0)]),
    ]

    private static func set(_ x: (Int, Double, Int), planned: Bool, _ n: Int) -> [String: Any] {
        var s: [String: Any] = ["type": n == 0 && x.1 > 100 ? "warmup" : "normal"]
        switch templates[x.0].6 {
        case "duration": s["duration_seconds"] = 60
        case "distance_duration": s["duration_seconds"] = 600; s["distance_meters"] = 1000
        default:
            if x.1 > 0 { s["weight_kg"] = n == 0 && x.1 > 100 ? x.1 / 2 : x.1 }
            if planned { s["rep_range"] = ["start": x.2 - 4, "end": x.2] } else { s["reps"] = x.2 - max(n - 2, 0) }
        }
        return s
    }

    private static func entries(_ p: Int, planned: Bool) -> [[String: Any]] {
        plans[p].list.enumerated().map { i, x in
            var e: [String: Any] = ["title": planned ? templates[x.0].2 : templates[x.0].1, "exercise_template_id": templates[x.0].0,
                                    "notes": i == 1 ? "Garde le dos à plat." : "",
                                    "sets": (0..<(x.0 == 10 ? 1 : x.1 > 100 ? 4 : 3)).map { set(x, planned: planned, $0) }]
            if planned { e["rest_seconds"] = x.1 > 50 ? 120 : 75 }
            if p == 0 && i >= 4 { e["superset_id"] = 0 }
            return e
        }
    }

    private static let workouts: [[String: Any]] = {
        let iso = ISO8601DateFormatter(), calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let many = arguments.contains("-seances-130")
        return (0..<(many ? 130 : 34)).map { i in
            let p = [0, 1, 2, 3][i % 4], day = calendar.date(byAdding: .day, value: -(i * 2), to: today)!
            // Celle du jour vient de finir, pour ne jamais être dans le futur
            let start = i == 0 ? max(today, Date().addingTimeInterval(-3600)) : day.addingTimeInterval(18 * 3600)
            let end = i == 0 ? min(start.addingTimeInterval(plans[p].start * 60), Date()) : start.addingTimeInterval(plans[p].start * 60)
            return ["id": "w\(i)", "title": plans[p].title, "description": i == 0 ? "Bonne séance" : "", "routine_id": plans[p].id,
                    "start_time": iso.string(from: start), "end_time": iso.string(from: end), "updated_at": iso.string(from: end),
                    "exercises": many ? lighter(entries(p, planned: false), 1 - Double(i) / 260 + Double(i % 3) * 0.04) : entries(p, planned: false)]
        }
    }()

    /// Charges d'il y a quelques mois, au demi-kilo.
    private static func lighter(_ list: [[String: Any]], _ k: Double) -> [[String: Any]] {
        list.map { e in
            var e = e
            e["sets"] = (e["sets"] as? [[String: Any]])?.map { s in
                var s = s
                if let kg = s["weight_kg"] as? Double { s["weight_kg"] = (kg * k * 2).rounded() / 2 }
                return s
            }
            return e
        }
    }

    private static func answer(_ r: URLRequest) throws -> (Data, Int) {
        if arguments.contains("-sans-internet") { throw URLError(.notConnectedToInternet) }
        let path = r.url?.path ?? "", query = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func number(_ name: String) -> Int { query.first { $0.name == name }?.value.flatMap(Int.init) ?? 1 }
        let all: [[String: Any]], key: String
        switch path {
        case "/v1/workouts/count": return (try JSONSerialization.data(withJSONObject: ["workout_count": workouts.count]), 200)
        case "/v1/workouts": (all, key) = (workouts, "workouts")
        case "/v1/routines":
            key = "routines"
            all = plans.indices.map { p in
                var o: [String: Any] = ["id": plans[p].id, "title": plans[p].title, "updated_at": "2026-12-01T10:00:00Z", "exercises": entries(p, planned: true)]
                if let f = plans[p].folder { o["folder_id"] = f }
                return o
            }
        case "/v1/routine_folders": (all, key) = ([["id": 1, "index": 0, "title": "Salle"], ["id": 2, "index": 1, "title": "Maison"]], "routine_folders")
        case "/v1/exercise_templates":
            key = "exercise_templates"
            all = templates.map { ["id": $0.0, "title": $0.2, "type": $0.6, "primary_muscle_group": $0.3, "secondary_muscle_groups": $0.4, "equipment": $0.5,
                                   "is_custom": $0.0 == "essai-perso"] }
        default: return (Data(), 404)
        }
        let size = number("pageSize"), page = number("page"), count = max(1, (all.count + size - 1) / size)
        if key == "workouts" && page == 3 && arguments.contains("-hevy-panne") { throw URLError(.networkConnectionLost) }
        guard page <= count else { return (Data(), 404) }
        let part = Array(all.dropFirst((page - 1) * size).prefix(size))
        return (try JSONSerialization.data(withJSONObject: ["page": page, "page_count": count, key: part]), 200)
    }
}
#endif
