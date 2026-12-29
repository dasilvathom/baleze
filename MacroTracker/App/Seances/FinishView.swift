import SwiftUI

/// Fin de séance : résumé, records, routine et objectifs du jour.
struct FinishView: View {
    let live: LiveWorkout
    let end: Date
    let back: () -> Void
    @State private var minutes: Double?
    @State private var updatesRoutine = false
    @State private var accepted: Set<UUID> = []
    @State private var failed = false
    @EnvironmentObject private var liveStore: LiveStore
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var steps: StepsService
    @EnvironmentObject private var hevy: HevyService

    init(live: LiveWorkout, end: Date, back: @escaping () -> Void) {
        self.live = live
        self.end = end
        self.back = back
        _minutes = State(initialValue: max((end.timeIntervalSince(live.start) / 60).rounded(), 1))
    }

    private var workout: Workout { live.finished(minutes: Int(min(minutes ?? 1, 1440)), end: end) }

    var body: some View {
        let w = workout, change = store.journal.change(on: DateKey.from(w.start))
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    RoundButton(symbol: "chevron.left", label: "Revenir à la séance", action: back)
                    Text("Séance terminée").font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                }
                hero(w)
                Card {
                    TextRow(label: "Nom", text: Binding(get: { live.name }, set: { n in liveStore.change { $0.name = n } }))
                    HStack {
                        Text("Durée, en minutes").font(.body.weight(.semibold))
                        Spacer()
                        NumberCell(value: $minutes, label: "Durée en minutes", decimal: false).frame(width: 90)
                    }
                    NoteField(text: Binding(get: { live.note }, set: { n in liveStore.change { $0.note = n } }))
                    let left = live.setCount - live.doneCount
                    if left > 0 { Note(left > 1 ? "\(left) séries non cochées ne seront pas enregistrées." : "1 série non cochée ne sera pas enregistrée.") }
                }
                records
                if let change {
                    let s = store.journal.settings
                    objective(isToday: DateKey.from(w.start) == store.journal.date, s.label(for: change.to), change.targets, s.targets(for: change.to),
                              "Tu étais en \(s.label(for: change.from)). La séance fait passer la journée en \(s.label(for: change.to)).")
                } else if let new = auto(w) {
                    objective(isToday: true, "Auto", store.journal.targets, new.targets, "Cette séance : \((gym.kcal(w, weightKg: store.journal.settings.weightKg) ?? 0).whole) kcal.")
                }
                advice
                routine
                if failed { Text("La séance n'a pas pu être enregistrée. Vérifie la place libre sur l'iPhone, puis réessaie.").font(.subheadline).foregroundStyle(Theme.bad) }
                Button("Enregistrer") { save(w, follow: true) }.buttonStyle(.wide)
                if change != nil {
                    Button("Garder mes objectifs actuels") { save(w, follow: false) }
                        .buttonStyle(WideButton(background: Theme.card, foreground: Theme.ink, height: 54))
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func save(_ w: Workout, follow: Bool) {
        UIApplication.shared.endEditing()
        var newRoutine = updatesRoutine ? changed : nil
        let weights = advices.filter { accepted.contains($0.id) }
        if !weights.isEmpty, let r = newRoutine ?? gym.library.routine(live.routineID) { newRoutine = live.applying(weights, to: r, gym.exercises) }
        // La séance d'abord. Celle en cours n'est effacée qu'une fois l'autre écrite
        guard gym.save(w, routine: newRoutine) else { failed = true; return }
        if follow { store.update { $0.sessionDone(on: DateKey.from(w.start)) } }
        liveStore.close()
    }

    private func hero(_ w: Workout) -> some View {
        let warmup = gym.library.settings.countsWarmup, volume = w.volumeKg(warmup: warmup)
        var stats = [("Durée", GymText.minutes(w.minutes)), ("Séries", "\(w.setCount(warmup: warmup))")]
        if volume > 0 { stats.append(("Volume", GymText.volume(volume))) }
        return GymHero(stats: stats) {
            if let k = gym.kcal(w, weightKg: store.journal.settings.weightKg) {
                Text("Dépense estimée").font(.callout).foregroundStyle(Theme.heroSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(k.whole).font(.figure(size: 72))
                    Text("kcal").font(.title3).foregroundStyle(Theme.heroSecondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                Text(live.name).font(.title.weight(.bold))
            }
        }
    }

    // MARK: Records

    /// Le meilleur record de chaque exercice.
    @ViewBuilder private var records: some View {
        let list: [(id: UUID, name: String, text: String)] = live.entries.compactMap { e in
            let x = gym.exercises[e.exerciseID], t = x?.tracking ?? .weightReps
            let found = live.records(e, t, best: gym.best(e.exerciseID))
            let all = e.sets.compactMap { found[$0.id] }
            guard let best = all.last(where: { if case .weight = $0 { return true } else { return false } }) ?? all.last else { return nil }
            return (e.id, x?.name ?? "Exercice", best.label)
        }
        if !list.isEmpty {
            Card(spacing: 10) {
                CardTitle(list.count > 1 ? "\(list.count) records" : "1 record")
                ForEach(list, id: \.id) { r in
                    HStack(spacing: 10) {
                        Image(systemName: "trophy.fill").foregroundStyle(Theme.good).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).font(.body.weight(.semibold))
                            Text(r.text).font(.subheadline).foregroundStyle(Theme.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Objectifs

    /// Objectif Auto avec cette séance, s'il change.
    private func auto(_ w: Workout) -> AutoDay? {
        guard store.journal.autoDay != nil, DateKey.from(w.start) == store.journal.date,
              let new = store.autoDay(steps, hevy, gym, isTraining: false, adding: w.session(gym.exercises)), new.targets.kcal != store.journal.targets.kcal else { return nil }
        return new
    }

    private func objective(isToday: Bool, _ name: String, _ old: Macros, _ new: Macros, _ note: String) -> some View {
        Card(spacing: 10) {
            HStack {
                CardTitle(isToday ? "Objectifs du jour" : "Objectifs de la veille")
                Spacer(minLength: 8)
                StatePill(text: name, good: true)
            }
            ForEach([MacroKey.kcal, .gluc, .prot] + [.lip, .fibr].filter { old[$0] != new[$0] }) { k in
                HStack(spacing: 8) {
                    Text(k.name).font(.callout.weight(.semibold))
                    Spacer()
                    Text(old[k].shown + (k == .kcal ? "" : " g")).font(.figure(.title3)).foregroundStyle(Theme.secondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.secondary).accessibilityLabel("devient")
                    Text(new[k].shown + (k == .kcal ? "" : " g")).font(.figure(.title2))
                }
                .accessibilityElement(children: .combine)
            }
            Note(note)
        }
    }

    // MARK: Conseil de poids

    private var advices: [WeightAdvice] {
        guard gym.library.settings.suggestsWeight, let r = gym.library.routine(live.routineID) else { return [] }
        return live.advice(r, gym.exercises)
    }

    @ViewBuilder private var advice: some View {
        let list = advices
        if !list.isEmpty {
            Card(spacing: 8) {
                CardTitle("À la prochaine séance")
                ForEach(list) { a in
                    let name = gym.exercises[a.exerciseID]?.name ?? "Exercice"
                    if let to = a.to {
                        Toggle(isOn: Binding(get: { accepted.contains(a.id) }, set: { if $0 { accepted.insert(a.id) } else { accepted.remove(a.id) } })) {
                            VStack(alignment: .leading, spacing: 4) {
                                adviceText(name, a)
                                StatePill(text: "Passer à \(charge(to, a))", good: true)
                            }
                            .padding(.vertical, 4)
                        }
                        .tint(Theme.switchOn)
                    } else {
                        HStack(spacing: 8) {
                            adviceText(name, a)
                            Spacer(minLength: 8)
                            Text("reste à \(charge(a.from, a))").font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                        }
                        .frame(minHeight: 48)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func charge(_ kg: Double, _ a: WeightAdvice) -> String { GymText.kg(kg) + (a.assisted ? " d'aide" : "") }

    private func adviceText(_ name: String, _ a: WeightAdvice) -> some View {
        let reps = a.reps.map { Format.value($0) }
        let made = Set(reps).count == 1 && reps.count > 1 ? "\(reps[0]) reps partout" : (reps.count > 1 ? reps.dropLast().joined(separator: ", ") + " et " + reps.last! : reps.first ?? "0") + " reps"
        return VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.body.weight(.semibold))
            Text("\(made) à \(charge(a.from, a))").font(.subheadline).foregroundStyle(Theme.secondary)
        }
    }

    // MARK: Routine

    private var changed: Routine? { gym.library.routine(live.routineID).flatMap(live.updated) }

    @ViewBuilder private var routine: some View {
        if let new = changed, let old = gym.library.routine(live.routineID) {
            Card(spacing: 8) {
                Toggle(isOn: $updatesRoutine) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Mettre à jour la routine").font(.body.weight(.semibold))
                        Text(summary(old, new)).font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                }
                .tint(Theme.switchOn).frame(minHeight: 48)
            }
        }
    }

    private func summary(_ old: Routine, _ new: Routine) -> String {
        let a = Set(old.entries.map(\.id)), b = Set(new.entries.map(\.id))
        var parts: [String] = []
        let added = b.subtracting(a).count, removed = a.subtracting(b).count
        if added > 0 { parts.append("\(added) exercice\(added > 1 ? "s" : "") en plus") }
        if removed > 0 { parts.append("\(removed) exercice\(removed > 1 ? "s" : "") en moins") }
        let changes = new.entries.filter { e in old.entries.first { $0.id == e.id }.map { $0.sets != e.sets } ?? false }
        if changes.count == 1, let name = gym.exercises[changes[0].exerciseID]?.name { parts.append("séries de \(name)") } else if !changes.isEmpty { parts.append("séries de \(changes.count) exercices") }
        return (parts.isEmpty ? "ordre, repos ou supersets" : parts.joined(separator: ", ")).capitalizedFirst
    }
}
