import Foundation

/// Ce que l'iPhone sait de sa sauvegarde dans le dépôt.
struct BackupState: Codable, Equatable {
    /// Coupée par l'interrupteur des Réglages.
    var isOff = false
    /// Dernière sauvegarde écrite ou restaurée par cet iPhone. nil : celle du dépôt, s'il y en a une, n'est pas à lui.
    var sent: RepoState.Sent?
    var date: Date?
    var size: Size?
    /// Envoi commencé dont la réponse n'est pas arrivée.
    var trying: String?
    /// Une bonne sauvegarde serait écrasée : rien ne part avant une réponse.
    var waits = false
    /// La réponse a été de remplacer celle du dépôt, ou elle vient d'être restaurée.
    var mayReplace = false

    struct Size: Codable, Equatable {
        var workouts: Int
        var hasJournal: Bool

        init(_ b: Backup) {
            workouts = b.bibliotheque.workouts.count
            hasJournal = !b.journal.foods.isEmpty || !b.journal.history.isEmpty || b.journal.settings != AppSettings()
        }

        /// L'app a été vidée, en tout ou en grande partie.
        func lost(_ now: Size) -> Bool { now.workouts * 2 < workouts || (hasJournal && !now.hasJournal) }
    }
}

/// Sauvegarde de toute l'app dans le dépôt privé. L'historique du dépôt garde les anciennes.
struct RepoBackup {
    static let path = "sauvegarde/baleze.json"
    let client: RepoClient

    /// Empreinte du contenu, sans la date de la sauvegarde ni l'ordre des ensembles.
    static func digest(_ data: Data) -> String? {
        guard var o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        o["date"] = nil
        func sorted(_ x: Any) -> Any {
            if let d = x as? [String: Any] { return d.mapValues(sorted) }
            if let a = x as? [String] { return a.sorted() }
            if let a = x as? [Any] { return a.map(sorted) }
            return x
        }
        return (try? JSONSerialization.data(withJSONObject: sorted(o), options: [.sortedKeys])).map(ClaudeText.digest)
    }

    /// Envoie la sauvegarde si elle a changé. `save` garde l'état avant l'envoi : l'app peut être arrêtée pendant.
    func send(_ backup: Backup, _ state: inout BackupState, save: (BackupState) -> Void = { _ in }) async throws {
        guard !state.isOff, !state.waits || state.mayReplace else { return }
        let data = try backup.compact, size = BackupState.Size(backup)
        guard let digest = Self.digest(data) else { throw FormatError("La sauvegarde n'a pas pu être créée.") }
        if state.sent?.digest == digest, !state.mayReplace { state.trying = nil; return }
        if !state.mayReplace, state.size?.lost(size) ?? false { state.waits = true; return }
        let before = state.trying
        state.trying = digest
        save(state)

        try await client.check()
        func done(_ sha: String) {
            state.sent = .init(digest: digest, sha: sha)
            (state.date, state.size, state.trying, state.waits, state.mayReplace) = (backup.date, size, nil, false, false)
        }
        // Avant de remplacer, on regarde : après une restauration, c'est souvent déjà la même
        var sha = state.mayReplace ? nil : state.sent?.sha
        for _ in 0..<3 {
            if sha == nil, let there = try await client.read(Self.path) {
                let theirs = Self.digest(there.data)
                if theirs == digest { done(there.sha); return }
                // La sienne, si la réponse du dernier envoi s'est perdue
                guard state.mayReplace || (theirs != nil && theirs == before) else { (state.sent, state.trying, state.waits) = (nil, nil, true); return }
                sha = there.sha
            }
            if let new = try await client.write(Self.path, data, sha: sha, message: "Sauvegarde") { done(new); return }
            // Changée depuis : on regarde ce qu'il y a
            sha = nil
        }
        throw RepoError.busy
    }

    /// Les trois dernières, puis la dernière de chaque jour d'avant.
    func versions(_ calendar: Calendar = .current) async throws -> [RepoClient.Version] {
        try await client.check()
        var days: Set<Date> = []
        return try await client.versions(Self.path).enumerated().filter { days.insert(calendar.startOfDay(for: $1.date)).inserted || $0 < 3 }.map(\.element)
    }

    func read(_ version: RepoClient.Version) async throws -> Backup {
        try await client.check()
        return try Backup.read(try await client.raw(Self.path, version: version.id))
    }
}
