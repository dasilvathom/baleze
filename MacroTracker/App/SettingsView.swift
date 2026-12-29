import SwiftUI

/// Pages ouvertes depuis les Réglages.
enum SettingsPage: Hashable { case targets, presets, gym, claude, backup }

struct SettingsView: View {
    @Binding var path: [SettingsPage]
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var steps: StepsService
    @EnvironmentObject private var hevy: HevyService
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var claude: ClaudeStore
    @EnvironmentObject private var advice: AdviceStore
    @EnvironmentObject private var health: HealthExport
    @State private var confirmClear = false
    @State private var form: BodyFormKind?
    @State private var hevyKey = ""

    private enum BodyFormKind: Identifiable {
        case activating, editing
        var id: Self { self }
    }

    private var settings: AppSettings { store.journal.settings }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenHeader(title: "Réglages")
                    phase
                    pages
                    sources
                    data
                    journal
                    Text("App iPhone, version \(AppInfo.version) · \(AppInfo.build)")
                        .font(.footnote).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity)
                    Link("Exercise data by RepDB (repdb.co)", destination: URL(string: "https://repdb.co")!)
                        .font(.footnote.weight(.semibold)).underline().frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsPage.self) {
                switch $0 {
                case .targets: TargetsView()
                case .presets: PresetsView()
                case .gym: GymSettingsView()
                case .claude: ClaudeLinkView()
                case .backup: BackupView()
                }
            }
        }
        .sheet(item: $form) { BodyForm(enablesSteps: $0 == .activating) }
    }

    // MARK: Période

    private var phase: some View {
        Card {
            CardTitle("Période en cours")
            HStack(spacing: 8) {
                phaseButton(.cut, "Un déficit s'affiche en vert")
                phaseButton(.bulk, "Un surplus s'affiche en vert")
            }
        }
    }

    private func phaseButton(_ p: Phase, _ detail: String) -> some View {
        let on = settings.phase == p
        return Button { store.update { $0.setPhase(p) } } label: {
            Text(p.label).font(.headline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(on ? .white : Theme.ink)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(on ? Theme.hero : Theme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.label)
        .accessibilityHint(detail)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Pages

    private var pages: some View {
        Card(spacing: 6) {
            page("Objectifs", "\(settings.visibleDays.count) affiché\(settings.visibleDays.count > 1 ? "s" : "") sur \(settings.days.count)") { path = [.targets] }
            page("Raccourcis", "\(settings.presets.count) aliment\(settings.presets.count > 1 ? "s" : "")") { path = [.presets] }
            page("Repos et séries", gym.library.settings.restSeconds > 0 ? "Repos \(GymText.clock(Double(gym.library.settings.restSeconds)))" : "Sans repos") { path = [.gym] }
            page("Mes mesures", bodySummary) { form = .editing }
        }
    }

    private var bodySummary: String {
        guard let w = settings.weightKg, let h = settings.heightCm else { return "À compléter" }
        let fromHealth = steps.body.weightKg == w && steps.body.heightCm == h
        return "\(w.shown) kg, \(h.shown) cm" + (fromHealth ? ", lus dans Santé" : "")
    }

    private func page(_ name: String, _ detail: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack {
                line(name, detail)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(detail)
    }

    private func line(_ name: String, _ detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.body.weight(.semibold))
            if let detail { Text(detail).font(.subheadline).foregroundStyle(Theme.secondary) }
        }
    }

    // MARK: Pas et Hevy

    private var sources: some View {
        Card(spacing: 10) {
            Toggle(isOn: Binding(get: { settings.stepsEnabled }, set: setSteps)) { line("Pas du jour") }
                .tint(Theme.switchOn)
                .frame(minHeight: 48)
            HStack {
                line("Séances Hevy", hevy.connected ? "Clé API enregistrée sur cet iPhone" : nil)
                Spacer(minLength: 8)
                if hevy.connected { StatePill(text: "Connecté", good: true) }
            }
            .frame(minHeight: 48)
            if hevy.connected {
                if let date = gym.library.imported {
                    let count = gym.library.workouts.count
                    line("Reprise Hevy", "\(count) séance\(count > 1 ? "s" : ""), le \(GymDate.text(date, "dMMMMyyyy"))")
                    HevyImportButton(title: "Refaire la reprise", style: .wideSoft)
                }
                deleteButton("Retirer ma clé Hevy") { Task { await store.disconnect(hevy, steps) } }
            } else {
                Note("La clé API se crée sur hevy.com, dans Settings puis Developer, avec un compte Hevy Pro. Elle reste dans le trousseau de cet iPhone et n'est envoyée qu'à Hevy.")
                SecureField("Clé API Hevy", text: $hevyKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 14).frame(minHeight: 48)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button(hevy.loading ? "Vérification…" : "Connecter Hevy") {
                    Task { if await store.connect(hevy, key: hevyKey, steps) { hevyKey = "" } }
                }
                .buttonStyle(.wide)
                .disabled(hevy.loading || hevyKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let error = hevy.error { Text(error).font(.subheadline).foregroundStyle(Theme.bad) }
            }
        }
    }

    // MARK: Données

    private var data: some View {
        Card(spacing: 6) {
            page("Lien Claude", claude.summary) { path = [.claude] }
            if claude.linked {
                page("Sauvegarde", claude.backupSummary) { path = [.backup] }
                if ClaudeAdvice.isOn {
                    Toggle(isOn: Binding(get: { advice.notifies }, set: advice.setNotifies)) { line("Notification des avis de Claude") }
                        .tint(Theme.switchOn).frame(minHeight: 48)
                }
            }
            if HealthExport.isAvailable {
                Toggle(isOn: Binding(get: { health.isOn }, set: { on in Task { await health.turn(on, gym, weightKg: settings.weightKg) } })) { line("Séances dans Santé") }
                    .tint(Theme.switchOn).frame(minHeight: 48)
                if let e = health.error { Text(e).font(.subheadline).foregroundStyle(Theme.bad) }
            }
        }
    }

    private func setSteps(_ on: Bool) {
        if on {
            Task { if await !store.activate(steps, hevy) { form = .activating } }
        } else {
            store.update { $0.setSteps(enabled: false) }
        }
    }

    private func deleteButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.body.weight(.semibold)).foregroundStyle(Theme.bad)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Journal

    private var journal: some View {
        let empty = store.journal.foods.isEmpty
        return Card {
            deleteButton("Réinitialiser le journal du jour") { confirmClear = true }
                .disabled(empty).opacity(empty ? 0.4 : 1)
                .confirmationDialog("Réinitialiser le journal du jour ?", isPresented: $confirmClear, titleVisibility: .visible) {
                    Button("Réinitialiser", role: .destructive) { store.update { $0.clearDay() } }
                }
        }
    }
}

// MARK: Objectifs

/// Tous les types de jour. Toucher une carte l'ouvre pour la modifier.
struct TargetsView: View {
    @EnvironmentObject private var store: Store
    @State private var open: DayType?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PairsCard()
                ForEach(store.journal.settings.days) { d in
                    TargetCard(day: d, isOpen: open == d) { withAnimation(.easeOut(duration: 0.2)) { open = open == d ? nil : d } }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Objectifs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .keyboardDone()
        .foregroundStyle(Theme.ink)
        .onAppear { if open == nil { open = store.journal.day } }
    }
}

struct TargetCard: View {
    @EnvironmentObject private var store: Store
    let day: DayType
    let isOpen: Bool
    let toggle: () -> Void
    @State private var renaming = false
    @State private var confirmDelete = false
    @State private var name = ""

    var body: some View {
        let settings = store.journal.settings, label = settings.label(for: day), targets = settings.targets(for: day)
        Card {
            HStack {
                Button(action: toggle) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).font(.headline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(targets.kcal.shown).font(.figure(.title))
                            Text("kcal").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Modifier \(label)")
                .accessibilityValue("\(targets.kcal.shown) kcal")
                Toggle("Afficher \(label)", isOn: Binding(get: { settings.isVisible(day) }, set: { on in store.update { $0.setVisible(on, day) } }))
                    .labelsHidden().tint(Theme.switchOn)
                    .disabled(settings.visibleDays == [day])
            }
            MacroSplit(macros: targets, height: 12)
            if isOpen {
                MacroFields(values: targets) { k, v in store.update { $0.setTarget(v, k, for: day) } }
                HStack(spacing: 8) {
                    Button { name = label; renaming = true } label: { Label("Renommer", systemImage: "pencil") }.buttonStyle(.wideSoft)
                    Button { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }.buttonStyle(.wideDelete)
                        .disabled(settings.days == [day])
                        .confirmationDialog("Supprimer l'objectif « \(label) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Supprimer", role: .destructive) { store.update { $0.deleteDay(day) } }
                        }
                }
            } else {
                MacroLine(macros: targets, font: .callout.weight(.bold)).contentShape(Rectangle()).onTapGesture(perform: toggle)
            }
        }
        .alert("Renommer l'objectif", isPresented: $renaming) {
            TextField("Nom", text: $name)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") { store.update { $0.rename(day, to: name) } }
        }
    }
}

