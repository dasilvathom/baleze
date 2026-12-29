#if DEBUG
import Foundation

/// Faux dépôt privé pour les tests d'écran, gardé dans un fichier du simulateur. Rien ne part sur internet.
/// - « -github-claude » : Claude vient de renommer la première routine
/// - « -github-garde » : avec « -hevy-neuf », l'app est neuve mais le dépôt reste
/// - « -github-invalide » : routines.json est coupé
enum DemoGitHub {
    static let state = URL.applicationSupportDirectory.appendingPathComponent("lien-essai.json")
    private static let file = URL.applicationSupportDirectory.appendingPathComponent("depot-essai.json")
    static let secret = Secret(service: "GitHub", account: "lien-essai")
    private static var files: [String: Data] = [:]
    /// Anciennes sauvegardes.
    private static let old = URL.applicationSupportDirectory.appendingPathComponent("depot-versions-essai.json")
    private struct Saved: Codable { var id: String; var date: Date; var data: Data }
    private static var saved: [Saved] = []

    static func install(_ arguments: [String]) {
        if arguments.contains("-hevy-neuf") {
            for url in [state, URL.applicationSupportDirectory.appendingPathComponent("avant-restauration-essai.json")] + (arguments.contains("-github-garde") ? [] : [file, old]) { try? FileManager.default.removeItem(at: url) }
            secret.delete()
        }
        files = (try? JSONDecoder().decode([String: Data].self, from: Data(contentsOf: file))) ?? [:]
        saved = (try? JSONDecoder().decode([Saved].self, from: Data(contentsOf: old))) ?? []
        if let data = files["routines.json"], var f = try? JSONDecoder().decode(RoutineFile.self, from: data) {
            if arguments.contains("-github-claude") { f.routines[0].nom += " par Claude"; files["routines.json"] = f.data }
            if arguments.contains("-github-invalide") { files["routines.json"] = data.prefix(data.count / 2) }
        }
        RepoClient.network = { r in
            if arguments.contains("-sans-internet") { throw URLError(.notConnectedToInternet) }
            return try await answer(r)
        }
    }

    @MainActor private static func answer(_ r: URLRequest) throws -> (Data, Int) {
        func json(_ o: Any) throws -> Data { try JSONSerialization.data(withJSONObject: o) }
        let path = r.url?.path ?? "", repo = path.split(separator: "/").dropFirst().prefix(2).joined(separator: "/")
        if r.value(forHTTPHeaderField: "Authorization") != "Bearer essai" { return (Data(), 401) }
        if path.hasSuffix("/commits") { return (try json(saved.map { ["sha": $0.id, "commit": ["committer": ["date": ISO8601DateFormatter().string(from: $0.date)]]] }), 200) }
        if let id = r.url?.query?.components(separatedBy: "ref=").last, let s = saved.first(where: { $0.id == id }) { return (s.data, 200) }
        guard let range = path.range(of: "/contents/") else { return (try json(["private": repo != "essai/public", "full_name": repo, "permissions": ["push": true]]), 200) }
        let name = String(path[range.upperBound...])
        if r.httpMethod == "PUT", let body = r.httpBody, let o = try JSONSerialization.jsonObject(with: body) as? [String: Any], let text = o["content"] as? String {
            if let old = files[name], o["sha"] as? String != ClaudeText.digest(old) { return (Data(), 409) }
            let new = Data(base64Encoded: text) ?? Data()
            files[name] = new
            try JSONEncoder().encode(files).write(to: file, options: .atomic)
            if name == RepoBackup.path {
                saved.insert(Saved(id: String(ClaudeText.digest(Data(UUID().uuidString.utf8)).prefix(40)), date: Date(), data: new), at: 0)
                try JSONEncoder().encode(saved).write(to: old, options: .atomic)
            }
            return (try json(["content": ["sha": ClaudeText.digest(new)]]), 200)
        }
        guard let data = files[name] else { return (Data(), 404) }
        return (try json(["content": data.base64EncodedString(), "encoding": "base64", "sha": ClaudeText.digest(data)]), 200)
    }
}
#endif
