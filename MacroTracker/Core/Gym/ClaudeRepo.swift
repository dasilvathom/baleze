import Foundation

enum RepoError: LocalizedError, Equatable {
    case badName, refusedKey, notFound, isPublic, readOnly, offline, status(Int), unreadable, moved, busy

    var errorDescription: String? {
        switch self {
        case .badName: return "Écris le dépôt sous la forme compte/nom."
        case .refusedKey: return "GitHub refuse cette clé. Elle est peut-être expirée."
        case .notFound: return "Dépôt introuvable, ou la clé n'y a pas accès."
        case .isPublic: return "Ce dépôt est public. Balèze n'envoie rien ailleurs que dans un dépôt privé."
        case .readOnly: return "La clé ne permet pas d'écrire dans ce dépôt. Il faut « Contents » en lecture et écriture."
        case .offline: return "Connexion à GitHub impossible. L'envoi reprendra plus tard."
        case .status(let code): return "GitHub ne répond pas correctement (erreur \(code)). L'envoi reprendra plus tard."
        case .unreadable: return "La réponse de GitHub est illisible."
        case .moved: return "Ce dépôt a changé de nom. Écris son nouveau nom."
        case .busy: return "Le dépôt a changé pendant l'envoi. L'envoi reprendra plus tard."
        }
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// Lecture et écriture de fichiers dans un dépôt GitHub privé.
struct RepoClient {
    typealias Fetch = (URLRequest) async throws -> (Data, Int)

    struct File: Equatable {
        var data: Data
        var sha: String
    }

    let repo: String
    let key: String
    var fetch: Fetch = RepoClient.network

    /// Sans cache ni cookie sur le disque. Une redirection n'est pas suivie : la clé ne part jamais ailleurs.
    static var network: Fetch = { request in
        let (data, response) = try await session.data(for: request, delegate: NoRedirect())
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
    private static let session = URLSession(configuration: .ephemeral)

    /// « compte/nom », aussi depuis une adresse GitHub collée. nil si ce n'est pas un dépôt.
    static func name(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for start in ["https://", "http://", "www.", "github.com/"] where t.lowercased().hasPrefix(start) { t = String(t.dropFirst(start.count)) }
        while t.hasSuffix("/") { t.removeLast() }
        if t.hasSuffix(".git") { t = String(t.dropLast(4)) }
        let parts = t.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.unicodeScalars.allSatisfy(allowed.contains) }) else { return nil }
        return t
    }

    private func call(_ path: String, method: String = "GET", body: Data? = nil, accept: String = "application/vnd.github+json") async throws -> (Data, Int) {
        var r = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)\(path)")!)
        r.httpMethod = method
        r.httpBody = body
        r.timeoutInterval = body.map { $0.count > 500_000 } ?? false ? 60 : 20
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        do { return try await fetch(r) } catch { throw RepoError.offline }
    }

    /// À faire avant tout envoi : le dépôt existe, il est privé, et la clé peut y écrire.
    func check() async throws {
        struct Repo: Decodable {
            struct Permissions: Decodable { let push: Bool? }
            let `private`: Bool
            let full_name: String
            let permissions: Permissions?
        }
        let (data, code) = try await call("")
        switch code {
        case 200: break
        case 301, 302, 307, 308: throw RepoError.moved
        case 401: throw RepoError.refusedKey
        case 403, 404: throw RepoError.notFound
        default: throw RepoError.status(code)
        }
        // Sans réponse claire sur « privé », on refuse aussi
        guard let r = try? JSONDecoder().decode(Repo.self, from: data) else { throw RepoError.unreadable }
        guard r.full_name.lowercased() == repo.lowercased() else { throw RepoError.moved }
        guard r.private else { throw RepoError.isPublic }
        if r.permissions?.push == false { throw RepoError.readOnly }
    }

