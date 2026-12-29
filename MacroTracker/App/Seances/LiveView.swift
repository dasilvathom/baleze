import SwiftUI

/// Commence une séance, ou revient à celle en cours : il n'y en a jamais deux.
struct StartButton: View {
    let title: String
    var symbol = "play"
    var style = WideButton.wideAdd
    let make: () -> LiveWorkout
    @EnvironmentObject private var live: LiveStore

    var body: some View {
        Button { if live.live == nil { live.start(make()) } else { live.isShown = true } } label: {
            Label(live.live == nil ? title : "Reprendre la séance", systemImage: symbol)
        }
        .buttonStyle(style)
    }
}

/// Barre au-dessus des onglets pour revenir à la séance.
struct LiveBar: View {
    @EnvironmentObject private var live: LiveStore

    var body: some View {
        if let l = live.live {
            Button { live.isShown = true } label: {
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    HStack(spacing: 10) {
                        Image(systemName: "dumbbell.fill").font(.footnote.weight(.bold))
                        Text(l.name).font(.callout.weight(.bold)).lineLimit(1)
                        Spacer(minLength: 8)
                        if let r = l.rest, r.left(t.date) > 0 {
                            Text("Repos \(GymText.clock(r.left(t.date).rounded(.up)))").font(.figure(.title3)).monospacedDigit()
                        } else {
                            Text(GymText.minutes(LiveView.minutes(l, t.date))).font(.figure(.title3))
                        }
                        Image(systemName: "chevron.up").font(.footnote.weight(.bold))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18).frame(minHeight: 50)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Revenir à la séance").accessibilityValue(l.name).accessibilityAddTraits(.isButton)
            .padding(.horizontal, 12).padding(.top, 8)
        }
    }
}

/// Séance à la salle, puis sa fin.
struct LiveView: View {
    @EnvironmentObject private var live: LiveStore
    @EnvironmentObject private var gym: GymStore
    @State private var path: [GymPage] = []
    /// Heure de fin, figée quand on touche « Terminer ».
    @State private var end: Date?
    @State private var picking: Picking?
    @State private var warming: ExerciseEntry?
    @State private var confirmAbandon = false
    @State private var empty = false

    private enum Picking: Identifiable {
        case add, replace(UUID)
        var id: String { if case .replace(let e) = self { return e.uuidString } else { return "add" } }
    }

    static func minutes(_ l: LiveWorkout, _ now: Date) -> Int { max(Int(now.timeIntervalSince(l.start) / 60), 0) }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let l = live.live {
                    if let end { FinishView(live: l, end: end) { self.end = nil } } else { content(l) }
                } else {
                    Color.clear
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .keyboardDone()
            .navigationDestination(for: GymPage.self) { GymDestination(page: $0, path: $path) {} }
        }
        .foregroundStyle(Theme.ink)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func content(_ l: LiveWorkout) -> some View {
        VStack(spacing: 12) {
            header(l)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if live.saveFailed { Text("La séance n'a pas pu être enregistrée. Vérifie la place libre sur l'iPhone.").font(.footnote).foregroundStyle(Theme.bad) }
                    if let e = l.shown { exercise(l, e) }
                    others(l)
                    Button { picking = .add } label: { Label("Ajouter un exercice", systemImage: "plus") }
                        .buttonStyle(WideButton(background: Theme.card, foreground: Theme.ink, height: 50))
                    Card { NoteField(text: Binding(get: { l.note }, set: { n in live.change { $0.note = n } })) }
                    Button { confirmAbandon = true } label: { Text("Abandonner la séance") }
                        .buttonStyle(WideButton(background: Theme.card, foreground: Theme.bad, height: 50))
                        .confirmationDialog("Abandonner la séance ? Rien ne sera enregistré.", isPresented: $confirmAbandon, titleVisibility: .visible) {
                            Button("Abandonner", role: .destructive) { live.close() }
                        }
                }
                .padding(.horizontal, 16).padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(item: $picking) { p in
            ExercisePicker(title: { if case .replace = p { return "Remplacer l'exercice" } else { return "Ajouter un exercice" } }()) { e in
                gym.update { $0.adopt(e) }
                let new = gym.library.filled(gym.library.newEntry(e.id), routineID: l.routineID)
                live.change { if case .replace(let old) = p { $0.replace(old, with: new) } else { $0.add(new) } }
            }
        }
        .sheet(item: $warming) { WarmupView(entry: $0) }
        .alert("Aucune série cochée", isPresented: $empty) {
            Button("Continuer la séance", role: .cancel) {}
            Button("Abandonner", role: .destructive) { live.close() }
        }
    }


