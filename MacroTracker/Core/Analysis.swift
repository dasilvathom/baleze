import Foundation

/// Un constat ou un conseil : un titre court, puis les chiffres.
struct AnalysisPoint: Equatable, Identifiable {
    enum State: String { case good = "bien", watch = "attention", info = "info" }
    let title: String
    let text: String
    var state = State.info
    var id: String { title }
}

/// Alimentation, poids et séances : où il en est, et quoi faire. Des règles fixes, calculées sur l'iPhone.
/// Aujourd'hui n'est jamais jugé : la journée n'est pas finie. Rien n'est changé dans les objectifs ni les routines.
struct Analysis: Equatable {
    static let maxPoints = 5
    /// Au-dessus de l'objectif d'autant : jour à part, qui fausserait la moyenne.
    static let highDay = 300.0
    static let onTarget = 100.0
    static let kcalPerKg = 7700.0
    /// En sèche, jours d'aliments notés avant de conseiller moins de calories.
    static let enoughDays = 21
    /// Hausse des calories mangées qui fait remonter le poids d'abord par l'eau.
    static let clearRise = 150.0
    /// Repère de séries par semaine et par muscle principal pour progresser au maximum.
    static let fullVolume = 12...20
    static let bigMuscles = ["Pecs", "Dos", "Épaules", "Quadriceps", "Ischios", "Fessiers", "Biceps", "Triceps"]

    /// Part du poids à perdre ou à prendre par semaine.
    static func range(_ p: Phase) -> ClosedRange<Double> {
        switch p {
        case .cut: return 0.005...0.01
        case .maintain: return 0...0.0025
        case .bulk: return 0.0025...0.005
        }
    }

    let now: [AnalysisPoint]
    let short: [AnalysisPoint]
    let medium: [AnalysisPoint]

    init(journal: Journal, walk: [String: Int], sessions: [GymSession]?, weighIns: [WeighIn], library: GymLibrary, followUp: FollowUp = FollowUp(), date: Date) {
        var b = AnalysisBuilder(journal: journal, walk: walk, sessions: sessions, weights: WeightPace.daily(weighIns), library: library, followUp: followUp, date: date)
        b.food()
        b.weight()
        b.training()
        /// Le plus important d'abord ; à égalité, l'ordre d'écriture.
        func top(_ l: [(rank: Int, point: AnalysisPoint)]) -> [AnalysisPoint] {
            l.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.prefix(Self.maxPoints).map(\.element.point)
        }
        now = top(b.now)
        short = top(b.short)
        medium = top(b.medium)
    }
}

/// Sens d'un exercice sur huit semaines.
enum ExerciseTrend: Equatable { case up, flat, down }

private struct AnalysisBuilder {
    let journal: Journal
    let walk: [String: Int]
    let sessions: [GymSession]?
    let weights: [String: Double]
    let library: GymLibrary
    let followUp: FollowUp
    let date: Date

    var now: [(rank: Int, point: AnalysisPoint)] = []
    var short: [(rank: Int, point: AnalysisPoint)] = []
    var medium: [(rank: Int, point: AnalysisPoint)] = []
    /// Moyenne mangée moins objectif, hors jours à part. nil avec moins de 3 jours notés.
    private var gap: Double?
    private var target = 0.0

    init(journal: Journal, walk: [String: Int], sessions: [GymSession]?, weights: [String: Double], library: GymLibrary, followUp: FollowUp, date: Date) {
        self.journal = journal; self.walk = walk; self.sessions = sessions; self.weights = weights; self.library = library; self.followUp = followUp; self.date = date
    }

    private var settings: AppSettings { journal.settings }
    private var isCut: Bool { settings.phase == .cut }

    /// Sèche où le poids ne baisse pas, mais où c'est trop tôt pour conclure : peu de jours notés, ou calories remontées depuis peu.
    private var isSettling: Bool {
        guard isCut, let pace = WeightPace(weights, days: 28, until: journal.date) ?? WeightPace(weights, days: 14, until: journal.date),
              -pace.perWeek < Analysis.range(.cut).lowerBound * pace.average else { return false }
        return eaten.count < Analysis.enoughDays || hasRisen
    }

