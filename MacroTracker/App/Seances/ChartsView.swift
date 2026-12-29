import Charts
import SwiftUI

/// Barres horizontales, une par muscle.
struct MuscleBars: View {
    let list: [(muscle: String, sets: Int)]

    var body: some View {
        let top = Double(list.first?.sets ?? 1)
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

/// Ligne « ‹ période › ».
struct PeriodBar: View {
    let title: String
    let previous: String
    let next: String
    let canGoBack: Bool
    let canGoOn: Bool
    let move: (Int) -> Void

    var body: some View {
        HStack {
            RoundButton(symbol: "chevron.left", label: previous) { move(-1) }.disabled(!canGoBack).opacity(canGoBack ? 1 : 0.35)
            Text(title).font(.body.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            RoundButton(symbol: "chevron.right", label: next) { move(1) }.disabled(!canGoOn).opacity(canGoOn ? 1 : 0.35)
        }
    }
}

extension GymStep {
    func title(_ i: DateInterval) -> String { self == .week ? GymDate.week(i) : GymDate.text(i.start, "MMMMyyyy").capitalizedFirst }
}

// MARK: Graphiques

/// Séances, durée, volume et séries, par semaine ou par mois.
struct ChartsView: View {
    @EnvironmentObject private var gym: GymStore
    @State private var step = GymStep.week
    @State private var chosen: Date?
    @State private var muscle: String?

    private static let count = 12

    var body: some View {
        let list = gym.library.buckets(step, count: Self.count)
        let index = list.firstIndex { $0.id == chosen } ?? list.count - 1, now = list[index]
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ChoiceBar(choices: GymStep.allCases.map { ($0, $0.rawValue) }, selected: step) { step = $0; chosen = nil }
                    .padding(6).background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                PeriodBar(title: step.title(now.interval), previous: step == .week ? "Semaine précédente" : "Mois précédent", next: step == .week ? "Semaine suivante" : "Mois suivant",
                          canGoBack: index > 0, canGoOn: index < list.count - 1) { chosen = list[index + $0].id }
                card("Séances", list, now, value: { Double($0.sessions) }, text: { "\(Int($0))" })
                card("Durée", list, now, value: { Double($0.minutes) }, text: { GymText.minutes(Int($0)) }, axis: { $0 / 60 }, unit: "h")
                card("Volume", list, now, value: \.volumeKg, text: GymText.volume, axis: { $0 / 1000 }, unit: "t")
                sets(list, now)
                muscles(now)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .navigationTitle("Graphiques")
    }

    private func card(_ title: String, _ list: [GymBucket], _ now: GymBucket, value: @escaping (GymBucket) -> Double, text: @escaping (Double) -> String,
                      axis: @escaping (Double) -> Double = { $0 }, unit: String = "") -> some View {
        Card(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                CardTitle(title)
                Spacer()
                Text(text(value(now))).font(.figure(.title2))
            }
            .accessibilityElement(children: .combine)
            bars(title, list, now, value: value, text: text, axis: axis, unit: unit)
        }
    }

    private func bars(_ title: String, _ list: [GymBucket], _ now: GymBucket, value: @escaping (GymBucket) -> Double, text: @escaping (Double) -> String,
                      axis: @escaping (Double) -> Double, unit: String) -> some View {
        let every = step == .week ? 3 : 2
        return Chart(list) { b in
            BarMark(x: .value("Période", key(b)), y: .value(title, axis(value(b))), width: .ratio(0.72))
                .cornerRadius(4)
                .foregroundStyle(b.id == now.id ? Theme.gym : Theme.walk.opacity(0.55))
                .accessibilityLabel(step.title(b.interval))
                .accessibilityValue(text(value(b)))
        }
        .chartXAxis {
            // Depuis la dernière, pour toujours nommer la période en cours
            AxisMarks { v in
                AxisValueLabel {
                    if let k = v.as(String.self), let i = list.firstIndex(where: { key($0) == k }), (list.count - 1 - i) % every == 0 {
                        Text(GymDate.text(list[i].interval.start, step == .week ? "dMMM" : "MMM")).font(.caption).foregroundStyle(Theme.secondary).fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.soft)
                AxisValueLabel {
                    if let n = v.as(Double.self) { Text(Format.value(n) + (unit.isEmpty ? "" : " \(unit)")).font(.caption).foregroundStyle(Theme.secondary) }
                }
            }
        }
        .chartYScale(domain: 0...max(list.map { axis(value($0)) }.max() ?? 0, 1) * 1.05)
        .chartOverlay { proxy in
            GeometryReader { g in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { p in
                        if let k: String = proxy.value(atX: p.x - g[proxy.plotAreaFrame].minX), let b = list.first(where: { key($0) == k }) { chosen = b.id }
                    }
            }
        }
        .frame(height: 130)
    }

    private func key(_ b: GymBucket) -> String { DateKey.from(b.interval.start) }

    // MARK: Muscles

    private func sets(_ list: [GymBucket], _ now: GymBucket) -> some View {
        let names = Muscle.choices.map(\.label).filter { n in list.contains { $0.byName.contains { $0.muscle == n } } }
        let count: (GymBucket) -> Double = { b in Double(muscle.map { m in b.byName.first { $0.muscle == m }?.sets ?? 0 } ?? b.sets) }
        return Card(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                CardTitle("Séries")
                Spacer()
                Text("\(Int(count(now)))").font(.figure(.title2))
            }
            .accessibilityElement(children: .combine)
            Menu {
                Picker("Muscle", selection: $muscle) {
                    Text("Tous les muscles").tag(String?.none)
                    ForEach(names, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(muscle ?? "Tous les muscles")
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold))
                }
                .font(.callout.weight(.bold)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(Theme.background, in: Capsule())
            }
            .accessibilityLabel("Muscle : \(muscle ?? "tous")")
            bars("Séries", list, now, value: count, text: { "\(Int($0))" }, axis: { $0 }, unit: "")
        }
    }

    private func muscles(_ b: GymBucket) -> some View {
        Card(spacing: 8) {
            CardTitle("Séries par muscle")
            Note(step.title(b.interval))
            BodyMap(sets: b.byName).padding(.vertical, 6)
            if b.byName.isEmpty { Note(step == .week ? "Aucune série cette semaine." : "Aucune série ce mois-ci.") }
            MuscleBars(list: b.byName)
        }
    }
}

// MARK: Bilan du mois

struct MonthView: View {
    @EnvironmentObject private var gym: GymStore
    @State private var offset = 0

    var body: some View {
        let r = gym.library.review(offset: offset), m = r.month
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PeriodBar(title: GymStep.month.title(m.interval), previous: "Mois précédent", next: "Mois suivant",
                          canGoBack: gym.library.workouts.last.map { $0.start < m.interval.start } ?? false, canGoOn: offset < 0) { offset += $0 }
                if m.sessions == 0 {
                    Card { Note(r.isRunning ? "Aucune séance ce mois-ci pour l'instant." : "Aucune séance ce mois-là.") }
                } else {
                    GymHero(stats: [("Durée", GymText.minutes(m.minutes)), ("Séries", "\(m.sets)"), ("Volume", GymText.volume(m.volumeKg))]) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(m.sessions)").font(.figure(size: 72))
                            Text(m.sessions > 1 ? "séances" : "séance").font(.title3).foregroundStyle(Theme.heroSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                compared(r)
                if !r.records.isEmpty { records(r.records) }
                if m.sessions > 0 {
                    Card(spacing: 8) {
                        CardTitle("Séries par muscle")
                        BodyMap(sets: m.byName).padding(.vertical, 6)
                        MuscleBars(list: m.byName)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .navigationTitle("Bilan du mois")
    }

    @ViewBuilder private func compared(_ r: MonthReview) -> some View {
        let a = r.before, b = r.month
        let last = GymWeek.calendar.date(byAdding: .day, value: -1, to: a.interval.end) ?? a.interval.end
        let title = r.isRunning ? "Du 1er au \(GymDate.text(last, "dMMMM"))" : GymDate.text(a.interval.start, "MMMMyyyy").capitalizedFirst
        if a.sessions > 0 || b.sessions > 0 {
            Card(spacing: 6) {
                CardTitle("Par rapport au mois d'avant")
                Note(title)
                if a.sessions == 0 { Note("Aucune séance, rien à comparer.") } else {
                    row("Séances", "\(a.sessions)", b.sessions - a.sessions) { "\($0)" }
                    row("Durée", GymText.minutes(a.minutes), b.minutes - a.minutes, GymText.minutes)
                    row("Séries", "\(a.sets)", b.sets - a.sets) { "\($0)" }
                    row("Volume", GymText.volume(a.volumeKg), Int((b.volumeKg - a.volumeKg).rounded())) { GymText.volume(Double($0)) }
                }
            }
        }
    }

    private func row(_ name: String, _ before: String, _ change: Int, _ text: (Int) -> String) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.body.weight(.semibold))
            Spacer()
            Text(before).font(.figure(.title3)).foregroundStyle(Theme.secondary)
            Text(change == 0 ? "pareil" : (change > 0 ? "+" : "−") + text(abs(change))).font(.figure(.title3)).frame(minWidth: 92, alignment: .trailing)
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }

    private func records(_ list: [MonthReview.MonthRecord]) -> some View {
        Card(spacing: 10) {
            CardTitle(list.count > 1 ? "\(list.count) records" : "1 record")
            ForEach(list) { r in
                HStack(spacing: 10) {
                    Image(systemName: "trophy.fill").foregroundStyle(Theme.good).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(gym.exercises[r.exerciseID]?.name ?? "Exercice").font(.body.weight(.semibold))
                        Text(r.record.label).font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: Fiche d'exercice

/// Courbe d'un exercice, une valeur par séance.
struct ExerciseChart: View {
    let exercise: Exercise
    @EnvironmentObject private var gym: GymStore
    @State private var metric: ExerciseMetric?
    @State private var months = 6
    @State private var touched: Date?

    var body: some View {
        let all = ExerciseMetric.list(exercise.tracking), m = metric.flatMap { all.contains($0) ? $0 : nil } ?? all[0]
        let since = months == 0 ? nil : GymWeek.calendar.date(byAdding: .month, value: -months, to: Date())
        let points = gym.library.points(exercise.id, m, since: since)
        let best = m.lowerIsBetter ? points.min { $0.value < $1.value } : points.reduce(nil as ChartPoint?) { b, p in b.map { p.value > $0.value ? p : $0 } ?? p }
        let shown = touched.flatMap { t in points.min { abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t)) } } ?? best
        Card(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                CardTitle(m.label)
                Spacer()
                Text("par séance").font(.subheadline).foregroundStyle(Theme.secondary)
            }
            if all.count > 1 { ChoiceBar(choices: all.map { ($0, $0.short) }, selected: m) { metric = $0; touched = nil } }
            if let shown {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(m.text(shown.value)).font(.figure(.title))
                    Text(GymDate.text(shown.date, "dMMMMyyyy")).font(.subheadline).foregroundStyle(Theme.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.7).accessibilityElement(children: .combine)
                chart(m, points, shown)
            } else {
                Note("Rien sur cette période.")
            }
            ChoiceBar(choices: [(3, "3 mois"), (6, "6 mois"), (12, "1 an"), (0, "Tout")], selected: months) { months = $0; touched = nil }
        }
    }

    private func chart(_ m: ExerciseMetric, _ points: [ChartPoint], _ shown: ChartPoint) -> some View {
        let low = points.map(\.value).min() ?? 0, high = points.map(\.value).max() ?? 1, room = max((high - low) * 0.15, high * 0.05, 0.5)
        return Chart {
            ForEach(points) { p in
                LineMark(x: .value("Jour", p.date), y: .value(m.label, p.value)).foregroundStyle(Theme.walk).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                    .accessibilityHidden(true)
                // Au-delà, les points se touchent et cachent la courbe
                if points.count <= 30 { PointMark(x: .value("Jour", p.date), y: .value(m.label, p.value)).foregroundStyle(Theme.walk).symbolSize(28).accessibilityHidden(true) }
            }
            PointMark(x: .value("Jour", shown.date), y: .value(m.label, shown.value)).foregroundStyle(Theme.add).symbolSize(110)
                .accessibilityLabel(GymDate.text(shown.date, "dMMMMyyyy")).accessibilityValue(m.text(shown.value))
        }
        .chartYScale(domain: max(low - room, 0)...(high + room))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisValueLabel {
                    if let d = v.as(Date.self) { Text(GymDate.text(d, spansMonths(points) ? "MMM" : "dMMM")).font(.caption).foregroundStyle(Theme.secondary).fixedSize() }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.soft)
                AxisValueLabel { if let n = v.as(Double.self) { Text(m.text(n)).font(.caption).foregroundStyle(Theme.secondary) } }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { g in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { p in touched = proxy.value(atX: p.x - g[proxy.plotAreaFrame].minX) }
                    // Glissement horizontal seulement : la page doit encore défiler
                    .gesture(DragGesture(minimumDistance: 12).onChanged { d in
                        if abs(d.translation.width) > abs(d.translation.height) { touched = proxy.value(atX: d.location.x - g[proxy.plotAreaFrame].minX) }
                    })
            }
        }
        .frame(height: 170)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Courbe, \(points.count) séance\(points.count > 1 ? "s" : "")")
    }

    private func spansMonths(_ p: [ChartPoint]) -> Bool { (p.last?.date.timeIntervalSince(p.first?.date ?? Date()) ?? 0) > 80 * 86400 }
}

/// Records de toujours, puis poids le plus lourd par nombre de reps.
struct ExerciseRecords: View {
    let exercise: Exercise
    @EnvironmentObject private var gym: GymStore
    @State private var whole = false

    var body: some View {
        let list = gym.library.records(exercise.id, exercise.tracking)
        let reps = [.weightReps, .weighted].contains(exercise.tracking) ? gym.library.repRecords(exercise.id) : []
        if !list.isEmpty {
            Card(spacing: 8) {
                CardTitle("Records")
                ForEach(list) { row($0.metric.label, $0.metric.text($0.value), $0.date) }
            }
        }
        if !reps.isEmpty {
            Card(spacing: 8) {
                CardTitle("Records par reps")
                ForEach(reps.prefix(whole ? reps.count : 5)) { row("\($0.reps) rep\($0.reps > 1 ? "s" : "")", GymText.kg($0.kg), $0.date) }
                if reps.count > 5 { Button(whole ? "Réduire" : "Voir les \(reps.count)") { whole.toggle() }.buttonStyle(.wideSoft) }
            }
        }
    }

    private func row(_ name: String, _ value: String, _ date: Date) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.body.weight(.semibold))
                Text(GymDate.text(date, "dMMMMyyyy")).font(.subheadline).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Text(value).font(.figure(.title2)).lineLimit(1).fixedSize()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
