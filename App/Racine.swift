import SwiftUI
import UIKit

enum Onglet: Hashable { case accueil, cours, devoirs, notes, claude }

/// Barre d'onglets système : iOS lui donne lui-même le rendu Liquid Glass.
struct Racine: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(PronoteStore.self) private var pronote
    @Environment(ClaudeStore.self) private var claude
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("autoSyncReminders") private var autoSync = true
    @State private var onglet = Onglet.accueil
    @State private var cheminDevoirs = NavigationPath()
    @State private var cheminNotes = NavigationPath()
    @State private var matiereAOuvrir: MoyenneMatiere?
    @State private var jourCoursAOuvrir: Date?
    @State private var devoirMentorAOuvrir: Devoir?

    var body: some View {
        TabView(selection: $onglet) {
            Tab("Accueil", systemImage: "house.fill", value: Onglet.accueil) {
                AccueilView(
                    onglet: $onglet,
                    ouvrirMatiere: ouvrirMatiere,
                    ouvrirMatiereDirect: { m in
                        matiereAOuvrir = m
                        onglet = .notes
                    },
                    ouvrirDevoirDirect: { d in
                        cheminDevoirs = NavigationPath()
                        cheminDevoirs.append(d)
                        onglet = .devoirs
                    },
                    ouvrirCoursLe: { jour in
                        jourCoursAOuvrir = jour
                        onglet = .cours
                    },
                    ouvrirMentorDirect: { d in
                        devoirMentorAOuvrir = d
                        onglet = .claude
                    }
                )
            }
            Tab("Cours", systemImage: "calendar", value: Onglet.cours) {
                CoursView(jourDemande: $jourCoursAOuvrir)
            }
            Tab("Devoirs", systemImage: "checklist", value: Onglet.devoirs) {
                DevoirsView(chemin: $cheminDevoirs)
            }
            Tab("Notes", systemImage: "chart.bar.fill", value: Onglet.notes) {
                NotesView(chemin: $cheminNotes, matiereAOuvrir: $matiereAOuvrir)
            }
            Tab("Mentor", systemImage: "sparkles", value: Onglet.claude) {
                ClaudeView(devoirAOuvrirExterne: $devoirMentorAOuvrir)
            }
        }
        .tabBarMinimizeBehavior(.never)
        .sensoryFeedback(.selection, trigger: onglet)
        .modifier(AccessoireSession(store: store))
        .overlay(alignment: .top) { Bandeau() }
        .onChange(of: onglet) { _, _ in
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        .onOpenURL { url in
            gererLienProfond(url)
        }
        .task {
            claude.reprendreEnCours()
            await Notifs.demanderAutorisation()
            await actualiser()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                claude.reprendreEnCours()
                Task { await actualiser() }
            }
            if phase == .background { Rafraichissement.programmer() }
        }
    }

    private func ouvrirMatiere(pour note: Note) {
        if let cible = pronote.matiere(pour: note) {
            matiereAOuvrir = cible
        }
        onglet = .notes
    }

    private func gererLienProfond(_ url: URL) {
        switch url.host() {
        case "devoir":
            guard let cle = url.pathComponents.last,
                  let devoir = store.devoirs.first(where: { $0.key == cle }) else {
                onglet = .devoirs
                return
            }
            onglet = .devoirs
            cheminDevoirs = NavigationPath()
            cheminDevoirs.append(devoir)
        case "mentor":
            let cle = url.pathComponents.last ?? ""
            onglet = .claude
            if !cle.isEmpty && cle != ClaudeStore.generale,
               let devoir = store.devoirs.first(where: { $0.key == cle }) {
                devoirMentorAOuvrir = devoir
            }
        case "onglet":
            let cible = url.pathComponents.last?.lowercased() ?? ""
            switch cible {
            case "accueil": onglet = .accueil
            case "cours": onglet = .cours
            case "devoirs": onglet = .devoirs
            case "notes": onglet = .notes
            case "mentor", "claude": onglet = .claude
            default: break
            }
        default:
            break
        }
    }

    private func actualiser() async {
        async let notes: Void = pronote.actualiser()
        await store.actualiser(synchroniserRappels: autoSync)
        await notes
    }
}

/// Session de travail au-dessus de la barre d'onglets, visible dans toute l'app.
struct AccessoireSession: ViewModifier {
    let store: DevoirsStore

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: store.session != nil) { SessionBarre(store: store) }
        } else {
            content
        }
    }
}

struct SessionBarre: View {
    let store: DevoirsStore

    var body: some View {
        if let session = store.session {
            HStack(spacing: 10) {
                Image(systemName: "timer")
                Text(session.attributes.titre).lineLimit(1)
                Spacer(minLength: 8)
                Text(timerInterval: session.content.state.debut...session.content.state.fin, countsDown: true)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70, alignment: .trailing)
                Button("Terminer la session", systemImage: "stop.fill") {
                    Task { await store.terminerSession() }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .frame(width: 44, height: 44)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.leading, 16)
        }
    }
}

// MARK: - Éléments communs

/// Bouton Réglages, le même dans chaque onglet.
struct BoutonReglages: ViewModifier {
    @State private var ouvert = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Réglages", systemImage: "gearshape") { ouvert = true }
                }
            }
            .sheet(isPresented: $ouvert) { ReglagesView() }
    }
}

extension View {
    func avecReglages() -> some View { modifier(BoutonReglages()) }

    /// Fond opaque du contenu : le verre est réservé à la navigation et aux commandes.
    func carte() -> some View {
        background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
    }
}

struct Rubrique<Contenu: View>: View {
    let titre: String
    var voirTout: (() -> Void)?
    @ViewBuilder let contenu: Contenu

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(titre).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if let voirTout {
                    Button("Tout voir", action: voirTout)
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(.secondary)
                }
            }
            contenu
        }
    }
}

/// Explique pourquoi les notes ou les cours manquent ; rien à afficher quand tout va bien.
struct EtatPronote: View {
    @Environment(PronoteStore.self) private var pronote

    var body: some View {
        switch pronote.etat {
        case .nonAutorise:
            message("Autorise cet iPhone", "key.fill", "Sur le Wi-Fi de la maison, saisis le code du mini-PC dans Réglages pour voir tes notes et tes cours.")
        case .refuse:
            message("iPhone non autorisé", "lock.fill", "Cet iPhone a été retiré du mini-PC. Autorise-le à nouveau dans Réglages.")
        case .horsLigne where pronote.donnees == nil:
            message("Mini-PC injoignable", "wifi.slash", "Vérifie ta connexion, puis tire vers le bas pour actualiser.")
        case .horsLigne:
            Label("Dernière version connue", systemImage: "wifi.slash").font(.footnote).foregroundStyle(.secondary)
        case .ok:
            EmptyView()
        }
    }

    private func message(_ titre: String, _ symbole: String, _ texte: String) -> some View {
        ContentUnavailableView(titre, systemImage: symbole, description: Text(texte))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .carte()
    }
}
