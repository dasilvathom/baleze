import SwiftUI

extension Store {
    /// Calcul Auto d'aujourd'hui. nil si une mesure ou les pas manquent. `adding` : séance pas encore enregistrée.
    func autoDay(_ steps: StepsService, _ hevy: HevyService, _ gym: GymStore, isTraining: Bool, adding: GymSession? = nil) -> AutoDay? {
        let s = journal.settings, now = Date()
        guard s.stepsEnabled, case .ready(let n, _) = steps.state, let body = AutoBody(s, today: journal.date) else { return nil }
        let usual = Activity(before: journal.date, walk: steps.pastWalk, sessions: nil, weightKg: s.weightKg, heightCm: s.heightCm)?.steps
        let done = (adding.map(hevy.today(adding:)) ?? hevy.today).compactMap { $0.kcal(weightKg: body.kg) }
        return AutoDay(body, now: now, steps: n - steps.sessionSteps, usual: usual, done: done, planned: gym.library.plannedKcal(now: now, weightKg: body.kg), isTraining: isTraining)
    }

    /// Suit les pas et les séances. Attend les données en cours de lecture : l'objectif sauterait juste après.
    func followAuto(_ steps: StepsService, _ hevy: HevyService, _ gym: GymStore, isTraining: Bool) {
        guard journal.isAuto || journal.auto?.days.isEmpty == false else { return }
        refreshDay()
        var j = journal
        if j.settings.stepsEnabled {
            if steps.pastRead { j.settleAuto(walk: steps.pastWalk, sessions: hevy.past(before: j.date)) }
            switch steps.state {
            case .idle, .loading: break
            case .unavailable: j.updateAuto(nil)
            case .ready where steps.pastRead && gym.isOpen && !(hevy.connected && hevy.loading && !hevy.loaded):
                j.updateAuto(autoDay(steps, hevy, gym, isTraining: isTraining))
            case .ready: break
            }
        } else {
            j.updateAuto(nil)
        }
        if j != journal { update { $0 = j } }
    }
}

/// Refait le calcul Auto dès que ce dont il dépend change.
struct AutoFollower: ViewModifier {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var steps: StepsService
    @EnvironmentObject private var hevy: HevyService
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var live: LiveStore

    private struct Key: Equatable {
        let date: String, settings: AppSettings, isOn: Bool, state: StepsService.State, sessionSteps: Int, walk: [String: Int]
        let read: Bool, today: [GymSession], loading: Bool, gym: Int, training: Bool
    }

    private var isTraining: Bool { live.live != nil }

    func body(content: Content) -> some View {
        let j = store.journal
        content
            .onChange(of: Key(date: j.date, settings: j.settings, isOn: j.isAuto, state: steps.state, sessionSteps: steps.sessionSteps, walk: steps.pastWalk,
                              read: steps.pastRead, today: hevy.today, loading: hevy.loading, gym: gym.revision, training: isTraining)) { _ in follow() }
            // L'heure compte aussi : la part de la journée qui reste, et la séance prévue après 21 h
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in follow() }
            .onAppear(perform: follow)
    }

    private func follow() { store.followAuto(steps, hevy, gym, isTraining: isTraining) }
}
