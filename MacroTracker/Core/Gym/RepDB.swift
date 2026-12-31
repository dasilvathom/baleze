import Foundation

/// Fiche d'exercice de RepDB (repdb.co), réduite à ce que l'app utilise.
/// La licence interdit de republier ces données : elles ne sont jamais dans le dépôt.
struct RepDBExercise: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let muscle: Muscle
    let others: [Muscle]
    let equipment: Equipment
    let tracking: Tracking
    let instructions: [String]
    /// Chemins des images, dans l'ordre du mouvement.
    let images: [String]
    /// Absent des listes gardées par l'app avant la 1.11.
    var movement: Movement?

    /// Version des données pour laquelle la table des correspondances a été vérifiée.
    static let base: URL = {
        #if DEBUG
        // Essai sans internet : aucune adresse ne répond
        if ProcessInfo.processInfo.arguments.contains("-sans-internet") { return URL(string: "http://127.0.0.1:9")! }
        #endif
        return URL(string: "https://raw.githubusercontent.com/RepDB/exercise-dataset/15c0273dafab3c84e13dd879d48668c3ad950c68/")!
    }()

    static func list(from data: Data) throws -> [RepDBExercise] {
        struct File: Decodable { let exercises: [Raw] }
        return try JSONDecoder().decode(File.self, from: data).exercises.map(\.exercise)
    }

    private struct Raw: Decodable {
        let id: String
        let name_en: String
        let category: String?
        let force_type: String?
        let equipment: String?
        let is_bodyweight: Bool?
        let mechanic: String?
        let difficulty: String?
        let is_unilateral: Bool?
        let variation_group: String?
        let primary_muscles: [String]?
        let secondary_muscles: [String]?
        let instructions_en: [String]?
        let images: [String: [String: String]]?

        var exercise: RepDBExercise {
            var primary = Raw.muscles(primary_muscles ?? [])
            if category == "cardio" { primary.insert(.cardio, at: 0) }
            let main = primary.first ?? .other
            var others: [Muscle] = []
            for m in primary.dropFirst() + Raw.muscles(secondary_muscles ?? []) where m != main && m != .other && !others.contains(m) { others.append(m) }
            let tracking: Tracking = category == "cardio" ? .distanceDuration
                : category == "stretching" || force_type == "static" ? .duration
                : is_bodyweight == true ? .reps : .weightReps
            let flat = images?["flat"] ?? [:]
            return RepDBExercise(id: id, name: name_en, muscle: main, others: others, equipment: Raw.equipment(equipment), tracking: tracking,
                                 instructions: instructions_en ?? [], images: ["main", "start", "peak"].compactMap { flat[$0] },
                                 movement: Movement(category: category ?? "", force: force_type ?? "", mechanic: mechanic ?? "", targets: Set(primary_muscles ?? []),
                                                    station: equipment ?? "", oneSide: is_unilateral == true, advanced: difficulty == "advanced", family: variation_group ?? ""))
        }

        /// RepDB range les muscles par ordre alphabétique : on met d'abord celui sous lequel on cherche l'exercice.
        private static let priority: [Muscle] = [.chest, .lats, .shoulders, .quadriceps, .hamstrings, .glutes, .abdominals, .upperBack, .traps, .triceps,
                                                 .biceps, .lowerBack, .forearms, .calves, .adductors, .abductors, .neck]

        private static func muscles(_ names: [String]) -> [Muscle] {
            let found = names.map { names -> Muscle in
                switch names {
                case "pectoralis_major": return .chest
                case "latissimus_dorsi": return .lats
                case "rhomboids": return .upperBack
                case "trapezius": return .traps
                case "erector_spinae", "quadratus_lumborum": return .lowerBack
                case "anterior_deltoid", "lateral_deltoid", "posterior_deltoid", "infraspinatus_teres_minor": return .shoulders
                case "biceps_brachii", "brachialis": return .biceps
                case "triceps_brachii": return .triceps
                case "forearm_flexors", "forearm_extensors", "brachioradialis": return .forearms
                case "rectus_abdominis", "obliques", "transverse_abdominis": return .abdominals
                case "quadriceps": return .quadriceps
                case "hamstrings": return .hamstrings
                case "gluteus_maximus", "gluteus_medius": return .glutes
                case "gastrocnemius", "soleus", "tibialis_anterior": return .calves
                case "adductors": return .adductors
                case "abductors": return .abductors
                default: return .other
                }
            }
            return priority.filter(found.contains)
        }

        private static func equipment(_ name: String?) -> Equipment {
            guard let name else { return .bodyweight }
            switch name {
            case "dumbbell", "kettlebell", "cable", "barbell": return Equipment(rawValue: name) ?? .other
            case "ez_bar", "trap_bar": return .barbell
            case "resistance_band", "loop_band": return .band
            case "suspension_trainer", "rings": return .suspension
            case "plates": return .plate
            case "lat_pulldown_machine": return .cable
            case "leg_press", "leg_curl", "leg_extension", "hack_squat", "pec_deck", "sled", "glute_ham_developer", "treadmill", "elliptical", "rower",
                 "ski_erg", "stair_climber", "stationary_bike", "air_bike": return .machine
            case let n where n.hasSuffix("machine"): return .machine
            default: return .other
            }
        }
    }
}

/// Traductions et correspondances faites pour Balèze. Fichier privé, hors du dépôt : voir docs/fonctionnement.md.
struct RepDBFrench: Codable, Equatable {
    /// Augmente à chaque nouvelle version du fichier.
    var version = 0
    /// Noms français, par identifiant RepDB.
    var names: [String: String] = [:]
    /// Consignes françaises, par identifiant RepDB.
    var steps: [String: [String]] = [:]
    /// Fiche RepDB des exercices repris de Hevy, vérifiée une par une.
    var hevy: [String: String] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.read(.version) ?? 0
        names = c.read(.names) ?? [:]
        steps = c.read(.steps) ?? [:]
        hevy = c.read(.hevy) ?? [:]
    }
}

extension Exercise {
    init(_ r: RepDBExercise, french: RepDBFrench) {
        self.init(id: "repdb:\(r.id)", name: french.names[r.id] ?? r.name, muscle: r.muscle, others: r.others, equipment: r.equipment,
                  tracking: r.tracking, repdbID: r.id)
    }
}