/// Objectifs liés deux par deux.
struct PairsCard: View {
    @EnvironmentObject private var store: Store
    /// Paire commencée, pas encore complète.
    @State private var draft: (rest: DayType?, gym: DayType?)?

    var body: some View {
        let settings = store.journal.settings
        Card(spacing: 10) {
            CardTitle("Objectifs liés")
            if !settings.pairs.isEmpty || draft != nil {
                HStack(spacing: 8) {
                    Text("Repos").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Séance").frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(width: 32, height: 1)
                }
                .font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            }
            ForEach(settings.pairs) { p in
                row(p.rest, p.gym, { d in store.update { $0.link(rest: d, gym: p.gym, replacing: p) } }, { d in store.update { $0.link(rest: p.rest, gym: d, replacing: p) } },
                    remove: { store.update { $0.unlink(p) } })
            }
            if let d = draft {
                row(d.rest, d.gym, { finish($0, d.gym) }, { finish(d.rest, $0) }, remove: { draft = nil })
            } else {
                Button { draft = (nil, nil) } label: { Label("Lier deux objectifs", systemImage: "link") }.buttonStyle(.wideSoft)
            }
        }
    }

    private func finish(_ rest: DayType?, _ gym: DayType?) {
        guard let rest, let gym else { draft = (rest, gym); return }
        draft = nil
        store.update { $0.link(rest: rest, gym: gym) }
    }

