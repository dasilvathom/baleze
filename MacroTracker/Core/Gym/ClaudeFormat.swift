import CryptoKit
import Foundation

/// Erreur dans un fichier du dépôt : il est alors refusé en entier.
struct FormatError: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Contenu de `routines.json`, lisible et modifiable par Claude.
struct RoutineFile: Codable, Equatable {
    static let format = 1

    struct Folder: Codable, Equatable, Identifiable {
        var id: String
        var nom: String
    }

    struct Item: Codable, Equatable, Identifiable {
        var id: String
        var nom: String
        var detail: String?
        var dossier: String?
        var jours: [Int]
        var exercices: [Line]
        /// Seule façon de supprimer une routine depuis le dépôt.
        var supprimee: Bool?
    }

    struct Line: Codable, Equatable {
        var exercice: String
        var nom: String?
        var note: String?
        var superset: Int?
        var reposSecondes: Int?
        var series: [Series]
    }

    struct Series: Codable, Equatable {
        var type: String
        var kg: Double?
        var reps: Double?
        var repsMin: Int?
        var repsMax: Int?
        var secondes: Double?
        var metres: Double?
        var autre: Double?
    }

    var format = RoutineFile.format
    var dossiers: [Folder] = []
    var routines: [Item] = []

    static let types: [(SetType, String)] = [(.warmup, "echauffement"), (.normal, "normale"), (.drop, "degressive"), (.failure, "echec")]
    static func name(_ t: SetType) -> String { types.first { $0.0 == t }!.1 }
}

extension RoutineFile {
    init(_ l: GymLibrary) {
        let names = Dictionary(l.exercises.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        dossiers = l.folders.map { Folder(id: $0.id, nom: $0.name) }
        routines = l.routines.map { Item($0, names) }
    }

    /// Lit un fichier du dépôt. Tout ou rien : la première erreur le refuse, avec une phrase qui dit où elle est.
    static func read(_ data: Data, knows: (String) -> Bool) throws -> RoutineFile {
        guard !data.isEmpty else { throw FormatError("routines.json est vide.") }
        let file: RoutineFile
        do { file = try JSONDecoder().decode(RoutineFile.self, from: data) } catch let e as DecodingError { throw FormatError("routines.json n'est pas lisible : \(place(e)).") }
        // Un nom de champ mal écrit serait perdu sans rien dire
        if let key = unknownKey(try JSONSerialization.jsonObject(with: data)) { throw FormatError("routines.json : champ « \(key) » inconnu.") }
        guard file.format == format else { throw FormatError("routines.json : format \(file.format) inconnu, \(format) attendu.") }
        try unique(file.dossiers.map(\.id), "deux dossiers")
        try unique(file.routines.map(\.id), "deux routines")
        let folders = Set(file.dossiers.map(\.id))
        for f in file.dossiers where f.nom.trimmed.isEmpty || f.id.trimmed.isEmpty { throw FormatError("Un dossier n'a pas de nom ou d'identifiant.") }
        for r in file.routines {
            let at = "Routine « \(r.nom) »"
            guard !r.id.trimmed.isEmpty, !r.nom.trimmed.isEmpty else { throw FormatError("Une routine n'a pas de nom ou d'identifiant.") }
            guard r.jours.allSatisfy((1...7).contains) else { throw FormatError("\(at) : les jours vont de 1 (lundi) à 7 (dimanche).") }
            if let d = r.dossier, !folders.contains(d) { throw FormatError("\(at) : dossier « \(d) » inconnu.") }
            for e in r.exercices {
                guard knows(e.exercice) else { throw FormatError("\(at) : exercice « \(e.exercice) » inconnu.") }
                guard (0...3600).contains(e.reposSecondes ?? 0) else { throw FormatError("\(at) : repos de \(e.reposSecondes ?? 0) secondes impossible.") }
                guard e.series.count <= 50 else { throw FormatError("\(at) : trop de séries pour un exercice.") }
                for s in e.series {
                    guard types.contains(where: { $0.1 == s.type }) else { throw FormatError("\(at) : type de série « \(s.type) » inconnu.") }
                    let numbers = [s.kg, s.reps, s.secondes, s.metres, s.autre, s.repsMin.map(Double.init), s.repsMax.map(Double.init)].compactMap { $0 }
                    guard numbers.allSatisfy({ (0...100_000).contains($0) }) else { throw FormatError("\(at) : une série a un nombre impossible.") }
                    if let max = s.repsMax, max < s.repsMin ?? 0 { throw FormatError("\(at) : repsMax est plus petit que repsMin.") }
                }
            }
        }
        return file
    }

    private static let keys: Set<String> = ["format", "dossiers", "routines", "id", "nom", "detail", "dossier", "jours", "exercices", "supprimee", "exercice", "note", "superset", "reposSecondes",
                                            "series", "type", "kg", "reps", "repsMin", "repsMax", "secondes", "metres", "autre"]

    private static func unknownKey(_ value: Any) -> String? {
        if let list = value as? [Any] { return list.lazy.compactMap(unknownKey).first }
        guard let object = value as? [String: Any] else { return nil }
        return object.keys.sorted().first { !keys.contains($0) } ?? object.values.lazy.compactMap(unknownKey).first
    }

    private static func unique(_ ids: [String], _ what: String) throws {
        var seen = Set<String>()
        for id in ids where !seen.insert(id).inserted { throw FormatError("routines.json : \(what) ont l'identifiant « \(id) ».") }
    }

    private static func place(_ e: DecodingError) -> String {
        func path(_ c: DecodingError.Context) -> String { c.codingPath.map { $0.intValue.map { "n° \($0 + 1)" } ?? $0.stringValue }.joined(separator: ", ") }
        switch e {
        case .keyNotFound(let key, let c): return "« \(key.stringValue) » manque" + (c.codingPath.isEmpty ? "" : " dans \(path(c))")
        case .typeMismatch(_, let c), .valueNotFound(_, let c): return "valeur du mauvais type dans \(path(c))"
        case .dataCorrupted(let c): return c.codingPath.isEmpty ? "le fichier est coupé ou mal écrit" : "valeur impossible dans \(path(c))"
        @unknown default: return "format inattendu"
        }
    }

    /// Texte du fichier, toujours écrit de la même façon.
    var data: Data { ClaudeText.json(self) }
}

extension RoutineFile.Item {
    init(_ r: Routine, _ names: [String: String]) {
        id = r.id
        nom = r.name
        detail = r.detail.isEmpty ? nil : r.detail
        dossier = r.folderID
        jours = r.days.sorted()
        exercices = r.entries.map { RoutineFile.Line($0, names) }
    }