    // MARK: Haut de l'écran

    private func header(_ l: LiveWorkout) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                RoundButton(symbol: "chevron.down", label: "Réduire la séance") { live.isShown = false }
                VStack(alignment: .leading, spacing: 1) {
                    Text(l.name).font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    TimelineView(.periodic(from: l.start, by: 1)) { t in
                        Text("\(GymText.minutes(Self.minutes(l, t.date))) · \(l.doneCount) série\(l.doneCount > 1 ? "s" : "") sur \(l.setCount)")
                            .font(.callout).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 4)
                Button("Terminer") {
                    UIApplication.shared.endEditing()
                    if l.doneCount == 0 { empty = true } else { end = l.proposedEnd() }
                }
                .buttonStyle(.plain).font(.headline.weight(.bold)).foregroundStyle(Theme.onAction)
                .padding(.horizontal, 18).frame(minHeight: 46).background(Theme.action, in: Capsule())
            }
            if let r = l.rest { RestPanel(rest: r) }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    // MARK: Exercice en cours

    private func tracking(_ e: ExerciseEntry) -> Tracking { gym.exercises[e.exerciseID]?.tracking ?? .weightReps }
    private func name(_ e: ExerciseEntry) -> String { gym.exercises[e.exerciseID]?.name ?? "Exercice" }

    private func goal(_ l: LiveWorkout, _ e: ExerciseEntry) -> String {
        let t = tracking(e)
        var parts: [String] = []
        if t.hasReps, let s = l.nextSet(e) ?? e.workingSets.first, let reps = GymText.target(LoggedSet(repMin: s.repMin, repMax: s.repMax)) { parts.append("Objectif \(reps) reps") }
        parts.append(e.restSeconds.map { "repos \(GymText.clock(Double($0)))" } ?? "sans repos")
        return parts.joined(separator: " · ").capitalizedFirst
    }

