import SwiftUI

/// Dernières séances et séries par muscle.
struct HistoryView: View {
    @Binding var path: [GymPage]
    @EnvironmentObject private var gym: GymStore
    @State private var week = 0

    var body: some View {
        let all = gym.library.workouts
        Card(spacing: 8) {
            CardTitle("Dernières séances")
            if all.isEmpty { Note("Aucune séance.") }
            ForEach(all.prefix(5)) { WorkoutRow(workout: $0, path: $path) }
            if all.count > 5 {
                Button("Toutes mes séances (\(all.count))") { path = [.workouts] }.buttonStyle(.wideSoft)
            }
        }
        if !all.isEmpty { muscles }
    }

    private var muscles: some View {
        let interval = GymWeek.interval(Date(), offset: week), list = gym.library.setsByMuscle(in: interval), top = Double(list.first?.sets ?? 1)
        return Card(spacing: 8) {
            CardTitle("Séries par muscle")
            HStack {
                RoundButton(symbol: "chevron.left", label: "Semaine précédente", background: Theme.background) { week -= 1 }
                Text(GymDate.week(interval)).font(.callout.weight(.semibold)).frame(maxWidth: .infinity)
                RoundButton(symbol: "chevron.right", label: "Semaine suivante", background: Theme.background) { week += 1 }
                    .disabled(week == 0).opacity(week == 0 ? 0.35 : 1)
            }
            if list.isEmpty { Note("Aucune série cette semaine.") }
            ForEach(list, id: \.muscle) { m in
                HStack(spacing: 10) {
                    Text(m.muscle).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(width: 96, alignment: .leading)
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.walk).frame(width: g.size.width * Double(m.sets) / top)
                    }
                    .frame(height: 14)
                    Text("\(m.sets)").font(.figure(.title3)).frame(width: 34, alignment: .trailing)
                }
                .frame(minHeight: 28)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(m.muscle) : \(m.sets) séries")
            }
        }
    }
}

struct WorkoutRow: View {
    let workout: Workout
    @Binding var path: [GymPage]
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var store: Store

    var body: some View {
        let w = workout
        let volume = w.volumeKg(warmup: gym.library.settings.countsWarmup)
        let day = GymDate.text(w.start, "EEEd") + " · " + GymText.minutes(w.minutes) + (volume > 0 ? " · " + GymText.volume(volume) : "")
        GymRow(name: w.name, detail: day, chevron: false, open: { path.append(.workout(w.id)) }) {
            KcalText(kcal: gym.kcal(w, weightKg: store.journal.settings.weightKg))
        }
    }
}

/// Toutes les séances, mois par mois.
struct AllWorkoutsView: View {
    @Binding var path: [GymPage]
    @EnvironmentObject private var gym: GymStore

