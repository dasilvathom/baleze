import SwiftUI

/// Silhouette de face et de dos, dessinée ici : chaque muscle est plus soutenu quand il a plus de séries.
struct BodyMap: View {
    /// Séries par nom de muscle.
    let sets: [(muscle: String, sets: Int)]

    static let levels = [
        Color(light: 0xE3E7F0, dark: 0x2C3661), Color(light: 0xB3BDDD, dark: 0x4C5A94), Color(light: 0x7E8CC0, dark: 0x7383C2),
        Color(light: 0x4F5E94, dark: 0xA3B0E6), Color(light: 0x17224D, dark: 0xE6EBFF),
    ]

    private func level(_ m: Muscle) -> Int {
        let top = sets.map(\.sets).max() ?? 0, n = sets.first { $0.muscle == m.label }?.sets ?? 0
        return n == 0 || top == 0 ? 0 : max(Int((Double(n) / Double(top) * 4).rounded(.up)), 1)
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                figure("Face", BodyShapes.front)
                figure("Dos", BodyShapes.back)
            }
            HStack(spacing: 6) {
                Text("Moins")
                ForEach(1..<5) { RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Self.levels[$0]).frame(width: 22, height: 12) }
                Text("Plus")
            }
            .font(.footnote).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Silhouette des muscles")
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        let onBody = Set((BodyShapes.front + BodyShapes.back).map(\.muscle.label)), done = Set(sets.map(\.muscle))
        let worked = sets.map { "\($0.muscle), \($0.sets) série\($0.sets > 1 ? "s" : "")" }.joined(separator: " ; ")
        let rest = Muscle.choices.map(\.label).filter { onBody.contains($0) && !done.contains($0) }
        return (worked.isEmpty ? "Aucun muscle travaillé" : worked) + (worked.isEmpty || rest.isEmpty ? "" : ". Pas travaillés : " + rest.joined(separator: ", "))
    }

    private func figure(_ name: String, _ parts: [BodyShapes.Part]) -> some View {
        VStack(spacing: 6) {
            Canvas { c, size in
                let k = min(size.width / BodyShapes.size.width, size.height / BodyShapes.size.height)
                let move = CGAffineTransform(translationX: size.width / 2, y: 0).scaledBy(x: k, y: k)
                c.fill(BodyShapes.outline.applying(move), with: .color(Self.levels[0]))
                for p in parts {
                    let path = p.path.applying(move), n = level(p.muscle)
                    if n > 0 { c.fill(path, with: .color(Self.levels[n])) }
                    c.stroke(path, with: .color(Theme.card), lineWidth: 1.2)
                }
            }
            .aspectRatio(BodyShapes.size.width / BodyShapes.size.height, contentMode: .fit)
            .frame(maxHeight: 270)
            Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Contours, en points depuis l'axe du corps. Seul le côté droit est décrit, l'autre est son reflet.
enum BodyShapes {
    struct Part {
        let muscle: Muscle
        let path: Path
    }

    static let size = CGSize(width: 86, height: 210)
    private typealias P = (Double, Double)

    static let outline: Path = {
        var p = Path(ellipseIn: CGRect(x: -8.5, y: 2, width: 17, height: 22))
        p.addPath(both([(0, 20), (5, 21), (5.5, 28), (15, 32.5), (23, 36), (28, 43), (29, 54), (32, 67), (35, 80), (38, 95), (40, 105), (36.5, 110), (33, 104), (31, 95), (27, 83),
                        (23, 70), (20, 57), (19, 70), (17, 80), (18.5, 91), (20.5, 105), (20, 121), (17.5, 137), (16.5, 147), (17.5, 158), (15.5, 175), (12.5, 191), (13, 198), (15.5, 204),
                        (9, 206.5), (5.5, 203), (6.5, 191), (5, 173), (4.5, 158), (4.5, 146), (3, 128), (1.2, 111), (0, 109)]))
        return p
    }()

    private static let arms: [Part] = [
        part(.shoulders, [(17.5, 35.2), (23.5, 37.5), (27.3, 44), (27, 51.5), (22.5, 50), (19.5, 43)]),
        part(.forearms, [(24, 69.5), (30.5, 67.5), (33.5, 79), (36, 93.5), (32.5, 95), (28, 83)]),
    ]

    static let front: [Part] = arms + [
        part(.neck, [(0.6, 25), (4.6, 24.5), (4.8, 29), (0.6, 32)]),
        part(.traps, [(5.4, 29), (15.5, 33.6), (7, 34.6), (1.5, 33.5)]),
        part(.chest, [(0.8, 37), (9, 35.6), (17, 38), (19.4, 45), (15.5, 51.5), (7, 53), (0.8, 50)]),
        part(.biceps, [(21.5, 52), (27, 53.5), (30, 65), (27, 68), (23.5, 66), (21, 58)]),
        part(.abdominals, [(0.6, 54.5), (7.5, 55), (8.8, 70), (7.8, 86), (4, 97.5), (0.6, 100)]),
        part(.abdominals, [(9.8, 55), (17.8, 52), (17, 67), (15.4, 78), (10, 85), (10.6, 70)]),
        part(.abductors, [(15.8, 81), (17.6, 88), (19.4, 98), (16.8, 95), (13, 88)]),
        part(.quadriceps, [(9, 90), (16, 97), (19.2, 108), (18, 126), (14.5, 139), (8.5, 139), (5.6, 124), (6, 104)]),
        part(.adductors, [(1.2, 103), (6, 98), (5, 112), (4.4, 127), (2.6, 118)]),
        part(.calves, [(11.8, 149), (16.2, 151), (16.2, 162), (12.8, 180), (11, 172)]),
        part(.calves, [(5.6, 150), (9, 149), (9.6, 170), (8, 180), (6, 166)]),
    ]

    static let back: [Part] = arms + [
        part(.neck, [(0.6, 24), (4.6, 23.5), (4.8, 28), (0.6, 28.5)]),
        part(.traps, [(0.6, 30), (5.5, 29.5), (15.5, 33.6), (10, 39), (5.5, 50), (0.6, 62)]),
        part(.upperBack, [(11, 39.8), (17, 36.5), (19.2, 44), (18.6, 50), (8, 47.5)]),
        part(.lats, [(7, 49.5), (18.6, 52), (18, 63), (14.8, 74), (8, 79), (3.6, 70), (2.6, 61)]),
        part(.triceps, [(21.5, 52), (27.4, 53.5), (30, 65), (27, 68), (23.5, 66), (21, 58)]),
        part(.lowerBack, [(0.6, 65), (3, 72.5), (8, 81), (7, 88), (0.6, 89)]),
        part(.abductors, [(9.5, 81.5), (15.8, 77), (18, 88), (15.5, 91), (9, 88)]),
        part(.glutes, [(0.8, 91), (8, 90), (16.5, 93), (19.4, 101), (16.5, 110.5), (7, 111.5), (0.8, 106.5)]),
        part(.hamstrings, [(6.4, 113.5), (18, 112), (18, 126), (14.5, 142), (7.4, 142), (5.2, 126)]),
        part(.adductors, [(1.5, 111), (5, 113.5), (4.4, 127), (2.8, 120)]),
        part(.calves, [(5.8, 150), (11, 146.5), (16.5, 152), (16.6, 163), (13, 178), (8, 178), (5.8, 164)]),
    ]

    private static func part(_ m: Muscle, _ points: [P]) -> Part { Part(muscle: m, path: both(points)) }

    private static func both(_ points: [P]) -> Path {
        let right = smooth(points)
        var p = right
        p.addPath(right.applying(CGAffineTransform(scaleX: -1, y: 1)))
        return p
    }

    /// Courbe fermée qui passe par tous les points.
    private static func smooth(_ points: [P]) -> Path {
        let c = points.map { CGPoint(x: $0.0, y: $0.1) }, n = c.count
        var p = Path()
        p.move(to: c[0])
        for i in 0..<n {
            let a = c[(i + n - 1) % n], b = c[i], d = c[(i + 1) % n], e = c[(i + 2) % n], k = 7.0
            // Les points de contrôle ne passent jamais de l'autre côté de l'axe
            p.addCurve(to: d, control1: CGPoint(x: max(b.x + (d.x - a.x) / k, 0), y: b.y + (d.y - a.y) / k), control2: CGPoint(x: max(d.x - (e.x - b.x) / k, 0), y: d.y - (e.y - b.y) / k))
        }
        p.closeSubpath()
        return p
    }
}
