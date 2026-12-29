import SwiftUI

/// Prochaine séance et liste des routines, rangées par dossier.
struct RoutinesView: View {
    @Binding var path: [GymPage]
    let openSettings: () -> Void
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var hevy: HevyService
    @EnvironmentObject private var catalog: ExerciseCatalog
    @State private var naming: Naming?
    @State private var name = ""
    @State private var deleting: RoutineFolder?

    private enum Naming: Equatable { case routine, folder, rename(RoutineFolder) }

    private var library: GymLibrary { gym.library }

    var body: some View {
        if library.imported == nil { takeOver }
        if let next = library.nextRoutine() { hero(next.routine, next.days) }
        Card(spacing: 8) {
            HStack {
                CardTitle("Mes routines")
                Spacer()
                Menu {
                    Button("Nouvelle routine", systemImage: "dumbbell") { name = ""; naming = .routine }
                    Button("Nouveau dossier", systemImage: "folder") { name = ""; naming = .folder }
                } label: {
                    Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44).background(Theme.background, in: Circle())
                }
                .accessibilityLabel("Ajouter une routine ou un dossier")
            }
            if library.routines.isEmpty && library.folders.isEmpty { Note("Aucune routine.") }
            ForEach(library.folders) { f in
                let list = library.routines.filter { $0.folderID == f.id }, isOpen = gym.openFolders.contains(f.id)
                folder(f, list.count, isOpen)
                if isOpen {
                    if list.isEmpty { Note("Dossier vide") }
                    ForEach(list, content: row)
                }
            }
            if !library.folders.isEmpty && !library.looseRoutines.isEmpty { heading("Sans dossier").frame(minHeight: 36) }
            ForEach(library.looseRoutines, content: row)
            StartButton(title: "Séance libre", symbol: "plus", style: .wideSoft) { LiveWorkout() }
        }
        .alert(title, isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }), presenting: naming) { n in
            TextField("Nom", text: $name)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") { save(n) }
        }
        .confirmationDialog("Supprimer le dossier « \(deleting?.name ?? "") » ? Ses routines sont gardées.",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { f in
            Button("Supprimer", role: .destructive) { gym.update { $0.deleteFolder(f.id) } }
        }
    }

    // MARK: Reprise

    private var takeOver: some View {
        Card {
            CardTitle("Mes séances Hevy")
            if hevy.connected {
                HevyImportButton(title: "Reprendre mes séances et routines")
            } else {
                Note("Hevy n'est pas connecté.")
                Button("Connecter Hevy", action: openSettings).buttonStyle(.wide)
            }
        }
    }

    // MARK: Prochaine séance

    private func hero(_ r: Routine, _ days: Int) -> some View {
        let day = days == 0 ? "aujourd'hui" : days == 1 ? "demain" : GymTitle.days[(GymWeek.weekday(Date()) - 1 + days) % 7]
        var stats = [("Exercices", "\(r.entries.count)"), ("Séries", "\(r.setCount)")]
        if let m = library.usualMinutes(r) { stats.append(("Durée", "\(GymText.about(m)) env.")) }
        return GymHero(stats: stats, open: { path = [.routine(r.id)] }, start: r.entries.isEmpty ? nil : { LiveWorkout(routine: r, library: library) }) {
                Text("Prochaine séance, \(day)").font(.callout).foregroundStyle(Theme.heroSecondary)
                Text(r.name).font(.largeTitle.weight(.bold)).multilineTextAlignment(.leading)
                if !r.detail.isEmpty { Text(r.detail).font(.callout).foregroundStyle(Theme.heroSecondary).multilineTextAlignment(.leading) }
        }
    }

    // MARK: Liste

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.bold)).foregroundStyle(Theme.secondary).accessibilityAddTraits(.isHeader)
    }

    private func folder(_ f: RoutineFolder, _ count: Int, _ isOpen: Bool) -> some View {
        HStack(spacing: 0) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { gym.setFolder(f.id, open: !isOpen) } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 14)
                    Text(f.name).font(.subheadline.weight(.bold)).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    if !isOpen { Text("\(count)").font(.subheadline) }
                }
                .foregroundStyle(Theme.secondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(f.name), \(count) routine\(count > 1 ? "s" : "")")
            .accessibilityValue(isOpen ? "ouvert" : "fermé")
            Menu {
                Button("Renommer", systemImage: "pencil") { name = f.name; naming = .rename(f) }
                Button("Supprimer", systemImage: "trash", role: .destructive) { deleting = f }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Theme.secondary).frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
            }
            .accessibilityLabel("Dossier \(f.name)")
        }
    }

    private func row(_ r: Routine) -> some View {
        GymRow(name: r.name, detail: r.detail, open: { path = [.routine(r.id)] }) {
            Text(r.days.isEmpty ? "libre" : r.days.count == 1 ? GymTitle.days[r.days[0] - 1] : r.days.sorted().map { String(GymTitle.days[$0 - 1].prefix(3)) }.joined(separator: ", "))
                .font(.subheadline).foregroundStyle(Theme.secondary)
        }
    }

    private var title: String {
        switch naming {
        case .folder: return "Nouveau dossier"
        case .rename: return "Renommer le dossier"
        default: return "Nouvelle routine"
        }
    }

    private func save(_ n: Naming) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        switch n {
        case .routine:
            let r = Routine(name: clean)
            gym.update { $0.save(r) }
            path = [.routine(r.id)]
        case .folder: gym.update { $0.save(RoutineFolder(name: clean)) }
        case .rename(var f):
            f.name = clean
            gym.update { $0.save(f) }
        }
    }
}

