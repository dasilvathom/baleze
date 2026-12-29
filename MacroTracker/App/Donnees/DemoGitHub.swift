#if DEBUG
import Foundation

/// Faux dépôt privé pour les tests d'écran, gardé dans un fichier du simulateur. Rien ne part sur internet.
/// - « -github-claude » : Claude vient de renommer la première routine
/// - « -github-invalide » : routines.json est coupé
enum DemoGitHub {
    static let state = URL.applicationSupportDirectory.appendingPathComponent("lien-essai.json")
    private static let file = URL.applicationSupportDirectory.appendingPathComponent("depot-essai.json")
    static let secret = Secret(service: "GitHub", account: "lien-essai")
    private static var files: [String: Data] = [:]

    static func install(_ arguments: [String]) {
        if arguments.contains("-hevy-neuf") {
            for url in [state, file] { try? FileManager.default.removeItem(at: url) }
            secret.delete()
        }
        files = (try? JSONDecoder().decode([String: Data].self, from: Data(contentsOf: file))) ?? [:]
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
        guard let range = path.range(of: "/contents/") else { return (try json(["private": repo != "essai/public", "full_name": repo, "permissions": ["push": true]]), 200) }
        let name = String(path[range.upperBound...])
        if r.httpMethod == "PUT", let body = r.httpBody, let o = try JSONSerialization.jsonObject(with: body) as? [String: Any], let text = o["content"] as? String {
            if let old = files[name], o["sha"] as? String != ClaudeText.digest(old) { return (Data(), 409) }
            let new = Data(base64Encoded: text) ?? Data()
            files[name] = new
            try JSONEncoder().encode(files).write(to: file, options: .atomic)
            return (try json(["content": ["sha": ClaudeText.digest(new)]]), 200)
        }
        guard let data = files[name] else { return (Data(), 404) }
        return (try json(["content": data.base64EncodedString(), "encoding": "base64", "sha": ClaudeText.digest(data)]), 200)
    }
}
#endif