    /// Jours en équilibre. nil : depuis plus longtemps qu'on ne le sait.
    private var steadyDays: Int? {
        guard let since = settings.phaseSince, let a = DateKey.date(since).map(GymWeek.calendar.startOfDay) else { return nil }
        return GymWeek.calendar.dateComponents([.day], from: a, to: GymWeek.calendar.startOfDay(for: date)).day
    }

    /// Calories de chaque jour noté, hors jours exclus.
    private var eaten: [String: Double] {
        var eaten = followUp.jours.compactMapValues { $0.exclu == true ? nil : $0.mange?.kcal }
        for k in journal.pastDays { eaten[k] = journal.history[k].flatMap { $0.excluded ? nil : $0.totals.kcal } }
        return eaten
    }

    /// Calories nettement remontées depuis une semaine.
    private var hasRisen: Bool {
        let eaten = eaten, week = DateKey.adding(-7, to: journal.date), start = DateKey.adding(-28, to: journal.date)
        let recent = eaten.filter { $0.key >= week }.map(\.value), before = eaten.filter { $0.key >= start && $0.key < week }.map(\.value)
        guard !recent.isEmpty, !before.isEmpty else { return false }
        return recent.reduce(0, +) / Double(recent.count) - before.reduce(0, +) / Double(before.count) >= Analysis.clearRise
    }

    /// Dépense d'une journée habituelle.
    private var usualSpent: Double? {
        guard settings.stepsEnabled, let a = Activity(before: journal.date, walk: walk, sessions: sessions, weightKg: settings.weightKg, heightCm: settings.heightCm) else { return nil }
        return DailyEnergy(weightKg: settings.weightKg, heightCm: settings.heightCm, birthYear: settings.birthYear, sex: settings.sex, today: journal.date, activity: a)?.total
    }

    // MARK: Alimentation