    /// nil si le fichier n'existe pas encore.
    func read(_ path: String) async throws -> File? {
        struct Content: Decodable { let content: String?; let encoding: String?; let sha: String }
        let (data, code) = try await call("/contents/\(path)")
        switch code {
        case 200: break
        case 404: return nil
        // Dépôt tout neuf, sans aucun fichier : le premier envoi crée tout
        case 409 where String(decoding: data, as: UTF8.self).lowercased().contains("empty"): return nil
        case 401: throw RepoError.refusedKey
        case 403: throw RepoError.readOnly
        default: throw RepoError.status(code)
        }
        // Au-delà de 1 Mo, GitHub ne donne que l'identifiant : le contenu se demande à part
        if let c = try? JSONDecoder().decode(Content.self, from: data), c.encoding == "none" { return File(data: try await raw(path), sha: c.sha) }
        guard let c = try? JSONDecoder().decode(Content.self, from: data), c.encoding == "base64", let text = c.content,
              let file = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { throw RepoError.unreadable }
        return File(data: file, sha: c.sha)
    }

    /// Contenu brut, jusqu'à 100 Mo. `version` : tel qu'il était à cet enregistrement.
    func raw(_ path: String, version: String? = nil) async throws -> Data {
        let (data, code) = try await call("/contents/\(path)" + (version.map { "?ref=\($0)" } ?? ""), accept: "application/vnd.github.raw+json")
        switch code {
        case 200: return data
        case 401: throw RepoError.refusedKey
        case 403: throw RepoError.readOnly
        default: throw RepoError.status(code)
        }
    }

    /// Un enregistrement d'un fichier dans l'historique du dépôt.
    struct Version: Equatable, Identifiable {
        var id: String
        var date: Date
    }

    /// Du plus récent au plus ancien, 100 au plus.
    func versions(_ path: String) async throws -> [Version] {
        struct Commit: Decodable {
            struct Info: Decodable { struct Person: Decodable { let date: String }; let committer: Person }
            let sha: String
            let commit: Info
        }
        let (data, code) = try await call("/commits?path=\(path)&per_page=100")
        switch code {
        case 200: break
        case 404, 409: return []
        case 401: throw RepoError.refusedKey
        case 403: throw RepoError.readOnly
        default: throw RepoError.status(code)
        }
        guard let list = try? JSONDecoder().decode([Commit].self, from: data) else { throw RepoError.unreadable }
        let iso = ISO8601DateFormatter()
        return list.compactMap { c in
            // L'identifiant repart dans une adresse
            guard !c.sha.isEmpty, c.sha.allSatisfy({ $0.isHexDigit }) else { return nil }
            return iso.date(from: c.commit.committer.date).map { Version(id: c.sha, date: $0) }
        }
    }

    /// Écrit un fichier, seulement si le dépôt en est toujours à `sha`. nil si quelqu'un l'a changé entre-temps.
    func write(_ path: String, _ data: Data, sha: String?, message: String) async throws -> String? {
        struct Body: Encodable { let message: String; let content: String; let sha: String? }
        struct Answer: Decodable { struct Content: Decodable { let sha: String }; let content: Content }
        let (answer, code) = try await call("/contents/\(path)", method: "PUT", body: try JSONEncoder().encode(Body(message: message, content: data.base64EncodedString(), sha: sha)))
        switch code {
        case 200, 201: break
        case 409, 422: return nil
        case 401: throw RepoError.refusedKey
        case 403, 404: throw RepoError.readOnly
        default: throw RepoError.status(code)
        }
        guard let a = try? JSONDecoder().decode(Answer.self, from: answer) else { throw RepoError.unreadable }
        return a.content.sha
    }
}

/// Ce que l'iPhone sait du dépôt. Ne contient jamais la clé.
struct RepoState: Codable, Equatable {
    struct Sent: Codable, Equatable { var digest: String; var sha: String }
    /// Routines d'avant un changement venu du dépôt.
    struct Version: Codable, Equatable, Identifiable {
        var date: Date
        var folders: [RoutineFolder]
        var routines: [Routine]
        var id: Date { date }
    }

    var repo: String?
    /// Dernières routines communes à l'iPhone et au dépôt.
    var base: RoutineFile?
    var sent: [String: Sent] = [:]
    var versions: [Version] = []
    /// Routines changées des deux côtés, en attente d'une réponse.
    var conflicts: [String] = []
    var lastDone: Date?
    var backup = BackupState()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repo = c.read(.repo); base = c.read(.base); sent = c.read(.sent) ?? [:]
        versions = c.readList(.versions); conflicts = c.readList(.conflicts); lastDone = c.read(.lastDone)
        backup = c.read(.backup) ?? BackupState()
    }

    /// Un autre dépôt repart de zéro, mais les versions gardées restent.
    mutating func connect(_ name: String) {
        if repo?.lowercased() != name.lowercased() { base = nil; sent = [:]; conflicts = []; lastDone = nil; backup = BackupState() }
        repo = name
    }

    /// Débrancher ne supprime rien, ni ici ni dans le dépôt.
    mutating func disconnect() { let kept = versions; self = RepoState(); versions = kept }

    mutating func keep(_ l: GymLibrary, _ date: Date) {
        versions.insert(Version(date: date, folders: l.folders, routines: l.routines), at: 0)
        versions = Array(versions.prefix(10))
    }
}

