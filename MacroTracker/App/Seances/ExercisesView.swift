import SwiftUI

/// Recherche et filtres, communs à toutes les listes d'exercices.
struct ExerciseFilter: Equatable {
    var text = ""
    var area: MuscleArea?
    var equipment: Equipment?

    var isEmpty: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty && area == nil && equipment == nil }

    func keeps(_ e: Exercise) -> Bool {
        (area.map { $0.muscles.contains(e.muscle) } ?? true) && (equipment.map { $0 == e.equipment } ?? true)
            && GymText.matches([e.name, e.muscle.label, e.equipment.label, e.hevy?.title ?? ""].joined(separator: " "), text)
    }
}

struct FilterBar: View {
    @Binding var filter: ExerciseFilter

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary).accessibilityHidden(true)
            TextField("Chercher un exercice", text: $filter.text).autocorrectionDisabled().submitLabel(.search)
            if !filter.text.isEmpty {
                Button { filter.text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary).frame(width: 32, height: 44) }
                    .buttonStyle(.plain).accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(.horizontal, 16).frame(minHeight: 52)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Matériel", selection: $filter.equipment) {
                        Text("Tout le matériel").tag(Equipment?.none)
                        ForEach(Equipment.allCases) { Text($0.label).tag(Equipment?.some($0)) }
                    }
                } label: {
                    chip(filter.equipment?.label ?? "Matériel", on: filter.equipment != nil, symbol: "chevron.down")
                }
                .accessibilityLabel("Matériel").accessibilityValue(filter.equipment?.label ?? "Tout")
                area("Tous", nil)
                ForEach(MuscleArea.allCases) { area($0.rawValue, $0) }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }

    private func area(_ name: String, _ a: MuscleArea?) -> some View {
        Button { filter.area = a } label: { chip(name, on: filter.area == a) }
            .buttonStyle(.plain).accessibilityAddTraits(filter.area == a ? .isSelected : [])
    }

    private func chip(_ name: String, on: Bool, symbol: String? = nil) -> some View {
        HStack(spacing: 5) {
            Text(name)
            if let symbol { Image(systemName: symbol).font(.caption2.weight(.bold)) }
        }
        .font(.callout.weight(.bold)).lineLimit(1).fixedSize()
        .foregroundStyle(on ? Theme.onAction : Theme.ink)
        .padding(.horizontal, 16).frame(minHeight: 44)
        .background(on ? Theme.action : Theme.card, in: Capsule())
    }
}

/// Ses exercices, du plus récent au plus ancien, avec le dernier poids.
struct MyExercises: View {
    let filter: ExerciseFilter
    let open: (Exercise) -> Void
    @EnvironmentObject private var gym: GymStore
    @State private var whole = false

    var body: some View {
        let last = gym.lastTimes
        let list = gym.library.exercises.filter(filter.keeps).sorted {
            let a = last[$0.id]?.date ?? .distantPast, b = last[$1.id]?.date ?? .distantPast
            return a == b ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : a > b
        }
        if !list.isEmpty {
            Card(spacing: 8) {
                HStack {
                    CardTitle("Les miens")
                    Spacer()
                    Text("dernier poids").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                LazyVStack(spacing: 8) {
                    ForEach(whole || !filter.isEmpty ? list : Array(list.prefix(8))) { e in
                        GymRow(name: e.name, detail: e.muscle.label, chevron: false, open: { open(e) }) {
                            if let t = last[e.id], let best = GymText.best(t.entry, e.tracking) { Text(best).font(.figure(.title3)).lineLimit(1).fixedSize() }
                        }
                    }
                }
                if list.count > 8 && filter.isEmpty {
                    Button(whole ? "Réduire" : "Voir les \(list.count)") { whole.toggle() }.buttonStyle(.wideSoft)
                }
            }
        }
    }
}

/// La grande liste, sans les exercices déjà présents dans « Les miens ».
struct CatalogList: View {
    let filter: ExerciseFilter
    let open: (Exercise) -> Void
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var catalog: ExerciseCatalog

