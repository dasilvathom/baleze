import SwiftUI

/// Restaure une sauvegarde, et garde de quoi l'annuler.
@MainActor
enum BackupFiles {
    /// État d'avant la dernière restauration.
    static var previous: URL {
        #if DEBUG
        if DemoHevy.isOn { return URL.applicationSupportDirectory.appendingPathComponent("avant-restauration-essai.json") }
        #endif
        return URL.applicationSupportDirectory.appendingPathComponent("avant-restauration.json")
    }

    static func openPrevious() throws -> Backup {
        guard let data = try? Data(contentsOf: previous) else { throw FormatError("Ce fichier n'a pas pu être ouvert.") }
        return try Backup.read(data)
    }

    /// Remplace tout, ou rien. L'état d'avant est écrit d'abord.
    static func restore(_ b: Backup, _ store: Store, _ gym: GymStore, _ follow: FollowUpStore) throws {
        guard gym.isOpen, gym.importing == nil else { throw FormatError("Tes séances ne sont pas disponibles. Relance Balèze, puis réessaie.") }
        let before = Backup(date: Date(), journal: store.journal, library: gym.library, followUp: follow.followUp)
        try before.data.write(to: previous, options: .atomic)
        // Le journal d'abord : il suit ensuite les séances restaurées
        guard store.replace(b.journal) else { throw FormatError("La sauvegarde n'a pas pu être enregistrée. Rien n'a été changé.") }
        guard gym.replace(b.bibliotheque) else {
            _ = store.replace(before.journal)
            throw FormatError("La sauvegarde n'a pas pu être enregistrée. Rien n'a été changé.")
        }
        if let f = b.suivi { follow.replace(f) }
    }
}

struct BackupView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var live: LiveStore
    @EnvironmentObject private var claude: ClaudeStore
    @EnvironmentObject private var follow: FollowUpStore
    @State private var versions: [RepoClient.Version]?
    @State private var loading = false
    @State private var fromGitHub = false
    @State private var confirmReplace = false
    @State private var found: Backup?
    @State private var message: (text: String, good: Bool)?
    @State private var hasPrevious = FileManager.default.fileExists(atPath: BackupFiles.previous.path)

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                gitHub
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Sauvegarde").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .foregroundStyle(Theme.ink)
        .confirmationDialog("Remplacer la sauvegarde de GitHub par celle de cet iPhone ? L'ancienne restera dans la liste.", isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Remplacer", role: .destructive) { Task { await claude.replaceBackup() } }
        }
        .alert("Tout remplacer ?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), presenting: found) { b in
            Button("Remplacer", role: .destructive) { restore(b) }
            Button("Annuler", role: .cancel) {}
        } message: { b in
            Text("Sauvegarde du \(GymDate.text(b.date, "dMMMMyyyyjjmm")) : \(b.bibliotheque.workouts.count) séances, \(b.bibliotheque.routines.count) routines, \(b.journal.history.count) jours de journal. Elle remplace le journal, les réglages, les séances et les routines de cet iPhone.")
        }
    }

    private var gitHub: some View {
        let b = claude.state.backup
        return Card(spacing: 10) {
            Toggle(isOn: Binding(get: { !b.isOff }, set: { claude.setBackup($0) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sauvegarde automatique").font(.body.weight(.semibold))
                    if let d = b.date { Text("GitHub, le \(GymDate.text(d, "dMMMMjjmm"))").font(.subheadline).foregroundStyle(Theme.secondary) }
                }
            }
            .tint(Theme.switchOn).frame(minHeight: 48)
            if let e = claude.backupError { Text(e).font(.subheadline).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) }
            if b.waits, !b.isOff {
                Text("GitHub contient une autre sauvegarde.").font(.subheadline).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true)
                Button("Remplacer par cet iPhone") { confirmReplace = true }.buttonStyle(.wideSoft).disabled(claude.working)
            }
            Button(loading ? "Chargement…" : "Restaurer depuis GitHub") {
                guard ready else { return }
                ask { versions = try await claude.backups() }
            }
            .buttonStyle(.wideSoft).disabled(loading)
            if let versions {
                if versions.isEmpty { Text("Aucune sauvegarde.").font(.subheadline).foregroundStyle(Theme.secondary) }
                ForEach(versions) { v in
                    GymRow(name: GymDate.text(v.date, "EEEEdMMMMjjmm").capitalizedFirst, detail: "GitHub", open: {
                        guard ready, !loading else { return }
                        ask { found = try await claude.backup(v); fromGitHub = true }
                    }) {}
                }
            }
            if hasPrevious { Button("Annuler la dernière restauration") { if ready { undo() } }.buttonStyle(.wideSoft).disabled(loading) }
            if let message { Text(message.text).font(.subheadline).foregroundStyle(message.good ? Theme.good : Theme.bad).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func ask(_ work: @escaping () async throws -> Void) {
        loading = true
        Task {
            do { try await work() } catch { message = (error.localizedDescription, false) }
            loading = false
        }
    }

    /// Une séance en cours s'appuie sur les routines qui seraient remplacées.
    private var ready: Bool {
        message = live.live == nil ? nil : ("Termine d'abord ta séance en cours.", false)
        return live.live == nil
    }

    private func undo() {
        do { found = try BackupFiles.openPrevious(); fromGitHub = false } catch { message = (error.localizedDescription, false) }
    }

    private func restore(_ b: Backup) {
        do {
            try BackupFiles.restore(b, store, gym, follow)
            message = ("Sauvegarde restaurée.", true)
            versions = nil
            if fromGitHub { Task { await claude.replaceBackup() } } else { claude.forgetReplace() }
        } catch { message = (error.localizedDescription, false) }
        hasPrevious = FileManager.default.fileExists(atPath: BackupFiles.previous.path)
    }
}
