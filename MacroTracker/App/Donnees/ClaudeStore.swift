import Foundation
import SwiftUI
import UIKit

/// Lien avec le dépôt privé que Claude lit et modifie. Tout le reste de l'app marche sans lui.
@MainActor
final class ClaudeStore: ObservableObject {
    @Published private(set) var state = RepoState()
    @Published private(set) var working = false
    @Published private(set) var error: String?
    @Published private(set) var backupError: String?
    /// Demande quelle version garder.
    @Published var asksConflict = false

    private let file: URL
    private let secret: Secret
    private weak var gym: GymStore?
    private weak var store: Store?
    private weak var follow: FollowUpStore?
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

    var backupSummary: String {
        if state.backup.isOff { return "Coupée" }
        if state.backup.waits { return "Une réponse est attendue" }
        if backupError != nil { return "À vérifier" }
        return state.backup.date.map { "GitHub, le \(GymDate.text($0, "dMMMMjjmm"))" } ?? "Pas encore faite"
    }

    func use(_ gym: GymStore, _ catalog: ExerciseCatalog, _ store: Store, _ follow: FollowUpStore) {
        self.follow = follow
        self.gym = gym
        self.store = store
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
        // La sauvegarde d'abord : une app neuve n'envoie rien avant d'être restaurée
        await backUp()
        await sync()
        return true
    }

    func disconnect() {
        waiting?.cancel()
        secret.delete()
        state.disconnect()
        error = nil
        backupError = nil
        save()
    }

    /// Un court instant après le dernier changement, pour ne pas envoyer chaque lettre tapée.
    func syncSoon() {
        guard linked else { return }
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            waiting = nil
            await sync()
        }
    }

    // MARK: Sauvegarde

    /// À l'ouverture : ce qui n'est pas parti la dernière fois.
    func open() async {
        if state.backup.sent == nil || state.backup.trying != nil { await backUp() }
        await sync()
    }

    /// En quittant l'app : iOS laisse quelques secondes pour finir l'envoi.
    func leave() {
        guard linked else { return }
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        func end() { if id != .invalid { app.endBackgroundTask(id); id = .invalid } }
        id = app.beginBackgroundTask(withName: "Sauvegarde") { end() }
        Task {
            if let w = waiting { w.cancel(); waiting = nil; await sync() }
            await backUp()
            end()
        }
    }

    func backUp() async {
        // Une synchronisation en cours change le même état
        for _ in 0..<100 where working { try? await Task.sleep(nanoseconds: 200_000_000) }
        guard !working, let repo = state.repo, !state.backup.isOff, let gym, let store, gym.isOpen, store.isOpen else { return }
        guard let key = secret.read() else { backupError = "La clé n'est plus sur cet iPhone. Débranche puis reconnecte le dépôt."; return }
        working = true
        var b = state.backup
        do {
            try await RepoBackup(client: RepoClient(repo: repo, key: key)).send(Backup(date: Date(), journal: store.journal, library: gym.library, followUp: follow?.followUp), &b) { state.backup = $0; save() }
            backupError = nil
        } catch { backupError = error.localizedDescription }
        working = false
        guard state.repo == repo else { return }
        b.isOff = state.backup.isOff
        state.backup = b
        save()
        if again { again = false; syncSoon() }
    }

    /// Tout ce qui attend, tout de suite. Vrai si le dépôt est à jour.
    func sendAll() async -> Bool {
        waiting?.cancel()
        waiting = nil
        await backUp()
        for _ in 0..<100 where working { try? await Task.sleep(nanoseconds: 200_000_000) }
        guard linked, !working, backupError == nil, !state.backup.waits else { return false }
        await sync()
        return error == nil
    }

    func setBackup(_ on: Bool) {
        state.backup.isOff = !on
        backupError = nil
        save()
        if on { Task { await backUp() } }
    }

    /// Remplace la sauvegarde du dépôt par celle de cet iPhone. L'ancienne reste dans l'historique.
    func replaceBackup() async {
        state.backup.mayReplace = true
        save()
        await backUp()
        await sync()
    }

    /// Une restauration annulée ne doit pas partir à la place de la bonne sauvegarde.
    func forgetReplace() {
        guard linked else { return }
        state.backup.mayReplace = false
        save()
    }

    func backups() async throws -> [RepoClient.Version] { try await reader().versions() }
    func backup(_ v: RepoClient.Version) async throws -> Backup { try await reader().read(v) }

    private func reader() throws -> RepoBackup {
        guard let repo = state.repo, let key = secret.read() else { throw FormatError("La clé n'est plus sur cet iPhone. Débranche puis reconnecte le dépôt.") }
        return RepoBackup(client: RepoClient(repo: repo, key: key))
    }

    /// App neuve ou vidée, face à un dépôt plein : ses routines absentes ne sont pas des suppressions.
    private func isEmptied(_ l: GymLibrary) -> Bool {
        l.workouts.isEmpty && l.routines.isEmpty && (state.backup.waits || state.backup.size?.workouts ?? 0 > 0)
    }

    func sync(_ choice: ConflictChoice? = nil) async {
        guard let repo = state.repo, let gym, gym.isOpen, !isEmptied(gym.library) else { return }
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
        }, knows: { [catalog] id in gym.exercises[id] != nil || catalog?.all.contains { $0.id == id } ?? false }, followUp: { [follow] in follow?.followUp ?? FollowUp() })
        var s = state
        do {
            try await sync.run(&s, choice: choice)
            error = nil
        } catch { self.error = error.localizedDescription }
        working = false
        // Débranché entre-temps : rien à garder
        guard state.repo == repo else { return }
        let isNew = !s.conflicts.isEmpty && s.conflicts != state.conflicts
        s.backup = state.backup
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
        }
        gym.flush()
    }
}
