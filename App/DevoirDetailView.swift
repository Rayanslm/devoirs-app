import SwiftUI

struct DevoirDetailView: View {
    private enum Vue { case aFaire, brouillon }

    private let initial: Devoir
    @Environment(DevoirsStore.self) private var store
    @State private var vue = Vue.aFaire
    @State private var claudeOuvert = false

    init(devoir: Devoir) { initial = devoir }

    /// Version à jour du store (elle change quand on marque le devoir fait).
    private var devoir: Devoir { store.devoirs.first { $0.key == initial.key } ?? initial }

    private var sessionEnCours: Bool { store.session?.attributes.devoirKey == devoir.key }

    private var liens: [URL] {
        devoir.consigne.split(whereSeparator: { $0 == " " || $0 == "\n" })
            .compactMap { mot in mot.hasPrefix("http") ? URL(string: String(mot)) : nil }
    }

    private var consigneSansLiens: String {
        devoir.consigne.split(separator: " ").filter { !$0.hasPrefix("http") }.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ·"))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                entete
                VStack(alignment: .leading, spacing: 24) {
                    switch vue {
                    case .aFaire: vueAFaire
                    case .brouillon: vueBrouillon
                    }
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(devoir.titre)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: "\(devoir.matiere) — \(devoir.titre)\n\n\(devoir.brouillonMarkdown ?? devoir.resume)")
            }
        }
    }

    @ViewBuilder
    private var vueAFaire: some View {
        boutonSession
        if !devoir.resume.isEmpty { Text(devoir.resume) }
        if !devoir.etapes.isEmpty {
            Section2(titre: "Étapes") {
                Avancement(devoir: devoir)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(devoir.etapes, id: \.self) { EtapeLigne(texte: $0, cle: devoir.key) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .carte()
            }
        }
        Button { claudeOuvert = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.title2)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Demander à Claude").font(.headline.weight(.heavy))
                    Text("Explique, interroge ou relit ton travail").font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline.bold())
            }
            .foregroundStyle(Color.claude)
            .padding(16)
            .background(Color.claude.opacity(0.13), in: .rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $claudeOuvert) { ClaudeDevoirView(devoir: devoir).fontDesign(.rounded) }
        Section2(titre: "Consigne PRONOTE") {
            VStack(alignment: .leading, spacing: 10) {
                if !consigneSansLiens.isEmpty { Text(consigneSansLiens) }
                ForEach(liens, id: \.self) { lien in
                    Link(destination: lien) {
                        Label(lien.host()?.replacingOccurrences(of: "www.", with: "") ?? "Ouvrir le lien",
                              systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
        }
        if devoir.faisable == false, !devoir.raisonNonFaisable.isEmpty {
            Section2(titre: "Pourquoi à faire toi-même") {
                Text(devoir.raisonNonFaisable).foregroundStyle(.secondary)
            }
        }
        if !devoir.fait || store.peutRouvrir(devoir) {
            Button(devoir.fait ? "Remettre à faire" : "Marquer comme fait",
                   systemImage: devoir.fait ? "arrow.uturn.backward" : "checkmark") {
                Task { await store.marquer(devoir, fait: !devoir.fait) }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    @ViewBuilder
    private var vueBrouillon: some View {
        if let md = devoir.brouillonMarkdown, !md.isEmpty {
            MarkdownView(md, cle: devoir.key)
        } else {
            Text("Le brouillon apparaîtra ici après l'analyse.").foregroundStyle(.secondary)
        }
        if !devoir.sources.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Sources consultées").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(devoir.sources, id: \.self) { s in
                    if let u = URL(string: s) {
                        Link(u.host() ?? s, destination: u).font(.caption)
                    }
                }
            }
        }
        Text("Préparé par Claude : relis-le, comprends-le et refais-le avec tes mots.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var entete: some View {
        EnTeteCouleur(code: devoir.matierePronote) {
            VStack(alignment: .leading, spacing: 6) {
                Text(devoir.matiere).font(.subheadline.weight(.semibold))
                Text(devoir.titre)
                    .font(.largeTitle.weight(.heavy))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("\(Format.jour(devoir.echeance)) · \(devoir.dureeTexte) · \(devoir.statut.texte)").font(.subheadline)
            }
            Picker("Affichage", selection: $vue) {
                Text("À faire").tag(Vue.aFaire)
                Text(devoir.prepare ? "Brouillon" : "Conseils").tag(Vue.brouillon)
            }
            .pickerStyle(.segmented)
            .environment(\.colorScheme, .dark)
        }
    }

    @ViewBuilder
    private var boutonSession: some View {
        if !devoir.fait {
            if sessionEnCours, let session = store.session {
                HStack {
                    Label {
                        Text(timerInterval: session.content.state.debut...session.content.state.fin, countsDown: true)
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: "timer")
                    }
                    .font(.headline)
                    Spacer()
                    Button("Terminer", systemImage: "stop.fill") {
                        Task { await store.terminerSession() }
                    }
                    .buttonStyle(.glass)
                }
            } else {
                Button {
                    Task { await store.commencer(devoir) }
                } label: {
                    Label("Commencer · \(devoir.dureeTexte)", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(devoir.couleurMatiere)
            }
        }
    }
}

struct Section2<Contenu: View>: View {
    let titre: String
    @ViewBuilder let contenu: Contenu

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(titre)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            contenu
        }
    }
}
