import Foundation

enum SetType: String, Codable, CaseIterable, Identifiable {
    case warmup, normal, drop = "dropset", failure
    var id: String { rawValue }

    var label: String {
        switch self {
        case .warmup: return "Échauffement"
        case .normal: return "Normale"
        case .drop: return "Dégressive"
        case .failure: return "Échec"
        }
    }

    init(from decoder: Decoder) throws {
        self = SetType(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .normal
    }
}

/// Une série, prévue dans une routine ou faite dans une séance.
struct LoggedSet: Codable, Equatable, Identifiable {
    var id = UUID()
    var type = SetType.normal
    /// Poids soulevé, lest, ou aide si l'exercice est assisté.
    var weightKg: Double?
    var reps: Double?
    var repMin: Int?
    var repMax: Int?
    var seconds: Double?
    var meters: Double?
    /// Étages ou pas, pour les rares machines comptées ainsi.
    var custom: Double?

    init(id: UUID = UUID(), type: SetType = .normal, weightKg: Double? = nil, reps: Double? = nil, repMin: Int? = nil, repMax: Int? = nil,
         seconds: Double? = nil, meters: Double? = nil, custom: Double? = nil) {
        self.id = id; self.type = type; self.weightKg = weightKg; self.reps = reps; self.repMin = repMin; self.repMax = repMax
        self.seconds = seconds; self.meters = meters; self.custom = custom
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.read(.id) ?? UUID()
        type = c.read(.type) ?? .normal
        weightKg = c.read(.weightKg); reps = c.read(.reps); repMin = c.read(.repMin); repMax = c.read(.repMax)
        seconds = c.read(.seconds); meters = c.read(.meters); custom = c.read(.custom)
    }

    /// Reps prévues : une fourchette, ou un seul nombre si `high` est vide.
    var low: Int? {
        get { repMin ?? reps.map { Int($0) } }
        set {
            if repMax != nil { repMin = newValue } else { reps = newValue.map(Double.init); repMin = nil }
        }
    }
    var high: Int? {
        get { repMax }
        set {
            let bottom = low
            if let newValue { (repMin, repMax, reps) = (bottom, newValue, nil) } else { (repMin, repMax, reps) = (nil, nil, bottom.map(Double.init)) }
        }
    }

    /// Même série à remplir, avec un nouvel identifiant.
    var copy: LoggedSet { var s = self; s.id = UUID(); return s }
}

/// Un exercice dans une routine ou dans une séance.
struct ExerciseEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var exerciseID: String
    var note = ""
    /// Les exercices voisins qui portent le même numéro s'enchaînent.
    var superset: Int?
    var restSeconds: Int?
    var sets: [LoggedSet] = []

    init(id: UUID = UUID(), exerciseID: String, note: String = "", superset: Int? = nil, restSeconds: Int? = nil, sets: [LoggedSet] = []) {
        self.id = id; self.exerciseID = exerciseID; self.note = note; self.superset = superset; self.restSeconds = restSeconds; self.sets = sets
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exerciseID = try c.decode(String.self, forKey: .exerciseID)
        id = c.read(.id) ?? UUID()
        note = c.read(.note) ?? ""
        superset = c.read(.superset); restSeconds = c.read(.restSeconds)
        sets = c.readList(.sets)
    }

    var workingSets: [LoggedSet] { sets.filter { $0.type != .warmup } }
}

extension [ExerciseEntry] {
    /// L'exercice s'enchaîne avec le suivant.
    func isLinked(_ i: Int) -> Bool { indices.contains(i + 1) && self[i].superset != nil && self[i].superset == self[i + 1].superset }

    mutating func setLinked(_ linked: Bool, _ i: Int) {
        guard indices.contains(i), indices.contains(i + 1), linked != isLinked(i) else { return }
        let free = (compactMap(\.superset).max() ?? 0) + 1
        if linked {
            let group = self[i].superset ?? self[i + 1].superset ?? free, old = self[i + 1].superset
            self[i].superset = group
            self[i + 1].superset = group
            for j in indices where j > i && old != nil && self[j].superset == old { self[j].superset = group }
        } else {
            let group = self[i].superset
            for j in indices where j > i && self[j].superset == group { self[j].superset = free }
        }
        tidySupersets()
    }