    /// Sans le nom des exercices, donné pour la lecture seulement.
    var plain: Self {
        var r = self
        r.jours = Array(Set(r.jours)).sorted()
        if r.detail?.isEmpty == true { r.detail = nil }
        for i in r.exercices.indices {
            r.exercices[i].nom = nil
            if r.exercices[i].note?.isEmpty == true { r.exercices[i].note = nil }
        }
        r.supprimee = nil
        return r
    }

    /// La routine de l'app. Ce que le fichier ne dit pas (identifiants, origine) est repris de l'ancienne.
    func routine(old: Routine?) -> Routine {
        var r = old ?? Routine(id: id, name: nom)
        r.name = nom
        r.detail = detail ?? ""
        r.folderID = dossier
        r.days = Array(Set(jours)).sorted()
        var left = old?.entries ?? []
        r.entries = exercices.map { line in
            let same = left.firstIndex { $0.exerciseID == line.exercice }
            let before = same.map { left.remove(at: $0) }
            var e = before ?? ExerciseEntry(exerciseID: line.exercice)
            e.note = line.note ?? ""
            e.superset = line.superset
            e.restSeconds = line.reposSecondes
            e.sets = line.series.enumerated().map { i, s in
                LoggedSet(id: (before?.sets.indices.contains(i) ?? false) ? before!.sets[i].id : UUID(), type: RoutineFile.types.first { $0.1 == s.type }?.0 ?? .normal,
                          weightKg: s.kg, reps: s.reps, repMin: s.repsMin, repMax: s.repsMax, seconds: s.secondes, meters: s.metres, custom: s.autre)
            }
            return e
        }
        r.entries.tidySupersets()
        r.edited = true
        return r
    }
}

extension RoutineFile.Line {
    init(_ e: ExerciseEntry, _ names: [String: String]) {
        exercice = e.exerciseID
        nom = names[e.exerciseID]
        note = e.note.isEmpty ? nil : e.note
        superset = e.superset
        reposSecondes = e.restSeconds
        series = e.sets.map(RoutineFile.Series.init)
    }
}

extension RoutineFile.Series {
    init(_ s: LoggedSet) {
        type = RoutineFile.name(s.type)
        kg = s.weightKg; reps = s.reps; repsMin = s.repMin; repsMax = s.repMax; secondes = s.seconds; metres = s.meters; autre = s.custom
        // À l'envers, le temps de taper le deuxième nombre
        if let a = repsMin, let b = repsMax, a > b { (repsMin, repsMax) = (b, a) }
    }
}

// MARK: Accord entre l'iPhone et le dépôt

/// Réponse de l'utilisateur quand la même routine a changé des deux côtés.
enum ConflictChoice { case mine, theirs }

struct RoutineMerge: Equatable {
    /// Ce que l'iPhone et le dépôt doivent contenir tous les deux.
    var merged = RoutineFile()
    /// Noms des routines et dossiers modifiés des deux côtés. Tant qu'il y en a, rien n'est écrit nulle part.
    var conflicts: [String] = []

