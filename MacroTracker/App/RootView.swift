import SwiftUI

/// Les quatre écrans, la barre du bas et le bouton + qui ouvre « Ajouter ».
struct RootView: View {
    enum Tab: CaseIterable {
        case today, gym, week, settings
        var label: String {
            switch self {
            case .today: return "Aujourd'hui"
            case .gym: return "Séances"
            case .week: return "7 jours"
            case .settings: return "Réglages"
            }
        }
        var symbol: String {
            switch self {
            case .today: return "calendar"
            case .gym: return "dumbbell.fill"
            case .week: return "chart.bar.fill"
            case .settings: return "gearshape"
            }
        }
    }

    @EnvironmentObject private var claude: ClaudeStore
    @EnvironmentObject private var advice: AdviceStore
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var steps: StepsService
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var live: LiveStore
    @StateObject private var draft = FoodDraft()
    @State private var tab = Tab.today
    @State private var settingsPath: [SettingsPage] = []
    @State private var gymPath: [GymPage] = []
    @State private var gymSection = GymSection.routines
    @State private var adding = false
    @State private var typing = false
    /// Pas des jours passés lus au moins une fois : ils servent à l'accueil et à « 7 jours ».
    @State private var pastRead = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch tab {
                case .today: HomeView(pastRead: pastRead)
                case .gym: SeancesView(path: $gymPath, section: $gymSection, openTargets: { settingsPath = [.targets]; tab = .settings }, openLink: { settingsPath = [.claude]; tab = .settings })
                case .week: AveragesView(pastRead: pastRead)
                case .settings: SettingsView(path: $settingsPath)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Cachée pendant la saisie et dans les pages des Réglages et des Séances, pour leur laisser la place
            if !typing { LiveBar() }
            if !typing && !inPage { bar }
        }
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $adding, onDismiss: { draft.clearLabel() }) { AddFoodView(draft: draft) }
        .fullScreenCover(isPresented: $live.isShown) { LiveView() }
        .alert("Routines modifiées des deux côtés", isPresented: $claude.asksConflict) {
            Button("Garder celles de l'iPhone") { Task { await claude.sync(.mine) } }
            Button("Prendre celles de Claude") { Task { await claude.sync(.theirs) } }
            Button("Plus tard", role: .cancel) {}
        } message: { Text(claude.state.conflicts.joined(separator: ", ")) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
        .onReceive(advice.$wantsOpen) { open in
            guard open else { return }
            advice.wantsOpen = false
            adding = false
            live.isShown = false
            gymPath = []
            gymSection = .analysis
            tab = .gym
        }
        .modifier(AutoFollower())
        .task(id: PastSteps(store.journal, gym)) {
            await PastSteps(store.journal, gym).read(steps)
            if !Task.isCancelled { pastRead = true }
        }
    }

    private var inPage: Bool { tab == .settings && !settingsPath.isEmpty || tab == .gym && !gymPath.isEmpty }

    private var bar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { t in
                    let on = t == tab
                    Button { tab = t } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.symbol).font(.system(size: 19, weight: .semibold)).frame(height: 23)
                            Text(t.label).font(.system(size: 12.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 2)
                        }
                        .foregroundStyle(on ? Theme.ink : Theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(on ? Theme.soft : .clear, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .topTrailing) { if t == .gym && advice.inbox.isNew { NewDot().padding(8) } }
                    .accessibilityLabel(t.label)
                    .accessibilityValue(t == .gym && advice.inbox.isNew ? "nouveau" : "")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(5)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            Button { adding = true } label: {
                Image(systemName: "plus").font(.system(size: 27, weight: .bold)).foregroundStyle(Theme.onAdd)
                    .frame(width: 66, height: 66)
                    .background(Theme.add, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ajouter un aliment")
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
    }
}

/// Ce qui oblige à relire les pas des jours passés. L'accueil et « 7 jours » lisent la même période.
struct PastSteps: Equatable {
    let days: [String]
    let sessions: [GymSession]
    let enabled: Bool

    @MainActor init(_ journal: Journal, _ gym: GymStore) {
        days = DateKey.before(journal.date, count: Activity.days)
        sessions = gym.past(before: journal.date, days: Activity.days) ?? []
        enabled = journal.settings.stepsEnabled
    }

    @MainActor func read(_ steps: StepsService) async {
        if enabled { await steps.readPast(days: days, sessions: sessions) }
    }
}