    private func exercise(_ l: LiveWorkout, _ e: ExerciseEntry) -> some View {
        let i = l.entries.firstIndex { $0.id == e.id } ?? 0
        return Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name(e)).font(.title3.weight(.bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Text(goal(l, e)).font(.subheadline).foregroundStyle(Theme.secondary)
                    if e.superset != nil { SupersetPill().padding(.top, 3) }
                }
                Spacer(minLength: 8)
                Menu {
                    Button("Voir la fiche", systemImage: "info.circle") { path.append(.exercise(e.exerciseID)) }
                    if tracking(e) == .weightReps, e.workingSets.contains(where: { ($0.weightKg ?? 0) > 0 }) {
                        Button("Calculer l'échauffement", systemImage: "flame") { warming = e }
                    }
                    Menu("Repos", systemImage: "timer") {
                        Picker("Repos", selection: Binding(get: { e.restSeconds ?? 0 }, set: { s in edit(e.id) { $0.restSeconds = s > 0 ? s : nil } })) {
                            Text("Aucun").tag(0)
                            ForEach(Array(Set(Array(stride(from: 15, through: 300, by: 15)) + [e.restSeconds ?? 90])).sorted().filter { $0 > 0 }, id: \.self) { Text(GymText.clock(Double($0))).tag($0) }
                        }
                    }
                    if l.entries.indices.contains(i + 1) {
                        Button(l.entries.isLinked(i) ? "Séparer du suivant" : "Superset avec le suivant", systemImage: "link") {
                            live.change { $0.entries.setLinked(!$0.entries.isLinked(i), i) }
                        }
                    }
                    Divider()
                    if i > 0 { Button("Monter", systemImage: "arrow.up") { live.change { $0.move(e.id, by: -1) } } }
                    if i < l.entries.count - 1 { Button("Descendre", systemImage: "arrow.down") { live.change { $0.move(e.id, by: 1) } } }
                    Button("Remplacer", systemImage: "arrow.triangle.2.circlepath") { picking = .replace(e.id) }
                    Button("Retirer", systemImage: "trash", role: .destructive) { live.change { $0.removeEntry(e.id) } }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44).background(Theme.background, in: Circle())
                }
                .accessibilityLabel("Options de l'exercice")
            }
            TextField("Note", text: Binding(get: { e.note }, set: { n in edit(e.id) { $0.note = n } }), axis: .vertical)
                .font(.callout).padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel("Note de l'exercice")
            LiveSets(live: l, entry: e, tracking: tracking(e))
        }
        .id(e.id)
    }

    private func edit(_ id: UUID, _ change: (inout ExerciseEntry) -> Void) {
        live.change { l in if let i = l.entries.firstIndex(where: { $0.id == id }) { change(&l.entries[i]) } }
    }

    // MARK: Les autres exercices

    /// Exercices autres que celui affiché, les supersets regroupés.
    private func groups(_ l: LiveWorkout) -> [[ExerciseEntry]] {
        var list: [[ExerciseEntry]] = [], i = 0
        while i < l.entries.count {
            let g = l.group(i), rest = l.entries[g].filter { $0.id != l.shown?.id }
            if !rest.isEmpty { list.append(rest) }
            i = g.upperBound
        }
        return list
    }

    @ViewBuilder private func others(_ l: LiveWorkout) -> some View {
        let list = groups(l)
        if !list.isEmpty {
            Card(spacing: 8) {
                CardTitle("Ensuite")
                ForEach(list, id: \.first?.id) { g in
                    let done = g.reduce(0) { $0 + l.doneCount($1) }, all = g.reduce(0) { $0 + $1.sets.count }
                    GymRow(name: g.map(name).joined(separator: " + "),
                           detail: g.count > 1 ? "Superset, sans repos entre les deux" : g[0].superset != nil ? "Superset avec l'exercice en cours" : GymText.plan(g[0], tracking(g[0])),
                           chevron: false, open: { let next = g.first { !l.isFinished($0) } ?? g[0]; live.change { $0.current = next.id } }) {
                        if all > 0 && done == all {
                            Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(Theme.good).accessibilityLabel("Fait")
                        } else {
                            Text("\(done)/\(all)").font(.figure(.title3)).foregroundStyle(Theme.secondary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: Repos

struct RestPanel: View {
    let rest: Rest
    @EnvironmentObject private var live: LiveStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { t in
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 6) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Repos").font(.callout).foregroundStyle(Theme.heroSecondary)
                        Text(GymText.clock(rest.left(t.date).rounded(.up))).font(.figure(size: 56)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                            .accessibilityLabel("Repos restant").accessibilityValue(GymText.clock(rest.left(t.date).rounded(.up)))
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 6) {
                        button("−15", "15 secondes en moins") { $0.moveRest(by: -15) }
                        button("+15", "15 secondes en plus") { $0.moveRest(by: 15) }
                        button("Passer", "Passer le repos") { $0.rest = nil }
                    }
                    .padding(.bottom, 8).layoutPriority(1)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.heroGhost)
                        Capsule().fill(Theme.add).frame(width: g.size.width * rest.part(t.date))
                    }
                }
                .frame(height: 10).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private func button(_ title: String, _ label: String, _ edit: @escaping (inout LiveWorkout) -> Void) -> some View {
        Button { live.change(edit) } label: {
            Text(title).font(.headline.weight(.bold)).foregroundStyle(.white).lineLimit(1).fixedSize()
                .padding(.horizontal, 10).frame(minWidth: 56, minHeight: 48)
                .background(Theme.heroGhost, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

// MARK: Séries

struct LiveSets: View {
    let live: LiveWorkout
    let entry: ExerciseEntry
    let tracking: Tracking
    @EnvironmentObject private var store: LiveStore
    @EnvironmentObject private var gym: GymStore

    var body: some View {
        let last = gym.library.lastTime(entry.exerciseID, routineID: live.routineID)
        let records = live.records(entry, tracking, best: gym.best(entry.exerciseID))
        let next = live.nextSet(entry)?.id
        VStack(spacing: 6) {
            if !entry.sets.isEmpty { header }
            ForEach(entry.sets) { s in
                row(s, LiveWorkout.previous(s, in: entry.sets, last: last), isNext: s.id == next, records[s.id])
            }
            Button { store.change { $0.addSet(entry.id) } } label: { Label("Ajouter une série", systemImage: "plus") }
                .buttonStyle(.wideSoft).padding(.top, 4)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Série").frame(width: 44, alignment: .leading)
            Text("Avant").frame(width: 62, alignment: .leading)
            if tracking.hasWeight { Text(tracking == .assisted ? "Aide, kg" : tracking == .weighted ? "Lest, kg" : "kg").frame(maxWidth: .infinity) }
            if tracking.hasReps { Text("Reps").frame(maxWidth: .infinity) }
            if tracking.hasDuration { Text("min : s").frame(maxWidth: .infinity) }
            if tracking.hasDistance { Text(tracking == .distanceDuration ? "km" : "m").frame(maxWidth: .infinity) }
            Color.clear.frame(width: 46, height: 1)
        }
        .font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityHidden(true)
    }

    private func bind<T>(_ s: LoggedSet, _ key: WritableKeyPath<LoggedSet, T>) -> Binding<T> {
        Binding(get: { (store.live?.entries.first { $0.id == entry.id }?.sets.first { $0.id == s.id } ?? s)[keyPath: key] }, set: { v in
            store.change { l in
                guard let i = l.entries.firstIndex(where: { $0.id == entry.id }), let j = l.entries[i].sets.firstIndex(where: { $0.id == s.id }) else { return }
                l.entries[i].sets[j][keyPath: key] = v
            }
        })
    }

    private func label(_ s: LoggedSet) -> String {
        switch s.type {
        case .warmup: return "Éch."
        case .drop: return "Dég."
        case .failure: return "Échec"
        case .normal: return "\(entry.sets.prefix { $0.id != s.id }.filter { $0.type != .warmup }.count + 1)"
        }
    }

    private func short(_ s: LoggedSet?) -> String {
        guard let s else { return "–" }
        let kg = tracking.hasWeight ? s.weightKg.flatMap { $0 > 0 ? GymText.number($0) : nil } : nil, reps = tracking.hasReps ? s.reps.map { Format.value($0) } : nil
        let parts = [kg, reps, tracking.hasDuration ? s.seconds.map(GymText.clock) : nil,
                     tracking.hasDistance ? s.meters.map(GymText.distance) : nil].compactMap { $0 }
        return parts.isEmpty ? "–" : parts.joined(separator: tracking == .distanceDuration ? "\n" : " × ")
    }

    private func row(_ s: LoggedSet, _ previous: LoggedSet?, isNext: Bool, _ record: GymRecord?) -> some View {
        let done = live.done.contains(s.id), name = "série \((entry.sets.firstIndex { $0.id == s.id } ?? 0) + 1)"
        let cell = done || isNext ? Theme.card : Theme.background
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Type", selection: bind(s, \.type)) { ForEach(SetType.allCases) { Text($0.label).tag($0) } }
                    Button("Supprimer la série", systemImage: "trash", role: .destructive) { store.change { $0.removeSet(s.id) } }
                } label: {
                    Text(label(s)).font(.figure(.title3)).lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(s.type == .normal ? Theme.ink : Theme.secondary)
                        .frame(width: 44, height: 46, alignment: .leading).contentShape(Rectangle())
                }
                .accessibilityLabel("Type de la \(name)").accessibilityValue(s.type.label)
                Text(short(previous)).font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(2).minimumScaleFactor(0.6).frame(width: 62, alignment: .leading)
                    .accessibilityLabel("Avant, \(name)").accessibilityValue(short(previous))
                if tracking.hasWeight { NumberCell(value: bind(s, \.weightKg), label: "Poids, \(name)", placeholder: previous?.weightKg.map(GymText.number), background: cell) }
                if tracking.hasReps {
                    NumberCell(value: bind(s, \.reps), label: "Reps, \(name)", decimal: false, placeholder: LiveWorkout.proposedReps(s, previous).map { Format.value($0) }, background: cell)
                }
                if tracking.hasDuration { DurationCell(seconds: bind(s, \.seconds), name: name, background: cell) }
                if tracking.hasDistance {
                    let m = bind(s, \.meters), unit = tracking == .distanceDuration ? 1000.0 : 1
                    NumberCell(value: Binding(get: { m.wrappedValue.map { $0 / unit } }, set: { m.wrappedValue = $0.map { $0 * unit } }), label: "Distance, \(name)", background: cell)
                }
                check(s, previous, done: done, isNext: isNext, name)
            }
            if tracking.hasDuration, isNext { chrono(s) }
            if let record {
                Label(record.label, systemImage: "trophy.fill").font(.subheadline.weight(.bold)).foregroundStyle(Theme.good).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(done ? Theme.goodBackground : isNext ? Theme.tint(.kcal) : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, -8)
    }

    private func check(_ s: LoggedSet, _ previous: LoggedSet?, done: Bool, isNext: Bool, _ name: String) -> some View {
        Button {
            UIApplication.shared.endEditing()
            if done { return store.change { $0.uncheck(s.id) } }
            var ok = false
            store.change { ok = $0.check(s.id, tracking: tracking, previous: previous) }
            let beaten = ok && store.live.map { $0.records(entry, tracking, best: gym.best(entry.exerciseID))[s.id] != nil } == true
            if gym.library.settings.vibration { UINotificationFeedbackGenerator().notificationOccurred(!ok ? .error : beaten ? .warning : .success) }
        } label: {
            Image(systemName: "checkmark").font(.body.weight(.bold))
                .foregroundStyle(done ? Theme.card : isNext ? Theme.onAdd : Theme.secondary)
                .frame(width: 46, height: 46)
                .background(done ? Theme.good : isNext ? Theme.add : Theme.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "Décocher la \(name)" : "Cocher la \(name)")
    }

    private func chrono(_ s: LoggedSet) -> some View {
        let running = live.timer?.setID == s.id
        return Button { store.change { running ? $0.stopTimer() : $0.startTimer(s.id) } } label: {
            TimelineView(.periodic(from: live.timer?.start ?? .now, by: 1)) { t in
                Label(running ? "Arrêter, \(GymText.clock(max(t.date.timeIntervalSince(live.timer?.start ?? t.date), 0).rounded(.down)))" : "Chronomètre",
                      systemImage: running ? "stop.fill" : "stopwatch")
            }
        }
        .buttonStyle(WideButton(background: Theme.card, foreground: Theme.ink, height: 46))
    }
}

// MARK: Échauffement

struct WarmupView: View {
    let entry: ExerciseEntry
    @EnvironmentObject private var live: LiveStore
    @EnvironmentObject private var gym: GymStore
    @Environment(\.dismiss) private var dismiss
    @State private var weight: Double?

    init(entry: ExerciseEntry) {
        self.entry = entry
        _weight = State(initialValue: entry.workingSets.compactMap(\.weightKg).max())
    }

    var body: some View {
        let sets = Warmup.sets(to: weight ?? 0, gym.exercises[entry.exerciseID]?.equipment ?? .other)
        NavigationStack {
            ScrollView {
                Card {
                    HStack {
                        Text("Poids de travail, kg").font(.body.weight(.semibold))
                        Spacer()
                        NumberCell(value: $weight, label: "Poids de travail").frame(width: 90)
                    }
                    ForEach(sets) { s in
                        HStack {
                            Text(GymText.kg(s.weightKg ?? 0)).font(.figure(.title2))
                            Spacer()
                            Text("\(s.repMin ?? 0) reps").font(.callout).foregroundStyle(Theme.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Button("Ajouter ces séries") {
                        live.change { $0.setWarmup(sets, entry.id) }
                        dismiss()
                    }
                    .buttonStyle(.wide).disabled(sets.isEmpty)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Échauffement").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .keyboardDone()
        }
        .foregroundStyle(Theme.ink)
        .presentationDetents([.medium, .large])
    }
}
