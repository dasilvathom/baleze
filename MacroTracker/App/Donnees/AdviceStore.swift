import BackgroundTasks
import SwiftUI
import UserNotifications

/// Avis de Claude : le lit dans le dépôt, prévient quand il est nouveau, et le garde pour l'afficher hors ligne.
@MainActor
final class AdviceStore: NSObject, ObservableObject {
    nonisolated static let task = "com.dasilvathom.macrotracker.avis"
    nonisolated private static let notification = "avis-claude"

    @Published private(set) var inbox = AdviceInbox()
    /// Une notification a été touchée : ouvrir Séances > Analyse.
    @Published var wantsOpen = false
    @Published private(set) var notifies: Bool

    private let file: URL
    private let secret: Secret
    private let notifiesKey: String
    private var reading = false

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("avis-claude.json"), secret: Secret = Secret(service: "GitHub", account: "lien-claude"), notifiesKey: String = "avis-notifies") {
        self.file = file
        self.secret = secret
        self.notifiesKey = notifiesKey
        notifies = UserDefaults.standard.object(forKey: notifiesKey) as? Bool ?? true
        super.init()
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(AdviceInbox.self, from: data) { inbox = saved }
        // Avant la fin du lancement, pour recevoir aussi la notification qui a ouvert l'app
        UNUserNotificationCenter.current().delegate = self
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(inbox).write(to: file, options: .atomic)
    }

    /// Dépôt branché, changé ou débranché.
    func use(_ repo: String?) {
        guard repo != inbox.repo else { return }
        inbox = AdviceInbox(repo: repo)
        save()
        clearNotification()
        if repo == nil { cancel() } else { Task { await refresh() } }
    }

    /// Une seule petite lecture. Vrai si un nouvel avis est arrivé.
    @discardableResult
    func refresh() async -> Bool {
        guard ClaudeAdvice.isOn, !reading, let repo = inbox.repo, let key = secret.read() else { return false }
        reading = true
        defer { reading = false }
        guard let found = try? await RepoClient(repo: repo, key: key).read(ClaudeAdvice.path).map(\.data) as Data?? else { return false }
        // Débranché entre-temps
        guard inbox.repo == repo else { return false }
        var new = inbox
        let isNew = new.receive(found, today: DateKey.from(Date()))
        if new != inbox { inbox = new; save() }
        return isNew
    }

    func markRead() {
        clearNotification()
        guard inbox.isNew else { return }
        inbox.isNew = false
        save()
    }

    // MARK: Notification

    func setNotifies(_ on: Bool) {
        notifies = on
        UserDefaults.standard.set(on, forKey: notifiesKey)
        if on { askPermission() } else { cancel(); clearNotification() }
    }

    /// iOS ne pose la question que si elle ne l'a jamais été.
    func askPermission() {
        guard notifies, inbox.repo != nil else { return }
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    private func clearNotification() { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.notification]) }

    private func notify() async {
        let content = UNMutableNotificationContent()
        content.title = "Nouvel avis de Claude"
        content.body = inbox.headline
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.notification, content: content, trigger: nil))
    }

    // MARK: Arrière-plan

    private func cancel() { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.task) }

    /// iOS choisit le moment exact, jamais avant celui demandé.
    func schedule() {
        guard ClaudeAdvice.isOn, notifies, inbox.repo != nil else { cancel(); return }
        let r = BGAppRefreshTaskRequest(identifier: Self.task)
        r.earliestBeginDate = AdviceInbox.next(after: Date())
        try? BGTaskScheduler.shared.submit(r)
    }

    /// Passage en arrière-plan accordé par iOS.
    func check() async {
        schedule()
        guard notifies else { return }
        // Ouverte entre-temps : la pastille suffit
        if await refresh(), UIApplication.shared.applicationState != .active { await notify() }
    }
}

extension AdviceStore: UNUserNotificationCenterDelegate {
    // Sans `willPresent`, rien ne s'affiche quand l'app est ouverte : le repos garde son comportement
    // Forme avec `done` : la forme `async` rend la main hors du fil principal, et iOS ferme l'app
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let isAdvice = response.notification.request.identifier == Self.notification
        DispatchQueue.main.async {
            if isAdvice { self.wantsOpen = true }
            done()
        }
    }
}