    /// Après un déplacement ou un retrait : un superset n'a que des exercices voisins, et au moins deux.
    mutating func tidySupersets() {
        var number = 0, i = 0
        while i < count {
            var end = i + 1
            if let group = self[i].superset {
                while end < count, self[end].superset == group { end += 1 }
                if end - i > 1 { number += 1 }
                for j in i..<end { self[j].superset = end - i > 1 ? number : nil }
            }
            i = end
        }
    }
}

/// Origine de ce qui a été repris de Hevy avant le retrait du lien. L'identifiant sert encore au calcul des calories.
struct HevyOrigin: Codable, Equatable {
    var id: String
    /// Titre d'origine.
    var title = ""
    var updated: Date?
}

struct Exercise: Codable, Equatable, Identifiable {
    /// « hevy: », « repdb: » ou « perso: » suivi de l'identifiant. Ne change jamais.
    var id: String
    var name: String
    var muscle: Muscle = .other
    var others: [Muscle] = []
    var equipment: Equipment = .other
    var tracking: Tracking = .weightReps
    var hevy: HevyOrigin?
    /// Fiche RepDB qui donne l'image et la consigne.
    var repdbID: String?
    var isCustom = false
    /// Modifié dans Balèze : la table des noms n'y touche plus.
    var edited = false

    init(id: String, name: String, muscle: Muscle = .other, others: [Muscle] = [], equipment: Equipment = .other, tracking: Tracking = .weightReps,
         hevy: HevyOrigin? = nil, repdbID: String? = nil, isCustom: Bool = false, edited: Bool = false) {
        self.id = id; self.name = name; self.muscle = muscle; self.others = others; self.equipment = equipment; self.tracking = tracking
        self.hevy = hevy; self.repdbID = repdbID; self.isCustom = isCustom; self.edited = edited
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.read(.name) ?? "Sans nom"
        muscle = c.read(.muscle) ?? .other
        others = c.readList(.others)
        equipment = c.read(.equipment) ?? .other
        tracking = c.read(.tracking) ?? .weightReps
        hevy = c.read(.hevy); repdbID = c.read(.repdbID)
        isCustom = c.read(.isCustom) ?? false
        edited = c.read(.edited) ?? false
    }
}

struct RoutineFolder: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var hevy: HevyOrigin?
    var edited = false

    init(id: String = UUID().uuidString, name: String, hevy: HevyOrigin? = nil) { self.id = id; self.name = name; self.hevy = hevy }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.read(.name) ?? "Dossier"
        hevy = c.read(.hevy)
        edited = c.read(.edited) ?? false
    }
}

struct Routine: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var detail = ""
    var folderID: String?
    /// Jours prévus, de 1 (lundi) à 7 (dimanche).
    var days: [Int] = []
    var entries: [ExerciseEntry] = []
    var hevy: HevyOrigin?
    var edited = false

    init(id: String = UUID().uuidString, name: String, detail: String = "", folderID: String? = nil, days: [Int] = [],
         entries: [ExerciseEntry] = [], hevy: HevyOrigin? = nil) {
        self.id = id; self.name = name; self.detail = detail; self.folderID = folderID; self.days = days; self.entries = entries; self.hevy = hevy
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.read(.name) ?? "Routine"
        detail = c.read(.detail) ?? ""
        folderID = c.read(.folderID)
        days = (c.readList(.days) as [Int]).filter((1...7).contains)
        entries = c.readList(.entries)
        hevy = c.read(.hevy)
        edited = c.read(.edited) ?? false
    }

    var setCount: Int { entries.reduce(0) { $0 + $1.sets.count } }
}

