import Foundation
#if SANTE
import HealthKit
#endif

/// Écrit les séances de Balèze dans Santé. Éteint au départ. Ne lit jamais les séances de Santé.
@MainActor
final class HealthExport: ObservableObject {
    private struct Saved: Codable { var on = false; var sent: [String: String] = [:] }

    @Published private(set) var isOn = false
    @Published private(set) var error: String?
    private var saved = Saved()
    private let file: URL

    static var isAvailable: Bool {
        #if SANTE
        return HKHealthStore.isHealthDataAvailable()
        #else
        return false
        #endif
    }

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("seances-sante.json")) {
        self.file = file
        if let data = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Saved.self, from: data) { saved = s }
        isOn = saved.on
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(saved).write(to: file, options: .atomic)
    }

    func turn(_ on: Bool, _ gym: GymStore, weightKg: Double?) async {
        error = nil
        #if SANTE
        if on {
            do { try await health.requestAuthorization(toShare: [HKObjectType.workoutType(), energy], read: []) } catch { self.error = "Santé n'a pas répondu. Réessaie."; return }
            guard health.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
                error = "Santé refuse l'écriture. Autorise les entraînements pour Balèze dans l'app Santé."
                return
            }
        }
        saved.on = on
        isOn = on
        try? save()
        await sync(gym, weightKg: weightKg)
        #endif
    }

    #if SANTE
    private let health = HKHealthStore()
    private let energy = HKQuantityType(.activeEnergyBurned)
    private var working = false, again = false

    func sync(_ gym: GymStore, weightKg: Double?) async {
        guard isOn, gym.isOpen else { return }
        guard !working else { again = true; return }
        working = true
        defer { working = false }
        repeat {
            again = false
            let plan = HealthPlan(gym.library, sent: saved.sent, kcal: { gym.kcal($0, weightKg: $1) }, weightKg: weightKg)
            do {
                // Retirer d'abord : une écriture interrompue ne laisse jamais deux fois la même séance
                for id in plan.delete {
                    try await remove(id)
                    if saved.sent.removeValue(forKey: id) != nil { try save() }
                }
                for w in plan.save {
                    try await write(w)
                    saved.sent[w.id] = w.signature
                    try save()
                }
                error = nil
            } catch { self.error = "Des séances n'ont pas pu être envoyées dans Santé. L'envoi reprendra plus tard."; return }
        } while again && isOn
    }

    private func remove(_ id: String) async throws {
        let mine = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id])
        for type in [HKObjectType.workoutType(), energy] as [HKSampleType] where health.authorizationStatus(for: type) == .sharingAuthorized {
            _ = try await health.deleteObjects(of: type, predicate: mine)
        }
    }

    private func write(_ w: HealthWorkout) async throws {
        let c = HKWorkoutConfiguration()
        c.activityType = .traditionalStrengthTraining
        c.locationType = .indoor
        let b = HKWorkoutBuilder(healthStore: health, configuration: c, device: .local()), tag = [HKMetadataKeyExternalUUID: w.id]
        try await b.beginCollection(at: w.start)
        if let k = w.kcal, k > 0, health.authorizationStatus(for: energy) == .sharingAuthorized {
            try await b.addSamples([HKQuantitySample(type: energy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: k), start: w.start, end: w.end, metadata: tag)])
        }
        try await b.addMetadata(tag)
        try await b.endCollection(at: w.end)
        _ = try await b.finishWorkout()
    }
    #else
    func sync(_ gym: GymStore, weightKg: Double?) async {}
    #endif
}
