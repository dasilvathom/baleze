#if os(iOS)
import ActivityKit
import Foundation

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
    }

    var name: String
    var start: Date
}
#endif
