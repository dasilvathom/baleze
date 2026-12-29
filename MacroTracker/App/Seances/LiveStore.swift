import AudioToolbox
import SwiftUI
import UserNotifications

/// Séance en cours. Écrite à chaque changement : elle revient telle quelle si l'app est fermée ou tuée.
@MainActor
final class LiveStore: ObservableObject {
    @Published private(set) var live: LiveWorkout?
    /// Écran de séance ouvert.
    @Published var isShown = false
    @Published private(set) var saveFailed = false
    /// Donne les noms des exercices.
    weak var gym: GymStore? { didSet { if live != nil { LockScreen.show(live, gym) } } }

    private let file: LiveFile
    private var isOpen = false
    private var ringing: Task<Void, Never>?

    init(file: LiveFile = .standard) {
        self.file = file
        RestAlert.current = { [weak self] in self?.live?.rest }
        open()
    }

    /// Relit la séance si le fichier n'a pas pu l'être, et rouvre son écran si elle vient d'avoir lieu.
    func open() {
        if !isOpen {
            do {
                live = try file.load()
                isOpen = true
                isShown = live.map { Date().timeIntervalSince($0.lastActivity) < 2 * 3600 } ?? false
            } catch { return }
        }
        change { $0.clearRest() }
        wait()
        LockScreen.show(live, gym)
    }

    func start(_ new: LiveWorkout) {
        open()
        guard isOpen else { return }
        if live == nil { set(new) }
        isShown = true
    }

    func change(_ edit: (inout LiveWorkout) -> Void) {
        guard var l = live else { return }
        edit(&l)
        if l != live { set(l) }
    }

    /// Séance enregistrée ou abandonnée.
    func close() {
        set(nil)
        isShown = false
    }

    private func set(_ new: LiveWorkout?) {
        let old = live?.rest
        live = new
        do {
            try file.save(new)
            saveFailed = false
        } catch { saveFailed = true }
        LockScreen.show(new, gym)
        guard new?.rest != old else { return }
        let settings = gym?.library.settings ?? GymSettings()
        RestAlert.schedule(new?.rest, next: new?.shown.flatMap { gym?.exercises[$0.exerciseID]?.name }, settings)
        wait()
    }

    /// Attend la fin du repos pendant que l'app est ouverte. Sinon, c'est la notification qui prévient.
    private func wait() {
        ringing?.cancel()
        guard let rest = live?.rest else { return }
        ringing = Task {
            try? await Task.sleep(nanoseconds: UInt64(rest.left(Date()) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            // En arrière-plan, la notification prévient : finir le repos ici l'effacerait. Il l'est au retour dans l'app
            guard UIApplication.shared.applicationState == .active else { return }
            let onTime = Date().timeIntervalSince(rest.end) < 2
            change { $0.clearRest(now: max(Date(), rest.end)) }
            if onTime { RestAlert.ring(gym?.library.settings ?? GymSettings()) }
        }
    }
}

/// Fin du repos : notification quand l'app n'est pas à l'écran, son et vibration quand elle l'est.
enum RestAlert {
    private static let id = "repos"
    private static let silence = "silence.wav"

    static func ring(_ s: GymSettings) {
        if s.sound { AudioServicesPlaySystemSound(1007) }
        if s.vibration { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) }
    }

    static func schedule(_ rest: Rest?, next: String?, _ s: GymSettings) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
        guard let rest else { return }
        let content = UNMutableNotificationContent()
        content.title = "Repos terminé"
        content.body = next.map { "Série suivante : \($0)" } ?? ""
        if s.sound { content.sound = .default } else if s.vibration, makeSilence() { content.sound = UNNotificationSound(named: UNNotificationSoundName(silence)) }
        Task { @MainActor in
            // La question n'est posée qu'au premier repos. Refusée, le minuteur marche quand même
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            // Le repos a pu être passé ou changé pendant la question
            guard current?() == rest, rest.end.timeIntervalSinceNow > 1 else { return }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: rest.end.timeIntervalSinceNow, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            if current?() != rest { center.removePendingNotificationRequests(withIdentifiers: [id]) }
        }
    }

    /// Repos en cours au moment où on le demande.
    @MainActor static var current: (() -> Rest?)?

    /// Son vide : l'iPhone vibre sans rien jouer.
    private static func makeSilence() -> Bool {
        let folder = URL.libraryDirectory.appendingPathComponent("Sounds", isDirectory: true), url = folder.appendingPathComponent(silence)
        if FileManager.default.fileExists(atPath: url.path) { return true }
        let samples = Data(count: 8000)
        var wav = Data()
        func add(_ s: String) { wav.append(Data(s.utf8)) }
        func add(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
        func add(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
        add("RIFF"); add(UInt32(36 + samples.count)); add("WAVEfmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(8000)); add(UInt32(16000)); add(UInt16(2)); add(UInt16(16)); add("data"); add(UInt32(samples.count))
        wav.append(samples)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try wav.write(to: url, options: .atomic)
            return true
        } catch { return false }
    }
}
