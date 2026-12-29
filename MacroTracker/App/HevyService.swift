import Foundation

/// Séances du jour et des 30 jours passés, lues directement chez Hevy avec la clé API de l'utilisateur (compte Hevy Pro).
@MainActor
final class HevyService: ObservableObject {
    @Published private(set) var connected = HevyKey.read() != nil
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    /// Séances telles que Hevy les donne.
    @Published private var read: [GymSession] = []
    /// Séances modifiées, créées ou supprimées dans Balèze : elles passent avant celles de Hevy.
    @Published var changes = SessionChanges()
    /// Dernière lecture réussie, en entier, pour compléter l'historique.
    @Published private(set) var workouts: [HevyWorkout] = []
    @Published private(set) var lastRead: Date?
    @Published private(set) var loaded = false
    /// Type de chaque exercice déjà vu, gardé sur l'iPhone pour ne pas le redemander à chaque fois.
    private var kinds: [String: ExerciseKind] = {
        let saved = UserDefaults.standard.dictionary(forKey: kindsKey) as? [String: String] ?? [:]
        return saved.compactMapValues(ExerciseKind.init)
    }()

    private static let kindsKey = "hevyExerciseKinds"

    private static let maxPages = 5

    /// Tant que Hevy n'a rien donné, les séances déjà dans Balèze.
    private var recent: [GymSession] { changes.apply(to: loaded ? read : changes.known) }

    var today: [GymSession] { Self.today(recent) }

    /// Séances du jour une fois celle-ci enregistrée : elle remplace la même notée dans Hevy.
    func today(adding s: GymSession) -> [GymSession] {
        var c = changes
        c.own.append(s)
        c.known.append(s)
        c.native.insert(s.id)
        return Self.today(c.apply(to: loaded ? read : c.known))
    }

    private static func today(_ all: [GymSession]) -> [GymSession] {
        all.filter { Calendar.current.isDateInToday($0.start) }.sorted { $0.start < $1.start }
    }

    /// nil si aucune séance n'est connue, ni par Hevy ni par Balèze : « pas de séance » serait faux.
    func past(before today: String, days: Int = Journal.historyDays) -> [GymSession]? {
        loaded || !changes.known.isEmpty ? recent.past(before: today, days: days) : nil
    }

    /// Essaie la clé et ne la garde que si Hevy l'accepte.
    func connect(key: String) async -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, await load(key: key) else { return false }
        guard HevyKey.save(key) else {
            error = "La clé n'a pas pu être enregistrée dans le trousseau de l'iPhone."
            return false
        }
        connected = true
        return true
    }

    func disconnect() {
        HevyKey.delete()
        connected = false
        loaded = false
        read = []
        workouts = []
        kinds = [:]
        UserDefaults.standard.removeObject(forKey: Self.kindsKey)
        error = nil
    }

    func refresh() async {
        guard let key = HevyKey.read() else { return }
        connected = true
        _ = await load(key: key)
    }

    private func load(key: String) async -> Bool {
        loading = true
        error = nil
        defer { loading = false }
        do {
            // Hevy donne les séances de la plus récente à la plus ancienne, 10 au plus par page
            let oldest = DateKey.adding(-Activity.days, to: DateKey.from(Date()))
            var found: [GymSession] = [], full: [HevyWorkout] = []
            for number in 1...Self.maxPages {
                let (data, status) = try await HevyClient.network(request("workouts", page: number, size: 10, key: key))
                switch status {
                case 200:
                    break
                case 401, 403:
                    error = HevyError.refusedKey.errorDescription
                    return false
                case let code:
                    error = HevyError.status(code).errorDescription
                    return false
                }
                let page = try HevyResponse.page(from: data)
                found += page.sessions
                full += try JSONDecoder().decode(HevyPage<HevyWorkout>.self, from: data).items
                if number >= page.pageCount { break }
                if let last = page.sessions.last, DateKey.from(last.start) < oldest { break }
            }
            await learnKinds(of: found, key: key)
            loaded = true
            read = found.map { $0.classified(kinds) }
            workouts = full
            lastRead = Date()
            return true
        } catch is DecodingError {
            error = HevyError.unreadable.errorDescription
        } catch {
            self.error = HevyError.offline.errorDescription
        }
        return false
    }

    /// Demande à Hevy les muscles des exercices encore inconnus. En cas d'échec, l'estimation les compte
    /// comme des exercices moyens, et l'app réessaie à la prochaine lecture.
    private func learnKinds(of sessions: [GymSession], key: String) async {
        var missing = Set(sessions.flatMap(\.exercises).map(\.templateID)).subtracting(kinds.keys)
        guard !missing.isEmpty else { return }
        var number = 1, pageCount = 1
        repeat {
            guard let (data, status) = try? await HevyClient.network(request("exercise_templates", page: number, size: 100, key: key)), status == 200,
                  let page = try? HevyResponse.kinds(from: data) else { break }
            for id in missing { if let kind = page.kinds[id] { kinds[id] = kind } }
            missing.subtract(page.kinds.keys)
            pageCount = page.pageCount
            number += 1
        } while !missing.isEmpty && number <= pageCount
        // Toute la liste a été lue : un exercice absent (supprimé, par exemple) ne sera jamais trouvé
        if number > pageCount { for id in missing { kinds[id] = .compound } }
        UserDefaults.standard.set(kinds.mapValues(\.rawValue), forKey: Self.kindsKey)
    }

    private func request(_ path: String, page: Int, size: Int, key: String) -> URLRequest {
        HevyClient.request(path, query: "?page=\(page)&pageSize=\(size)", key: key)
    }
}
