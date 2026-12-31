import ActivityKit
import Foundation

/// Montre la série et le repos en cours sur l'écran verrouillé, à partir d'iOS 16.1.
@MainActor
enum LockScreen {
    private static var last: Task<Void, Never>?

    /// Attend que la dernière mise à jour demandée soit faite.
    static func settle() async { await last?.value }

    static func show(_ live: LiveWorkout?, _ gym: GymStore?) {
        guard #available(iOS 16.1, *) else { return }
        let before = last, content = live.map { (LiveShare(name: $0.name, start: $0.start), state($0, gym)) }
        // L'une après l'autre : la dernière demandée est la dernière affichée
        last = Task {
            await before?.value
            guard let (seance, state) = content else {
                for a in ActivityKit.Activity<LiveShare>.activities { await a.end(dismissalPolicy: .immediate) }
                return
            }
            // Une séance renommée ou recommencée remplace l'ancienne
            for a in ActivityKit.Activity<LiveShare>.activities where a.attributes.start != seance.start { await a.end(dismissalPolicy: .immediate) }
            if let a = ActivityKit.Activity<LiveShare>.activities.first {
                if #available(iOS 16.2, *) { await a.update(ActivityContent(state: state, staleDate: state.restEnd)) } else { await a.update(using: state) }
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                if #available(iOS 16.2, *) { _ = try? ActivityKit.Activity.request(attributes: seance, content: ActivityContent(state: state, staleDate: state.restEnd)) } else { _ = try? ActivityKit.Activity.request(attributes: seance, contentState: state) }
            }
        }
    }

    @available(iOS 16.1, *)
    private static func state(_ l: LiveWorkout, _ gym: GymStore?) -> LiveShare.ContentState {
        let e = l.shown, x = e.flatMap { gym?.exercises[$0.exerciseID] }
        var set = "", setID: UUID?, reps: [Int] = []
        if let e, let i = e.sets.firstIndex(where: { !l.done.contains($0.id) }) {
            // Ce que le bouton noterait, sinon ce qui est prévu
            var ready = gym.flatMap { l.ready(e.sets[i].id, $0.library) }
            if ready != nil { setID = e.sets[i].id }
            // Les reps se lisent sur les boutons
            if #available(iOS 17.0, *), ready != nil, let gym {
                reps = l.repChoices(e.sets[i].id, gym.library)
                if !reps.isEmpty { ready?.reps = nil }
            }
            let values = GymText.one(ready ?? e.sets[i], x?.tracking ?? .weightReps)
            set = "Série \(i + 1) sur \(e.sets.count)" + (values == "–" ? "" : " · \(values)")
        }
        let rest = l.rest.flatMap { $0.end > Date() && $0.end > $0.start ? $0 : nil }
        return .init(exercise: x?.name ?? l.name, set: set, progress: "\(l.doneCount) série\(l.doneCount > 1 ? "s" : "") sur \(l.setCount)", restStart: rest?.start, restEnd: rest?.end, setID: setID, reps: reps, restID: rest?.setID)
    }
}
