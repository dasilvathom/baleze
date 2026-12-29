import SwiftUI

@main
struct MacroTrackerApp: App {
    @StateObject private var store = Store()
    @StateObject private var steps = StepsService()
    @StateObject private var hevy = HevyService()
    @StateObject private var gym = GymStore(file: Self.gymFile)
    @StateObject private var catalog = ExerciseCatalog()
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        DemoHevy.install()
        #endif
    }

    private static var gymFile: GymFile {
        #if DEBUG
        if DemoHevy.isOn { return DemoHevy.file }
        #endif
        return .standard
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(steps)
                .environmentObject(hevy)
                .environmentObject(gym)
                .environmentObject(catalog)
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .tint(Theme.ink)
                .foregroundStyle(Theme.ink)
                .task(id: phase) {
                    while phase == .active {
                        try? await Task.sleep(nanoseconds: 60_000_000_000)
                        if Task.isCancelled { return }
                        await store.refreshLive(steps, hevy)
                    }
                }
                // Table de noms plus récente que celle des exercices déjà enregistrés
                .task { gym.update { $0.apply(catalog.french) } }
                // Une séance modifiée ou supprimée dans Balèze change aussi les calories dépensées
                .onReceive(gym.$changes) { changes in
                    guard changes != hevy.changes else { return }
                    let before = hevy.today
                    hevy.changes = changes
                    if hevy.today != before { Task { await store.refreshLive(steps, hevy) } }
                }
                .onReceive(hevy.$workouts) { recent in Task { await gym.add(recent, matches: catalog.french.matches) } }
                .alert("Tes séances n'ont pas pu être enregistrées", isPresented: $gym.saveFailed) { Button("OK") {} } message: {
                    Text("Vérifie la place libre sur l'iPhone, puis relance Balèze.")
                }
        }
        .onChange(of: phase) { newPhase in
            guard newPhase == .active else { return gym.flush() }
            gym.open()
            store.refreshDay()
            Task { await store.refresh(steps, hevy) }
        }
    }
}