    /// `base` : dernier contenu commun. nil la première fois.
    static func plan(base: RoutineFile?, mine: RoutineFile, theirs: RoutineFile, choice: ConflictChoice? = nil) -> RoutineMerge {
        var m = RoutineMerge()
        let deleted = Set(theirs.routines.filter { $0.supprimee == true }.map(\.id))
        m.merged.dossiers = m.merge(base?.dossiers ?? [], mine.dossiers, theirs.dossiers, deleted: [], choice, same: ==, name: \.nom)
        m.merged.routines = m.merge(base?.routines ?? [], mine.routines, theirs.routines.filter { $0.supprimee != true }, deleted: deleted, choice, same: { $0.plain == $1.plain }, name: \.nom)
        // Un dossier supprimé d'un côté et utilisé de l'autre
        let folders = Set(m.merged.dossiers.map(\.id))
        for i in m.merged.routines.indices { if let d = m.merged.routines[i].dossier, !folders.contains(d) { m.merged.routines[i].dossier = nil } }
        return m
    }

    private mutating func merge<T: Identifiable>(_ base: [T], _ mine: [T], _ theirs: [T], deleted: Set<String>, _ choice: ConflictChoice?,
                                                 same: (T, T) -> Bool, name: (T) -> String) -> [T] where T.ID == String {
        func index(_ l: [T]) -> [String: T] { Dictionary(l.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        func equal(_ a: T?, _ b: T?) -> Bool { a == nil && b == nil || a.flatMap { x in b.map { same(x, $0) } } ?? false }
        let old = index(base), here = index(mine), there = index(theirs)
        var ids = mine.map(\.id)
        for id in theirs.map(\.id) + base.map(\.id) where !ids.contains(id) { ids.append(id) }
        return ids.compactMap { id in
            let o = old[id], a = here[id]
            // Absente du dépôt sans être marquée supprimée : fichier coupé ou oubli, ce n'est pas une suppression
            let b = deleted.contains(id) ? nil : there[id] ?? o
            if equal(a, b) || equal(b, o) { return a }
            if equal(a, o) { return b }
            switch choice {
            case .mine: return a
            case .theirs: return b
            case nil:
                conflicts.append((a ?? b ?? o).map(name) ?? id)
                return a
            }
        }
    }
}

extension RoutineFile {
    /// Même contenu, sans tenir compte de l'ordre des routines ni du nom des exercices.
    func says(_ other: RoutineFile) -> Bool {
        func key(_ f: RoutineFile) -> ([String: Folder], [String: Item]) {
            (Dictionary(f.dossiers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), Dictionary(f.routines.map { ($0.id, $0.plain) }, uniquingKeysWith: { a, _ in a }))
        }
        return key(self) == key(other) && !routines.contains { $0.supprimee == true } && !other.routines.contains { $0.supprimee == true }
    }
}

extension GymLibrary {
    /// Met les routines et les dossiers de l'iPhone d'accord avec `file`. Le reste ne bouge pas.
    mutating func take(_ file: RoutineFile) {
        for f in folders where !file.dossiers.contains(where: { $0.id == f.id }) { deleteFolder(f.id) }
        for f in file.dossiers {
            var x = folders.first { $0.id == f.id } ?? RoutineFolder(id: f.id, name: f.nom)
            guard folders.first(where: { $0.id == f.id })?.name != f.nom else { continue }
            x.name = f.nom
            save(x)
        }
        for r in routines where !file.routines.contains(where: { $0.id == r.id }) { deleteRoutine(r.id) }
        for r in file.routines {
            let old = routine(r.id)
            if let old, RoutineFile.Item(old, [:]).plain == r.plain { continue }
            save(r.routine(old: old))
        }
    }
}

// MARK: Séances, exercices et README, écrits seulement par l'app

struct WorkoutFile: Codable, Equatable {
    struct Item: Codable, Equatable {
        var id: String
        var nom: String
        var detail: String?
        var note: String?
        var debut: String
        var fin: String
        var routine: String?
        var exercices: [RoutineFile.Line]
    }
    var format = RoutineFile.format
    var mois: String
    var seances: [Item]

    /// Un fichier par mois, en heure universelle : le fichier ne change pas quand l'iPhone voyage.
    static func all(_ l: GymLibrary) -> [String: Data] {
        let names = Dictionary(l.exercises.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let iso = ISO8601DateFormatter()
        let months = Dictionary(grouping: l.workouts) { String(iso.string(from: $0.start).prefix(7)) }
        return Dictionary(uniqueKeysWithValues: months.map { month, list in
            let items = list.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.map { w in
                Item(id: w.id, nom: w.name, detail: w.detail.isEmpty ? nil : w.detail, note: w.note.isEmpty ? nil : w.note, debut: iso.string(from: w.start), fin: iso.string(from: w.end),
                     routine: w.routineID, exercices: w.entries.map { RoutineFile.Line($0, names) })
            }
            return (path(month), ClaudeText.json(WorkoutFile(mois: month, seances: items)))
        })
    }

    static func path(_ month: String) -> String { "seances/\(month).json" }
    static func empty(_ path: String) -> Data { ClaudeText.json(WorkoutFile(mois: String(path.dropFirst(8).prefix(7)), seances: [])) }
}

struct ExerciseFile: Codable, Equatable {
    struct Item: Codable, Equatable {
        var id: String
        var nom: String
        var muscle: String
        var materiel: String
        var mesure: String
    }
    var format = RoutineFile.format
    var exercices: [Item]

    init(_ l: GymLibrary) {
        exercices = l.exercises.sorted { $0.id < $1.id }.map { Item(id: $0.id, nom: $0.name, muscle: $0.muscle.label, materiel: $0.equipment.label, mesure: $0.tracking.rawValue) }
    }
}

enum ClaudeText {
    static func json(_ value: some Encodable) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return ((try? e.encode(value)) ?? Data()) + Data("\n".utf8)
    }

    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    static let readme = """
    # Séances et routines de Balèze

    Ce dépôt est écrit par l'app Balèze et lu par Claude. Il doit rester privé.

    | Fichier | Écrit par | Contenu |
    |---|---|---|
    | `routines.json` | l'app et Claude | dossiers et routines |
    | `seances/AAAA-MM.json` | l'app seulement | séances faites, un fichier par mois |
    | `exercices.json` | l'app seulement | exercices utilisables et leurs identifiants |
    | `suivi/AAAA-MM.json` | l'app seulement | totaux de chaque jour terminé, un fichier par mois |
    | `analyse.json` | Claude seulement | avis affiché dans Séances > Analyse |
    | `sauvegarde/baleze.json` | l'app seulement | sauvegarde de toute l'app |
    | `README.md` | l'app seulement | ce texte |

    ## routines.json

    ```json
    {
      "format": 1,
      "dossiers": [{ "id": "salle", "nom": "Salle" }],
      "routines": [{
        "id": "haut-a",
        "nom": "Haut du corps",
        "detail": "Pecs et dos",
        "dossier": "salle",
        "jours": [1, 4],
        "exercices": [{
          "exercice": "identifiant pris dans exercices.json",
          "note": "Coudes serrés",
          "reposSecondes": 90,
          "series": [
            { "type": "echauffement", "kg": 20, "reps": 10 },
            { "type": "normale", "kg": 40, "repsMin": 8, "repsMax": 12 }
          ]
        }]
      }]
    }
    ```

    - `format` : toujours 1.
    - `id` : ne change jamais. Une nouvelle routine prend un nouvel identifiant, unique dans le fichier.
    - `jours` : jours prévus, de 1 (lundi) à 7 (dimanche). Liste vide si aucun.
    - `exercice` : identifiant d'`exercices.json`. Un identifiant inconnu fait refuser le fichier.
    - `nom` d'un exercice : écrit par l'app pour la lecture, ignoré au retour.
    - `superset` : facultatif. Les exercices voisins avec le même numéro s'enchaînent.
    - `reposSecondes` : facultatif, de 0 à 3600.
    - `type` d'une série : `echauffement`, `normale`, `degressive` ou `echec`.
    - Une série prévoit `reps`, ou une fourchette `repsMin` et `repsMax`, ou `secondes`, ou `metres`. `kg` est le poids soulevé, le lest, ou l'aide si l'exercice est assisté.
    - Un champ inconnu ou mal écrit fait refuser le fichier.
    - Un champ facultatif s'omet : ne pas écrire de texte vide.

    ## Règles

    1. Garder tout ce qui n'est pas à changer. Relire le fichier juste avant de l'écrire.
    2. Pour supprimer une routine, ajouter `"supprimee": true` à la routine. Une routine simplement absente n'est pas supprimée : l'app la remet.
    3. Un fichier avec une seule erreur est refusé en entier. L'iPhone garde alors ses routines et l'app dit où est l'erreur.
    4. Si la même routine a changé ici et sur l'iPhone, rien n'est remplacé : l'app demande quelle version garder.
    5. L'app lit le fichier à son ouverture. Les changements y apparaissent à ce moment.
    6. Ne jamais modifier ni supprimer `suivi/` ni `sauvegarde/baleze.json` : la sauvegarde sert à restaurer l'app. Ses anciennes versions sont dans l'historique du dépôt.

    ## seances/AAAA-MM.json

    Mêmes champs que les routines pour les exercices et les séries, avec ce qui a été fait. `debut` et `fin` sont en heure universelle (UTC). `routine` est l'identifiant de la routine suivie. Une correction se fait dans l'app : ce qui serait écrit ici est remplacé.

    ## suivi/AAAA-MM.json

    Un objet par jour terminé, sous sa date. `mange` et `cibles` : `kcal`, `prot`, `gluc`, `lip` et `fibr` (grammes sauf `kcal`). `objectif` est le nom de l'objectif du jour. `pas` ne compte pas ceux des séances. `depense` est la dépense totale estimée. `poids` est la moyenne des pesées du jour. `exclu` : jour retiré des moyennes. Ce qui n'est pas connu est absent, ce n'est pas zéro.

    ## analyse.json

    ```json
    {
      "format": 1,
      "date": "2026-12-29",
      "situation": [{ "titre": "Poids", "texte": "Une phrase courte, avec les chiffres.", "etat": "bien" }],
      "courtTerme": [{ "titre": "Ce qu'il faut faire cette semaine", "texte": "Pourquoi." }],
      "moyenTerme": [{ "titre": "Ce qu'il faut faire en 4 à 8 semaines", "texte": "Pourquoi." }]
    }
    ```

    - Les trois listes sont obligatoires, avec 5 points au plus chacune, le plus important d'abord. Une liste peut être vide, pas les trois.
    - Les cinq champs `format`, `date`, `situation`, `courtTerme` et `moyenTerme` sont obligatoires, sans aucun autre.
    - `date` : AAAA-MM-JJ, pas plus tard que demain.
    - `titre` : obligatoire, 80 caractères au plus, jamais deux fois le même dans une liste. `texte` : obligatoire, 400 au plus.
    - `etat` : facultatif, `bien`, `attention` ou `info`.
    - Un champ inconnu ou mal écrit fait refuser le fichier : l'app garde l'avis d'avant.
    - L'app ne l'écrit jamais. Sans ce fichier, la partie n'est pas affichée. Après 14 jours, elle est marquée « ancien ».

    ## exercices.json

    `mesure` dit ce qui se note : `\(Tracking.allCases.map(\.rawValue).joined(separator: "`, `"))`.

    """
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
