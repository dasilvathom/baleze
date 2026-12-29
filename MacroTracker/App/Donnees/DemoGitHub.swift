#if DEBUG
import UIKit

/// Faux dépôt privé pour les tests d'écran, gardé dans un fichier du simulateur. Rien ne part sur internet.
/// - « -github-claude » : Claude vient de renommer la première routine
/// - « -github-garde » : avec « -essai-neuf », l'app est neuve mais le dépôt reste
/// - « -analyse-coupee », « -analyse-trop », « -analyse-lente » : réponses de la fausse tâche Claude
/// - « -github-invalide » : routines.json est coupé
enum DemoGitHub {
    static let state = URL.applicationSupportDirectory.appendingPathComponent("lien-essai.json")
    private static let file = URL.applicationSupportDirectory.appendingPathComponent("depot-essai.json")
    static let secret = Secret(service: "GitHub", account: "lien-essai")
    static let advice = URL.applicationSupportDirectory.appendingPathComponent("avis-essai.json")
    /// « -avis-arriere-plan » : quitter l'app fait un passage en arrière-plan, et Claude vient d'écrire un avis.
    static let checksInBackground = ProcessInfo.processInfo.arguments.contains("-avis-arriere-plan")

    private static func adviceFile(_ title: String, daysAgo: Int = 0) -> Data {
        let list: (String, String, String) -> [[String: String]] = { [["titre": $0, "texte": $1, "etat": $2]] }
        let o: [String: Any] = ["format": 1, "date": DateKey.adding(-daysAgo, to: DateKey.from(Date())),
                                "situation": list("Ta sèche avance", "0,5 kg de moins par semaine depuis un mois, et tes charges tiennent.", "bien"),
                                "courtTerme": list(title, "Trois jours au-dessus de l'objectif cette semaine, les autres sont bons.", "attention"),
                                "moyenTerme": list("Garde trois séances par semaine", "C'est le rythme qui te réussit depuis deux mois.", "info")]
        return (try? JSONSerialization.data(withJSONObject: o)) ?? Data()
    }
    private static var files: [String: Data] = [:]
    private static var calls = 0
    /// Anciennes sauvegardes.
    private static let old = URL.applicationSupportDirectory.appendingPathComponent("depot-versions-essai.json")
    private struct Saved: Codable { var id: String; var date: Date; var data: Data }
    private static var saved: [Saved] = []

    static func install(_ arguments: [String]) {
        if arguments.contains("-essai-neuf") {
            for url in [state, advice, URL.applicationSupportDirectory.appendingPathComponent("avant-restauration-essai.json")] + (arguments.contains("-github-garde") ? [] : [file, old]) { try? FileManager.default.removeItem(at: url) }
            secret.delete()
            for a in ["analyse-essai-adresse", "analyse-essai-cle"] { Secret(service: "Claude", account: a).delete() }
        }
        files = (try? JSONDecoder().decode([String: Data].self, from: Data(contentsOf: file))) ?? [:]
        saved = (try? JSONDecoder().decode([Saved].self, from: Data(contentsOf: old))) ?? []
        if let data = files["routines.json"], var f = try? JSONDecoder().decode(RoutineFile.self, from: data) {
            if arguments.contains("-github-claude") { f.routines[0].nom += " par Claude"; files["routines.json"] = f.data }
            if arguments.contains("-github-invalide") { files["routines.json"] = data.prefix(data.count / 2) }
        }
        if arguments.contains("-avis") { files[ClaudeAdvice.path] = adviceFile("Reviens à ton objectif") }
        if arguments.contains("-avis-ancien") { files[ClaudeAdvice.path] = adviceFile("Reviens à ton objectif", daysAgo: 20) }
        if arguments.contains("-avis-nouveau") { files[ClaudeAdvice.path] = adviceFile("Pèse-toi trois matins") }
        if arguments.contains("-avis-invalide") { files[ClaudeAdvice.path] = Data("{\"format\": 1".utf8) }
        // Fausse tâche Claude : l'avis arrive 6 secondes après l'appel
        AdviceStore.pace = 2
        AnalysisCall.network = { r in
            if arguments.contains("-analyse-coupee") { throw URLError(.timedOut) }
            if r.value(forHTTPHeaderField: "Authorization") != "Bearer sk-ant-oat01-essai" { return (401, nil) }
            if arguments.contains("-analyse-trop") { return (429, "3600") }
            if !arguments.contains("-analyse-lente") {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    calls += 1
                    files[ClaudeAdvice.path] = adviceFile("Nouvelle analyse numéro \(calls)")
                }
            }
            return (200, nil)
        }
        RepoClient.network = { r in
            if arguments.contains("-sans-internet") { throw URLError(.notConnectedToInternet) }
            return try await answer(r)
        }
    }

    @MainActor private static func answer(_ r: URLRequest) throws -> (Data, Int) {
        if checksInBackground, UIApplication.shared.applicationState == .background { files[ClaudeAdvice.path] = adviceFile("Dors et mange comme d'habitude") }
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
