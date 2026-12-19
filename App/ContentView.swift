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
                GlassEffectContainer(spacing: 16) {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ResumeCarte()
                        if store.devoirs.isEmpty {
                            VideCarte()
                        }
                        ForEach(store.parJour, id: \.date) { groupe in
                            Text(Format.jour(groupe.date))
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .padding(.leading, 6)
                                .padding(.top, 6)
                            ForEach(groupe.devoirs) { devoir in
                                NavigationLink(value: devoir) {
                                    DevoirCarte(devoir: devoir)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding()
                }
            }
            .background(FondDegrade())
            .navigationTitle("Devoirs")
            .navigationDestination(for: Devoir.self) { DevoirDetailView(devoir: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await store.synchroniser() }
                    } label: {
                        Label("Rappels", systemImage: "checklist")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        reglages = true
                    } label: {
                        Label("Réglages", systemImage: "gearshape")
                    }
                }
            }
            .refreshable { await store.actualiser(synchroniserRappels: autoSync) }
            .sheet(isPresented: $reglages) { ReglagesView() }
            .alert(store.messageSynchro ?? "", isPresented: Binding(
                get: { store.messageSynchro != nil },
                set: { if !$0 { store.messageSynchro = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .onOpenURL { url in
                // devoirs://devoir/<clé> depuis un widget
                guard url.host() == "devoir", let cle = url.pathComponents.last,
                      let devoir = store.devoirs.first(where: { $0.key == cle }) else { return }
                chemin = NavigationPath()
                chemin.append(devoir)
            }
        }
        .task { await store.actualiser(synchroniserRappels: autoSync) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.actualiser(synchroniserRappels: autoSync) } }
        }
    }
}

// MARK: - Cartes

struct ResumeCarte: View {
    @Environment(DevoirsStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(store.aFaire.count)")
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                VStack(alignment: .leading) {
                    Text(store.aFaire.count > 1 ? "devoirs à faire" : "devoir à faire")
                        .font(.title3.weight(.semibold))
                    Text("≈ \(Format.duree(store.totalMinutes)) de travail")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if store.chargement { ProgressView() }
            }
            HStack(spacing: 6) {
                Image(systemName: store.horsLigne ? "wifi.slash" : "checkmark.icloud")
                Text(store.texteMiseAJour)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

struct DevoirCarte: View {
    let devoir: Devoir

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: devoir.symbole)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(devoir.couleur.gradient, in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(devoir.matiere)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(devoir.pastille) \(devoir.dureeTexte)")
                        .font(.subheadline.weight(.bold))
                }
                Text(devoir.titre)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .strikethrough(devoir.fait)
                Text(devoir.etat)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(devoir.couleur.opacity(0.12)).interactive(), in: .rect(cornerRadius: 24))
        .opacity(devoir.fait ? 0.55 : 1)
    }
}

struct VideCarte: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "party.popper.fill").font(.largeTitle)
            Text("Aucun devoir à venir").font(.headline)
            Text("Tire vers le bas pour actualiser depuis la maison.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

struct FondDegrade: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: scheme == .dark
                ? [.indigo, .blue, .purple, .blue, .black, .teal, .purple, .indigo, .blue]
                : [.blue.opacity(0.55), .cyan.opacity(0.45), .purple.opacity(0.45),
                   .mint.opacity(0.4), .white, .blue.opacity(0.35),
                   .purple.opacity(0.4), .teal.opacity(0.45), .indigo.opacity(0.45)]
        )
        .ignoresSafeArea()
    }
}