/// Lance la reprise et montre où elle en est.
struct HevyImportButton: View {
    let title: String
    var style = WideButton.wide
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var catalog: ExerciseCatalog

    var body: some View {
        if let p = gym.importing {
            VStack(alignment: .leading, spacing: 8) {
                Text("Reprise en cours…").font(.callout.weight(.semibold))
                ProgressView(value: p).tint(Theme.fill(.kcal))
            }
            .frame(minHeight: 48)
        } else {
            if let e = gym.importError { Text(e).font(.subheadline).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) }
            // Hors de l'écran : la reprise continue si on change d'onglet
            Button(title) { Task { await gym.importHevy(matches: catalog.french.matches) } }.buttonStyle(style)
        }
    }
}

// MARK: Une routine

struct RoutineView: View {
    let id: String
    @Binding var path: [GymPage]
    let openTargets: () -> Void
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var store: Store
    @State private var renaming = false
    @State private var name = ""
    @State private var detail = ""
    @State private var confirmDelete = false
    @State private var picking = false

    var body: some View {
        if let r = gym.library.routine(id) { content(r) }
    }

    private func change(_ edit: (inout Routine) -> Void) {
        gym.update { l in
            guard var r = l.routine(id) else { return }
            edit(&r)
            if r != l.routine(id) { l.save(r) }
        }
    }

    private func content(_ r: Routine) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle("Jour prévu")
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { d in
                            let on = r.days.contains(d)
                            Button { change { x in if on { x.days.removeAll { $0 == d } } else { x.days = (x.days + [d]).sorted() } } } label: {
                                Text(GymTitle.days[d - 1].prefix(1).uppercased()).font(.callout.weight(.bold))
                                    .foregroundStyle(on ? Theme.onAction : Theme.ink)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(on ? Theme.action : Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(GymTitle.days[d - 1])
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    let settings = store.journal.settings
                    GymRow(name: "Objectif macros ce jour-là", detail: store.journal.isAuto ? "Auto" : settings.pair(of: store.journal.day).map { settings.label(for: $0.gym) } ?? "Aucun objectif lié",
                           open: openTargets) { EmptyView() }
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(Theme.card)
            Section {
                HStack {
                    CardTitle("\(r.entries.count) exercice\(r.entries.count > 1 ? "s" : "")")
                    Spacer()
                    Text("\(r.setCount) série\(r.setCount > 1 ? "s" : "")").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                .listRowSeparator(.hidden)
                ForEach(r.entries) { e in
                    row(e)
                        .listRowInsets(EdgeInsets(top: 4, leading: 18, bottom: 4, trailing: 18))
                        .listRowSeparator(.hidden)
                        .accessibilityAction(named: "Monter") { move(e.id, -1) }
                        .accessibilityAction(named: "Descendre") { move(e.id, 1) }
                }
                .onMove { from, to in
                    change { $0.entries.move(fromOffsets: from, toOffset: to); $0.entries.tidySupersets() }
                }
                .onDelete { at in change { $0.entries.remove(atOffsets: at); $0.entries.tidySupersets() } }
                Button { picking = true } label: { Label("Ajouter un exercice", systemImage: "plus") }
                    .buttonStyle(.wideSoft).listRowSeparator(.hidden).padding(.bottom, 6)
            }
            .listRowBackground(Theme.card)
            if !r.entries.isEmpty {
                Section { StartButton(title: "Commencer") { LiveWorkout(routine: r, library: gym.library) } }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
        }
        .listStyle(.insetGrouped)
        .tightSections()
        .scrollContentBackground(.hidden)
        .navigationTitle(r.name)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("Renommer", systemImage: "pencil") { (name, detail) = (r.name, r.detail); renaming = true }
                    if !gym.library.folders.isEmpty {
                        Picker("Dossier", selection: Binding(get: { gym.library.folders.contains { $0.id == r.folderID } ? r.folderID : nil }, set: { f in
                            change { $0.folderID = f }
                            // Rangée dans un dossier fermé, elle semblerait disparue
                            if let f { gym.setFolder(f, open: true) }
                        })) {
                            Text("Sans dossier").tag(String?.none)
                            ForEach(gym.library.folders) { Text($0.name).tag(String?.some($0.id)) }
                        }
                        .pickerStyle(.menu)
                    }
                    Button("Supprimer", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "square.and.pencil") }
                .accessibilityLabel("Modifier la routine")
            }
        }
        .alert("Renommer la routine", isPresented: $renaming) {
            TextField("Nom", text: $name)
            TextField("Détail", text: $detail)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") {
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines), d = detail.trimmingCharacters(in: .whitespacesAndNewlines)
                change { x in
                    if !n.isEmpty { x.name = n }
                    x.detail = d
                }
            }
        }
        .confirmationDialog("Supprimer la routine « \(r.name) » ? Tes séances passées sont gardées.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                path = []
                gym.update { $0.deleteRoutine(id) }
            }
        }
        .sheet(isPresented: $picking) {
            ExercisePicker { e in
                gym.update { $0.adopt(e) }
                let new = gym.library.newEntry(e.id)
                change { $0.entries.append(new) }
            }
        }
    }

    private func row(_ e: ExerciseEntry) -> some View {
        let exercise = gym.exercises[e.exerciseID]
        return HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            GymRow(name: exercise?.name ?? "Exercice", detail: GymText.plan(e, exercise?.tracking ?? .weightReps), chevron: false,
                   open: { path.append(.entry(routine: id, entry: e.id)) }) {
                if e.superset != nil { SupersetPill() }
            }
        }
    }

    private func move(_ entry: UUID, _ by: Int) {
        change { r in
            guard let i = r.entries.firstIndex(where: { $0.id == entry }), r.entries.indices.contains(i + by) else { return }
            r.entries.swapAt(i, i + by)
            r.entries.tidySupersets()
        }
    }
}