struct Workout: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var detail = ""
    var note = ""
    var start: Date
    var end: Date
    /// Routine de Balèze dont vient la séance.
    var routineID: String?
    var entries: [ExerciseEntry] = []
    var hevy: HevyOrigin?
    var edited = false

    init(id: String = UUID().uuidString, name: String, detail: String = "", note: String = "", start: Date, end: Date, routineID: String? = nil,
         entries: [ExerciseEntry] = [], hevy: HevyOrigin? = nil) {
        self.id = id; self.name = name; self.detail = detail; self.note = note; self.start = start; self.end = end
        self.routineID = routineID; self.entries = entries; self.hevy = hevy
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        start = try c.decode(Date.self, forKey: .start)
        end = c.read(.end) ?? start
        name = c.read(.name) ?? "Séance"
        detail = c.read(.detail) ?? ""
        note = c.read(.note) ?? ""
        routineID = c.read(.routineID)
        entries = c.readList(.entries)
        hevy = c.read(.hevy)
        edited = c.read(.edited) ?? false
    }

    var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
    func setCount(warmup: Bool) -> Int { entries.reduce(0) { $0 + (warmup ? $1.sets : $1.workingSets).count } }
    /// Poids × reps, en kg.
    func volumeKg(warmup: Bool) -> Double { entries.reduce(0) { $0 + $1.volumeKg(warmup: warmup) } }
}

extension ExerciseEntry {
    func volumeKg(warmup: Bool) -> Double { (warmup ? sets : workingSets).reduce(0) { $0 + max($1.weightKg ?? 0, 0) * max($1.reps ?? 0, 0) } }
}

/// Séances, routines et exercices. Enregistré dans un seul fichier, à part du journal.
struct GymLibrary: Codable, Equatable {
    static let currentVersion = 1

    var version = currentVersion
    var exercises: [Exercise] = []
    var folders: [RoutineFolder] = []
    var routines: [Routine] = []
    /// De la plus récente à la plus ancienne.
    var workouts: [Workout] = []
    var settings = GymSettings()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.read(.version) ?? 1
        exercises = c.readList(.exercises)
        folders = c.readList(.folders)
        routines = c.readList(.routines)
        workouts = c.readList(.workouts)
        settings = c.read(.settings) ?? GymSettings()
    }

    func exercise(_ id: String) -> Exercise? { exercises.first { $0.id == id } }
    func routine(_ id: String?) -> Routine? { routines.first { $0.id == id } }

    // MARK: Changements faits dans Balèze

    mutating func save(_ e: Exercise) {
        var e = e
        e.edited = true
        if let i = exercises.firstIndex(where: { $0.id == e.id }) { exercises[i] = e } else { exercises.append(e) }
    }

    /// Garde un exercice de la grande liste parmi les siens, pour qu'une routine puisse s'en servir.
    mutating func adopt(_ e: Exercise) {
        if exercise(e.id) == nil { exercises.append(e) }
    }

    /// Un exercice utilisé quelque part ne peut pas être supprimé.
    func isUsed(_ exerciseID: String) -> Bool {
        workouts.contains { $0.entries.contains { $0.exerciseID == exerciseID } } || routines.contains { $0.entries.contains { $0.exerciseID == exerciseID } }
    }

    mutating func deleteExercise(_ id: String) {
        guard !isUsed(id) else { return }
        exercises.removeAll { $0.id == id }
    }

    mutating func save(_ r: Routine) {
        var r = r
        r.edited = true
        if let i = routines.firstIndex(where: { $0.id == r.id }) { routines[i] = r } else { routines.append(r) }
    }

    mutating func deleteRoutine(_ id: String) {
        routines.removeAll { $0.id == id }
    }

    mutating func save(_ f: RoutineFolder) {
        var f = f
        f.edited = true
        if let i = folders.firstIndex(where: { $0.id == f.id }) { folders[i] = f } else { folders.append(f) }
    }

    /// Supprime le dossier et garde ses routines.
    mutating func deleteFolder(_ id: String) {
        folders.removeAll { $0.id == id }
        for i in routines.indices where routines[i].folderID == id {
            routines[i].folderID = nil
            routines[i].edited = true
        }
    }

    mutating func save(_ w: Workout) {
        var w = w
        w.edited = true
        if let i = workouts.firstIndex(where: { $0.id == w.id }) { workouts[i] = w } else { workouts.append(w) }
        workouts.sort { $0.start > $1.start }
    }

    mutating func deleteWorkout(_ id: String) {
        workouts.removeAll { $0.id == id }
    }
}

