import Foundation

enum HevyError: LocalizedError, Equatable {
    case refusedKey, status(Int), offline, unreadable, incomplete

    var errorDescription: String? {
        switch self {
        case .refusedKey: return "Hevy refuse cette clé. Vérifie-la, et vérifie que ton abonnement Hevy Pro est actif."
        case .status(let code): return "Hevy ne répond pas correctement (erreur \(code)). Réessaie plus tard."
        case .offline: return "Connexion à Hevy impossible. Vérifie ta connexion internet."
        case .unreadable: return "La réponse de Hevy est illisible."
        case .incomplete: return "Hevy n'a pas donné toutes tes séances. Réessaie."
        }
    }
}

/// Tout ce qu'une reprise lit chez Hevy.
struct HevySnapshot {
    var workouts: [HevyWorkout] = []
    var routines: [HevyRoutine] = []
    var folders: [HevyFolder] = []
    var templates: [HevyTemplate] = []
    /// Éléments que Hevy a envoyés sans date ou sans identifiant lisible.
    var skipped = 0
}

/// Lecture de l'API publique de Hevy. Ne modifie jamais rien chez Hevy.
struct HevyClient {
    /// Envoie la demande et renvoie la réponse avec son code HTTP. Remplacé dans les tests.
    typealias Fetch = (URLRequest) async throws -> (Data, Int)

    let key: String
    var fetch: Fetch = HevyClient.network
    /// Attente avant de réessayer quand Hevy est surchargé.
    var pause: UInt64 = 2_000_000_000

    /// Internet, ou les réponses d'essai des tests d'écran.
    static var network: Fetch = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func request(_ path: String, query: String = "", key: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.hevyapp.com/v1/\(path)\(query)")!)
        request.setValue(key, forHTTPHeaderField: "api-key")
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }

    /// Lit tout, ou échoue sans rien rendre. `progress` : pages de séances lues, sur le total.
    func everything(progress: @escaping (Int, Int) async -> Void = { _, _ in }) async throws -> HevySnapshot {
        var all = HevySnapshot()
        // Une séance ajoutée ou supprimée pendant la lecture décale les pages : on compare au nombre annoncé
        for attempt in 0..<2 {
            let expected = try await workoutCount()
            let read = try await list("workouts", size: 10, as: HevyWorkout.self, progress: progress)
            all.workouts = read.items
            all.skipped = read.skipped
            if read.items.count + read.skipped >= expected { break }
            if attempt == 1 { throw HevyError.incomplete }
        }
        let routines = try await list("routines", size: 10, as: HevyRoutine.self)
        let folders = try await list("routine_folders", size: 10, as: HevyFolder.self)
        all.routines = routines.items
        all.folders = folders.items
        all.skipped += routines.skipped + folders.skipped
        all.templates = try await templates()
        return all
    }

    func templates() async throws -> [HevyTemplate] { try await list("exercise_templates", size: 100, as: HevyTemplate.self).items }

    private func workoutCount() async throws -> Int {
        struct Count: Decodable { let workout_count: Int }
        guard let data = try await get("workouts/count") else { return 0 }
        guard let count = try? JSONDecoder().decode(Count.self, from: data) else { throw HevyError.unreadable }
        return count.workout_count
    }

    /// Toutes les pages, sans doublon.
    private func list<T: HevyItem>(_ path: String, size: Int, as: T.Type, progress: (Int, Int) async -> Void = { _, _ in }) async throws -> (items: [T], skipped: Int) {
        var items: [T] = [], seen = Set<String>(), skipped = 0, number = 1, count = 1
        repeat {
            guard let data = try await get(path, query: "?page=\(number)&pageSize=\(size)") else {
                // Hevy répond 404 quand la liste est vide, ou quand elle a raccourci entre deux pages
                break
            }
            guard let page = try? JSONDecoder().decode(HevyPage<T>.self, from: data) else { throw HevyError.unreadable }
            for item in page.items where seen.insert(item.id).inserted { items.append(item) }
            skipped += page.skipped
            count = page.count
            await progress(number, max(count, number))
            number += 1
        } while number <= count
        return (items, skipped)
    }

