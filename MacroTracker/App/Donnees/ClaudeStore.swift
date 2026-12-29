import Foundation
import SwiftUI

/// Lien avec le dépôt privé que Claude lit et modifie. Tout le reste de l'app marche sans lui.
@MainActor
final class ClaudeStore: ObservableObject {
    @Published private(set) var state = RepoState()
    @Published private(set) var working = false
    @Published private(set) var error: String?
    /// Demande quelle version garder.
    @Published var asksConflict = false

    private let file: URL
    private let secret: Secret
    private weak var gym: GymStore?
    private var catalog: ExerciseCatalog?
    private var waiting: Task<Void, Never>?
    /// Un changement est arrivé pendant une synchronisation.
    private var again = false

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("lien-claude.json"), secret: Secret = Secret(service: "GitHub", account: "lien-claude")) {
        self.file = file
        self.secret = secret
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(RepoState.self, from: data) { state = saved }
    }

    var linked: Bool { state.repo != nil }

    var summary: String {
        guard linked else { return "Non connecté" }
        if !state.conflicts.isEmpty { return "Une réponse est attendue" }
        return error == nil ? "Connecté" : "À vérifier"
    }

    func use(_ gym: GymStore, _ catalog: ExerciseCatalog) {
        self.gym = gym
        self.catalog = catalog
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(state).write(to: file, options: .atomic)
    }

    /// Vérifie le dépôt et la clé avant de rien garder, puis envoie tout.
    func connect(repo text: String, key: String) async -> Bool {
        guard !working else { return false }
        error = nil
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let repo = RepoClient.name(text) else { error = RepoError.badName.localizedDescription; return false }
        working = true
        do { try await RepoClient(repo: repo, key: key).check() } catch {
            self.error = error.localizedDescription
            working = false
            return false
        }
        working = false
        guard secret.save(key) else { error = "La clé n'a pas pu être rangée dans le trousseau."; return false }
        state.connect(repo)
        save()
        await sync()
        return true
    }

    func disconnect() {
        waiting?.cancel()
        secret.delete()
        state.disconnect()
        error = nil
        save()
    }

    /// Un court instant après le dernier changement, pour ne pas envoyer chaque lettre tapée.
    func syncSoon() {
        guard linked else { return }
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { await sync() }
        }
    }

    func sync(_ choice: ConflictChoice? = nil) async {
        guard let repo = state.repo, let gym, gym.isOpen, gym.importing == nil else { return }
        guard !working else { again = true; return }
        guard let key = secret.read() else { error = "La clé n'est plus sur cet iPhone. Débranche puis reconnecte le dépôt."; return }
        working = true
        gym.flush()
        let sync = RepoSync(client: RepoClient(repo: repo, key: key), library: { gym.library }, apply: { [catalog] file in
            gym.update { l in
                // Un exercice de la grande liste entre dans les siens dès qu'une routine s'en sert
                for id in Set(file.routines.flatMap(\.exercices).map(\.exercice)) where l.exercise(id) == nil { if let e = catalog?.all.first(where: { $0.id == id }) { l.adopt(e) } }
                l.take(file)
            }
            return gym.flush()
        }, knows: { [catalog] id in gym.exercises[id] != nil || catalog?.all.contains { $0.id == id } ?? false })
        var s = state
        do {
            try await sync.run(&s, choice: choice)
            error = nil
        } catch { self.error = error.localizedDescription }
        working = false
        // Débranché entre-temps : rien à garder
        guard state.repo == repo else { return }
        let isNew = !s.conflicts.isEmpty && s.conflicts != state.conflicts
        state = s
        save()
        if isNew { asksConflict = true }
        if again { again = false; syncSoon() }
    }

    /// Remet les routines d'une version gardée. Celles de maintenant sont gardées à leur tour.
    func restore(_ v: RepoState.Version) {
        guard let gym, gym.isOpen else { return }
        state.keep(gym.library, Date())
        save()
        gym.update { l in
            l.routines = v.routines
            l.folders = v.folders
            l.deletedHevy.subtract((v.routines.compactMap(\.hevy) + v.folders.compactMap(\.hevy)).map(\.id))
        }
        gym.flush()
    }
}