    var body: some View {
        let list = catalog.others(than: gym.library.exercises).filter(filter.keeps)
        if catalog.all.isEmpty {
            Card { CatalogState() }
        } else if !list.isEmpty {
            Card(spacing: 8) {
                HStack {
                    CardTitle("Toute la liste")
                    Spacer()
                    Text("\(list.count)").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                LazyVStack(spacing: 8) {
                    ForEach(list) { e in
                        GymRow(name: e.name, detail: "\(e.muscle.label) · \(e.equipment.label)", chevron: false, open: { open(e) }) { EmptyView() }
                    }
                }
            }
        }
    }
}

/// Liste pas encore téléchargée.
struct CatalogState: View {
    @EnvironmentObject private var catalog: ExerciseCatalog
    var body: some View {
        if catalog.loading {
            ProgressView("Téléchargement de la liste…").frame(maxWidth: .infinity)
        } else {
            Note("La grande liste n'est pas encore sur cet iPhone. Il faut internet une fois.")
            Button("Télécharger") { Task { await catalog.download() } }.buttonStyle(.wideSoft)
        }
    }
}

struct ExercisesView: View {
    @Binding var path: [GymPage]
    @EnvironmentObject private var catalog: ExerciseCatalog
    @State private var filter = ExerciseFilter()

    var body: some View {
        FilterBar(filter: $filter)
        MyExercises(filter: filter) { path = [.exercise($0.id)] }
        if filter.isEmpty {
            Card {
                if catalog.all.isEmpty {
                    CatalogState()
                } else {
                    GymRow(name: "Toute la liste", detail: "\(catalog.all.count) exercices, par muscle et matériel", open: { path = [.catalog] }) { EmptyView() }
                }
            }
        } else {
            CatalogList(filter: filter) { path = [.exercise($0.id)] }
        }
    }
}

/// Le record principal de chaque exercice. Le détail est sur sa fiche.
struct RecordsView: View {
    @Binding var path: [GymPage]
    @EnvironmentObject private var gym: GymStore
    @State private var filter = ExerciseFilter()

    var body: some View {
        let all = gym.records, list = all.filter { filter.keeps($0.exercise) }
        if all.isEmpty {
            Card { Note("Aucun record.") }
        } else {
            FilterBar(filter: $filter)
            Card(spacing: 8) {
                HStack {
                    CardTitle("Records")
                    Spacer()
                    Text("\(list.count)").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                if list.isEmpty { Note("Aucun record.") }
                LazyVStack(spacing: 8) {
                    ForEach(list) { b in
                        GymRow(name: b.exercise.name, detail: "\(b.main.metric.label) · \(GymDate.text(b.main.date, "dMMMyyyy"))", chevron: false, open: { path = [.exercise(b.id)] }) {
                            Text(b.main.metric.text(b.main.value)).font(.figure(.title3)).lineLimit(1).fixedSize()
                        }
                    }
                }
            }
        }
    }
}

struct CatalogView: View {
    @Binding var path: [GymPage]
    @State private var filter = ExerciseFilter()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                FilterBar(filter: $filter)
                CatalogList(filter: filter) { path.append(.exercise($0.id)) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Toute la liste")
    }
}

/// Choix d'un exercice pour une routine ou une séance.
struct ExercisePicker: View {
    var title = "Ajouter un exercice"
    let onPick: (Exercise) -> Void
    @State private var filter = ExerciseFilter()
    @State private var creating = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    FilterBar(filter: $filter)
                    MyExercises(filter: filter, open: pick)
                    CatalogList(filter: filter, open: pick)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Créer") { creating = true } }
            }
            .foregroundStyle(Theme.ink)
            .sheet(isPresented: $creating) { ExerciseForm(exercise: nil, onSave: pick) }
        }
    }

    private func pick(_ e: Exercise) {
        onPick(e)
        dismiss()
    }
}

// MARK: Fiche

struct ExerciseView: View {
    let id: String
    @Binding var path: [GymPage]
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var catalog: ExerciseCatalog
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var whole = false

    var body: some View {
        if let e = gym.exercises[id] ?? catalog.all.first(where: { $0.id == id }) { content(e) }
    }

