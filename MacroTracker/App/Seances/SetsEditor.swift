import SwiftUI

struct NoteField: View {
    @Binding var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Note").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary)
            TextField("", text: $text, axis: .vertical)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel("Note")
        }
    }
}

/// Titres des colonnes de valeurs, pour une routine comme pour la séance en cours.
struct SetTitles: View {
    let tracking: Tracking
    var reps = "Reps"

    var body: some View {
        if tracking.hasWeight { Text(tracking == .assisted ? "Aide, kg" : tracking == .weighted ? "Lest, kg" : "kg").frame(maxWidth: .infinity) }
        if tracking.hasReps { Text(reps).frame(maxWidth: .infinity) }
        if tracking.hasDuration { Text("min : s").frame(maxWidth: .infinity) }
        if tracking.hasDistance { Text(tracking == .distanceDuration ? "km" : "m").frame(maxWidth: .infinity) }
    }
}

extension [LoggedSet] {
    /// Type de la série, ou son numéro parmi celles hors échauffement.
    func label(_ s: LoggedSet) -> String {
        switch s.type {
        case .warmup: return "Éch."
        case .drop: return "Dég."
        case .failure: return "Échec"
        case .normal: return "\(prefix { $0.id != s.id }.filter { $0.type != .warmup }.count + 1)"
        }
    }
}

/// Séries d'un exercice, prévues (fourchette de reps) ou faites (nombre de reps).
struct SetsEditor: View {
    @Binding var sets: [LoggedSet]
    let tracking: Tracking
    let planned: Bool

    var body: some View {
        VStack(spacing: 8) {
            if !sets.isEmpty { header }
            ForEach(sets) { s in row(s) }
            Button {
                var s = sets.last?.copy ?? LoggedSet()
                if s.type == .warmup { s.type = .normal }
                sets.append(s)
            } label: { Label("Ajouter une série", systemImage: "plus") }
            .buttonStyle(.wideSoft)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Série").frame(width: 54, alignment: .leading)
            SetTitles(tracking: tracking, reps: planned ? "Reps, de … à …" : "Reps")
            Color.clear.frame(width: 32, height: 1)
        }
        .font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityHidden(true)
    }

    private func bind<T>(_ s: LoggedSet, _ key: WritableKeyPath<LoggedSet, T>) -> Binding<T> {
        Binding(get: { (sets.first { $0.id == s.id } ?? s)[keyPath: key] }, set: { v in
            if let i = sets.firstIndex(where: { $0.id == s.id }) { sets[i][keyPath: key] = v }
        })
    }

    private func whole(_ s: LoggedSet, _ key: WritableKeyPath<LoggedSet, Int?>) -> Binding<Double?> {
        let b = bind(s, key)
        return Binding(get: { b.wrappedValue.map(Double.init) }, set: { b.wrappedValue = $0.map { Int(min($0, 9999)) } })
    }

    private func row(_ s: LoggedSet) -> some View {
        let name = "série \((sets.firstIndex { $0.id == s.id } ?? 0) + 1)"
        return HStack(spacing: 8) {
            Menu {
                Picker("Type", selection: bind(s, \.type)) { ForEach(SetType.allCases) { Text($0.label).tag($0) } }
            } label: {
                HStack(spacing: 3) {
                    Text(sets.label(s)).font(.figure(.body)).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
                }
                .foregroundStyle(Theme.ink)
                .frame(width: 54, height: 46, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityLabel("Type de la \(name)").accessibilityValue(s.type.label)
            if tracking.hasWeight { NumberCell(value: bind(s, \.weightKg), label: "Poids, \(name)") }
            if tracking.hasReps {
                if planned {
                    HStack(spacing: 4) {
                        NumberCell(value: whole(s, \.low), label: "Reps au moins, \(name)", decimal: false)
                        Text("à").font(.footnote).foregroundStyle(Theme.secondary).accessibilityHidden(true)
                        NumberCell(value: whole(s, \.high), label: "Reps au plus, \(name)", decimal: false)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    NumberCell(value: bind(s, \.reps), label: "Reps, \(name)", decimal: false)
                }
            }
            if tracking.hasDuration { DurationCell(seconds: bind(s, \.seconds), name: name) }
            if tracking.hasDistance {
                let m = bind(s, \.meters), unit = tracking == .distanceDuration ? 1000.0 : 1
                NumberCell(value: Binding(get: { m.wrappedValue.map { $0 / unit } }, set: { m.wrappedValue = $0.map { $0 * unit } }), label: "Distance, \(name)")
            }
            Button { sets.removeAll { $0.id == s.id } } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).frame(width: 32, height: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Supprimer la \(name)")
        }
    }
}

/// Nombre enregistré à chaque frappe. Vide : pas de valeur.
struct NumberCell: View {
    @Binding var value: Double?
    let label: String
    var decimal = true
    var placeholder: String?
    var background: Color
    @State private var text: String
    @FocusState private var focused: Bool

    init(value: Binding<Double?>, label: String, decimal: Bool = true, placeholder: String? = nil, background: Color = Theme.background) {
        _value = value
        self.label = label
        self.decimal = decimal
        self.placeholder = placeholder
        self.background = background
        _text = State(initialValue: value.wrappedValue.map(GymText.number) ?? "")
    }

    var body: some View {
        TextField(placeholder ?? "–", text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .font(.figure(.title3)).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel(label)
            .focused($focused)
            .onChange(of: focused) { now in
                // Toucher la case sélectionne son nombre : taper le remplace.
                guard now else { return }
                DispatchQueue.main.async { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
            }
            .onChange(of: text) { t in
                let v = Format.number(t)
                if v != value.flatMap({ Format.number(GymText.number($0)) }) { value = v }
            }
            .onChange(of: value) { v in
                let shown = v.map(GymText.number) ?? ""
                if Format.number(text) != Format.number(shown) { text = shown }
            }
    }
}

struct DurationCell: View {
    @Binding var seconds: Double?
    let name: String
    var background = Theme.background

    var body: some View {
        let total = Int(seconds ?? 0)
        HStack(spacing: 3) {
            NumberCell(value: Binding(get: { seconds == nil ? nil : Double(total / 60) }, set: { set(minutes: $0, rest: Double(total % 60)) }), label: "Minutes, \(name)", decimal: false, background: background)
            Text(":").font(.figure(.title3)).accessibilityHidden(true)
            NumberCell(value: Binding(get: { seconds == nil ? nil : Double(total % 60) }, set: { set(minutes: Double(total / 60), rest: $0) }), label: "Secondes, \(name)", decimal: false, background: background)
        }
        .frame(maxWidth: .infinity)
    }

    private func set(minutes: Double?, rest: Double?) {
        let s = min(minutes ?? 0, 999) * 60 + min(rest ?? 0, 59)
        seconds = s > 0 ? s : nil
    }
}
