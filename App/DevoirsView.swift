import SwiftUI

private enum FiltreDevoirs: String, CaseIterable, Identifiable {
    case tous = "Tous"
    case aFaire = "À faire"
    case brouillons = "Brouillons"
    case termines = "Terminés"

    var id: String { rawValue }
}

struct DevoirsView: View {
    @Environment(DevoirsStore.self) private var store
    @AppStorage("autoSyncReminders") private var autoSync = true
    @Binding var chemin: NavigationPath
    @Namespace private var selecteurFiltre
    @State private var filtre: FiltreDevoirs = .tous
    @State private var recherche = ""

    private var requete: String { recherche.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func correspond(_ d: Devoir) -> Bool {
        guard !requete.isEmpty else { return true }
        return d.titre.localizedCaseInsensitiveContains(requete)
            || d.matiere.localizedCaseInsensitiveContains(requete)
            || d.consigne.localizedCaseInsensitiveContains(requete)
            || d.resume.localizedCaseInsensitiveContains(requete)
    }

    private var groupesFiltres: [(date: Date, devoirs: [Devoir])] {
        let base: [(date: Date, devoirs: [Devoir])]
        switch filtre {
        case .tous, .aFaire:
            base = store.parJour
        case .brouillons:
            base = store.parJour.compactMap { g in
                let d = g.devoirs.filter(\.prepare)
                return d.isEmpty ? nil : (g.date, d)
            }
        case .termines:
            return []
        }
        guard !requete.isEmpty else { return base }
        return base.compactMap { g in
            let d = g.devoirs.filter(correspond)
            return d.isEmpty ? nil : (g.date, d)
        }
    }

    private var terminesFiltres: [Devoir] {
        requete.isEmpty ? store.termines : store.termines.filter(correspond)
    }

    private var afficherTermines: Bool {
        (filtre == .tous || filtre == .termines) && !terminesFiltres.isEmpty
    }

    var body: some View {
        NavigationStack(path: $chemin) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !store.devoirs.isEmpty {
                        bilanDevoirs
                        barreFiltres
                    }
                    if groupesFiltres.isEmpty && !afficherTermines {
                        if !requete.isEmpty {
                            ContentUnavailableView.search(text: requete)
                        } else {
                            VideCarte(filtre: filtre)
                                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        }
                    } else {
                        ForEach(groupesFiltres, id: \.date) { groupe in
                            Rubrique(titre: Format.jour(groupe.date)) {
                                ForEach(groupe.devoirs) { CarteDevoir(devoir: $0) }
                            }
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                        if afficherTermines {
                            Rubrique(titre: "Terminés") {
                                ForEach(terminesFiltres) { LigneTerminee(devoir: $0) }
                            }
                            .transition(.opacity)
                        }
                    }
                    Label(store.texteMiseAJour, systemImage: store.horsLigne ? "wifi.slash" : "checkmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .animation(.spring(duration: 0.34, bounce: 0.14), value: filtre)
            }
            .background(Fond(gauche: Matiere.couleur("ANGLAIS LV1"), droite: Matiere.couleur("HIST.GEO.EN.MOR.CIV.")))
            .navigationTitle("Devoirs")
            .navigationSubtitle(store.aFaire.isEmpty ? "" : "\(store.aFaire.count) à faire · \(Format.duree(store.totalMinutes)) de travail")
            .searchable(text: $recherche, prompt: "Rechercher un devoir ou une matière")
            .navigationDestination(for: Devoir.self) { DevoirDetailView(devoir: $0) }
            .avecReglages()
            .sensoryFeedback(.selection, trigger: filtre)
            .refreshable { await store.actualiser(synchroniserRappels: autoSync) }
        }
    }

    private var bilanDevoirs: some View {
        let total = max(store.devoirs.count, 1)
        let faits = store.termines.count
        let ratio = Double(faits) / Double(total)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.aFaire.isEmpty ? "Tout est bouclé !" : "\(store.aFaire.count) devoir\(store.aFaire.count > 1 ? "s" : "") restant\(store.aFaire.count > 1 ? "s" : "")")
                        .font(.headline.weight(.semibold))
                        .contentTransition(.numericText())
                    Text("\(faits) sur \(store.devoirs.count) terminé\(faits > 1 ? "s" : "")")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Spacer()
                if !store.aFaire.isEmpty {
                    Label(Format.duree(store.totalMinutes), systemImage: "clock.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                        .contentTransition(.numericText())
                }
            }
            ProgressView(value: ratio)
                .tint(store.aFaire.isEmpty ? Palette.succes : Color.accentColor)
                .animation(.spring(duration: 0.4), value: ratio)
        }
        .padding(16)
        .carte()
    }

    private var barreFiltres: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(FiltreDevoirs.allCases) { f in
                    let actif = filtre == f
                    Button {
                        withAnimation(.spring(duration: 0.3, bounce: 0.18)) { filtre = f }
                    } label: {
                        Text(f.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(actif ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background {
                                if actif {
                                    Capsule()
                                        .fill(Color.accentColor)
                                        .matchedGeometryEffect(id: "filtreActif", in: selecteurFiltre)
                                } else {
                                    Capsule().fill(Color(.secondarySystemGroupedBackground))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollClipDisabled()
    }
}

/// Un devoir dans la couleur de sa matière, avec « Terminer » et l'accès à Mentor.
struct CarteDevoir: View {
    @Environment(DevoirsStore.self) private var store
    let devoir: Devoir
    /// false sur l'accueil : sans les boutons.
    var actions = true
    @State private var claudeOuvert = false

    private var detail: String {
        var parties: [String] = []
        if let e = store.progression(devoir) {
            parties.append("\(e.faites) étape\(e.faites > 1 ? "s" : "") sur \(e.total)")
        } else {
            parties.append(devoir.statut.texte)
        }
        parties.append(actions ? devoir.dureeTexte : devoir.minutesParJour.map { "\(Format.duree($0)) par jour" } ?? devoir.dureeTexte)
        return parties.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: devoir) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Text(Matiere.emoji(devoir.matierePronote)).font(.title3).accessibilityHidden(true)
                        Text(devoir.matiere).foregroundStyle(Matiere.encre(devoir.matierePronote))
                        Spacer(minLength: 8)
                        Text(devoir.texteJoursRestants)
                            .foregroundStyle(devoir.joursRestants <= 1 ? Palette.danger : Color.secondary)
                    }
                    .font(.subheadline.weight(.semibold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(devoir.titre).font(.headline.weight(.semibold)).multilineTextAlignment(.leading)
                        Text(detail).font(.subheadline.weight(.semibold))
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if actions {
                HStack {
                    Button { claudeOuvert = true } label: {
                        Label("Mentor", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.claude)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    Spacer()
                    Button { Task { await store.marquer(devoir, fait: true) } } label: {
                        Label("Terminer", systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Matiere.encre(devoir.matierePronote))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .overlay { Capsule().strokeBorder(Matiere.encre(devoir.matierePronote), lineWidth: 1.5) }
                            .contentShape(.capsule)
                    }
                }
                .buttonStyle(StyleBoutonRebond())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .pastel(devoir.matierePronote, rayon: 18)
        .sheet(isPresented: $claudeOuvert) { ClaudeDevoirView(devoir: devoir) }
    }
}

struct LigneTerminee: View {
    @Environment(DevoirsStore.self) private var store
    let devoir: Devoir

    var body: some View {
        HStack(spacing: 8) {
            Button { Task { await store.marquer(devoir, fait: false) } } label: {
                Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(Palette.succes).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(!store.peutRouvrir(devoir))
            .accessibilityLabel("Remettre à faire")
            NavigationLink(value: devoir) {
                HStack {
                    Text(devoir.titre).fontWeight(.semibold).strikethrough().multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Text(devoir.matiere).font(.subheadline)
                }
                .foregroundStyle(.secondary)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .carte()
    }
}

struct VideCarte: View {
    fileprivate var filtre: FiltreDevoirs = .tous

    private var message: (titre: String, detail: String, icone: String) {
        switch filtre {
        case .brouillons:
            return ("Aucun brouillon prêt", "Les devoirs préparés par Mentor apparaîtront ici.", "sparkles")
        case .termines:
            return ("Aucun devoir terminé", "Coche un devoir terminé pour le retrouver ici.", "checkmark.circle")
        default:
            return ("Aucun devoir à venir", "Tire vers le bas pour actualiser depuis la maison.", "checkmark.seal")
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: message.icone).font(.largeTitle).foregroundStyle(Palette.succes)
            Text(message.titre).font(.headline)
            Text(message.detail)
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }
}

/// Petit message en haut de l'écran, sans bloquer, qui disparaît tout seul.
struct Bandeau: View {
    @Environment(DevoirsStore.self) private var store

    var body: some View {
        if let texte = store.bandeau {
            Text(texte)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { withAnimation(.snappy) { store.bandeau = nil } }
                .task(id: texte) {
                    try? await Task.sleep(for: .seconds(2.5))
                    withAnimation(.snappy) { store.bandeau = nil }
                }
        }
    }
}

/// Barre d'étapes et rythme conseillé.
struct Avancement: View {
    @Environment(DevoirsStore.self) private var store
    let devoir: Devoir

    var body: some View {
        VStack(spacing: 8) {
            if let etapes = store.progression(devoir) {
                ProgressView(value: Double(etapes.faites), total: Double(etapes.total)).tint(Color.accentColor)
                HStack {
                    Text("\(etapes.faites) sur \(etapes.total)")
                        .contentTransition(.numericText())
                    Spacer()
                    if let minutes = devoir.minutesParJour { Text("environ \(Format.duree(minutes)) par jour") }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }
}