    private func content(_ e: Exercise) -> some View {
        let times = gym.library.times(of: id), images = catalog.detail(e)?.images ?? [], steps = catalog.steps(e)
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(e.name).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip(e.muscle.label, main: true)
                        ForEach(others(e), id: \.self) { chip($0) }
                        chip(e.equipment.label)
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.horizontal, -16)
                if !images.isEmpty {
                    HStack(spacing: 8) { ForEach(images, id: \.self) { ExerciseImage(path: $0).frame(maxWidth: 300) } }.frame(maxWidth: .infinity)
                }
                if !times.isEmpty {
                    ExerciseChart(exercise: e)
                    ExerciseRecords(exercise: e)
                    Card(spacing: 8) {
                        CardTitle("Dernières fois")
                        ForEach(times.prefix(whole ? times.count : 5)) { t in
                            GymRow(name: GymDate.text(t.date, "EEEEdMMMM").capitalizedFirst, detail: GymText.done(t.entry, e.tracking), chevron: false,
                                   open: { path.append(.workout(t.workoutID)) }) {
                                let volume = t.entry.volumeKg(warmup: gym.library.settings.countsWarmup)
                                if volume > 0 { Text(GymText.volume(volume)).font(.figure(.title3)).fixedSize() }
                            }
                        }
                        if times.count > 5 { Button(whole ? "Réduire" : "Voir les \(times.count)") { whole.toggle() }.buttonStyle(.wideSoft) }
                    }
                }
                if !steps.isEmpty {
                    Card(spacing: 10) {
                        CardTitle("Consigne")
                        ForEach(steps.indices, id: \.self) { i in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(i + 1)").font(.figure(.body)).foregroundStyle(Theme.secondary).frame(width: 18, alignment: .leading)
                                Text(steps[i]).font(.callout).fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .navigationTitle("Exercice")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("Modifier", systemImage: "pencil") { editing = true }
                    if gym.exercises[id] != nil && !gym.library.isUsed(id) {
                        Button("Supprimer", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    }
                } label: { Image(systemName: "square.and.pencil") }
                .accessibilityLabel("Modifier l'exercice")
            }
        }
        .confirmationDialog("Supprimer « \(e.name) » de tes exercices ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                path.removeLast()
                gym.update { $0.deleteExercise(id) }
            }
        }
        .sheet(isPresented: $editing) { ExerciseForm(exercise: e) { _ in } }
    }

    /// Autres muscles, sans répéter un même nom.
    private func others(_ e: Exercise) -> [String] {
        e.others.map(\.label).reduce(into: []) { if $1 != e.muscle.label && !$0.contains($1) { $0.append($1) } }
    }

    private func chip(_ name: String, main: Bool = false) -> some View {
        Text(name).font(.subheadline.weight(.bold)).lineLimit(1).fixedSize()
            .foregroundStyle(main ? Theme.onAction : Theme.ink)
            .padding(.horizontal, 14).frame(minHeight: 36)
            .background(main ? Theme.action : Theme.card, in: Capsule())
    }
}

/// Création ou modification d'un exercice.
struct ExerciseForm: View {
    let onSave: (Exercise) -> Void
    @State private var draft: Exercise
    private let isNew: Bool
    @EnvironmentObject private var gym: GymStore
    @Environment(\.dismiss) private var dismiss

    init(exercise: Exercise?, onSave: @escaping (Exercise) -> Void) {
        isNew = exercise == nil
        self.onSave = onSave
        var e = exercise ?? Exercise(id: "perso:\(UUID().uuidString)", name: "", muscle: .chest, equipment: .barbell, isCustom: true)
        // « Dos » est un seul choix à l'écran
        if e.muscle == .upperBack { e.muscle = .lats }
        _draft = State(initialValue: e)
        upperBack = exercise?.muscle == .upperBack
    }

    /// Garde le muscle précis si « Dos » n'a pas été changé.
    private let upperBack: Bool

    private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                Card {
                    TextRow(label: "Nom", text: $draft.name)
                    choice("Muscle", $draft.muscle, Muscle.choices) { $0.label }
                    choice("Matériel", $draft.equipment, Equipment.allCases) { $0.label }
                    choice("À noter", $draft.tracking, Tracking.allCases) { $0.label }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(isNew ? "Exercice" : "Modifier l'exercice").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        var e = draft
                        e.name = name
                        if upperBack && e.muscle == .lats { e.muscle = .upperBack }
                        gym.update { $0.save(e) }
                        dismiss()
                        onSave(e)
                    }
                    .disabled(name.isEmpty)
                }
            }
            .foregroundStyle(Theme.ink)
        }
    }

    private func choice<T: Hashable & Identifiable>(_ label: String, _ value: Binding<T>, _ all: [T], _ name: @escaping (T) -> String) -> some View {
        HStack {
            Text(label).font(.body.weight(.semibold))
            Spacer()
            Picker(label, selection: value) { ForEach(all) { Text(name($0)).tag($0) } }.labelsHidden().pickerStyle(.menu)
        }
        .frame(minHeight: 48)
    }
}