    private func row(_ rest: DayType?, _ gym: DayType?, _ setRest: @escaping (DayType) -> Void, _ setGym: @escaping (DayType) -> Void, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            choice("Objectif de repos", rest, not: gym, setRest)
            choice("Objectif de séance", gym, not: rest, setGym)
            Button(action: remove) {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).frame(width: 32, height: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Retirer ce lien")
        }
    }

    private func choice(_ label: String, _ value: DayType?, not other: DayType?, _ set: @escaping (DayType) -> Void) -> some View {
        let settings = store.journal.settings
        return Menu {
            ForEach(settings.days.filter { $0 != other }) { d in Button(settings.label(for: d)) { set(d) } }
        } label: {
            HStack(spacing: 4) {
                Text(value.map(settings.label) ?? "Choisir").font(.callout.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
            }
            .foregroundStyle(value == nil ? Theme.secondary : Theme.ink)
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 46)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel(label).accessibilityValue(value.map(settings.label) ?? "Aucun")
    }
}

// MARK: Séances

struct GymSettingsView: View {
    @EnvironmentObject private var gym: GymStore

    private func bind<T>(_ key: WritableKeyPath<GymSettings, T>) -> Binding<T> {
        Binding(get: { gym.library.settings[keyPath: key] }, set: { v in gym.update { $0.settings[keyPath: key] = v } })
    }

    var body: some View {
        let rest = gym.library.settings.restSeconds
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Card(spacing: 6) {
                    CardTitle("Repos")
                    toggle("Son", \.sound)
                    toggle("Vibration", \.vibration)
                    HStack {
                        Text("Par défaut").font(.body.weight(.semibold))
                        Spacer()
                        RoundButton(symbol: "minus", label: "15 secondes de repos en moins", background: Theme.background) { bind(\.restSeconds).wrappedValue = max(rest - 15, 0) }
                        Text(rest > 0 ? GymText.clock(Double(rest)) : "aucun").font(.figure(.title2)).frame(minWidth: 64)
                        RoundButton(symbol: "plus", label: "15 secondes de repos en plus", background: Theme.background) { bind(\.restSeconds).wrappedValue = min(rest + 15, 600) }
                    }
                    .frame(minHeight: 48)
                }
                Card(spacing: 6) {
                    CardTitle("Séries")
                    toggle("Compter l'échauffement", \.countsWarmup)
                    toggle("Conseil de poids", \.suggestsWeight)
                    HStack {
                        Text("Valeurs d'avant").font(.body.weight(.semibold))
                        Spacer()
                        Picker("Valeurs d'avant", selection: bind(\.sameRoutine)) {
                            Text("Toutes").tag(false)
                            Text("Même routine").tag(true)
                        }
                        .labelsHidden()
                    }
                    .frame(minHeight: 48)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Repos et séries").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .foregroundStyle(Theme.ink)
    }

    private func toggle(_ name: String, _ key: WritableKeyPath<GymSettings, Bool>) -> some View {
        Toggle(isOn: bind(key)) { Text(name).font(.body.weight(.semibold)) }.tint(Theme.switchOn).frame(minHeight: 48)
    }
}

// MARK: Raccourcis

/// Liste des raccourcis : toucher pour modifier, garder le doigt appuyé pour déplacer.
struct PresetsView: View {
    @EnvironmentObject private var store: Store
    @State private var open: UUID?
    @State private var confirmReset = false

