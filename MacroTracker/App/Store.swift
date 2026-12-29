import Foundation
import SwiftUI

/// Garde le journal en mémoire et l'enregistre sur l'iPhone à chaque changement.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var journal: Journal
    @Published var saveFailed = false

    private let file: URL

    init(file: URL = Store.defaultFile) {
        self.file = file
        let today = DateKey.from(Date())
        if let data = try? Data(contentsOf: file) {
            if let saved = try? JSONDecoder().decode(Journal.self, from: data) {
                journal = saved
            } else {
                // Fichier illisible : on le met de côté au lieu de l'écraser
                let backup = file.deletingPathExtension().appendingPathExtension("illisible.json")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.moveItem(at: file, to: backup)
                journal = Journal(today: today)
            }
        } else {
            journal = Journal(today: today)
        }
        refreshDay()
    }

    nonisolated static var defaultFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("journal.json")
    }

    /// Applique un changement puis enregistre. Si minuit est passé, on change d'abord de jour.
    func update(_ change: (inout Journal) -> Void) {
        var j = journal
        j.rollOver(to: DateKey.from(Date()))
        change(&j)
        journal = j
        save()
    }

    /// Journal venu d'une sauvegarde. Faux s'il n'a pas pu être enregistré : l'ancien reste.
    func replace(_ new: Journal) -> Bool {
        let old = journal
        journal = new
        journal.rollOver(to: DateKey.from(Date()))
        save()
        if saveFailed { journal = old }
        return !saveFailed
    }

    /// Met à jour les pas, le poids et la taille. Les pas d'une séance ne sont pas comptés aussi dans la marche.
    func refresh(_ steps: StepsService, _ gym: GymStore) async {
        refreshDay()
        await refreshSteps(steps, sessions: gym.today)
    }

    private func refreshSteps(_ steps: StepsService, sessions: [GymSession]) async {
        guard journal.settings.stepsEnabled else { return }
        await steps.refresh(sessions: sessions)
        apply(steps.body)
    }

    /// Active les pas si le poids et la taille sont connus. Renvoie false s'il faut les demander.
    func activate(_ steps: StepsService, _ gym: GymStore) async -> Bool {
        await steps.readBody()
        apply(steps.body)
        let s = journal.settings
        guard StepCalories(steps: 0, weightKg: s.weightKg, heightCm: s.heightCm) != nil else { return false }
        update { $0.setSteps(enabled: true) }
        await refresh(steps, gym)
        return true
    }

    private func apply(_ body: BodyMeasures) {
        var j = journal
        j.applyHealth(body)
        if j != journal { update { $0.applyHealth(body) } }
    }

    /// Objectif du matin, et retour en arrière pour les jours dont la séance a été supprimée ou déplacée.
    func follow(_ library: GymLibrary) {
        refreshDay()
        var j = journal
        j.startDay(planned: library.routines.contains { $0.days.contains(GymWeek.weekday(Date())) })
        if let switches = j.switches, !switches.isEmpty {
            let days = Set(library.workouts.map { DateKey.from($0.start) })
            for key in switches.keys where !days.contains(key) { j.sessionsGone(on: key) }
        }
        guard j != journal else { return }
        journal = j
        save()
    }

    func refreshDay() {
        if journal.date != DateKey.from(Date()) { update { _ in } }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(journal).write(to: file, options: .atomic)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}
