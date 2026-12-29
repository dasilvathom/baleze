import SwiftUI

/// Où il en est et quoi faire : l'avis de Claude s'il y en a un, puis le calcul de l'iPhone.
struct AnalysisView: View {
    /// Réglages > Lien Claude.
    let openLink: () -> Void
    @EnvironmentObject private var link: ClaudeStore
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var steps: StepsService
    @EnvironmentObject private var gym: GymStore
    @EnvironmentObject private var advice: AdviceStore
    @EnvironmentObject private var follow: FollowUpStore
    @Environment(\.scenePhase) private var phase
    @State private var analysis: Analysis?

    /// Ce qui oblige à refaire le calcul.
    private struct Key: Equatable { let journal: Journal; let walk: [String: Int]; let weighIns: [WeighIn]?; let sessions: [GymSession]?; let gym: Int; let followUp: FollowUp }
    private var key: Key {
        Key(journal: store.journal, walk: steps.pastWalk, weighIns: steps.weighIns, sessions: gym.past(before: store.journal.date), gym: gym.revision, followUp: follow.followUp)
    }

    var body: some View {
        if ClaudeAdvice.isOn { claude }
        Group {
            if let a = analysis {
                if ClaudeAdvice.isOn { heading("Calcul de l'iPhone") }
                part("Situation actuelle", a.now)
                part("À court terme", a.short, "cette semaine")
                part("À moyen terme", a.medium, "4 à 8 semaines")
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
            }
        }
        .task(id: phase) { if phase == .active { await steps.readWeighIns() } }
        .task(id: key) {
            // Les pesées arrivent juste après : ne pas afficher « aucune pesée » entre-temps
            guard let w = steps.weighIns else { return }
            analysis = Analysis(journal: store.journal, walk: steps.pastWalk, sessions: gym.past(before: store.journal.date), weighIns: w, library: gym.library, followUp: follow.followUp, date: Date())
        }
    }

    // MARK: Avis de Claude

    @ViewBuilder private var claude: some View {
        Group {
            HStack(spacing: 8) {
                heading("Avis de Claude")
                if let a = advice.inbox.advice {
                    if a.isOld(today: store.journal.date) { StatePill(text: "Ancien", good: false) }
                    Spacer(minLength: 8)
                    Text(DateKey.date(a.date).map { GymDate.text($0, "dMMMM") } ?? a.date).font(.subheadline).foregroundStyle(Theme.secondary)
                }
            }
            newAnalysis
            if let a = advice.inbox.advice {
                part("Situation actuelle", ClaudeAdvice.points(a.situation))
                part("À court terme", ClaudeAdvice.points(a.courtTerme), "cette semaine")
                part("À moyen terme", ClaudeAdvice.points(a.moyenTerme), "4 à 8 semaines")
            }
            if let p = advice.inbox.problem { Card { Text(p).font(.subheadline).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) } }
        }
        .onAppear { advice.markRead(); advice.askPermission() }
        .onChange(of: advice.inbox.isNew) { if $0 && phase == .active { advice.markRead() } }
        .onChange(of: phase) { if $0 == .active { advice.markRead() } }
    }

    @ViewBuilder private var newAnalysis: some View {
        let busy = advice.isSending || advice.isWaiting
        Button {
            guard advice.canAsk, link.linked else { return openLink() }
            advice.askPermission()
            Task {
                follow.update(store, steps, gym)
                await advice.ask { await link.sendAll() }
            }
        } label: {
            HStack(spacing: 8) {
                if busy { ProgressView() }
                Text(advice.isSending ? "Envoi de tes données…" : busy ? "Analyse en cours" : "Nouvelle analyse")
            }
        }
        .buttonStyle(WideButton(background: Theme.card, foreground: busy ? Theme.secondary : Theme.ink, height: 50)).disabled(busy)
        if let e = advice.askError { Text(e).font(.subheadline).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4) }
    }

    // MARK: Blocs

    private func heading(_ text: String) -> some View {
        Text(text).font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader).padding(.leading, 4).padding(.top, 6)
    }

    @ViewBuilder private func part(_ title: String, _ points: [AnalysisPoint], _ when: String? = nil) -> some View {
        if !points.isEmpty {
            Card(spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    CardTitle(title)
                    Spacer(minLength: 8)
                    if let when { Text(when).font(.subheadline).foregroundStyle(Theme.secondary) }
                }
                ForEach(points) { p in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: symbol(p.state)).font(.body.weight(.bold)).foregroundStyle(color(p.state)).frame(width: 22)
                            .accessibilityLabel(p.state == .good ? "Bien" : p.state == .watch ? "À surveiller" : "Info")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.title).font(.body.weight(.semibold))
                            if !p.text.isEmpty { Text(p.text).font(.subheadline).foregroundStyle(Theme.secondary) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func symbol(_ s: AnalysisPoint.State) -> String {
        switch s {
        case .good: return "checkmark.circle.fill"
        case .watch: return "exclamationmark.circle.fill"
        case .info: return "arrow.right.circle.fill"
        }
    }

    private func color(_ s: AnalysisPoint.State) -> Color {
        switch s {
        case .good: return Theme.good
        case .watch: return Theme.text(.kcal)
        case .info: return Theme.secondary
        }
    }
}
