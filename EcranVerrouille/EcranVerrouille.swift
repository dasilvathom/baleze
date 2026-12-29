import ActivityKit
import SwiftUI
import WidgetKit

@main
struct EcranVerrouille: WidgetBundle {
    var body: some Widget { SeanceEnDirect() }
}

/// Mêmes couleurs que le grand panneau de l'app.
private enum Couleur {
    static let fond = Color(red: 0x17 / 255, green: 0x22 / 255, blue: 0x4D / 255)
    static let secondaire = Color(red: 0xC3 / 255, green: 0xCA / 255, blue: 0xE6 / 255)
    static let creux = Color(red: 0x33 / 255, green: 0x40 / 255, blue: 0x7A / 255)
    static let orange = Color(red: 1, green: 0x6B / 255, blue: 0x2C / 255)
}

struct SeanceEnDirect: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveShare.self) { c in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Serie(state: c.state)
                    Spacer(minLength: 8)
                    Repos(state: c.state, isOver: c.isOver, size: 40)
                }
                if let start = c.state.restStart, let end = c.state.restEnd, !c.isOver {
                    ProgressView(timerInterval: start...end, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() }).tint(Couleur.orange)
                }
                HStack {
                    Text(c.attributes.name)
                    Spacer()
                    Text(c.state.progress)
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(Couleur.secondaire).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(16)
            .activityBackgroundTint(Couleur.fond)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Serie(state: c.state).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) { Repos(state: c.state, isOver: c.isOver, size: 30) }
                DynamicIslandExpandedRegion(.bottom) { Text(c.state.progress).font(.footnote.weight(.semibold)).foregroundStyle(Couleur.secondaire) }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(Couleur.orange)
            } compactTrailing: {
                Repos(state: c.state, isOver: c.isOver, size: 15).frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundStyle(Couleur.orange)
            }
        }
    }
}

private extension ActivityViewContext<LiveShare> {
    /// Le repos est fini, sans que l'app ait eu à le dire.
    var isOver: Bool {
        if #available(iOS 16.2, *) { return isStale }
        return (state.restEnd ?? .distantFuture) <= Date()
    }
}

private struct Serie: View {
    let state: LiveShare.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.exercise).font(.headline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8)
            Text(state.set).font(.subheadline).foregroundStyle(Couleur.secondaire).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

private struct Repos: View {
    let state: LiveShare.ContentState
    let isOver: Bool
    let size: CGFloat
    var body: some View {
        if let start = state.restStart, let end = state.restEnd {
            if isOver {
                Text("0:00").font(.system(size: size, weight: .heavy).width(.condensed)).foregroundStyle(Couleur.orange).accessibilityLabel("Repos terminé")
            } else {
                Text(timerInterval: start...end, countsDown: true)
                    .font(.system(size: size, weight: .heavy).width(.condensed)).monospacedDigit().multilineTextAlignment(.trailing)
                    .frame(maxWidth: size * 2.6, alignment: .trailing)
                    .accessibilityLabel("Repos restant")
            }
        }
    }
}
