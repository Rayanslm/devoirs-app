import SwiftUI

struct AccueilView: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(PronoteStore.self) private var pronote
    @AppStorage("autoSyncReminders") private var autoSync = true
    @Environment(\.dynamicTypeSize) private var taille
    @Binding var onglet: Onglet
    var ouvrirMatiere: (Note) -> Void = { _ in }

    private var salutation: String {
        let heure = Calendar.current.component(.hour, from: .now)
        switch heure {
        case 5..<13: return "Bonjour !"
        case 13..<18: return "Bon après-midi !"
        default: return "Bonsoir !"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    entete
                    VStack(alignment: .leading, spacing: 24) {
                        EtatPronote()
                        if let prochains = pronote.prochainsCours {
                            Rubrique(titre: Format.jour(prochains.jour), voirTout: {
                                withAnimation(.snappy) { onglet = .cours }
                            }) {
                                ListeCours(cours: Array(prochains.cours.prefix(4)), pauses: false)
                            }
                            .apparitionSection(index: 0)
                        }
                        if let devoir = store.prioritaire {
                            Rubrique(titre: "À commencer", voirTout: {
                                withAnimation(.snappy) { onglet = .devoirs }
                            }) {
                                CarteDevoir(devoir: devoir, actions: false)
                            }
                            .apparitionSection(index: 1)
                        } else if !store.devoirs.isEmpty {
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.title2)
                                    .foregroundStyle(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Tous tes devoirs sont faits !").font(.headline.weight(.semibold))
                                    Text("Profite de ton temps libre ou révise avec Mentor.").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(16)
                            .carte()
                            .apparitionSection(index: 1)
                        }
                        if let notes = pronote.donnees?.notes, !notes.isEmpty {
                            Rubrique(titre: "Dernières notes", voirTout: {
                                withAnimation(.snappy) { onglet = .notes }
                            }) {
                                BandeNotes(notes: Array(notes.prefix(6)), onSelect: ouvrirMatiere)
                            }
                            .apparitionSection(index: 2)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // feuille claire posée sur l'en-tête ; elle continue sous la fin du contenu
                    .background {
                        UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous)
                            .fill(Color(.systemGroupedBackground))
                            .padding(.bottom, -1000)
                    }
                }
            }
            .background(alignment: .top) {
                VStack(spacing: 0) {
                    LinearGradient(colors: [Matiere.teinte(0x1B264F), Matiere.teinte(0x27407C), Matiere.teinte(0x3957A8)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(height: 460)
                    Color(.systemGroupedBackground)
                }
                .ignoresSafeArea()
            }
            .navigationTitle("Accueil")
            .toolbar(removing: .title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .navigationDestination(for: Devoir.self) { DevoirDetailView(devoir: $0) }
            .avecReglages()
            .refreshable {
                await pronote.actualiser()
                await store.actualiser(synchroniserRappels: autoSync)
            }
        }
    }

    private var entete: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.jourComplet(.now))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.86))
                Text(salutation)
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
            }
            LazyVGrid(columns: colonnes, spacing: 10) {
                Button { withAnimation(.snappy) { onglet = .notes } } label: {
                    Raccourci(emoji: "📈", titre: "Moyenne", detail: "\(Format.moyenne(pronote.donnees?.moyennes.generale)) sur 20")
                }
                Button { withAnimation(.snappy) { onglet = .devoirs } } label: {
                    Raccourci(emoji: "📝", titre: "Devoirs", detail: store.aFaire.isEmpty ? "Rien à faire" : "\(store.aFaire.count) à faire")
                }
                if let d = pronote.donnees {
                    NavigationLink { VieScolaireView(donnees: d) } label: {
                        Raccourci(emoji: "🪑", titre: "Absences", detail: absences(d))
                    }
                }
                Button { withAnimation(.snappy) { onglet = .claude } } label: {
                    Raccourci(emoji: "✨", titre: "Mentor", detail: "Pose ta question")
                }
            }
            .buttonStyle(StyleBoutonRebond())
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    private var colonnes: [GridItem] {
        taille.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 10), GridItem(.flexible())]
    }

    private func absences(_ d: PronoteReponse) -> String {
        let aJustifier = d.absences.filter { !$0.justifiee }.count + d.retards.filter { !$0.justifie }.count
        if aJustifier > 0 { return "\(aJustifier) à justifier" }
        return d.absences.isEmpty && d.retards.isEmpty ? "Aucune" : "Tout est justifié"
    }
}

struct Raccourci: View {
    let emoji: String
    let titre: String
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            Text(emoji).font(.title2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(titre).font(.subheadline.weight(.semibold)).foregroundStyle(Color.black)
                Text(detail)
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(Color.black.opacity(0.72))
                    .contentTransition(.numericText())
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 60)
        .background(Color.white.opacity(0.94), in: .rect(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }
}

struct VieScolaireView: View {
    let donnees: PronoteReponse

    var body: some View {
        List {
            if !donnees.absences.isEmpty {
                Section("Absences") {
                    ForEach(donnees.absences) { a in
                        ligne(a.debut, a.heures.isEmpty ? "" : a.heures, a.motif, a.justifiee ? "Justifiée" : "À justifier", a.justifiee)
                    }
                }
            }
            if !donnees.retards.isEmpty {
                Section("Retards") {
                    ForEach(donnees.retards) { r in
                        ligne(r.date, "\(r.minutes) min", r.motif, r.justifie ? "Justifié" : "À justifier", r.justifie)
                    }
                }
            }
        }
        .navigationTitle("Vie scolaire")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func ligne(_ quand: String, _ duree: String, _ motif: String, _ etat: String, _ regle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(HeureServeur.date(quand).map(Format.jour) ?? quand).font(.headline)
                Spacer()
                Text(duree).foregroundStyle(.secondary)
            }
            if !motif.isEmpty { Text(motif).font(.subheadline).foregroundStyle(.secondary) }
            Label(etat, systemImage: regle ? "checkmark.circle" : "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(regle ? Color.secondary : Color.orange)
        }
    }
}