    mutating func food() {
        let days = journal.pastDays.filter { journal.history[$0]?.excluded != true }.sorted()
        let all = days.compactMap { journal.history[$0] }
        guard all.count >= 3 else {
            now.append((0, AnalysisPoint(title: "Alimentation", text: all.isEmpty ? "Aucun jour terminé noté sur les 7 derniers." : "\(all.count) jour\(all.count > 1 ? "s notés" : " noté") sur 7 : trop peu pour conclure.")))
            short.append((1, AnalysisPoint(title: "Note tes repas au moins 3 jours", text: "Sans eux, impossible de juger tes calories et tes protéines.")))
            return
        }
        func mean(_ l: [DayRecord], _ v: (DayRecord) -> Double) -> Double { l.reduce(0) { $0 + v($1) } / Double(l.count) }
        let high = days.filter { journal.history[$0].map { $0.totals.kcal - $0.targets.kcal >= Analysis.highDay } ?? false }
        let usual = days.filter { !high.contains($0) }.compactMap { journal.history[$0] }
        // Une majorité de jours au-dessus n'est plus une exception
        let apart = !high.isEmpty && usual.count >= 3
        let base = apart ? usual : all
        let eaten = mean(base) { $0.totals.kcal }
        target = mean(base) { $0.targets.kcal }
        let gap = eaten - target
        self.gap = gap

        var text = "\(Say.whole(eaten)) kcal par jour pour un objectif de \(Say.whole(target))"
        if apart { text += ", hors \(Say.days(high))" }
        text += "."
        let balances = days.compactMap { k in journal.spent(on: k, walk: walk, sessions: sessions).flatMap { s in journal.history[k].map { $0.totals.kcal - s } } }
        /// Calories remontées, mais encore sous la dépense : rien à corriger.
        var isLight = false
        if balances.count >= 3 {
            let b = balances.reduce(0, +) / Double(balances.count)
            isLight = isSettling && b <= 0
            text += " \(b > 0 ? "Surplus" : "Déficit") moyen de \(Say.whole(abs(b))) kcal, sur \(balances.count) jours."
        } else {
            text += " Dépense inconnue sur trop de jours pour donner un déficit."
        }
        now.append((0, AnalysisPoint(title: "Calories", text: text, state: isLight || abs(gap) <= Analysis.onTarget && !apart ? .good : .watch)))

        if apart && !isLight {
            let more = high.compactMap { journal.history[$0] }.reduce(0) { $0 + $1.totals.kcal - $1.targets.kcal }
            short.append((abs(gap) <= Analysis.onTarget ? 0 : 1, AnalysisPoint(title: "Reprends tes journées habituelles", text: "\(Say.days(high).capitalizedStart) : \(Say.whole(more)) kcal de plus que l'objectif en tout. Pas besoin de compenser.")))
        }
        if gap > Analysis.onTarget && !isLight {
            var t = "Il y a \(Say.whole(gap)) kcal de trop par jour."
            let parts: [(MacroKey, Double)] = [(.gluc, 4), (.lip, 9), (.prot, 4)]
            if let most = parts.map({ p in (p.0, mean(base) { $0.totals[p.0] - $0.targets[p.0] }, p.1) }).max(by: { $0.1 * $0.2 < $1.1 * $1.2 }), most.1 * most.2 > 50 {
                t += " L'écart vient surtout des \(most.0.name.lowercased()) : \(Say.whole(most.1)) g de plus par jour."
            }
            short.append((0, AnalysisPoint(title: "Reviens vers \(Say.whole(target)) kcal par jour", text: t, state: .watch)))
        } else if gap < -Analysis.highDay || (!isCut && gap < -Analysis.onTarget) {
            short.append((0, AnalysisPoint(title: "Mange jusqu'à ton objectif", text: "Il manque \(Say.whole(-gap)) kcal par jour en moyenne.", state: .watch)))
        }

        let prot = mean(base) { $0.totals.prot }, protTarget = mean(base) { $0.targets.prot }
        var p = "\(Say.whole(prot)) g par jour pour un objectif de \(Say.whole(protTarget)) g"
        if let kg = settings.weightKg, kg > 0 {
            p += ", soit \(Format.value(prot / kg)) g par kg."
            if isCut { p += " Repère en sèche : environ 2,2." }
        } else { p += "." }
        let enough = prot >= protTarget * 0.9
        now.append((2, AnalysisPoint(title: "Protéines", text: p, state: enough ? .good : .watch)))
        if !enough { short.append((2, AnalysisPoint(title: "Ajoute \(Say.whole(protTarget - prot)) g de protéines par jour", text: "C'est ce qui manque pour atteindre ton objectif de \(Say.whole(protTarget)) g."))) }

        let fibr = mean(base) { $0.totals.fibr }, fibrTarget = mean(base) { $0.targets.fibr }
        if fibrTarget > 0, fibr < fibrTarget * 0.8 {
            short.append((6, AnalysisPoint(title: "Ajoute \(Say.whole(fibrTarget - fibr)) g de fibres par jour", text: "\(Say.whole(fibr)) g en moyenne pour un objectif de \(Say.whole(fibrTarget)) g.")))
        }
        let lost = days.filter { k in
            guard !journal.isAuto, !journal.isAuto(on: k), let d = journal.history[k]?.day, let pair = settings.pairs.first(where: { $0.gym == d }), settings.isVisible(pair.rest) else { return false }
            return !library.workouts.contains { DateKey.from($0.start) == k }
        }
        if !isLight, !lost.isEmpty, !library.workouts.isEmpty, let d = journal.history[lost[0]]?.day, let pair = settings.pairs.first(where: { $0.gym == d }) {
            short.append((5, AnalysisPoint(title: "Les jours sans séance, prends « \(settings.label(for: pair.rest)) »", text: "\(Say.days(lost).capitalizedStart) : objectif de séance, mais aucune séance notée.")))
        }
    }

    // MARK: Poids

