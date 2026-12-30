import Foundation

/// Totaux par jour des derniers mois, dans leur propre fichier.
@MainActor
final class FollowUpStore: ObservableObject {
    @Published private(set) var followUp = FollowUp()
    private let file: URL
    /// Faux si le fichier existe mais n'a pas pu être lu, ou vient d'une version plus récente : rien n'est écrit par-dessus.
    private var isOpen = false

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("suivi.json")) {
        self.file = file
        open()
    }

    private func open() {
        guard !isOpen else { return }
        guard FileManager.default.fileExists(atPath: file.path) else { isOpen = true; return }
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode(FollowUp.self, from: data) {
            guard saved.version <= FollowUp.currentVersion else { return }
            followUp = saved
        } else {
            // Illisible : mis de côté au lieu d'être écrasé
            let aside = file.deletingPathExtension().appendingPathExtension("illisible.json")
            try? FileManager.default.removeItem(at: aside)
            guard (try? FileManager.default.moveItem(at: file, to: aside)) != nil else { return }
        }
        isOpen = true
    }

    func update(_ store: Store, _ steps: StepsService, _ gym: GymStore) {
        guard store.isOpen else { return }
        open()
        var f = followUp
        f.update(store.journal, walk: steps.pastWalk, sessions: gym.past(before: store.journal.date, days: Activity.days), weighIns: steps.weighIns ?? [])
        set(f)
    }

    /// Venu d'une sauvegarde.
    func replace(_ f: FollowUp) { open(); set(f) }

    private func set(_ f: FollowUp) {
        guard isOpen, f != followUp else { return }
        followUp = f
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(f).write(to: file, options: .atomic)
    }
}