extension GymLibrary {
    /// Applique une table de noms et de correspondances plus récente aux exercices déjà là.
    mutating func apply(_ french: RepDBFrench) {
        for i in exercises.indices {
            if let h = exercises[i].hevy?.id, exercises[i].repdbID == nil { exercises[i].repdbID = french.hevy[h] }
            // Un exercice repris garde le nom qu'il avait
            guard exercises[i].hevy == nil, !exercises[i].edited, !exercises[i].isCustom, let name = exercises[i].repdbID.flatMap({ french.names[$0] }) else { continue }
            exercises[i].name = name
        }
    }

    /// Séances assez récentes pour compter dans les dépenses, de la plus récente à la plus ancienne.
    func recentSessions(now: Date = Date()) -> [GymSession] {
        let byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return workouts.filter { $0.start > now.addingTimeInterval(-Double(Activity.days + 2) * 86400) }.map { $0.session(byID) }
    }
}

extension Workout {
    /// Même séance pour le calcul des calories, avec les identifiants d'exercices qu'il connaît.
    func session(_ exercises: [String: Exercise]) -> GymSession {
        GymSession(id: hevy?.id ?? id, title: name, start: start, end: end, exercises: entries.map { e in
            let known = exercises[e.exerciseID]
            return GymExercise(templateID: known?.hevy?.id ?? e.exerciseID,
                               kind: known.map { ExerciseKind(primary: $0.muscle.rawValue, secondary: $0.others.map(\.rawValue)) },
                               sets: e.sets.map { GymSet(weightKg: $0.weightKg, reps: $0.reps, seconds: $0.seconds, meters: $0.meters) })
        })
    }
}

// MARK: Lecture tolérante

private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension KeyedDecodingContainer {
    /// Valeur absente ou illisible : nil, sans perdre le reste.
    func read<T: Decodable>(_ key: Key) -> T? { (try? decodeIfPresent(T.self, forKey: key)) ?? nil }

    /// Un élément illisible ne fait pas perdre les autres.
    func readList<T: Decodable>(_ key: Key) -> [T] {
        ((try? decodeIfPresent([Lossy<T>].self, forKey: key)) ?? nil)?.compactMap(\.value) ?? []
    }
}

// MARK: Fichier

/// Lit et écrit la bibliothèque. Un fichier abîmé, ou écrit par une version plus récente, est copié à côté avant d'être remplacé.
struct GymFile {
    let url: URL

    static var standard: GymFile { GymFile(url: URL.applicationSupportDirectory.appendingPathComponent("seances.json")) }

    private func beside(_ name: String) -> URL { url.deletingPathExtension().appendingPathExtension("\(name).json") }

    /// Erreur seulement si le fichier existe et ne peut pas être ouvert : dans ce cas il ne faut rien écrire par-dessus.
    func load() throws -> GymLibrary {
        guard FileManager.default.fileExists(atPath: url.path) else { return GymLibrary() }
        let data = try Data(contentsOf: url)
        guard let library = try? JSONDecoder().decode(GymLibrary.self, from: data) else {
            try keep(data, as: "illisible")
            return GymLibrary()
        }
        if library.version > GymLibrary.currentVersion || Self.count(library) < Self.count(data) { try keep(data, as: "illisible") }
        return library
    }

    func save(_ library: GymLibrary) throws {
        var library = library
        library.version = GymLibrary.currentVersion
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(library).write(to: url, options: .atomic)
    }

    private func keep(_ data: Data, as name: String) throws { try data.write(to: beside(name), options: .atomic) }

    private static func count(_ l: GymLibrary) -> Int {
        l.exercises.count + l.folders.count + l.routines.count + l.workouts.count
            + (l.routines.flatMap(\.entries) + l.workouts.flatMap(\.entries)).reduce(0) { $0 + 1 + $1.sets.count }
    }

    /// Nombre d'éléments écrits dans le fichier, pour savoir si certains n'ont pas pu être lus.
    private static func count(_ data: Data) -> Int {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return 0 }
        func list(_ o: [String: Any], _ key: String) -> [Any] { o[key] as? [Any] ?? [] }
        let holders = (list(root, "routines") + list(root, "workouts")).compactMap { $0 as? [String: Any] }
        let entries = holders.flatMap { list($0, "entries") }
        return list(root, "exercises").count + list(root, "folders").count + holders.count + entries.count
            + entries.compactMap { $0 as? [String: Any] }.reduce(0) { $0 + list($1, "sets").count }
    }
}
