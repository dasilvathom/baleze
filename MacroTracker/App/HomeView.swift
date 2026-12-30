import SwiftUI

/// Aujourd'hui : calories restantes, macros, bilan mangé et dépensé, journal.
struct HomeView: View {
    let pastRead: Bool
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var steps: StepsService
    @State private var completing = false

    private var journal: Journal { store.journal }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if store.saveFailed {
                    Text(store.isOpen ? "L'enregistrement a échoué. Vérifie l'espace libre sur l'iPhone." : "Ton journal n'a pas pu être ouvert. Rien n'est écrit par-dessus. Relance Balèze.").font(.footnote).foregroundStyle(Theme.bad)
                }
                ScreenHeader(title: title) { dayPicker }
                CaloriesPanel(eaten: journal.totals.kcal, target: journal.targets.kcal) { if journal.isAuto { autoDetail } }
                gauges
                BalanceCard(pastRead: pastRead)
                log
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .sheet(isPresented: $completing) { BodyForm(enablesSteps: !journal.settings.stepsEnabled) }
    }

    private var title: String {
        let d = DateKey.date(journal.date) ?? Date()
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "fr_FR"))).capitalizedFirst
    }

    private var dayPicker: some View {
        let settings = journal.settings, name = journal.isAuto ? "Auto" : settings.label(for: journal.day)
        return Menu {
            Picker("Type de jour", selection: Binding(get: { journal.isAuto ? nil : journal.day }, set: choose)) {
                Text("Auto").tag(DayType?.none)
                ForEach(settings.visibleDays) { Text(settings.label(for: $0)).tag(DayType?.some($0)) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(name).font(.callout.weight(.bold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Theme.card, in: Capsule())
        }
        .accessibilityLabel("Type de jour : \(name)")
    }

    private func choose(_ d: DayType?) {
        if let d { store.update { $0.setDay(d) }; return }
        store.update { $0.setAuto() }
        if !hasAll { completing = true }
    }

    // MARK: Auto

    /// Mesures et pas demandés par Auto.
    private var hasAll: Bool { journal.settings.stepsEnabled && AutoBody(journal.settings, today: journal.date) != nil }

    /// D'où vient l'objectif, ou ce qui manque pour le calculer.
    @ViewBuilder private var autoDetail: some View {
        if let d = journal.autoDay {
            let walk = d.walk.rounded(), sport = d.sport.rounded(), spent = d.spent.rounded(), share = Int(((AutoGoal.share(d.body.phase) - 1) * 100).rounded())
            let least = d.targets.kcal > (d.spent * AutoGoal.share(d.body.phase) / 5).rounded() * 5
            detail("Dépense prévue \(spent.whole) kcal, \(d.body.phase.label.lowercased())" + (least ? " au minimum" : share == 0 ? "" : " \(share < 0 ? "−" : "+")\(abs(share))\u{00A0}%"),
                   "Base \((spent - walk - sport).whole), pas \(walk.whole)" + (sport > 0 ? ", séance\(d.isPlanned ? " prévue" : "") \(sport.whole)" : ""))
        } else if !hasAll {
            VStack(alignment: .leading, spacing: 4) {
                detail("Il manque tes mesures ou tes pas", "En attendant : \(journal.settings.label(for: journal.day))")
                Button("Compléter") { completing = true }.font(.subheadline.weight(.bold)).foregroundStyle(.white).frame(minHeight: 44)
            }
        } else if case .unavailable = steps.state {
            detail("Les pas du jour ne sont pas lisibles", "En attendant : \(journal.settings.label(for: journal.day))")
        }
    }

    private func detail(_ first: String, _ second: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(first).font(.footnote.weight(.semibold))
            Text(second).font(.footnote)
        }
        .foregroundStyle(Theme.heroSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var gauges: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach([MacroKey.prot, .gluc, .lip, .fibr]) { k in
                MacroGauge(key: k, eaten: journal.totals[k], target: journal.targets[k])
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var log: some View {
        Card(spacing: 8) {
            let n = journal.foods.count
            HStack {
                CardTitle("Journal")
                Spacer()
                if n > 0 { Text("\(n) aliment\(n > 1 ? "s" : "")").font(.subheadline).foregroundStyle(Theme.secondary) }
            }
            if n == 0 { Note("Aucun aliment aujourd'hui. Touche + pour en ajouter un.") }
            ForEach(journal.foods) { f in
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.body.weight(.semibold))
                        MacroLine(macros: f.macros)
                    }
                    Spacer(minLength: 8)
                    Text(f.macros.kcal.shown).font(.figure(.title2)).accessibilityLabel("\(f.macros.kcal.shown) kcal")
                    Button { store.update { $0.remove(f.id) } } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Supprimer \(f.name)")
                }
                .padding(.trailing, -12)
            }
        }
    }
}

/// Calories restantes, et la flamme qui se remplit.
struct CaloriesPanel<Detail: View>: View {
    let eaten: Double
    let target: Double
    @ViewBuilder let detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            gauge
            detail
        }
        .padding(.horizontal, 24).padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private var gauge: some View {
        let over = eaten > target
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(over ? "En trop" : "Il reste").font(.headline)
                Text(abs(target - eaten).shown).font(.figure(size: 100)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.4)
                Text("\(eaten.shown) sur \(target.shown) kcal").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Theme.heroSecondary)
            Spacer(minLength: 12)
            FlameGauge(ratio: reached(eaten, target), height: 156)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Calories")
        .accessibilityValue("\(abs(target - eaten).shown) \(over ? "en trop" : "restantes"), \(eaten.shown) sur \(target.shown)")
    }
}