    mutating func weight() {
        let today = journal.date, count = WeightPace.count(weights, days: 14, until: today)
        let two = WeightPace(weights, days: 14, until: today), four = WeightPace(weights, days: 28, until: today)
        let goal = Analysis.range(settings.phase), sign = isCut ? -1.0 : 1.0
        guard count >= 4, let pace = four ?? two else {
            now.append((1, AnalysisPoint(title: "Poids", text: "\(count == 0 ? "Aucun jour pesé" : "\(count) jour\(count > 1 ? "s" : "") pesé\(count > 1 ? "s" : "")") sur 14 : trop peu pour donner une tendance.")))
            short.append((3, AnalysisPoint(title: "Pèse-toi 3 ou 4 matins cette semaine", text: "Il faut au moins 4 jours pesés sur 14 pour savoir si tes calories sont bien réglées.")))
            return
        }
        guard settings.phase != .maintain else { return steady(two ?? pace) }
        let low = goal.lowerBound * pace.average, high = goal.upperBound * pace.average
        // Vers le but : positif si le poids va dans le sens voulu
        let toward = pace.perWeek * sign
        let aim = "\(Format.value(low)) à \(Format.value(high)) kg par semaine"
        var text = [(two, 14), (four, 28)].compactMap { p, n in p.map { "\(Say.signed($0.perWeek)) kg par semaine sur \(n) jours" } }.joined(separator: ", ") + "."
        let state: AnalysisPoint.State
        let settling = isSettling
        if settling {
            text += " Le poids ne baisse pas en ce moment. Quand on remange plus, il remonte d'abord avec l'eau."
            state = .info
        } else if toward < low {
            text += isCut ? " Repère en sèche : perdre \(aim)." : " Repère en prise de masse : prendre \(aim)."
            state = .watch
        } else if toward > high {
            text += isCut ? " C'est rapide : le repère est de \(aim)." : " C'est rapide : le repère est de \(aim)."
            state = .watch
        } else {
            text += " C'est le bon rythme."
            state = .good
        }
        now.append((1, AnalysisPoint(title: "Poids", text: text, state: state)))

        // Poids déjà bas pour la taille : aucun conseil pour en perdre
        if isCut, let cm = settings.heightCm, cm > 0, pace.average / pow(cm / 100, 2) < 20 {
            medium.append((0, AnalysisPoint(title: "Passe en Équilibre", text: "Ton poids est déjà bas pour ta taille.", state: .watch)))
            return
        }
        let later = pace.average + pace.perWeek * 4
        let projection = "À ce rythme : environ \(Format.value(later)) kg dans 4 semaines."
        if state == .good {
            medium.append((0, AnalysisPoint(title: journal.isAuto ? "Garde l'objectif Auto" : "Garde le même objectif de calories", text: projection, state: .good)))
            return
        }
        if settling {
            medium.append((0, AnalysisPoint(title: "Garde tes calories encore 2 à 3 semaines", text: "C'est trop tôt pour les baisser : attends que ton poids se pose. \(projection)")))
            if let s = usualSpent {
                medium.append((1, AnalysisPoint(title: "Prépare la prise de masse", text: "D'abord 1 à 2 semaines en Équilibre, autour de \(Say.whole((s / 50).rounded() * 50)) kcal. Ensuite, \(bulk(s, pace.average))")))
            }
            return
        }
        guard let gap else {
            medium.append((0, AnalysisPoint(title: isCut ? "Vise \(aim) de moins" : "Vise \(aim) de plus", text: projection)))
            return
        }
        let offTarget = toward < low ? gap * sign * -1 > Analysis.onTarget : gap * sign > Analysis.onTarget
        guard !offTarget, four != nil else {
            medium.append((0, AnalysisPoint(title: isCut ? "Vise \(aim) de moins" : "Vise \(aim) de plus", text: "Tiens d'abord ton objectif deux semaines, puis regarde ton poids. \(projection)")))
            return
        }
        let middle = (low + high) / 2
        let change = min(max(((abs(middle - toward) * Analysis.kcalPerKg / 7) / 50).rounded() * 50, 100), 300)
        // Moins de calories : trop lent en sèche, ou trop rapide en prise de masse
        if (toward < low) == isCut {
            let new = target - change
            let basal = DailyEnergy.basal(weightKg: settings.weightKg, heightCm: settings.heightCm, birthYear: settings.birthYear, sex: settings.sex, today: today)
            if journal.isAuto, let basal, new >= basal {
                medium.append((0, AnalysisPoint(title: "Remplace Auto par un objectif d'environ \(Say.whole(new)) kcal", text: "Auto surestime sans doute ta dépense. À faire si ton poids ne bouge pas plus d'ici deux semaines. \(projection)", state: .watch)))
            } else if let basal, new >= basal {
                medium.append((0, AnalysisPoint(title: "Baisse ton objectif d'environ \(Say.whole(change)) kcal", text: "Soit \(Say.whole(new)) par jour, si ton poids ne bouge pas plus d'ici deux semaines. \(projection)", state: .watch)))
            } else {
                medium.append((0, AnalysisPoint(title: "Marche un peu plus chaque jour", text: "Ton objectif est déjà assez bas : ne le baisse pas plus. \(projection)")))
            }
        } else if journal.isAuto {
            medium.append((0, AnalysisPoint(title: "Remplace Auto par un objectif d'environ \(Say.whole(target + change)) kcal", text: "Auto sous-estime sans doute ta dépense. \(projection)", state: .watch)))
        } else {
            medium.append((0, AnalysisPoint(title: "Monte ton objectif d'environ \(Say.whole(change)) kcal", text: "Soit \(Say.whole(target + change)) par jour. \(projection)", state: .watch)))
        }
    }