    private var presets: [Preset] { store.journal.settings.presets }

    var body: some View {
        ScrollViewReader { scroll in
            List {
                Group {
                    ForEach(presets) { p in
                        PresetCard(preset: p, isOpen: open == p.id) { withAnimation(.easeOut(duration: 0.2)) { open = open == p.id ? nil : p.id } }
                            .id(p.id)
                            .accessibilityAction(named: "Monter") { store.update { $0.movePreset(p.id, by: -1) } }
                            .accessibilityAction(named: "Descendre") { store.update { $0.movePreset(p.id, by: 1) } }
                    }
                    .onMove(perform: move)
                    Button("Rétablir les raccourcis par défaut") { confirmReset = true }
                        .buttonStyle(.plain).font(.callout.weight(.bold)).underline()
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .confirmationDialog("Remplacer tes raccourcis par ceux d'origine ?", isPresented: $confirmReset, titleVisibility: .visible) {
                            Button("Rétablir", role: .destructive) { store.update { $0.resetPresets() } }
                        }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Raccourcis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        let p = Preset(name: "", macros: Macros())
                        store.update { $0.addPreset(p) }
                        open = p.id
                        Task {
                            // La ligne doit exister avant de pouvoir y aller
                            try? await Task.sleep(nanoseconds: 150_000_000)
                            withAnimation { scroll.scrollTo(p.id, anchor: .center) }
                        }
                    } label: { Image(systemName: "plus").fontWeight(.bold).foregroundStyle(Theme.onAdd) }
                    .buttonStyle(.borderedProminent).tint(Theme.add)
                    .accessibilityLabel("Nouveau raccourci")
                }
            }
            .keyboardDone()
            .foregroundStyle(Theme.ink)
        }
    }

    private func move(_ from: IndexSet, _ to: Int) {
        guard let i = from.first, presets.indices.contains(i) else { return }
        let id = presets[i].id
        // `to` est la place visée avant que la ligne quitte la sienne
        let offset = (to > i ? to - 1 : to) - i
        guard offset != 0 else { return }
        store.update { j in for _ in 0..<abs(offset) { j.movePreset(id, by: offset.signum()) } }
    }
}

struct PresetCard: View {
    @EnvironmentObject private var store: Store
    let preset: Preset
    let isOpen: Bool
    let toggle: () -> Void
    @State private var confirmDelete = false

    private var shownName: String { preset.name.isEmpty ? "Sans nom" : preset.name }

    var body: some View {
        Card {
            Button(action: toggle) {
                HStack(spacing: 14) {
                    Image(systemName: "line.3.horizontal").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(shownName).font(.headline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                        MacroSplit(macros: preset.macros, height: 7)
                        MacroLine(macros: preset.macros)
                    }
                    Text(preset.macros.kcal.shown).font(.figure(.title)).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: 62, alignment: .trailing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Modifier \(shownName)")
            .accessibilityValue("\(preset.macros.kcal.shown) kcal")
            if isOpen {
                TextRow(label: "Nom du raccourci", text: Binding(get: { preset.name }, set: { n in change { $0.name = n } }))
                MacroFields(values: preset.macros) { k, v in change { $0.macros[k] = v } }
                Button { confirmDelete = true } label: { Label("Supprimer ce raccourci", systemImage: "trash") }.buttonStyle(.wideDelete)
                    .confirmationDialog("Supprimer le raccourci « \(shownName) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Supprimer", role: .destructive) { store.update { $0.deletePreset(preset.id) } }
                    }
            }
        }
    }

    private func change(_ edit: (inout Preset) -> Void) {
        var p = preset
        edit(&p)
        store.update { $0.updatePreset(p) }
    }
}