    var body: some View {
        let months = Dictionary(grouping: gym.library.workouts) { GymWeek.calendar.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(months.keys.sorted(by: >), id: \.self) { m in
                    let list = months[m] ?? []
                    Card(spacing: 8) {
                        HStack {
                            CardTitle(GymDate.text(m, "MMMMyyyy").capitalizedFirst)
                            Spacer()
                            Text("\(list.count) séance\(list.count > 1 ? "s" : "")").font(.subheadline).foregroundStyle(Theme.secondary)
                        }
                        ForEach(list) { WorkoutRow(workout: $0, path: $path) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .navigationTitle("Mes séances")
    }
}

// MARK: Une séance

struct WorkoutView: View {
    let id: String
    @Binding var path: [GymPage]
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var store: Store
    @State private var editing: Workout?
    @State private var confirmDelete = false

    var body: some View {
        if let w = gym.library.workouts.first(where: { $0.id == id }) { content(w) }
    }

    private func content(_ w: Workout) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                hero(w)
                if !w.note.isEmpty { Card { Text(w.note).font(.callout) } }
                ForEach(w.entries) { entry($0) }
                if !w.entries.isEmpty { StartButton(title: "Refaire cette séance") { LiveWorkout(repeating: w, library: gym.library) } }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .navigationTitle(w.name)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("Modifier", systemImage: "pencil") { editing = w }
                    Button("Supprimer", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "square.and.pencil") }
                .accessibilityLabel("Modifier la séance")
            }
        }
        .confirmationDialog("Supprimer cette séance ? Elle ne comptera plus dans tes calories dépensées.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                path.removeLast()
                gym.update { $0.deleteWorkout(id) }
                gym.flush()
            }
        }
        .sheet(item: $editing) { WorkoutEditor(workout: $0) }
    }

    private func hero(_ w: Workout) -> some View {
        let warmup = gym.library.settings.countsWarmup, volume = w.volumeKg(warmup: warmup)
        var stats = [("Durée", GymText.minutes(w.minutes)), ("Séries", "\(w.setCount(warmup: warmup))")]
        if volume > 0 { stats.append(("Volume", GymText.volume(volume))) }
        return GymHero(stats: stats) {
            Text(GymDate.text(w.start, "EEEEdMMMMyyyy").capitalizedFirst + ", " + GymDate.text(w.start, "Hmm")).font(.callout).foregroundStyle(Theme.heroSecondary)
            if !w.detail.isEmpty { Text(w.detail).font(.callout.weight(.semibold)) }
            if let k = gym.kcal(w, weightKg: store.journal.settings.weightKg) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(k.whole).font(.figure(size: 56))
                    Text("kcal").font(.title3).foregroundStyle(Theme.heroSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func entry(_ e: ExerciseEntry) -> some View {
        let exercise = gym.exercises[e.exerciseID], t = exercise?.tracking ?? .weightReps
        return Card(spacing: 8) {
            GymRow(name: exercise?.name ?? "Exercice", detail: exercise?.muscle.label ?? "", open: { path.append(.exercise(e.exerciseID)) }) {
                if e.superset != nil { SupersetPill() }
            }
            if !e.note.isEmpty { Note(e.note) }
            ForEach(Array(e.sets.enumerated()), id: \.element.id) { i, s in
                HStack {
                    let n = e.sets.prefix(i).filter { $0.type != .warmup }.count + 1
                    Text(s.type == .warmup ? "Échauffement" : s.type == .normal ? "\(n)" : "\(n) · \(s.type.label)").font(.callout).foregroundStyle(Theme.secondary)
                    Spacer()
                    Text(GymText.one(s, t)).font(.figure(.title3))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Modification d'une séance, sur une copie : rien ne change avant « Enregistrer ».
struct WorkoutEditor: View {
    @State private var draft: Workout
    private let original: Workout
    @State private var minutes: Double?
    @State private var picking = false
    @State private var confirmCancel = false
    @EnvironmentObject private var gym: GymStore
    @Environment(\.dismiss) private var dismiss

    init(workout: Workout) {
        original = workout
        _draft = State(initialValue: workout)
        _minutes = State(initialValue: Double(workout.minutes))
    }

    private var result: Workout {
        var w = draft
        // Une durée non touchée garde ses secondes
        let seconds = minutes == Double(original.minutes) ? original.end.timeIntervalSince(original.start) : min(minutes ?? 0, 1440) * 60
        w.end = w.start.addingTimeInterval(seconds)
        w.name = w.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if w.name.isEmpty { w.name = original.name }
        w.entries.tidySupersets()
        return w
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Card {
                        TextRow(label: "Nom", text: $draft.name)
                        TextRow(label: "Détail", text: $draft.detail)
                        DatePicker("Début", selection: $draft.start, in: ...Date()).font(.body.weight(.semibold)).frame(minHeight: 48)
                        HStack {
                            Text("Durée, en minutes").font(.body.weight(.semibold))
                            Spacer()
                            NumberCell(value: $minutes, label: "Durée en minutes", decimal: false).frame(width: 90)
                        }
                        NoteField(text: $draft.note)
                    }
                    ForEach(draft.entries) { e in card(e) }
                    Button { picking = true } label: { Label("Ajouter un exercice", systemImage: "plus") }
                        .buttonStyle(WideButton(background: Theme.card, foreground: Theme.ink, height: 50))
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Séance").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { if result == original { dismiss() } else { confirmCancel = true } }
                        .confirmationDialog("Abandonner les changements ?", isPresented: $confirmCancel, titleVisibility: .visible) {
                            Button("Abandonner", role: .destructive) { dismiss() }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let w = result
                        if w != original { gym.update { $0.save(w) }; gym.flush() }
                        dismiss()
                    }
                }
            }
            .keyboardDone()
            .foregroundStyle(Theme.ink)
            .sheet(isPresented: $picking) {
                ExercisePicker { e in
                    gym.update { $0.adopt(e) }
                    draft.entries.append(ExerciseEntry(exerciseID: e.id, sets: [LoggedSet()]))
                }
            }
        }
        .interactiveDismissDisabled(result != original)
    }

    private func card(_ e: ExerciseEntry) -> some View {
        let exercise = gym.exercises[e.exerciseID]
        return Card {
            HStack {
                CardTitle(exercise?.name ?? "Exercice")
                Spacer()
                RoundButton(symbol: "trash", label: "Retirer \(exercise?.name ?? "l'exercice")", background: Theme.background, foreground: Theme.bad) {
                    draft.entries.removeAll { $0.id == e.id }
                }
            }
            SetsEditor(sets: Binding(get: { draft.entries.first { $0.id == e.id }?.sets ?? [] }, set: { s in
                if let i = draft.entries.firstIndex(where: { $0.id == e.id }) { draft.entries[i].sets = s }
            }), tracking: exercise?.tracking ?? .weightReps, planned: false)
        }
    }
}
