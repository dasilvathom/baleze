import SwiftUI
import UniformTypeIdentifiers

/// Écrit et relit les fichiers de sauvegarde.
@MainActor
enum BackupFiles {
    /// État d'avant la dernière restauration.
    static var previous: URL {
        #if DEBUG
        if DemoHevy.isOn { return URL.applicationSupportDirectory.appendingPathComponent("avant-restauration-essai.json") }
        #endif
        return URL.applicationSupportDirectory.appendingPathComponent("avant-restauration.json")
    }

    static func export(_ store: Store, _ gym: GymStore) throws -> URL {
        let now = Date(), url = URL.temporaryDirectory.appendingPathComponent("Baleze-\(DateKey.from(now)).json")
        try Backup(date: now, journal: store.journal, library: gym.library).data.write(to: url, options: .atomic)
        return url
    }

    static func open(_ url: URL) throws -> Backup {
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw FormatError("Ce fichier n'a pas pu être ouvert.") }
        return try Backup.read(data)
    }

    /// Remplace tout, ou rien. L'état d'avant est écrit d'abord.
    static func restore(_ b: Backup, _ store: Store, _ gym: GymStore) throws {
        guard gym.isOpen, gym.importing == nil else { throw FormatError("Tes séances ne sont pas disponibles. Relance Balèze, puis réessaie.") }
        let before = Backup(date: Date(), journal: store.journal, library: gym.library)
        try before.data.write(to: previous, options: .atomic)
        // Le journal d'abord : il suit ensuite les séances restaurées
        guard store.replace(b.journal) else { throw FormatError("La sauvegarde n'a pas pu être enregistrée. Rien n'a été changé.") }
        guard gym.replace(b.bibliotheque) else {
            _ = store.replace(before.journal)
            throw FormatError("La sauvegarde n'a pas pu être enregistrée. Rien n'a été changé.")
        }
    }
}

struct BackupView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var live: LiveStore
    @State private var shared: Shared?
    @State private var picking = false
    @State private var found: Backup?
    @State private var message: (text: String, good: Bool)?
    @State private var hasPrevious = FileManager.default.fileExists(atPath: BackupFiles.previous.path)

    private struct Shared: Identifiable { let url: URL; var id: URL { url } }

    var body: some View {
        ScrollView {
            Card(spacing: 10) {
                Button("Exporter") {
                    do { shared = Shared(url: try BackupFiles.export(store, gym)) } catch { message = ("La sauvegarde n'a pas pu être créée.", false) }
                }
                .buttonStyle(.wide)
                .disabled(!gym.isOpen)
                Button("Restaurer un fichier") { if ready { picking = true } }.buttonStyle(.wideSoft)
                if hasPrevious { Button("Annuler la dernière restauration") { if ready { load(BackupFiles.previous) } }.buttonStyle(.wideSoft) }
                if let message { Text(message.text).font(.subheadline).foregroundStyle(message.good ? Theme.good : Theme.bad).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Sauvegarde").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .foregroundStyle(Theme.ink)
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { if case .success(let url) = $0 { load(url) } }
        .alert("Tout remplacer ?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), presenting: found) { b in
            Button("Remplacer", role: .destructive) { restore(b) }
            Button("Annuler", role: .cancel) {}
        } message: { b in
            Text("Sauvegarde du \(GymDate.text(b.date, "dMMMMyyyyjjmm")) : \(b.bibliotheque.workouts.count) séances, \(b.bibliotheque.routines.count) routines, \(b.journal.history.count) jours de journal. Elle remplace le journal, les réglages, les séances et les routines de cet iPhone.")
        }
    }

    /// Une séance en cours s'appuie sur les routines qui seraient remplacées.
    private var ready: Bool {
        message = live.live == nil ? nil : ("Termine d'abord ta séance en cours.", false)
        return live.live == nil
    }

    private func load(_ url: URL) {
        do { found = try BackupFiles.open(url) } catch { message = (error.localizedDescription, false) }
    }

    private func restore(_ b: Backup) {
        do {
            try BackupFiles.restore(b, store, gym)
            message = ("Sauvegarde restaurée.", true)
        } catch { message = (error.localizedDescription, false) }
        hasPrevious = FileManager.default.fileExists(atPath: BackupFiles.previous.path)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}
