import SwiftUI

struct ContentView: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("autoSyncReminders") private var autoSync = true
    @State private var reglages = false
    @State private var chemin = NavigationPath()

    var body: some View {
        NavigationStack(path: $chemin) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EnTete()
                    if let session = store.session {
                        SessionEnCoursCarte(attributs: session.attributes, etat: session.content.state)
                    }
                    if store.devoirs.isEmpty {
                        VideCarte()
                    }
                    ForEach(store.parJour, id: \.date) { groupe in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(Format.jour(groupe.date))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 4)
                            ForEach(groupe.devoirs) { devoir in
                                NavigationLink(value: devoir) {
                                    DevoirLigne(devoir: devoir)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .background(Color(.systemGroupedBackground))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Réglages", systemImage: "gearshape") { reglages = true }
                }
            }
            .navigationDestination(for: Devoir.self) { DevoirDetailView(devoir: $0) }
            .refreshable { await store.actualiser(synchroniserRappels: autoSync) }
            .sheet(isPresented: $reglages) { ReglagesView() }
            .onOpenURL { url in
                // devoirs://devoir/<clé> depuis un widget ou la Live Activity
                guard url.host() == "devoir", let cle = url.pathComponents.last,
                      let devoir = store.devoirs.first(where: { $0.key == cle }) else { return }
                chemin = NavigationPath()
                chemin.append(devoir)
            }
        }
        .overlay(alignment: .bottom) { Bandeau() }
        .task {
            await Notifs.demanderAutorisation()
            await store.actualiser(synchroniserRappels: autoSync)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.actualiser(synchroniserRappels: autoSync) } }
            if phase == .background { Rafraichissement.programmer() }
        }
    }
}

// MARK: - En-tête

struct EnTete: View {
    @Environment(DevoirsStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image("Logo")
                    .resizable()
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Devoirs").font(.largeTitle.bold())
                    HStack(spacing: 4) {
                        if store.chargement {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: store.horsLigne ? "wifi.slash" : "checkmark.circle")
                        }
                        Text(store.texteMiseAJour)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Chiffre(valeur: "\(store.aFaire.count)", libelle: store.aFaire.count > 1 ? "à faire" : "à faire")
                Chiffre(valeur: Format.duree(store.totalMinutes), libelle: "de travail")
                Chiffre(valeur: "\(store.nbPrepares)", libelle: store.nbPrepares > 1 ? "préparés" : "préparé")
            }
        }
        .padding(.top, 8)
    }
}

struct Chiffre: View {
    let valeur: String
    let libelle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(valeur)
                .font(.title3.weight(.bold))
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(libelle).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Lignes

struct DevoirLigne: View {
    let devoir: Devoir

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: devoir.symbole)
                .font(.body.weight(.semibold))
                .foregroundStyle(devoir.couleur)
                .frame(width: 42, height: 42)
                .background(devoir.couleur.opacity(0.14), in: .rect(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(devoir.titre)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .strikethrough(devoir.fait)
                HStack(spacing: 6) {
                    Text(devoir.matiere)
                    Text("·")
                    Label(devoir.statut.texte, systemImage: devoir.statut.symbole)
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(devoir.statut.couleur)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(devoir.dureeTexte)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(devoir.couleur)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(devoir.couleur.opacity(0.12), in: .capsule)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
        .opacity(devoir.fait ? 0.5 : 1)
        .contentShape(.rect)
    }
}

struct SessionEnCoursCarte: View {
    @Environment(DevoirsStore.self) private var store
    let attributs: SessionTravailAttributes
    let etat: SessionTravailAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "timer").font(.title3).foregroundStyle(attributs.couleur)
            VStack(alignment: .leading, spacing: 2) {
                Text("Session en cours").font(.caption).foregroundStyle(.secondary)
                Text(attributs.titre).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            Spacer()
            Text(timerInterval: etat.debut...etat.fin, countsDown: true)
                .font(.headline.monospacedDigit())
                .frame(width: 70, alignment: .trailing)
            Button("Terminer", systemImage: "stop.fill") {
                Task { await store.terminerSession() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
        }
        .padding(14)
        .background(attributs.couleur.opacity(0.1), in: .rect(cornerRadius: 20, style: .continuous))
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

/// Petit message en bas de l'écran, sans bloquer, qui disparaît tout seul.
struct Bandeau: View {
    @Environment(DevoirsStore.self) private var store

    var body: some View {
        if let texte = store.bandeau {
            Text(texte)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { withAnimation(.snappy) { store.bandeau = nil } }
                .task(id: texte) {
                    try? await Task.sleep(for: .seconds(2.5))
                    withAnimation(.snappy) { store.bandeau = nil }
                }
        }
    }
}