    /// « vise environ 2 750 kcal, pour prendre 0,2 à 0,4 kg par semaine. »
    private func bulk(_ spent: Double, _ kg: Double) -> String {
        let r = Analysis.range(.bulk)
        return "vise environ \(Say.whole((spent * AutoGoal.share(.bulk) / 50).rounded() * 50)) kcal, pour prendre \(Format.value(r.lowerBound * kg)) à \(Format.value(r.upperBound * kg)) kg par semaine."
    }

    /// Équilibre : le but est un poids stable. Les deux dernières semaines comptent, celles d'avant étaient peut-être en sèche.
    private mutating func steady(_ pace: WeightPace) {
        let band = Analysis.range(.maintain).upperBound * pace.average, days = steadyDays ?? .max
        let text = "\(Say.signed(pace.perWeek)) kg par semaine sur 14 jours."
        let keep = journal.isAuto ? "Garde l'objectif Auto" : "Garde le même objectif de calories"
        guard abs(pace.perWeek) > band else {
            now.append((1, AnalysisPoint(title: "Poids", text: text + " Il est stable.", state: .good)))
            if days >= 14 {
                medium.append((0, AnalysisPoint(title: "Passe en Prise de masse", text: "Ton poids est stable depuis deux semaines." + (usualSpent.map { " En prise de masse, \(bulk($0, pace.average))" } ?? ""), state: .good)))
            } else {
                medium.append((0, AnalysisPoint(title: keep, text: "Encore \(14 - days) jour\(14 - days > 1 ? "s" : "") pour confirmer que ton poids est stable.", state: .good)))
            }
            return
        }
        // L'eau bouge avant le reste
        guard days >= 7, !hasRisen else {
            now.append((1, AnalysisPoint(title: "Poids", text: text + " Trop tôt pour conclure : l'eau bouge en premier.")))
            medium.append((0, AnalysisPoint(title: "Garde tes calories encore une semaine", text: "Regarde ensuite si ton poids se pose.")))
            return
        }
        let up = pace.perWeek > 0
        now.append((1, AnalysisPoint(title: "Poids", text: text + " Repère en équilibre : \(Format.value(band, digits: 2)) kg au plus, dans un sens ou dans l'autre.", state: .watch)))
        guard let gap, up ? gap <= Analysis.onTarget : gap >= -Analysis.onTarget else {
            medium.append((0, AnalysisPoint(title: keep, text: "Tiens-le d'abord deux semaines, puis regarde ton poids.")))
            return
        }
        let change = min(max((abs(pace.perWeek) * Analysis.kcalPerKg / 7 / 50).rounded() * 50, 100), 150), new = target + (up ? -change : change)
        let basal = DailyEnergy.basal(weightKg: settings.weightKg, heightCm: settings.heightCm, birthYear: settings.birthYear, sex: settings.sex, today: journal.date)
        let isLight = settings.heightCm.map { $0 > 0 && pace.average / pow($0 / 100, 2) < 20 } ?? false
        if up, isLight {
            medium.append((0, AnalysisPoint(title: keep, text: "Ton poids est bas pour ta taille : en reprendre un peu est normal.")))
        } else if up, basal.map({ new < $0 }) ?? true {
            medium.append((0, AnalysisPoint(title: "Marche un peu plus chaque jour", text: "Ton objectif est déjà assez bas : ne le baisse pas plus.")))
        } else if journal.isAuto {
            medium.append((0, AnalysisPoint(title: "Remplace Auto par un objectif d'environ \(Say.whole(new)) kcal", text: "Auto \(up ? "surestime" : "sous-estime") sans doute ta dépense.", state: .watch)))
        } else {
            medium.append((0, AnalysisPoint(title: "\(up ? "Baisse" : "Monte") ton objectif d'environ \(Say.whole(change)) kcal", text: "Soit \(Say.whole(new)) par jour, pour garder un poids stable.", state: .watch)))
        }
    }