private extension View {
    /// Même écart entre les blocs que sur les autres écrans.
    @ViewBuilder func tightSections() -> some View {
        if #available(iOS 17, *) { listSectionSpacing(12).contentMargins(.top, 12, for: .scrollContent) } else { self }
    }
}

// MARK: Un exercice de la routine

struct RoutineEntryView: View {
    let routineID: String
    let entryID: UUID
    @Binding var path: [GymPage]
    @EnvironmentObject private var gym: GymStore
    @State private var confirmDelete = false

    private var routine: Routine? { gym.library.routine(routineID) }
    private var index: Int? { routine?.entries.firstIndex { $0.id == entryID } }

    var body: some View {
        if let r = routine, let i = index { content(r, i) }
    }

    private func change(_ edit: (inout ExerciseEntry) -> Void) {
        gym.update { l in
            guard var r = l.routine(routineID), let i = r.entries.firstIndex(where: { $0.id == entryID }) else { return }
            edit(&r.entries[i])
            if r != l.routine(routineID) { l.save(r) }
        }
    }

    private func content(_ r: Routine, _ i: Int) -> some View {
        let e = r.entries[i], exercise = gym.exercises[e.exerciseID]
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Card {
                    GymRow(name: exercise?.name ?? "Exercice", detail: exercise?.muscle.label ?? "", open: { path.append(.exercise(e.exerciseID)) }) { EmptyView() }
                }
                Card {
                    CardTitle("Séries prévues")
                    SetsEditor(sets: Binding(get: { e.sets }, set: { s in change { $0.sets = s } }), tracking: exercise?.tracking ?? .weightReps, planned: true)
                }
                Card {
                    HStack {
                        Text("Repos").font(.body.weight(.semibold))
                        Spacer()
                        RoundButton(symbol: "minus", label: "15 secondes de repos en moins", background: Theme.background) { rest(-15) }
                        Text(e.restSeconds.map { $0 > 0 ? GymText.clock(Double($0)) : "aucun" } ?? "aucun").font(.figure(.title2)).frame(minWidth: 64)
                        RoundButton(symbol: "plus", label: "15 secondes de repos en plus", background: Theme.background) { rest(15) }
                    }
                    if r.entries.indices.contains(i + 1) {
                        Toggle(isOn: Binding(get: { r.entries.isLinked(i) }, set: { on in
                            gym.update { l in
                                guard var x = l.routine(routineID), let j = x.entries.firstIndex(where: { $0.id == entryID }) else { return }
                                x.entries.setLinked(on, j)
                                l.save(x)
                            }
                        })) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Superset").font(.body.weight(.semibold))
                                Text("avec \(gym.exercises[r.entries[i + 1].exerciseID]?.name ?? "le suivant")").font(.subheadline).foregroundStyle(Theme.secondary)
                            }
                        }
                        .tint(Theme.switchOn).frame(minHeight: 48)
                    }
                    NoteField(text: Binding(get: { e.note }, set: { n in change { $0.note = n } }))
                }
                Button { confirmDelete = true } label: { Label("Retirer de la routine", systemImage: "trash") }
                    .buttonStyle(WideButton(background: Theme.card, foreground: Theme.bad, height: 50))
                    .confirmationDialog("Retirer cet exercice de la routine ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Retirer", role: .destructive) {
                            path.removeLast()
                            gym.update { l in
                                guard var x = l.routine(routineID) else { return }
                                x.entries.removeAll { $0.id == entryID }
                                x.entries.tidySupersets()
                                l.save(x)
                            }
                        }
                    }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(r.name)
        .keyboardDone()
    }

    private func rest(_ by: Int) {
        change { let s = max(0, ($0.restSeconds ?? 0) + by); $0.restSeconds = s > 0 ? s : nil }
    }
}
