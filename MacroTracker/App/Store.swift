import Foundation
import SwiftUI

/// Garde le journal en mémoire et l'enregistre sur l'iPhone à chaque changement.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var journal: Journal
    @Published var saveFailed = false

    private let file: JournalFile
    /// Faux si le fichier existe et n'a pas pu être ouvert : rien n'est alors écrit par-dessus.
    private(set) var isOpen = false

    init(file: URL = Store.defaultFile) {
        self.file = JournalFile(url: file)
        journal = Journal(today: DateKey.from(Date()))
        refreshDay()
    }

    /// Relit le fichier s'il n'a pas pu l'être, par exemple avant le premier déverrouillage de l'iPhone.
    private func open() {
        guard !isOpen else { return }
        do {
            if let saved = try file.load() { journal = saved }
            isOpen = true
            saveFailed = false
        } catch { saveFailed = true }
    }

    nonisolated static var defaultFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("journal.json")
    }

    /// Applique un changement puis enregistre. Si minuit est passé, on change d'abord de jour.
    func update(_ change: (inout Journal) -> Void) {
        open()
        guard isOpen else { return }
        var j = journal
        j.rollOver(to: DateKey.from(Date()))
        change(&j)
        journal = j
        save()
    }

    /// Journal venu d'une sauvegarde. Faux s'il n'a pas pu être enregistré : l'ancien reste.
    func replace(_ new: Journal) -> Bool {
        open()
        guard isOpen else { return false }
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
        guard isOpen else { return }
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
        open()
        if journal.date != DateKey.from(Date()) { update { _ in } }
    }

    private func save() {
        do {
            try file.save(journal)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}