    // MARK: Séances

    mutating func training() {
        let c = GymWeek.calendar, today = c.startOfDay(for: date)
        let start = c.date(byAdding: .day, value: -28, to: today) ?? today
        let recent = library.workouts.filter { $0.start >= start && $0.start < today }
        let planned = Set(library.routines.flatMap(\.days))

        for d in planned.sorted() {
            let same = library.orderedRoutines.filter { $0.days.contains(d) }
            guard same.count > 1 else { continue }
            let others = planned.filter { d2 in d2 != d && library.routines.filter { $0.days.contains(d2) }.count > 1 }.sorted()
            var text = "\(GymTitle.days[d - 1].capitalizedStart) : \(Say.list(same.map(\.name)))."
            if !others.isEmpty { text += " Pareil \(Say.list(others.map { GymTitle.days[$0 - 1] }))." }
            short.append((4, AnalysisPoint(title: "Garde une seule routine par jour", text: text + " Retire le jour de celles que tu ne fais plus.")))
            break
        }
        guard !recent.isEmpty else {
            now.append((3, AnalysisPoint(title: "Séances", text: "Aucune séance notée sur 4 semaines.")))
            short.append((3, AnalysisPoint(title: "Fais une première séance", text: planned.isEmpty ? "Une seule suffit pour relancer le suivi." : "Jours prévus : \(Say.list(planned.sorted().map { GymTitle.days[$0 - 1] })).")))
            return
        }
        let days = Set(recent.map { DateKey.from($0.start) }).count, perWeek = Double(days) / 4
        let regular = planned.isEmpty || perWeek >= Double(planned.count) - 0.5
        now.append((3, AnalysisPoint(title: "Séances", text: "\(Format.value(perWeek)) jour\(perWeek >= 2 ? "s" : "") par semaine sur 4 semaines" + (planned.isEmpty ? "." : ", pour \(planned.count) prévu\(planned.count > 1 ? "s" : "")."), state: regular ? .good : .watch)))
        if !regular { medium.append((1, AnalysisPoint(title: "Reviens à \(planned.count) séance\(planned.count > 1 ? "s" : "") par semaine", text: "Si c'est trop, prévois un jour de moins : un rythme tenu compte plus qu'un rythme prévu."))) }

        progress()
        raise()
        record()

        let sets = Dictionary(library.bucket(DateInterval(start: start, end: today)).byName.map { ($0.muscle, Double($0.sets) / 4) }, uniquingKeysWith: +)
        let least = Analysis.bigMuscles.map { ($0, sets[$0] ?? 0) }.filter { $0.1 < Double(Analysis.fullVolume.lowerBound) / 2 }.sorted { $0.1 < $1.1 }.prefix(3)
        if !least.isEmpty {
            medium.append((3, AnalysisPoint(title: "Ajoute des séries : \(Say.list(least.map { $0.0.lowercased() }))",
                text: "\(Say.list(least.map { Format.value($0.1) })) par semaine en ce moment, comme muscle principal. Repère pour progresser au maximum : \(Analysis.fullVolume.lowerBound) à \(Analysis.fullVolume.upperBound)." + (isCut ? " En sèche, moins suffit pour garder ton muscle." : ""))))
        }
    }

