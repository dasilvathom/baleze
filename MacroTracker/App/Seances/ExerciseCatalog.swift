import SwiftUI

/// Grande liste d'exercices de RepDB. Téléchargée une fois, puis gardée sur l'iPhone avec les images déjà vues.
@MainActor
final class ExerciseCatalog: ObservableObject {
    @Published private(set) var details: [String: RepDBExercise] = [:]
    @Published private(set) var all: [Exercise] = []
    @Published private(set) var french = RepDBFrench()
    @Published private(set) var loading = false
    @Published private(set) var failed = false

    private nonisolated static let folder = URL.applicationSupportDirectory.appendingPathComponent("repdb", isDirectory: true)
    private static let listFile = folder.appendingPathComponent("exercices.json")
    private static let frenchFile = folder.appendingPathComponent("exercices-fr.json")

    init() {
        readFrench()
        if let data = try? Data(contentsOf: Self.listFile), let list = try? JSONDecoder().decode([RepDBExercise].self, from: data) { show(list) }
    }

    /// Traductions livrées avec l'app compilée sur le Mac. Une copie reste sur l'iPhone :
    /// une version installée sans ce fichier privé garde donc les noms français.
    private func readFrench() {
        func read(_ url: URL?) -> RepDBFrench? { url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(RepDBFrench.self, from: $0) } }
        let bundled = Bundle.main.url(forResource: "exercices-fr", withExtension: "json"), saved = read(Self.frenchFile)
        guard let new = read(bundled), new.version > saved?.version ?? 0 else { french = saved ?? RepDBFrench(); return }
        french = new
        if let data = try? JSONEncoder().encode(new) { try? Self.write(data, to: Self.frenchFile) }
    }

    private func show(_ list: [RepDBExercise]) {
        details = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        all = list.map { Exercise($0, french: french) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func download() async {
        // Une liste gardée par une ancienne version ne dit pas quels mouvements se ressemblent : elle est relue une fois
        guard all.isEmpty || details.values.allSatisfy({ $0.movement == nil }), !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: RepDBExercise.base.appendingPathComponent("exercises.json"))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let list = try await Task.detached { try RepDBExercise.list(from: data) }.value
            try? Self.write(JSONEncoder().encode(list), to: Self.listFile)
            show(list)
            failed = false
        } catch {
            failed = true
        }
    }

    func detail(_ e: Exercise) -> RepDBExercise? { e.repdbID.flatMap { details[$0] } }

    func steps(_ e: Exercise) -> [String] { detail(e).map { french.steps[$0.id] ?? $0.instructions } ?? [] }

    /// Exercices de la grande liste qui ne sont pas déjà parmi ceux de l'utilisateur.
    func others(than mine: [Exercise]) -> [Exercise] {
        let known = Set(mine.compactMap(\.repdbID))
        return all.filter { !known.contains($0.repdbID ?? "") }
    }

    /// Télécharge d'avance les images de ces exercices, pour la salle sans réseau.
    func prefetch(_ exercises: [Exercise]) async {
        for path in exercises.compactMap(detail).flatMap(\.images) {
            if Task.isCancelled { return }
            guard await ExerciseImages.shared.keep(path) else { return }
        }
    }

    /// Ces fichiers se retéléchargent : ils ne vont pas dans la sauvegarde iCloud.
    nonisolated static func write(_ data: Data, to url: URL) throws {
        var folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    nonisolated static func imageFile(_ path: String) -> URL {
        folder.appendingPathComponent("images", isDirectory: true).appendingPathComponent((path as NSString).lastPathComponent)
    }
}

/// Images d'exercices : sur l'iPhone si elles y sont déjà, sinon téléchargées puis gardées.
actor ExerciseImages {
    static let shared = ExerciseImages()
    private var running: [String: Task<Data?, Never>] = [:]

    func data(_ path: String) async -> Data? {
        if let saved = try? Data(contentsOf: ExerciseCatalog.imageFile(path)) { return saved }
        if let task = running[path] { return await task.value }
        let task = Task<Data?, Never> {
            guard let (data, response) = try? await URLSession.shared.data(from: RepDBExercise.base.appendingPathComponent(path)),
                  (response as? HTTPURLResponse)?.statusCode == 200, UIImage(data: data) != nil else { return nil }
            try? ExerciseCatalog.write(data, to: ExerciseCatalog.imageFile(path))
            return data
        }
        running[path] = task
        let data = await task.value
        running[path] = nil
        return data
    }

    /// Faux si l'image n'a pas pu être téléchargée.
    func keep(_ path: String) async -> Bool {
        if FileManager.default.fileExists(atPath: ExerciseCatalog.imageFile(path).path) { return true }
        return await data(path) != nil
    }
}

/// Image d'un exercice. Rien ne s'affiche tant qu'elle manque.
struct ExerciseImage: View {
    let path: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            // Toujours présent : sans aucun contenu, SwiftUI ne lancerait pas le chargement
            Color.clear.frame(height: 0)
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityLabel("Image de l'exercice")
            }
        }
        .task(id: path) { image = await ExerciseImages.shared.data(path).flatMap(UIImage.init) }
    }
}
