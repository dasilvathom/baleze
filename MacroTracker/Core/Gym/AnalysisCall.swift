import Foundation

enum CallError: LocalizedError, Equatable {
    case badAddress, badKey, refusedKey, notFound, paused, tooMany(Date?), offline, unsure, down

    var errorDescription: String? {
        switch self {
        case .badAddress: return "Colle l'adresse complète donnée par claude.ai."
        case .badKey: return "Cette clé n'a pas la bonne forme. Elle commence par sk-ant-."
        case .refusedKey: return "Claude refuse cette clé. Crée-en une nouvelle sur claude.ai."
        case .notFound: return "Tâche introuvable. Vérifie l'adresse dans le Lien Claude."
        case .paused: return "La tâche est en pause sur claude.ai."
        case .tooMany(let d): return "Trop de demandes. " + (d.map { "Réessaie après \($0.formatted(.dateTime.hour().minute().locale(Locale(identifier: "fr_FR"))))." } ?? "Réessaie plus tard.")
        case .offline: return "Pas de réseau. Analyse non lancée."
        case .unsure: return "Pas de réponse de Claude. L'analyse a peut-être démarré."
        case .down: return "Claude est indisponible. Réessaie plus tard."
        }
    }
}

/// Demande à la tâche Claude d'écrire un nouvel avis. Rien de personnel n'est envoyé : la tâche lit le dépôt privé.
struct AnalysisCall {
    typealias Fetch = (URLRequest) async throws -> (Int, String?)

    let url: URL
    let key: String
    var fetch: Fetch = AnalysisCall.network

    /// Une redirection n'est pas suivie : la clé ne part jamais ailleurs.
    static var network: Fetch = { request in
        let (_, response) = try await session.data(for: request, delegate: NoRedirect())
        let r = response as? HTTPURLResponse
        return (r?.statusCode ?? 0, r?.value(forHTTPHeaderField: "Retry-After"))
    }
    private static let session = URLSession(configuration: .ephemeral)

    /// Seulement l'adresse d'une tâche Claude, sans rien autour. nil pour toute autre.
    static func address(_ text: String) -> URL? {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme == "https", c.host == "api.anthropic.com", c.port == nil, c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.percentEncodedPath.range(of: "^/v1/claude_code/routines/trig_[A-Za-z0-9_-]+/fire$", options: .regularExpression) != nil else { return nil }
        return c.url
    }

    static func key(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.range(of: "^sk-ant-[A-Za-z0-9_-]+$", options: .regularExpression) != nil ? t : nil
    }

    /// Un seul essai : chaque appel réussi lance une analyse de plus.
    func fire(now: Date = Date()) async throws {
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.timeoutInterval = 30
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        let code: Int, retry: String?
        do { (code, retry) = try await fetch(r) } catch {
            // Rien n'est parti seulement si la connexion n'a pas pu s'ouvrir
            let never: [URLError.Code] = [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .secureConnectionFailed]
            throw (error as? URLError).map { never.contains($0.code) } ?? false ? CallError.offline : CallError.unsure
        }
        switch code {
        case 200..<300: return
        case 400: throw CallError.paused
        case 401, 403: throw CallError.refusedKey
        case 404: throw CallError.notFound
        case 429: throw CallError.tooMany(retry.flatMap { Self.date($0, now) })
        default: throw CallError.down
        }
    }

    /// « Retry-After » : un nombre de secondes ou une date.
    static func date(_ text: String, _ now: Date) -> Date? {
        if let s = Double(text), s >= 0 { return now.addingTimeInterval(s) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: text)
    }
}