    private mutating func progress() {
        let all = library.trends(now: date, bodyKg: settings.weightKg)
        guard !all.isEmpty else {
            now.append((4, AnalysisPoint(title: "Progression", text: "Trop peu de séances du même exercice pour comparer.")))
            return
        }
        func names(_ t: ExerciseTrend) -> [String] { all.filter { $0.trend == t }.map(\.exercise.name) }
        let up = names(.up), flat = names(.flat), down = names(.down)
        let parts = [(up, "en hausse"), (flat, flat.count > 1 ? "stables" : "stable"), (down, "en baisse")].filter { !$0.0.isEmpty }.map { "\($0.0.count) \($0.1)" }
        let good = up.count >= down.count && (settings.phase != .bulk || up.count >= flat.count)
        now.append((4, AnalysisPoint(title: "Progression", text: "Sur \(all.count) exercice\(all.count > 1 ? "s" : "") suivi\(all.count > 1 ? "s" : "") : \(Say.list(parts)).", state: good ? .good : .watch)))
        if !down.isEmpty {
            medium.append((2, AnalysisPoint(title: "Stabilise ce qui baisse", text: "\(Say.some(down)). Garde le même poids et retrouve d'abord tes reps d'avant.", state: .watch)))
        }
        if !flat.isEmpty {
            medium.append((4, AnalysisPoint(title: "Relance ce qui stagne", text: "\(Say.some(flat)) : 3 séances sans hausse." + (isCut ? " En sèche, garder tes charges est déjà bien." : " Ajoute une rep par série avant de monter le poids."))))
        }
    }

    /// Même règle que le conseil de poids de fin de séance, d'après la dernière fois de chaque exercice prévu.
    private mutating func raise() {
        guard library.settings.suggestsWeight else { return }
        let list = library.raises().map { r in "\(r.exercise.name) \(GymText.number(r.from)) → \(GymText.kg(r.to))\(r.exercise.tracking == .assisted ? " d'aide" : "")" }
        guard !list.isEmpty else { return }
        short.append((3, AnalysisPoint(title: list.count > 1 ? "Change la charge de \(list.count) exercices" : "Change la charge d'un exercice", text: "\(Say.some(list)). Haut de la fourchette atteint partout la dernière fois.", state: .good)))
    }

    private mutating func record() {
        let last = library.lastTimes, limit = GymWeek.calendar.date(byAdding: .day, value: -28, to: date) ?? date
        let near = library.allRecords().compactMap { b -> (name: String, kg: Double, best: Double)? in
            guard b.exercise.tracking == .weightReps, b.main.metric == .weight, let t = last[b.id], t.date >= limit,
                  let kg = ExerciseMetric.weight.value(t.entry.workingSets), kg < b.main.value, b.main.value - kg <= WeightAdvice.step(b.exercise) else { return nil }
            return (b.exercise.name, kg, b.main.value)
        }
        guard !near.isEmpty else { return }
        medium.append((5, AnalysisPoint(title: near.count > 1 ? "\(near.count) records sont proches" : "Un record est proche", text: "\(Say.some(near.map { "\($0.name) : \(GymText.kg($0.kg)), record \(GymText.kg($0.best))" }, separator: " ; ")).")))
    }
}

extension GymLibrary {
    struct Trend: Equatable { let exercise: Exercise; let trend: ExerciseTrend }

    /// Exercices faits au moins trois fois en huit semaines, dont une dans les quatre dernières.
    /// Les trois dernières fois sont comparées au mieux d'avant ; avec trois fois en tout, les deux dernières à la première.
    func trends(now: Date, bodyKg: Double?) -> [Trend] {
        let c = GymWeek.calendar, since = c.date(byAdding: .day, value: -56, to: now) ?? now, active = c.date(byAdding: .day, value: -28, to: now) ?? now
        var scores: [String: [Double]] = [:], last: [String: Date] = [:]
        let known = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for w in workouts.reversed() where w.start >= since && w.start <= now {
            for (id, entries) in Dictionary(grouping: w.entries, by: \.exerciseID) {
                guard let e = known[id], let s = entries.flatMap(\.workingSets).compactMap({ Self.score($0, e.tracking, bodyKg ?? 75) }).max() else { continue }
                scores[id, default: []].append(s)
                last[id] = w.start
            }
        }
        return exercises.compactMap { e in
            guard let s = scores[e.id], s.count >= 3, let d = last[e.id], d >= active else { return nil }
            let n = s.count == 3 ? 2 : 3
            guard let new = s.suffix(n).max(), let old = s.dropLast(n).max() else { return nil }
            return Trend(exercise: e, trend: new > old * 1.005 ? .up : new < old * 0.95 ? .down : .flat)
        }
    }

