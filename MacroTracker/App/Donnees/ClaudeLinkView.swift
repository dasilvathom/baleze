import SwiftUI

struct ClaudeLinkView: View {
    @EnvironmentObject private var claude: ClaudeStore
    @State private var repo = ""
    @State private var key = ""
    @State private var chosen: RepoState.Version?
    @EnvironmentObject private var advice: AdviceStore
    @State private var address = ""
    @State private var callKey = ""
    @State private var callError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if claude.linked { linked } else { form }
                if claude.linked, ClaudeAdvice.isOn { analysis }
                if !claude.state.versions.isEmpty { versions }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Lien Claude").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .foregroundStyle(Theme.ink)
        .confirmationDialog("Remettre ces routines ? Celles de maintenant seront gardées dans la liste.", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }),
                            titleVisibility: .visible, presenting: chosen) { v in
            Button("Remettre") { claude.restore(v) }
        }
    }

    private var form: some View {
        Card(spacing: 10) {
            field { TextField("compte/depot", text: $repo).keyboardType(.URL).textContentType(.URL).accessibilityLabel("Dépôt GitHub privé") }
            field { SecureField("Clé GitHub", text: $key).textContentType(.oneTimeCode) }
            Button(claude.working ? "Vérification…" : "Connecter") {
                // Champ vidé avant de disparaître : sinon iOS propose d'enregistrer la clé ailleurs que dans le trousseau de l'app
                let typed = key
                key = ""
                Task {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    if !(await claude.connect(repo: repo, key: typed)) { key = typed }
                }
            }
            .buttonStyle(.wide)
            .disabled(claude.working || repo.isEmpty || key.isEmpty)
            problem
        }
    }

    private var analysis: some View {
        Card(spacing: 10) {
            HStack {
                CardTitle("Nouvelle analyse")
                Spacer(minLength: 8)
                if advice.canAsk { StatePill(text: "Clé enregistrée", good: true) }
            }
            if advice.canAsk {
                Button("Retirer la clé") { advice.removeCall() }.buttonStyle(.wideDelete)
            } else {
                field { TextField("Adresse", text: $address).keyboardType(.URL).accessibilityLabel("Adresse de la tâche") }
                field { SecureField("Clé d'analyse", text: $callKey).textContentType(.oneTimeCode) }
                Button("Enregistrer") {
                    let typed = callKey
                    callKey = ""
                    Task {
                        try? await Task.sleep(nanoseconds: 100_000_000)
                        callError = advice.saveCall(address: address, key: typed)
                        if callError == nil { address = "" } else { callKey = typed }
                    }
                }
                .buttonStyle(.wide).disabled(address.isEmpty || callKey.isEmpty)
                if let e = callError { Text(e).font(.subheadline).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    private func field(@ViewBuilder _ content: () -> some View) -> some View {
        content().textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var problem: some View {
        if let e = claude.error { Text(e).font(.subheadline).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) }
    }

    @ViewBuilder private var linked: some View {
        Card(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(claude.state.repo ?? "").font(.body.weight(.semibold))
                    if let d = claude.state.lastDone { Text("À jour le \(GymDate.text(d, "dMMMMjjmm"))").font(.subheadline).foregroundStyle(Theme.secondary) }
                }
                Spacer(minLength: 8)
                StatePill(text: claude.error == nil && claude.state.conflicts.isEmpty ? "Connecté" : "À vérifier", good: claude.error == nil && claude.state.conflicts.isEmpty)
            }
            .frame(minHeight: 48)
            problem
            Button(claude.working ? "Synchronisation…" : "Synchroniser") { Task { await claude.sync() } }.buttonStyle(.wide).disabled(claude.working)
            Button("Débrancher") { claude.disconnect() }.buttonStyle(.wideDelete)
        }
        if !claude.state.conflicts.isEmpty {
            Card(spacing: 10) {
                CardTitle("Modifié des deux côtés")
                ForEach(claude.state.conflicts, id: \.self) { Text($0).font(.body.weight(.semibold)) }
                Button("Garder celles de l'iPhone") { Task { await claude.sync(.mine) } }.buttonStyle(.wideSoft).disabled(claude.working)
                Button("Prendre celles de Claude") { Task { await claude.sync(.theirs) } }.buttonStyle(.wideSoft).disabled(claude.working)
            }
        }
    }

    private var versions: some View {
        Card(spacing: 6) {
            CardTitle("Routines d'avant")
            ForEach(claude.state.versions) { v in
                GymRow(name: GymDate.text(v.date, "EEEEdMMMMjjmm").capitalizedFirst, detail: "\(v.routines.count) routine\(v.routines.count > 1 ? "s" : "")", open: { chosen = v }) {}
            }
        }
    }
}