    /// nil si Hevy répond que la page n'existe pas.
    private func get(_ path: String, query: String = "") async throws -> Data? {
        for attempt in 0..<3 {
            try Task.checkCancellation()
            let answer: (Data, Int)
            do { answer = try await fetch(Self.request(path, query: query, key: key)) } catch is CancellationError { throw CancellationError() } catch { throw HevyError.offline }
            switch answer.1 {
            case 200: return answer.0
            case 404: return nil
            case 401, 403: throw HevyError.refusedKey
            case 429, 500...599:
                if attempt == 2 { throw HevyError.status(answer.1) }
                try await Task.sleep(nanoseconds: pause)
            case let code: throw HevyError.status(code)
            }
        }
        throw HevyError.offline
    }
}

// MARK: Réponses

protocol HevyItem: Decodable {
    static var listKey: String { get }
    var id: String { get }
}

struct HevyPage<T: HevyItem>: Decodable {
    let count: Int
    let items: [T]
    let skipped: Int

    private struct Key: CodingKey {
        let stringValue: String
        init(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }
    }
    private struct Item: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        count = c.read(Key(stringValue: "page_count")) ?? 1
        let all = try c.decode([Item].self, forKey: Key(stringValue: T.listKey))
        items = all.compactMap(\.value)
        skipped = all.count - items.count
    }
}

struct HevySet: Decodable {
    let type: String?
    let weight_kg: Double?
    let reps: Double?
    let distance_meters: Double?
    let duration_seconds: Double?
    let custom_metric: Double?
    let rep_range: Range?
    struct Range: Decodable { let start: Double?; let end: Double? }

    var logged: LoggedSet {
        LoggedSet(type: SetType(rawValue: type ?? "") ?? .normal, weightKg: weight_kg, reps: reps, repMin: rep_range?.start.map { Int($0) },
                  repMax: rep_range?.end.map { Int($0) }, seconds: duration_seconds, meters: distance_meters, custom: custom_metric)
    }
}

struct HevyEntry: Decodable {
    let title: String?
    let notes: String?
    let exercise_template_id: String
    let superset_id: Int?
    let rest_seconds: Double?
    let sets: [HevySet]?
}

struct HevyWorkout: HevyItem {
    static let listKey = "workouts"
    let id: String
    let title: String
    let note: String
    let routineID: String?
    let start: Date
    let end: Date
    let updated: Date?
    let exercises: [HevyEntry]

    private enum Keys: String, CodingKey { case id, title, description, routine_id, start_time, end_time, updated_at, exercises }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        guard let start = HevyResponse.date(try c.decode(String.self, forKey: .start_time)),
              let end = HevyResponse.date(try c.decode(String.self, forKey: .end_time)), end >= start else { throw HevyError.unreadable }
        self.start = start
        self.end = end
        title = c.read(.title) ?? ""
        note = c.read(.description) ?? ""
        routineID = c.read(.routine_id)
        updated = (c.read(.updated_at) as String?).flatMap(HevyResponse.date)
        exercises = c.readList(.exercises)
    }
}

struct HevyRoutine: HevyItem {
    static let listKey = "routines"
    let id: String
    let title: String
    let folderID: Int?
    let updated: Date?
    let exercises: [HevyEntry]

    private enum Keys: String, CodingKey { case id, title, folder_id, updated_at, exercises }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        title = c.read(.title) ?? ""
        folderID = c.read(.folder_id)
        updated = (c.read(.updated_at) as String?).flatMap(HevyResponse.date)
        exercises = c.readList(.exercises)
    }
}

struct HevyFolder: HevyItem {
    static let listKey = "routine_folders"
    let id: String
    let index: Int
    let title: String
    let updated: Date?

    private enum Keys: String, CodingKey { case id, index, title, updated_at }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = String(try c.decode(Int.self, forKey: .id))
        index = c.read(.index) ?? 0
        title = c.read(.title) ?? "Dossier"
        updated = (c.read(.updated_at) as String?).flatMap(HevyResponse.date)
    }
}

struct HevyTemplate: HevyItem {
    static let listKey = "exercise_templates"
    let id: String
    let title: String
    let type: String?
    let primary_muscle_group: String?
    let secondary_muscle_groups: [String]?
    let equipment: String?
    let is_custom: Bool?
}