    /// Poids et reps réunis : une rep de plus au même poids est un progrès. Le cardio n'est pas suivi.
    private static func score(_ s: LoggedSet, _ t: Tracking, _ body: Double) -> Double? {
        let reps = 1 + min(s.reps ?? 0, 100) / 30
        switch t {
        case .weightReps: return (s.weightKg ?? 0) > 0 && (s.reps ?? 0) > 0 ? s.weightKg! * reps : nil
        case .weighted: return (s.reps ?? 0) > 0 ? (body + (s.weightKg ?? 0)) * reps : nil
        case .assisted: return (s.reps ?? 0) > 0 ? max(body - (s.weightKg ?? 0), 1) * reps : nil
        case .reps: return s.reps.flatMap { $0 > 0 ? $0 : nil }
        case .duration: return s.seconds.flatMap { $0 > 0 ? $0 : nil }
        case .weightDuration, .distanceDuration, .weightDistance: return nil
        }
    }

    struct Raise: Equatable { let exercise: Exercise; let from: Double; let to: Double }

    /// Exercices des routines prévues, prêts pour la charge suivante.
    func raises() -> [Raise] {
        let known = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), last = lastTimes
        var seen: Set<String> = []
        return orderedRoutines.filter { !$0.days.isEmpty }.flatMap(\.entries).compactMap { p in
            guard let x = known[p.exerciseID], [.weightReps, .weighted, .assisted].contains(x.tracking), let t = last[p.exerciseID], !seen.contains(p.exerciseID) else { return nil }
            let plan = p.sets.filter { $0.type == .normal }, made = t.entry.sets.filter { $0.type == .normal }
            guard !plan.isEmpty, made.count >= plan.count, plan.allSatisfy({ $0.repMax != nil }),
                  let top = plan.compactMap(\.repMax).max(), made.allSatisfy({ ($0.reps ?? 0) >= Double(top) }) else { return nil }
            let assisted = x.tracking == .assisted, weights = made.map { $0.weightKg ?? 0 }
            guard let from = assisted ? weights.min() : weights.max(), from > 0 || x.tracking == .weighted else { return nil }
            let to = WeightAdvice.next(from, x), planned = plan.compactMap(\.weightKg)
            if let k = assisted ? planned.min() : planned.max(), assisted ? k <= to : k >= to { return nil }
            seen.insert(p.exerciseID)
            return Raise(exercise: x, from: from, to: to)
        }
    }
}

/// Petits textes de l'analyse.
private enum Say {
    private static let fr = Locale(identifier: "fr_FR")
    static func whole(_ v: Double) -> String { Int(v.rounded()).formatted(.number.locale(fr)) }
    static func signed(_ v: Double) -> String {
        let t = Format.value(abs(v), digits: 2)
        return t == "0" ? t : (v > 0 ? "+" : "−") + t
    }
    /// « a, b et c »
    static func list(_ l: [String]) -> String { l.count < 2 ? l.first ?? "" : l.dropLast().joined(separator: ", ") + " et " + l.last! }
    /// Trois au plus : « a, b, c et 2 autres »
    static func some(_ l: [String], separator: String = ", ") -> String {
        l.count > 3 ? l.prefix(3).joined(separator: separator) + " et \(l.count - 3) autre\(l.count > 4 ? "s" : "")" : separator == ", " ? list(l) : l.joined(separator: separator)
    }
    /// « le 24, le 25 et le 26 décembre »
    static func days(_ keys: [String]) -> String {
        let dates = keys.compactMap(DateKey.date)
        let months = dates.map { $0.formatted(.dateTime.month(.wide).locale(fr)) }
        return list(dates.indices.map { i in
            let day = GymWeek.calendar.component(.day, from: dates[i])
            return "le \(day == 1 ? "1er" : "\(day)")" + (i == dates.count - 1 || months[i] != months[i + 1] ? " \(months[i])" : "")
        })
    }
}

private extension String {
    var capitalizedStart: String { prefix(1).uppercased() + dropFirst() }
}
