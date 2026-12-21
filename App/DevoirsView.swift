import SwiftUI

struct DevoirsView: View {
    @Environment(DevoirsStore.self) private var store
    @AppStorage("autoSyncReminders") private var autoSync = true
    @Binding var chemin: NavigationPath
    @State private var terminesOuverts = false

    var body: some View {
        NavigationStack(path: $chemin) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EnTete()
                    if store.aFaire.isEmpty { VideCarte() }
                    ForEach(store.parJour, id: \.date) { groupe in
                        Rubrique(titre: Format.jour(groupe.date)) {
                            ForEach(groupe.devoirs) { DevoirLigne(devoir: $0) }
                        }
                    }
                    if !store.termines.isEmpty {
                        DisclosureGroup("Terminés (\(store.termines.count))", isExpanded: $terminesOuverts) {
                            VStack(spacing: 10) {
                                ForEach(store.termines) { DevoirLigne(devoir: $0) }
                            }
                            .padding(.top, 10)
                        }
                        .font(.subheadline.weight(.semibold))
                        .tint(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Devoirs")
            .navigationDestination(for: Devoir.self) { DevoirDetailView(devoir: $0) }
            .avecReglages()
            .refreshable { await store.actualiser(synchroniserRappels: autoSync) }
        }
    }
}

// MARK: - En-tête

struct EnTete: View {
    @Environment(DevoirsStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !store.aFaire.isEmpty {
                Text("\(store.aFaire.count) à faire · \(Format.duree(store.totalMinutes)) de travail")
                    .font(.subheadline)
                    .contentTransition(.numericText())
            }
            HStack(spacing: 4) {
                if store.chargement {
                    ProgressView().controlSize(.mini)
                } else if store.horsLigne {
                    Image(systemName: "wifi.slash")
                }
                Text(store.texteMiseAJour)
            }
            .font(.caption)
        }
        .foregroundStyle(.secondary)
    }
}

/// Le devoir par lequel commencer, avec son avancement.
struct PrioriteCarte: View {
    @Environment(DevoirsStore.self) private var store
    let devoir: Devoir

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: devoir) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(devoir.titre)
                        .font(.title2.bold())
                        .multilineTextAlignment(.leading)
                    Text("\(devoir.matiere) · \(Format.jour(devoir.echeance).lowercased()) · \(devoir.dureeTexte)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Avancement(devoir: devoir)
            if store.session == nil {
                Button {
                    Task { await store.commencer(devoir) }
                } label: {
                    Text("Commencer")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(.blue)
            }
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26, style: .continuous))
    }
}

/// Barre d'étapes et rythme conseillé.
struct Avancement: View {
    @Environment(DevoirsStore.self) private var store
    let devoir: Devoir

    var body: some View {
        let etapes = store.progression(devoir)
        if etapes != nil || devoir.minutesParJour != nil {
            VStack(spacing: 8) {
                if let etapes {
                    ProgressView(value: Double(etapes.faites), total: Double(etapes.total)).tint(.blue)
                }
                HStack {
                    if let etapes {
                        Text("\(etapes.faites) étape\(etapes.faites > 1 ? "s" : "") sur \(etapes.total)")
                    }
                    Spacer()
                    if let minutes = devoir.minutesParJour {
                        Text("environ \(Format.duree(minutes)) par jour")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Lignes

struct DevoirLigne: View {
    @Environment(DevoirsStore.self) private var store
    let devoir: Devoir

    var body: some View {
        HStack(spacing: 4) {
            Button {
                Task { await store.marquer(devoir, fait: !devoir.fait) }
            } label: {
                Image(systemName: devoir.fait ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(devoir.fait ? Color.green : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(devoir.fait && !store.peutRouvrir(devoir))
            .accessibilityLabel(devoir.fait ? "Remettre à faire" : "Marquer comme fait")
            NavigationLink(value: devoir) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(devoir.matiere, systemImage: devoir.symbole)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(devoir.couleurMatiere)
                        Text(devoir.titre)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .strikethrough(devoir.fait)
                        Text(devoir.statut.texte)
                            .font(.footnote)
                            .foregroundStyle(devoir.statut.couleur)
                    }
                    Spacer(minLength: 8)
                    Text(devoir.dureeTexte)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 12)
        .padding(.leading, 6)
        .padding(.trailing, 16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
        .opacity(devoir.fait ? 0.6 : 1)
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
