import Foundation

/// Muscles, avec les identifiants de Hevy : le calcul des calories s'en sert tels quels.
enum Muscle: String, Codable, CaseIterable, Identifiable {
    case chest, lats
    case upperBack = "upper_back"
    case lowerBack = "lower_back"
    case traps, shoulders, biceps, triceps, forearms
    case abdominals, quadriceps, hamstrings, glutes, calves, abductors, adductors, neck
    case fullBody = "full_body"
    case cardio, other
    var id: String { rawValue }

    /// Nom dans les listes et les séries par muscle. Grand dorsal et haut du dos sont réunis sous « Dos ».
    var label: String {
        switch self {
        case .chest: return "Pecs"
        case .lats, .upperBack: return "Dos"
        case .lowerBack: return "Lombaires"
        case .traps: return "Trapèzes"
        case .shoulders: return "Épaules"
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .forearms: return "Avant-bras"
        case .abdominals: return "Abdos"
        case .quadriceps: return "Quadriceps"
        case .hamstrings: return "Ischios"
        case .glutes: return "Fessiers"
        case .calves: return "Mollets"
        case .abductors: return "Abducteurs"
        case .adductors: return "Adducteurs"
        case .neck: return "Cou"
        case .fullBody: return "Corps entier"
        case .cardio: return "Cardio"
        case .other: return "Autre"
        }
    }

    /// Un seul muscle par nom, pour les choix à l'écran.
    static let choices: [Muscle] = allCases.filter { $0 != .upperBack }

    init(from decoder: Decoder) throws {
        self = Muscle(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }
}

/// Filtres de la liste d'exercices.
enum MuscleArea: String, CaseIterable, Identifiable {
    case chest = "Pecs", back = "Dos", shoulders = "Épaules", legs = "Jambes", arms = "Bras", abs = "Abdos", cardio = "Cardio"
    var id: String { rawValue }

    var muscles: Set<Muscle> {
        switch self {
        case .chest: return [.chest]
        case .back: return [.lats, .upperBack, .lowerBack, .traps]
        case .shoulders: return [.shoulders]
        case .legs: return [.quadriceps, .hamstrings, .glutes, .calves, .abductors, .adductors]
        case .arms: return [.biceps, .triceps, .forearms]
        case .abs: return [.abdominals]
        case .cardio: return [.cardio, .fullBody]
        }
    }
}

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case bodyweight = "none"
    case barbell, dumbbell, machine, cable, kettlebell, plate
    case band = "resistance_band"
    case suspension, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .bodyweight: return "Sans matériel"
        case .barbell: return "Barre"
        case .dumbbell: return "Haltères"
        case .machine: return "Machine"
        case .cable: return "Poulie"
        case .kettlebell: return "Kettlebell"
        case .plate: return "Disque"
        case .band: return "Élastique"
        case .suspension: return "Sangles et anneaux"
        case .other: return "Autre"
        }
    }

    init(from decoder: Decoder) throws {
        self = Equipment(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }

    /// Hevy range les poulies avec les machines : le nom anglais de l'exercice les distingue.
    init(hevy: String?, title: String) {
        let kind = Equipment(rawValue: hevy ?? "") ?? .other
        self = kind == .machine && title.localizedCaseInsensitiveContains("cable") ? .cable : kind
    }
}

/// Ce qui se note pour chaque série.
enum Tracking: String, Codable, CaseIterable, Identifiable {
    case weightReps = "weight_reps"
    case reps = "reps_only"
    case weighted = "bodyweight_weighted"
    case assisted = "bodyweight_assisted"
    case duration
    case weightDuration = "weight_duration"
    case distanceDuration = "distance_duration"
    case weightDistance = "short_distance_weight"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .weightReps: return "Poids et reps"
        case .reps: return "Reps"
        case .weighted: return "Poids du corps lesté"
        case .assisted: return "Poids du corps assisté"
        case .duration: return "Durée"
        case .weightDuration: return "Poids et durée"
        case .distanceDuration: return "Distance et durée"
        case .weightDistance: return "Poids et distance"
        }
    }

    var hasWeight: Bool { [.weightReps, .weighted, .assisted, .weightDuration, .weightDistance].contains(self) }
    var hasReps: Bool { [.weightReps, .reps, .weighted, .assisted].contains(self) }
    var hasDuration: Bool { [.duration, .weightDuration, .distanceDuration].contains(self) }
    var hasDistance: Bool { [.distanceDuration, .weightDistance].contains(self) }

    init(hevy: String?) {
        switch hevy ?? "" {
        case "bodyweight_reps": self = .reps
        case "bodyweight_assisted_reps": self = .assisted
        case "bodyweight_weighted_reps", "weighted_bodyweight": self = .weighted
        case "floors_duration", "steps_duration": self = .duration
        case let t: self = Tracking(rawValue: t) ?? .weightReps
        }
    }

    init(from decoder: Decoder) throws { self.init(hevy: try decoder.singleValueContainer().decode(String.self)) }
}
