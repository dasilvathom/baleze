import Foundation

/// Dernier avis de Claude lu dans le dépôt, et ce que l'utilisateur en a déjà vu.
struct AdviceInbox: Codable, Equatable {
    /// Dépôt d'où il vient.
    var repo: String?
    var advice: ClaudeAdvice?
    /// Dernier avis reçu, même retiré du dépôt ensuite : le même qui revient n'est pas nouveau.
    private(set) var last: ClaudeAdvice?
    /// Le dépôt a déjà été lu une fois : l'avis trouvé à ce moment n'est pas une nouvelle.
    private(set) var started = false
    var isNew = false
    /// Pourquoi le dernier fichier a été refusé. L'avis d'avant reste affiché.
    var problem: String?
    /// Analyse demandée, pas encore reçue. Écrit avant l'appel : fermer l'app ne permet pas d'en lancer deux.
    private(set) var asked: Date?
    static let patience = 20.0 * 60

    init(repo: String? = nil) { self.repo = repo }

    /// Contenu d'`analyse.json`, nil s'il n'existe pas. Vrai si un avis jamais vu vient d'arriver.
    mutating func receive(_ data: Data?, today: String) -> Bool {
        defer { started = true }
        guard let data else { advice = nil; problem = nil; isNew = false; return false }
        do {
            let a = try ClaudeAdvice.read(data, today: today)
            problem = nil
            advice = a
            guard a != last else { return false }
            // Un avis demandé est toujours une nouvelle
            isNew = started || asked != nil
            last = a
            asked = nil
            return isNew
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    /// Une analyse demandée peut encore arriver.
    func waits(_ now: Date) -> Bool { asked.map { now.timeIntervalSince($0) < Self.patience } ?? false }
    /// Faux si une analyse est déjà en cours : elle n'est pas demandée deux fois.
    mutating func ask(_ now: Date) -> Bool {
        guard !waits(now) else { return false }
        asked = now
        return true
    }
    mutating func forgetAsk() { asked = nil }

    /// Texte de la notification : le premier point à court terme, sinon le premier tout court.
    var headline: String { advice.flatMap { $0.courtTerme.first ?? $0.situation.first ?? $0.moyenTerme.first }?.titre ?? "" }

    /// Prochaine lecture en arrière-plan. Le dimanche soir, juste après l'avis de la semaine puis toutes les demi-heures.
    static func next(after now: Date, waits: Bool = false) -> Date {
        if waits { return now.addingTimeInterval(120) }
        let c = GymWeek.calendar, usual = now.addingTimeInterval(6 * 3600)
        let days = 7 - GymWeek.weekday(now)
        guard let sunday = c.date(byAdding: .day, value: days, to: now), let evening = c.date(bySettingHour: 19, minute: 50, second: 0, of: sunday) else { return usual }
        if now >= evening { return now.addingTimeInterval(1800) }
        return min(usual, evening)
    }
}
