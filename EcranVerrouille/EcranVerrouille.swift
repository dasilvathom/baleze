import ActivityKit
import AppIntents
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
            VStack(alignment: .leading, spacing: Boutons.exist ? 6 : 10) {
                HStack(alignment: .top, spacing: 12) {
                    Serie(state: c.state)
                    Spacer(minLength: 8)
                    Repos(state: c.state, isOver: c.isOver, size: 40)
                }
                if let start = c.state.restStart, let end = c.state.restEnd, !c.isOver {
                    ProgressView(timerInterval: start...end, countsDown: true, label: { EmptyView() }, currentValueLabel: { EmptyView() }).tint(Couleur.orange)
                }
                Boutons(state: c.state, isOver: c.isOver)
                HStack {
                    Text(c.attributes.name)
                    Spacer(minLength: 0)
                    Duree(start: c.attributes.start)
                    Spacer(minLength: 0)
                    Text(c.state.progress).layoutPriority(1)
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(Couleur.secondaire).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, Boutons.exist ? 12 : 16)
            // La carte ne peut pas dépasser 160 points
            .dynamicTypeSize(...(Boutons.exist ? .large : .accessibility5))
            .activityBackgroundTint(Couleur.fond)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Serie(state: c.state).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) { Repos(state: c.state, isOver: c.isOver, size: 30) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        Boutons(state: c.state, isOver: c.isOver)
                        HStack {
                            Duree(start: c.attributes.start)
                            Spacer()
                            Text(c.state.progress)
                        }
                        .font(.footnote.weight(.semibold)).foregroundStyle(Couleur.secondaire)
                    }
                    .dynamicTypeSize(...(Boutons.exist ? .large : .accessibility5))
                }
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

/// Reps de la série faite, ou réglage du repos. À partir d'iOS 17.
private struct Boutons: View {
    let state: LiveShare.ContentState
    let isOver: Bool

    static var exist: Bool { if #available(iOS 17.0, *) { return true } else { return false } }

    var body: some View {
        if #available(iOS 17.0, *) {
            if let id = state.restID, state.restEnd != nil, !isOver {
                HStack(spacing: 8) {
                    bouton("−15", "15 secondes en moins", .shift(id, -15))
                    bouton("+15", "15 secondes en plus", .shift(id, 15))
                    bouton("Passer", "Passer le repos", .skip(id))
                }
            } else if let id = state.setID, let reps = state.reps, !reps.isEmpty {
                HStack(spacing: 8) {
                    ForEach(reps, id: \.self) { n in
                        bouton("\(n) rep\(n > 1 ? "s" : "")", "Série faite, \(n) rep\(n > 1 ? "s" : "")", .check(id, reps: n), Couleur.orange, Couleur.fond)
                    }
                }
            } else if let id = state.setID {
                bouton("Série faite", "Série faite", .check(id), Couleur.orange, Couleur.fond)
            } else if !state.set.isEmpty {
                Text("Ouvre l'app pour noter cette série").font(.subheadline.weight(.semibold)).foregroundStyle(Couleur.secondaire).lineLimit(1).minimumScaleFactor(0.7).frame(height: 34)
            }
        }
    }

    @available(iOS 17.0, *)
    private func bouton(_ titre: String, _ label: String, _ action: LiveAction, _ fond: Color = Couleur.creux, _ texte: Color = .white) -> some View {
        Button(intent: LiveButtonIntent(action)) {
            Text(titre).font(.subheadline.weight(.bold)).foregroundStyle(texte).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
                .background(fond, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// Temps depuis le début de la séance. iOS le fait avancer seul, sans réveiller l'app.
private struct Duree: View {
    let start: Date
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "stopwatch").accessibilityLabel("Temps de la séance")
            // Sans largeur fixe, un compteur prend toute la ligne
            Text(timerInterval: start...start.addingTimeInterval(86_400), countsDown: false)
                .monospacedDigit().frame(width: 56, alignment: .leading)
        }
        .foregroundStyle(.white).layoutPriority(1)
        .accessibilityElement(children: .combine)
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
