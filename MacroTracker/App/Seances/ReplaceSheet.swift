import SwiftUI

/// Machine prise : quelques exercices proches, avec leur poids. Un geste remplace.
struct ReplaceSheet: View {
    let entry: ExerciseEntry
    @EnvironmentObject private var live: LiveStore
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var catalog: ExerciseCatalog
    @Environment(\.dismiss) private var dismiss
    /// Calculés une fois, pas à chaque seconde de repos.
    @State private var list: [Replacement]?
    @State private var searching = false

    private var finder: ReplacementFinder {
        ReplacementFinder(library: gym.library, lastTimes: gym.lastTimes, movement: { catalog.detail($0)?.movement })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let l = live.live {
                        Card(spacing: 8) {
                            CardTitle(gym.exercises[entry.exerciseID]?.name ?? "Exercice")
                            if let list {
                                if list.isEmpty { Note("Aucun exercice proche trouvé.") }
                                ForEach(list) { row($0, l) }
                            }
                            if catalog.all.isEmpty { CatalogState() }
                        }
                        if l.later(than: entry.id) != nil {
                            wide("Faire plus tard", "clock") {
                                live.change { $0.postpone(entry.id) }
                                dismiss()
                            }
                        }
                    }
                    wide("Chercher un autre exercice", "magnifyingglass") { searching = true }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Remplacer").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .foregroundStyle(Theme.ink)
        }
        .presentationDetents([.fraction(0.75), .large])
        .onAppear { if list == nil { find() } }
        .task {
            let before = catalog.details.count, known = catalog.details.values.contains { $0.movement != nil }
            await catalog.download()
            if catalog.details.count != before || !known { find() }
        }
        .sheet(isPresented: $searching) {
            ExercisePicker(title: "Remplacer l'exercice") { e in if let l = live.live { swap(finder.replacement(e, for: entry, in: l)) } }
        }
    }

    private func find() {
        guard let l = live.live else { return }
        list = finder.list(for: entry, in: l, among: gym.library.exercises + catalog.others(than: gym.library.exercises))
    }

    private func swap(_ r: Replacement) {
        gym.update { $0.adopt(r.exercise) }
        live.change { $0.swap(entry.id, for: r) }
        dismiss()
    }

    private func row(_ r: Replacement, _ l: LiveWorkout) -> some View {
        Button { swap(r) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.exercise.name).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        Text(plan(l) + (r.last.map { " · " + ago($0) } ?? "")).font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.leading)
                        if r.isTrial {
                            Text("à essayer").font(.footnote.weight(.bold)).foregroundStyle(Theme.text(.kcal)).lineLimit(1).fixedSize()
                                .padding(.horizontal, 8).padding(.vertical, 1).background(Theme.tint(.kcal), in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 8)
                if let kg = r.kg, kg > 0 { Text((r.isTrial ? "≈ " : "") + GymText.kg(kg)).font(.figure(.title3)).lineLimit(1).fixedSize() }
            }
            .frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    /// Séries qui restent et reps visées.
    private func plan(_ l: LiveWorkout) -> String {
        let left = entry.workingSets.filter { !l.done.contains($0.id) }
        let reps = left.first.flatMap { GymText.target(LoggedSet(reps: $0.reps, repMin: $0.repMin, repMax: $0.repMax)) }
        return reps.map { "\(max(left.count, 1)) × \($0)" } ?? "\(max(left.count, 1)) série\(left.count > 1 ? "s" : "")"
    }

    private func ago(_ date: Date) -> String {
        let days = max(Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: Date()).day ?? 0, 0)
        switch days {
        case 0: return "aujourd'hui"
        case 1: return "hier"
        case ..<60: return "il y a \(days) jours"
        default: return "il y a \(days / 30) mois"
        }
    }

    private func wide(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol) }.buttonStyle(WideButton(background: Theme.card, foreground: Theme.ink, height: 50))
    }
}
