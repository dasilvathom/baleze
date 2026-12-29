import Foundation

/// Séance de musculation, réduite à ce qui sert au calcul des calories.
struct GymSession: Equatable, Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    var exercises: [GymExercise] = []

    var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }

    /// Dépense en plus du repos. nil si le poids manque ou n'est pas plausible.
    func kcal(weightKg: Double?) -> Double? {
        guard let w = weightKg, StepCalories.weightRange.contains(w) else { return nil }
        return GymEnergy.kcal(exercises: exercises, hours: end.timeIntervalSince(start) / 3600, weightKg: w)
    }
}

extension [GymSession] {
    /// Séances des `days` jours avant `today`, sans aujourd'hui, de la plus récente à la plus ancienne.
    func past(before today: String, days: Int = Journal.historyDays) -> [GymSession] {
        let first = DateKey.adding(-days, to: today)
        return filter { (first..<today).contains(DateKey.from($0.start)) }.sorted { $0.start > $1.start }
    }
}

/// Dépense estimée d'un jour, en plus du repos : marche et séances de sport.
struct DayExpense: Equatable {
    /// nil si les pas ne sont pas connus.
    let walk: Double?
    /// nil si les séances ne sont pas connues, 0 s'il n'y en a pas eu.
    let sport: Double?
    var total: Double { (walk ?? 0) + (sport ?? 0) }

    /// `walkSteps` : pas du jour, sans ceux faits pendant les séances. nil si rien ne peut être estimé.
    init?(walkSteps: Int?, sessions: [GymSession]?, weightKg: Double?, heightCm: Double?) {
        guard let w = weightKg, StepCalories.weightRange.contains(w) else { return nil }
        walk = walkSteps.flatMap { StepCalories(steps: $0, weightKg: w, heightCm: heightCm)?.kcal }
        sport = sessions.map { $0.reduce(0) { $0 + ($1.kcal(weightKg: w) ?? 0) } }
        if walk == nil && sport == nil { return nil }
    }
}
