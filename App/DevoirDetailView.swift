import SwiftUI

struct DevoirDetailView: View {
    let devoir: Devoir
    @Environment(DevoirsStore.self) private var store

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
                boutonSession
                if !devoir.resume.isEmpty {
                    Section2(titre: "À faire") {
                        Text(devoir.resume)
                    }
                }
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
                Section2(titre: devoir.prepare ? "Brouillon expliqué" : "Conseils") {
                    if let md = devoir.brouillonMarkdown, !md.isEmpty {
                        MarkdownView(md)
                    } else {
                        Text("Le brouillon apparaîtra ici après l'analyse.").foregroundStyle(.secondary)
                    }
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
                Text("Brouillon préparé par Claude : relis-le, comprends-le et refais-le avec tes mots.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: "\(devoir.matiere) — \(devoir.titre)\n\n\(devoir.brouillonMarkdown ?? devoir.resume)")
            }
        }
    }

    private var entete: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(devoir.matiere, systemImage: devoir.symbole)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(devoir.couleur)
            Text(devoir.titre)
                .font(.title.bold())
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Etiquette(texte: Format.jour(devoir.echeance), symbole: "calendar", couleur: .secondary)
                Etiquette(texte: devoir.dureeTexte, symbole: "clock", couleur: devoir.couleur)
                Etiquette(texte: devoir.statut.texte, symbole: devoir.statut.symbole, couleur: devoir.statut.couleur)
            }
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
                .tint(devoir.couleur)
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
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            contenu
        }
    }
}

struct Etiquette: View {
    let texte: String
    let symbole: String
    let couleur: Color

    var body: some View {
        Label(texte, systemImage: symbole)
            .font(.caption.weight(.semibold))
            .foregroundStyle(couleur)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemFill), in: .capsule)
    }
}
