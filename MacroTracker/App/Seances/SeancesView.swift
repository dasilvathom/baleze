import SwiftUI

/// Pages ouvertes depuis l'onglet Séances.
enum GymPage: Hashable {
    case routine(String)
    /// Un exercice d'une routine.
    case entry(routine: String, entry: UUID)
    case workout(String)
    case workouts
    case exercise(String)
    case catalog
    case charts
    case month
}

enum GymSection: String, CaseIterable { case routines = "Routines", history = "Historique", exercises = "Exercices", records = "Records", analysis = "Analyse" }

struct SeancesView: View {
    @Binding var path: [GymPage]
    @Binding var section: GymSection
    let openSettings: () -> Void
    let openTargets: () -> Void
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var catalog: ExerciseCatalog
    @EnvironmentObject private var advice: AdviceStore
    @State private var creating = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenHeader(title: "Séances") {
                        if section == .exercises {
                            RoundButton(symbol: "plus", label: "Créer un exercice", background: Theme.add, foreground: Theme.onAdd) { creating = true }
                        }
                    }
                    sections
                    switch section {
                    case .routines: RoutinesView(path: $path, openSettings: openSettings)
                    case .history: HistoryView(path: $path)
                    case .exercises: ExercisesView(path: $path)
                    case .records: RecordsView(path: $path)
                    case .analysis: AnalysisView()
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: GymPage.self) { page in
                GymDestination(page: page, path: $path, openTargets: openTargets)
            }
        }
        .sheet(isPresented: $creating) {
            ExerciseForm(exercise: nil) { path = [.exercise($0.id)] }
        }
        .task {
            gym.open()
            await catalog.download()
        }
        .task(id: Known(mine: gym.library.exercises.compactMap(\.repdbID), ready: !catalog.all.isEmpty)) { await catalog.prefetch(gym.library.exercises) }
    }

    private struct Known: Equatable { let mine: [String]; let ready: Bool }

    private var sections: some View {
        // Sur un petit iPhone ou en grand texte, les mots passent sur deux lignes plutôt que d'être coupés
        ViewThatFits(in: .horizontal) {
            choices(GymSection.allCases, .callout)
            choices(GymSection.allCases, .subheadline)
            choices(GymSection.allCases, .footnote)
            VStack(spacing: 4) {
                choices([.routines, .history, .exercises], .callout)
                choices([.records, .analysis], .callout)
            }
            VStack(spacing: 4) {
                choices([.routines, .history], .callout)
                choices([.exercises, .records], .callout)
                choices([.analysis], .callout)
            }
            VStack(spacing: 4) { ForEach(GymSection.allCases, id: \.self) { choices([$0], .callout) } }
        }
        .padding(4)
        .background(Theme.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func choices(_ list: [GymSection], _ font: Font) -> some View {
        HStack(spacing: 4) {
            ForEach(list, id: \.self) { s in
                let on = s == section
                Button { section = s } label: {
                    Text(s.rawValue).font(font.weight(.bold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, font == .footnote ? 1 : 4)
                        .foregroundStyle(on ? Theme.onAction : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Theme.action : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .topTrailing) { if s == .analysis && advice.inbox.isNew { NewDot().padding(5) } }
                .accessibilityValue(s == .analysis && advice.inbox.isNew ? "nouveau" : "")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

}

struct GymDestination: View {
    let page: GymPage
    @Binding var path: [GymPage]
    let openTargets: () -> Void

    var body: some View {
        content
            .background(Theme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .foregroundStyle(Theme.ink)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .routine(let id): RoutineView(id: id, path: $path, openTargets: openTargets)
        case .entry(let routine, let entry): RoutineEntryView(routineID: routine, entryID: entry, path: $path)
        case .workout(let id): WorkoutView(id: id, path: $path)
        case .workouts: AllWorkoutsView(path: $path)
        case .exercise(let id): ExerciseView(id: id, path: $path)
        case .catalog: CatalogView(path: $path)
        case .charts: ChartsView()
        case .month: MonthView()
        }
    }
}

// MARK: Blocs communs

/// Pastille « nouveau ».
struct NewDot: View {
    var body: some View { Circle().fill(Theme.add).frame(width: 9, height: 9).accessibilityHidden(true) }
}

/// Ligne qui ouvre une page : nom, détail dessous, valeur à droite.
struct GymRow<Trailing: View>: View {
    let name: String
    var detail = ""
    var chevron = true
    let open: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 8)
                trailing
                if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary) }
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Grand panneau foncé, avec trois chiffres en bas.
struct GymHero<Content: View>: View {
    let stats: [(String, String)]
    var open: (() -> Void)?
    var start: (() -> LiveWorkout)?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let open { Button(action: open) { top.contentShape(Rectangle()) }.buttonStyle(.plain) } else { top }
            if let start { StartButton(title: "Commencer", make: start) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22).padding(.vertical, 20)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 4) {
            content
            HStack(alignment: .top, spacing: 8) {
                ForEach(stats, id: \.0) { s in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(s.0).font(.subheadline).foregroundStyle(Theme.heroSecondary)
                        Text(s.1).font(.figure(.title))
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SupersetPill: View {
    var body: some View {
        Text("Superset").font(.footnote.weight(.bold)).lineLimit(1).fixedSize()
            .foregroundStyle(Theme.text(.prot))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Theme.tint(.prot), in: Capsule())
    }
}

/// « 193 kcal », le chiffre en grand.
struct KcalText: View {
    let kcal: Double?
    var body: some View {
        if let kcal {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(kcal.whole).font(.figure(.title2))
                Text("kcal").font(.footnote).foregroundStyle(Theme.secondary)
            }
            .lineLimit(1).fixedSize()
        }
    }
}

enum GymDate {
    static func text(_ date: Date, _ template: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }

    /// « 21 au 27 déc. », « 28 déc. au 3 janv. »
    static func week(_ i: DateInterval) -> String {
        let last = GymWeek.calendar.date(byAdding: .day, value: -1, to: i.end) ?? i.end
        let same = GymWeek.calendar.isDate(i.start, equalTo: last, toGranularity: .month)
        return "\(text(i.start, same ? "d" : "dMMM")) au \(text(last, "dMMM"))"
    }
}