/// Une synchronisation complète. L'app lui donne de quoi lire et changer ses données.
@MainActor
struct RepoSync {
    let client: RepoClient
    let library: () -> GymLibrary
    /// Applique des routines venues du dépôt et les enregistre. Faux si elles n'ont pas pu l'être.
    let apply: (RoutineFile) -> Bool
    let knows: (String) -> Bool
    var followUp: () -> FollowUp = { FollowUp() }
    var now: () -> Date = Date.init

    /// `state` est à jour même après une erreur : la fois suivante reprend où celle-ci s'est arrêtée.
    func run(_ state: inout RepoState, choice: ConflictChoice? = nil) async throws {
        try await client.check()
        // Les séances partent même si le fichier des routines est refusé
        var problem: Error?
        do { try await routines(&state, choice) } catch let e as FormatError { problem = e }
        let l = library()
        try await send("README.md", Data(ClaudeText.readme.utf8), "Format des fichiers", &state)
        try await send("exercices.json", ClaudeText.json(ExerciseFile(l)), "Exercices", &state)
        let months = WorkoutFile.all(l)
        for path in months.keys.sorted() { try await send(path, months[path]!, "Séances", &state) }
        // Un mois dont toutes les séances ont été supprimées
        for path in state.sent.keys.sorted() where path.hasPrefix("seances/") && months[path] == nil { try await send(path, WorkoutFile.empty(path), "Séances", &state) }
        let totals = FollowUpFile.all(followUp())
        for path in totals.keys.sorted() { try await send(path, totals[path]!, "Suivi", &state) }
        if let problem { throw problem }
        state.lastDone = now()
    }

    private func routines(_ state: inout RepoState, _ choice: ConflictChoice?) async throws {
        for _ in 0..<4 {
            let remote = try await client.read("routines.json")
            let l = library(), mine = RoutineFile(l)
            var theirs = RoutineFile()
            if let remote {
                theirs = try RoutineFile.read(remote.data, knows: knows)
                if theirs.routines.isEmpty, !mine.routines.isEmpty, !(state.base?.routines.isEmpty ?? true) { throw FormatError("routines.json n'a plus aucune routine. Rien n'a été changé.") }
            }
            let m = RoutineMerge.plan(base: state.base, mine: mine, theirs: theirs, choice: choice)
            state.conflicts = m.conflicts
            guard m.conflicts.isEmpty else { return }
            if !m.merged.says(mine) {
                state.keep(l, now())
                guard apply(m.merged) else { throw FormatError("Les routines du dépôt n'ont pas pu être enregistrées sur l'iPhone.") }
            }
            let final = RoutineFile(library())
            if remote != nil, final.says(theirs) { state.base = final; return }
            // Un fichier que l'app ne saurait pas relire bloquerait les envois suivants, même une fois la routine corrigée
            _ = try RoutineFile.read(final.data, knows: { _ in true })
            guard try await client.write("routines.json", final.data, sha: remote?.sha, message: "Routines modifiées dans Balèze") != nil else { continue }
            state.base = final
            return
        }
        throw RepoError.busy
    }

    /// Fichiers que seule l'app écrit : envoyés quand leur contenu change.
    private func send(_ path: String, _ data: Data, _ message: String, _ state: inout RepoState) async throws {
        let digest = ClaudeText.digest(data)
        guard state.sent[path]?.digest != digest else { return }
        var sha = state.sent[path]?.sha
        if sha == nil, let there = try await client.read(path) {
            sha = there.sha
            if there.data == data { state.sent[path] = .init(digest: digest, sha: there.sha); return }
        }
        for _ in 0..<3 {
            if let new = try await client.write(path, data, sha: sha, message: message) { state.sent[path] = .init(digest: digest, sha: new); return }
            sha = try await client.read(path)?.sha
        }
        throw RepoError.busy
    }
}
