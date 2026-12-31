import Foundation

/// Bouton de l'écran verrouillé. Chacun porte la série qu'il montrait : une carte en retard ou un double appui n'agit jamais sur une autre.
enum LiveAction: Equatable {
    /// Les reps du bouton touché, ou rien pour une série sans reps.
    case check(UUID, reps: Int? = nil), shift(UUID, Double), skip(UUID)
}

#if os(iOS)
import ActivityKit
import AppIntents

/// Séance montrée sur l'écran verrouillé. Partagé entre l'app et son extension.
@available(iOS 16.1, *)
struct LiveShare: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var exercise: String
        /// « Série 2 sur 4 · 110 kg × 12 »
        var set: String
        var progress: String
        var restStart: Date?
        var restEnd: Date?
        /// Série à faire, si elle peut être cochée sans ouvrir l'app.
        var setID: UUID?
        /// Un bouton par nombre de reps. Vide : un seul bouton « Série faite ».
        var reps: [Int]?
        /// Série qui a lancé le repos.
        var restID: UUID?
    }

    var name: String
    var start: Date
}

/// Lancé par iOS dans l'app, réveillée au besoin sans s'ouvrir.
@available(iOS 17.0, *)
struct LiveButtonIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Séance en cours"
    static let isDiscoverable = false
    /// Donné par l'app à son lancement. Vide dans l'extension, qui ne fait qu'afficher le bouton.
    @MainActor static var run: ((LiveAction) async -> Void)?

    @Parameter(title: "Série") var set: String
    /// Secondes en plus ou en moins. 0 : passer le repos. Vide : série faite.
    @Parameter(title: "Repos") var seconds: Double?
    @Parameter(title: "Reps") var reps: Int?

    init() {}

    init(_ action: LiveAction) {
        switch action {
        case .check(let id, let r): set = id.uuidString; seconds = nil; reps = r
        case .shift(let id, let s): set = id.uuidString; seconds = s
        case .skip(let id): set = id.uuidString; seconds = 0
        }
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: set) else { return .result() }
        await Self.run?(seconds.map { $0 == 0 ? .skip(id) : .shift(id, $0) } ?? .check(id, reps: reps))
        return .result()
    }
}
#endif
