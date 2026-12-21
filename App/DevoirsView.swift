import SwiftUI

struct DevoirsView: View {
    @Environment(DevoirsStore.self) private var store
    @AppStorage("autoSyncReminders") private var autoSync = true
    @Binding var chemin: NavigationPath

    var body: some View {
        NavigationStack(path: $chemin) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if store.aFaire.isEmpty { VideCarte() }
                    ForEach(store.parJour, id: \.date) { groupe in
                        Rubrique(titre: Format.jour(groupe.date)) {
                            ForEach(groupe.devoirs) { CarteDevoir(devoir: $0, detaillee: true) }
                        }
                    }
                    if !store.termines.isEmpty {
                        Rubrique(titre: "Terminés") {
                            ForEach(store.termines) { LigneTerminee(devoir: $0) }
                        }
                    }
                    Label(store.texteMiseAJour, systemImage: store.horsLigne ? "wifi.slash" : "checkmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Fond(gauche: Matiere.couleur("ANGLAIS LV1"), droite: Matiere.couleur("HIST.GEO.EN.MOR.CIV.")))
            .navigationTitle("Devoirs")
            .navigationSubtitle(store.aFaire.isEmpty ? "" : "\(store.aFaire.count) à faire · \(Format.duree(store.totalMinutes)) de travail")
            .navigationDestination(for: Devoir.self) { DevoirDetailView(devoir: $0) }
            .avecReglages()
            .refreshable { await store.actualiser(synchroniserRappels: autoSync) }
        }
    }
}

/// Un devoir : matière, titre, avancement. Appui long pour le marquer comme fait.
struct CarteDevoir: View {
    @Environment(DevoirsStore.self) private var store
    let devoir: Devoir
    /// false sur l'accueil : le rythme conseillé remplace les pastilles.
    let detaillee: Bool

    private var sousTitre: String {
        if detaillee { return devoir.matiere }
        let rythme = devoir.minutesParJour.map { "\(Format.duree($0)) par jour" } ?? devoir.dureeTexte
        return Format.jour(devoir.echeance) + " · " + rythme
    }

    var body: some View {
        NavigationLink(value: devoir) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    TuileIcone(code: devoir.matierePronote, taille: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(devoir.titre).font(.headline).multilineTextAlignment(.leading).lineLimit(3)
                        Text(sousTitre).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if let etapes = store.progression(devoir) {
                        Anneau(faites: etapes.faites, total: etapes.total, couleur: .blue)
                    }
                }
                if detaillee {
                    HStack(spacing: 8) {
                        Pastille(texte: devoir.dureeTexte)
                        Pastille(texte: devoir.statut.texte)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 28, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Marquer comme fait", systemImage: "checkmark") { Task { await store.marquer(devoir, fait: true) } }
            Button("Commencer une session", systemImage: "play.fill") { Task { await store.commencer(devoir) } }
        }
    }
}

struct LigneTerminee: View {
    @Environment(DevoirsStore.self) private var store
    let devoir: Devoir

    var body: some View {
        HStack(spacing: 8) {
            Button { Task { await store.marquer(devoir, fait: false) } } label: {
                Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.green).frame(width: 44, height: 44)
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
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.seal").font(.largeTitle).foregroundStyle(.green)
            Text("Aucun devoir à venir").font(.headline)
            Text("Tire vers le bas pour actualiser depuis la maison.")
                .font(.footnote).foregroundStyle(.secondary)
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
                ProgressView(value: Double(etapes.faites), total: Double(etapes.total)).tint(.blue)
                HStack {
                    Text("\(etapes.faites) sur \(etapes.total)")
                    Spacer()
                    if let minutes = devoir.minutesParJour { Text("environ \(Format.duree(minutes)) par jour") }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }
}
