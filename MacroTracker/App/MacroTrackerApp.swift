import SwiftUI

@main
struct MacroTrackerApp: App {
    @StateObject private var store = Store(file: Self.journalFile)
    @StateObject private var steps = StepsService()
    @StateObject private var gym = Self.gymStore
    @StateObject private var live = Self.liveStore
    @StateObject private var catalog = ExerciseCatalog()
    @StateObject private var claude = Self.makeClaude()
    @StateObject private var health = Self.makeHealth()
    @StateObject private var follow = Self.makeFollow()
    @StateObject private var advice = Self.advice
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        DemoGym.install()
        #endif
        Secret.forgetHevy()
        // Dès le lancement, même en arrière-plan ou depuis une notification
        _ = Self.advice
        if #available(iOS 17.0, *) { LiveButtonIntent.run = { await Self.liveStore.apply($0) } }
    }

    private static let gymStore = GymStore(file: gymFile)
    private static let liveStore = LiveStore(file: liveFile, gym: gymStore)

    private static let advice: AdviceStore = {
        #if DEBUG
        if DemoGym.isOn { return AdviceStore(file: DemoGitHub.advice, secret: DemoGitHub.secret, notifiesKey: "avis-notifies-essai", call: "analyse-essai") }
        #endif
        return AdviceStore()
    }()

    private static func makeFollow() -> FollowUpStore {
        #if DEBUG
        if DemoGym.isOn { return FollowUpStore(file: DemoGym.follow) }
        #endif
        return FollowUpStore()
    }

    private static var journalFile: URL {
        #if DEBUG
        if DemoGym.isOn { return DemoGym.journal }
        #endif
        return Store.defaultFile
    }

    private static var liveFile: LiveFile {
        #if DEBUG
        if DemoGym.isOn { return DemoGym.live }
        #endif
        return .standard
    }

    private static var gymFile: GymFile {
        #if DEBUG
        if DemoGym.isOn { return DemoGym.file }
        #endif
        return .standard
    }

    private static func makeClaude() -> ClaudeStore {
        #if DEBUG
        if DemoGym.isOn { return ClaudeStore(file: DemoGitHub.state, secret: DemoGitHub.secret) }
        #endif
        return ClaudeStore()
    }

    private static func makeHealth() -> HealthExport {
        #if DEBUG
        if DemoGym.isOn { return HealthExport(file: DemoGym.health) }
        #endif
        return HealthExport()
    }

    /// Envoie ailleurs ce qui a changé : dépôt de Claude et Santé, si Bob les a activés.
    private func sendHealth() { Task { await health.sync(gym, weightKg: store.journal.settings.weightKg) } }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(steps)
                .environmentObject(gym)
                .environmentObject(live)
                .environmentObject(catalog)
                .environmentObject(claude)
                .environmentObject(health)
                .environmentObject(follow)
                .environmentObject(advice)
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .tint(Theme.ink)
                .foregroundStyle(Theme.ink)
                .task(id: phase) {
                    while phase == .active {
                        try? await Task.sleep(nanoseconds: 60_000_000_000)
                        if Task.isCancelled { return }
                        await store.refresh(steps, gym)
                        if gym.isOpen { store.follow(gym.library) }
                        // Rattrape un envoi qui n'a pas pu se faire
                        if claude.error != nil { await claude.sync() }
                        if claude.backupError != nil { await claude.backUp() }
                        if health.error != nil { sendHealth() }
                    }
                }
                .task(id: advice.isWaiting && phase == .active) { if phase == .active { await advice.watch() } }
                .onAppear {
                    claude.use(gym, catalog, store, follow)
                    advice.use(claude.state.repo)
                }
                .onReceive(claude.$state.map(\.repo).removeDuplicates().dropFirst()) { advice.use($0) }
                // Les pas et les pesées des jours passés viennent d'être lus, ou le jour a changé
                .onReceive(steps.$pastWalk.dropFirst().receive(on: DispatchQueue.main)) { _ in follow.update(store, steps, gym) }
                .onReceive(steps.$weighIns.dropFirst().receive(on: DispatchQueue.main)) { _ in follow.update(store, steps, gym) }
                .onReceive(store.$journal.map(\.history).removeDuplicates().debounce(for: .seconds(1), scheduler: DispatchQueue.main)) { _ in follow.update(store, steps, gym) }
                .onReceive(gym.$library) { if gym.isOpen { store.follow($0) } }
                .onReceive(gym.$library.dropFirst().debounce(for: .seconds(1), scheduler: DispatchQueue.main)) { _ in
                    claude.syncSoon()
                    sendHealth()
                }
                // Table de noms plus récente que celle des exercices déjà enregistrés
                .task { gym.update { $0.apply(catalog.french) } }
                // Une séance ajoutée, modifiée ou supprimée change aussi les pas à ne pas compter deux fois
                .onReceive(gym.$sessions.map(GymStore.today).removeDuplicates().dropFirst()) { _ in Task { await store.refresh(steps, gym) } }
                .alert("Tes séances n'ont pas pu être enregistrées", isPresented: $gym.saveFailed) { Button("OK") {} } message: {
                    Text("Vérifie la place libre sur l'iPhone, puis relance Balèze.")
                }
        }
        .backgroundTask(.appRefresh(AdviceStore.task)) { await Self.advice.check() }
        .onChange(of: phase) { newPhase in
            guard newPhase == .active else {
                gym.flush()
                if newPhase == .background {
                    claude.leave()
                    advice.schedule()
                    #if DEBUG
                    if DemoGitHub.checksInBackground { Task { await advice.check() } }
                    #endif
                }
                return
            }
            gym.open()
            live.open()
            store.refreshDay()
            if gym.isOpen { store.follow(gym.library) }
            Task {
                await store.refresh(steps, gym)
                if store.journal.settings.stepsEnabled { await steps.readWeighIns() }
            }
            Task { await advice.refresh() }
            Task {
                claude.use(gym, catalog, store, follow)
                await claude.open()
            }
            sendHealth()
        }
    }
}
