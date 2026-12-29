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
    /// Analyse demandée, avis attendu.
    @Published private(set) var isWaiting = false
    @Published private(set) var isSending = false
    @Published private(set) var askError: String?
    /// Adresse et clé de la tâche enregistrées.
    @Published private(set) var canAsk = false
    /// Secondes entre deux lectures quand un avis est attendu, app ouverte.
    nonisolated(unsafe) static var pace = 30.0

    private let file: URL
    private let secret: Secret
    private let callAddress: Secret
    private let callKey: Secret
    private let notifiesKey: String
    private var reading = false

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("avis-claude.json"), secret: Secret = Secret(service: "GitHub", account: "lien-claude"), notifiesKey: String = "avis-notifies", call: String = "analyse") {
        self.file = file
        callAddress = Secret(service: "Claude", account: call + "-adresse")
        callKey = Secret(service: "Claude", account: call + "-cle")
        self.secret = secret
        self.notifiesKey = notifiesKey
        notifies = UserDefaults.standard.object(forKey: notifiesKey) as? Bool ?? true
        super.init()
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(AdviceInbox.self, from: data) { inbox = saved }
        canAsk = self.call() != nil
        tick()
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
        tick()
        return isNew
    }

    // MARK: Nouvelle analyse

    private func call() -> AnalysisCall? {
        guard let a = callAddress.read().flatMap(AnalysisCall.address), let k = callKey.read().flatMap(AnalysisCall.key) else { return nil }
        return AnalysisCall(url: a, key: k)
    }

    /// Rien n'est lancé pour vérifier : ce serait une analyse de plus. nil si tout est enregistré.
    func saveCall(address: String, key: String) -> String? {
        guard let a = AnalysisCall.address(address) else { return CallError.badAddress.localizedDescription }
        guard let k = AnalysisCall.key(key) else { return CallError.badKey.localizedDescription }
        guard callAddress.save(a.absoluteString), callKey.save(k) else { removeCall(); return "La clé n'a pas pu être rangée dans le trousseau." }
        canAsk = true
        askError = nil
        return nil
    }

    func removeCall() {
        callAddress.delete()
        callKey.delete()
        canAsk = false
        askError = nil
    }

    /// Envoie d'abord les données du moment, puis demande l'analyse une seule fois.
    func ask(sending: () async -> Bool) async {
        guard !isSending, inbox.repo != nil, !inbox.waits(Date()), let call = call() else { return }
        isSending = true
        askError = nil
        defer { isSending = false; tick() }
        guard await sending() else { askError = "Tes données n'ont pas pu être envoyées. Analyse non lancée."; return }
        guard inbox.ask(Date()) else { return }
        save()
        do { try await call.fire() } catch {
            askError = error.localizedDescription
            // Sans réponse, elle a peut-être démarré : l'avis reste attendu
            if error as? CallError != .unsure { inbox.forgetAsk(); save() }
        }
    }

    private func tick() {
        isWaiting = inbox.waits(Date())
        if !isWaiting, inbox.asked != nil { askError = "Pas encore reçue." }
        if inbox.asked == nil, !isSending, askError == "Pas encore reçue." || askError == CallError.unsure.localizedDescription { askError = nil }
    }

    /// App ouverte : relit le dépôt jusqu'à l'arrivée de l'avis.
    func watch() async {
        tick()
        while isWaiting, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: UInt64(Self.pace * 1_000_000_000))
            if Task.isCancelled { return }
            await refresh()
            tick()
        }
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
        r.earliestBeginDate = AdviceInbox.next(after: Date(), waits: inbox.waits(Date()))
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
