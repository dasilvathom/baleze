import Foundation

/// Séance à écrire dans Santé.
struct HealthWorkout: Equatable {
    var id: String
    var start: Date
    var end: Date
    var kcal: Double?
    /// Change avec les heures et les séries, mais pas avec le poids de l'utilisateur : une pesée ne doit pas tout renvoyer.
    var signature: String
}

/// Ce qui change dans Santé pour suivre Balèze. Balèze ne relit jamais ces séances : elles ne comptent donc pas deux fois dans « Dépensé ».
struct HealthPlan: Equatable {
    /// À retirer de Santé, dont l'ancienne version des séances modifiées.
    var delete: [String] = []
    var save: [HealthWorkout] = []

    /// `sent` : ce qui a déjà été écrit, par séance. Une séance déjà écrite n'est pas renvoyée, même si l'utilisateur l'a retirée de Santé.
    init(_ l: GymLibrary, sent: [String: String], kcal: (Workout, _ weightKg: Double?) -> Double?, weightKg: Double?) {
        // Celles reprises de Hevy y sont peut-être déjà
        let wanted = l.workouts.filter { $0.hevy == nil && $0.end > $0.start }.map { w in
            HealthWorkout(id: w.id, start: w.start, end: w.end, kcal: kcal(w, weightKg),
                          signature: "\(Int(w.start.timeIntervalSince1970))|\(Int(w.end.timeIntervalSince1970))|\(Int((kcal(w, 70) ?? 0).rounded()))")
        }
        let ids = Set(wanted.map(\.id))
        save = wanted.filter { w in sent[w.id].map { $0 != w.signature } ?? true }
        delete = (sent.keys.filter { !ids.contains($0) } + save.map(\.id)).sorted()
    }
}
