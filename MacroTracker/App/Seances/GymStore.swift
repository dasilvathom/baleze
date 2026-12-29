import Foundation
import SwiftUI

/// Garde les séances, les routines et les exercices en mémoire et les enregistre dans leur propre fichier.
@MainActor
final class GymStore: ObservableObject {
    @Published private(set) var library = GymLibrary()
    /// Ce que Balèze change aux séances lues dans Hevy, pour les calories.
    @Published private(set) var changes = SessionChanges()
    /// Part de la reprise déjà lue, de 0 à 1. nil si aucune reprise n'est en cours.
    @Published private(set) var importing: Double?
    @Published private(set) var importError: String?
    @Published var saveFailed = false
    /// Dossiers de routines ouverts dans la liste. Un choix d'affichage : il reste sur cet iPhone.
    @Published private(set) var openFolders = Set(UserDefaults.standard.stringArray(forKey: GymStore.foldersKey) ?? [])
    /// Faux si le fichier existe et n'a pas pu être ouvert : rien n'est alors écrit par-dessus.
    @Published private(set) var isOpen = false
    /// Tirés de la bibliothèque une fois par changement, car les listes s'en servent à chaque ligne.
    private(set) var exercises: [String: Exercise] = [:]
    private(set) var lastTimes: [String: ExerciseTime] = [:]

    private let file: GymFile
    private var saving: Task<Void, Never>?
    private var dirty = false
    private var bests: [String: ExerciseBest] = [:]
    private var allRecords: [ExerciseBests]?
    /// Change à chaque modification : moins cher à comparer que toute la bibliothèque.
    private(set) var revision = 0

    init(file: GymFile = .standard) {
        self.file = file
        open()
    }

    /// Relit le fichier s'il n'a pas pu l'être, par exemple avant le premier déverrouillage de l'iPhone.
    func open() {
        guard !isOpen, let saved = try? file.load() else { return }
        isOpen = true
        show(saved)
    }

    private func show(_ new: GymLibrary) {
        exercises = Dictionary(new.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        lastTimes = new.lastTimes
        bests = [:]
        allRecords = nil
        revision += 1
        library = new
        let c = new.sessionChanges
        if c != changes { changes = c }
    }

    /// Applique un changement, puis enregistre un court instant après : une frappe ne réécrit pas tout le fichier à chaque lettre.
    func update(_ change: (inout GymLibrary) -> Void) {
        guard isOpen else { saveFailed = true; return }
        var l = library
        change(&l)
        guard l != library else { return }
        show(l)
        dirty = true
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { flush() }
        }
    }

    /// Enregistre tout de suite ce qui attend.
    @discardableResult
    func flush() -> Bool {
        saving?.cancel()
        guard dirty else { return true }
        do {
            try file.save(library)
            dirty = false
        } catch { saveFailed = true }
        return !dirty
    }

    /// Séance terminée, écrite tout de suite. Faux si elle n'a pas pu l'être.
    func save(_ w: Workout, routine: Routine?) -> Bool {
        guard isOpen else { return false }
        update { l in
            l.save(w)
            if let routine { l.save(routine) }
        }
        return flush()
    }

    static var foldersKey: String {
        #if DEBUG
        if DemoHevy.isOn { return "dossiers-ouverts-essai" }
        #endif
        return "dossiers-ouverts"
    }

    func setFolder(_ id: String, open: Bool) {
        if open { openFolders.insert(id) } else { openFolders.remove(id) }
        UserDefaults.standard.set(openFolders.sorted(), forKey: Self.foldersKey)
    }

    /// Bibliothèque venue d'une sauvegarde. Faux si elle n'a pas pu être enregistrée : l'ancienne reste.
    func replace(_ new: GymLibrary) -> Bool {
        guard isOpen, importing == nil else { return false }
        saving?.cancel()
        guard (try? file.save(new)) != nil else { return false }
        dirty = false
        show(new)
        return true
    }

    /// Meilleures valeurs d'avant la séance en cours.
    func best(_ exerciseID: String) -> ExerciseBest {
        if let b = bests[exerciseID] { return b }
        let b = library.best(of: exerciseID, exercises[exerciseID]?.tracking ?? .weightReps)
        bests[exerciseID] = b
        return b
    }

    /// Calculés à la première demande après un changement, pas à chaque affichage.
    var records: [ExerciseBests] {
        if let r = allRecords { return r }
        let r = library.allRecords()
        allRecords = r
        return r
    }

    func kcal(_ w: Workout, weightKg: Double?) -> Double? { w.session(exercises).kcal(weightKg: weightKg) }

    // MARK: Hevy

    /// Reprend tout. Rien ne change tant que la lecture n'est pas complète et enregistrée.
    func importHevy(matches: HevyMatches) async {
        guard importing == nil, let key = HevyKey.read() else { return }
        guard isOpen else { importError = "Tes séances n'ont pas pu être ouvertes. Ferme Balèze puis relance-la."; return }
        importing = 0
        importError = nil
        defer { importing = nil }
        do {
            let all = try await HevyClient(key: key).everything { page, count in
                // Les routines et les exercices sont lus après les séances
                self.progress(0.9 * Double(page) / Double(count))
            }
            flush()
            var l = library
            l.merge(all, matches: matches)
            try file.backup()
            try file.save(l)
            show(l)
            if all.skipped > 0 { importError = "\(all.skipped) élément\(all.skipped > 1 ? "s" : "") de Hevy illisible\(all.skipped > 1 ? "s" : ""), non repris. Le reste est enregistré." }
        } catch let e as HevyError {
            importError = (e.errorDescription ?? "") + " Rien n'a été changé."
        } catch {
            importError = "La reprise n'a pas pu être enregistrée. Rien n'a été changé."
        }
    }

    private func progress(_ p: Double) { importing = p }

    /// Ajoute à l'historique les séances que Hevy vient de donner.
    func add(_ recent: [HevyWorkout], matches: HevyMatches) async {
        guard isOpen, library.imported != nil, importing == nil, !recent.isEmpty else { return }
        var templates: [HevyTemplate] = []
        if !library.unknownExercises(in: recent).isEmpty {
            // Sans les muscles, on attend la prochaine lecture plutôt que d'enregistrer un exercice incomplet
            guard let key = HevyKey.read(), let read = try? await HevyClient(key: key).templates() else { return }
            templates = read
        }
        guard importing == nil else { return }
        update { $0.merge(recent: recent, templates: templates, matches: matches) }
    }
}
