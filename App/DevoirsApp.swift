import SwiftUI
import WidgetKit
import ActivityKit
import Observation

@main
struct DevoirsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = DevoirsStore()
    @State private var pronote = PronoteStore()
    @State private var claude = ClaudeStore()
    @State private var objectifs = ObjectifsStore()
    @State private var focus = FocusStore()
    @AppStorage(StylePolice.cle) private var stylePoliceRaw = StylePolice.systeme.rawValue
    @AppStorage(CouleurAccent.cle) private var couleurAccentRaw = CouleurAccent.indigo.rawValue

    private var stylePolice: StylePolice { StylePolice(rawValue: stylePoliceRaw) ?? .systeme }
    private var couleurAccent: CouleurAccent { CouleurAccent(rawValue: couleurAccentRaw) ?? .indigo }

    var body: some Scene {
        WindowGroup {
            Racine()
                .environment(store)
                .environment(pronote)
                .environment(claude)
                .environment(objectifs)
                .environment(focus)
                .fontDesign(stylePolice.design)
                .tint(couleurAccent.couleur)
        }
        .backgroundTask(.appRefresh(Rafraichissement.identifiant)) {
            await Rafraichissement.executer()
        }
    }
}

@MainActor
@Observable
final class DevoirsStore {
    var devoirs: [Devoir] = []
    var misAJour: String?
    var horsLigne = false
    var chargement = false
    /// Bandeau discret en haut de l'écran (disparaît tout seul).
    var bandeau: String?
    var dernierBilanRappels: String?
    var session: Activity<SessionTravailAttributes>?
    private var etapesCochees = Suivi.etapes

    init() {
        if let cache = DevoirsAPI.enCache() {
            devoirs = Suivi.appliquer(cache.devoirs)
            misAJour = cache.misAJour
            WidgetStore.enregistrerDevoirs(devoirs)
        }
        session = Activity<SessionTravailAttributes>.activities.first
    }

    var aFaire: [Devoir] { devoirs.filter { !$0.fait } }
    var totalMinutes: Int { aFaire.compactMap(\.minutes).reduce(0, +) }

    var termines: [Devoir] { devoirs.filter(\.fait).sorted { $0.echeance < $1.echeance } }

    /// Devoir à commencer en premier : le plus proche, puis le plus long.
    var prioritaire: Devoir? {
        aFaire.filter { $0.joursRestants >= 0 }
            .min { ($0.echeance, -($0.minutes ?? 0)) < ($1.echeance, -($1.minutes ?? 0)) }
    }

    var parJour: [(date: Date, devoirs: [Devoir])] {
        Dictionary(grouping: aFaire, by: { $0.echeance })
            .sorted { $0.key < $1.key }
            .map { (date: $0.key, devoirs: $0.value.sorted { $0.matiere < $1.matiere }) }
    }

    var texteMiseAJour: String {
        guard let misAJour, let date = ISO8601DateFormatter.local.date(from: misAJour) else { return "Pas encore synchronisé" }
        let rel = date.formatted(.relative(presentation: .named).locale(Locale(identifier: "fr_FR")))
        return horsLigne ? "Hors ligne · données \(rel)" : "Mis à jour \(rel)"
    }

    func actualiser(synchroniserRappels: Bool) async {
        guard !chargement else { return }
        chargement = true
        defer { chargement = false }
        do {
            let r = try await Liaison.devoirs()
            let recus = Suivi.appliquer(r.devoirs)
            withAnimation(.snappy) {
                devoirs = recus
                misAJour = r.misAJour
                horsLigne = false
            }
            WidgetStore.enregistrerDevoirs(recus)
            WidgetCenter.shared.reloadAllTimelines()
            await Notifs.signalerNouveaux(recus)
            await Notifs.planifierVeille(recus)
            PontMontre.shared.envoyer()
        } catch {
            horsLigne = true
        }
        if synchroniserRappels { await synchroniser(silencieux: true) }
    }

    // MARK: Avancement

    /// Un devoir déjà fait dans PRONOTE ne peut pas être rouvert depuis l'app.
    func peutRouvrir(_ devoir: Devoir) -> Bool { devoir.fait && Suivi.faits.contains(devoir.key) }

    func marquer(_ devoir: Devoir, fait: Bool) async {
        guard let i = devoirs.firstIndex(where: { $0.key == devoir.key }), devoirs[i].fait != fait,
              fait || peutRouvrir(devoirs[i]) else { return }
        if fait { Suivi.faits.insert(devoir.key) } else { Suivi.faits.remove(devoir.key) }
        withAnimation(.snappy) { devoirs[i].fait = fait }
        if fait, session?.attributes.devoirKey == devoir.key { await terminerSession() }
        WidgetStore.enregistrerDevoirs(devoirs)
        WidgetCenter.shared.reloadAllTimelines()
        await Notifs.planifierVeille(devoirs)
        PontMontre.shared.envoyer()
        if UserDefaults.standard.object(forKey: "autoSyncReminders") as? Bool ?? true {
            await synchroniser(silencieux: true, rouvrir: fait ? nil : devoir.key)
        }
    }

    func estCochee(_ etape: String, _ cle: String) -> Bool { etapesCochees[cle]?.contains(etape) ?? false }

    func basculer(_ etape: String, _ cle: String) {
        var cochees = etapesCochees[cle] ?? []
        if let i = cochees.firstIndex(of: etape) { cochees.remove(at: i) } else { cochees.append(etape) }
        withAnimation(.snappy) { etapesCochees[cle] = cochees }
        Suivi.etapes = etapesCochees
    }

    /// Étapes cochées et total, d'après les cases du brouillon. nil s'il n'y en a pas.
    func progression(_ devoir: Devoir) -> (faites: Int, total: Int)? {
        let etapes = devoir.etapes
        guard !etapes.isEmpty else { return nil }
        return (etapes.filter { estCochee($0, devoir.key) }.count, etapes.count)
    }

    /// silencieux : aucun message si rien n'a changé. rouvrir : devoir dont le rappel doit être décoché.
    func synchroniser(silencieux: Bool, rouvrir: String? = nil) async {
        let nom = UserDefaults.standard.string(forKey: "remindersList") ?? ""
        do {
            let b = try await RemindersSync.shared.synchroniser(devoirs, liste: nom.isEmpty ? "Devoirs" : nom,
                                                                      rouvrir: rouvrir)
            var parties: [String] = []
            if b.crees > 0 { parties.append("\(b.crees) ajouté\(b.crees > 1 ? "s" : "")") }
            if b.modifies > 0 { parties.append("\(b.modifies) mis à jour") }
            if b.termines > 0 { parties.append("\(b.termines) coché\(b.termines > 1 ? "s" : "")") }
            if b.doublons > 0 { parties.append("\(b.doublons) doublon\(b.doublons > 1 ? "s" : "") supprimé\(b.doublons > 1 ? "s" : "")") }
            dernierBilanRappels = parties.isEmpty ? "Rappels à jour" : "Rappels : " + parties.joined(separator: ", ")
            if !parties.isEmpty || !silencieux { afficher(dernierBilanRappels!) }
        } catch {
            dernierBilanRappels = error.localizedDescription
            afficher(error.localizedDescription)
        }
    }

    func afficher(_ texte: String) {
        withAnimation(.snappy) { bandeau = texte }
    }

    // MARK: Live Activity

    func commencer(_ devoir: Devoir, minutes dureePersonnalisee: Int? = nil) async {
        await terminerSession()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            afficher("Active les Activités en direct dans Réglages › Scolar")
            return
        }
        let minutes = max(dureePersonnalisee ?? devoir.minutes ?? 30, 5)
        let attributs = SessionTravailAttributes(
            devoirKey: devoir.key, matiere: devoir.matiere, titre: devoir.titre, symbole: devoir.symbole,
            categorie: devoir.categorie ?? "", minutes: minutes, prepare: devoir.prepare)
        let etat = SessionTravailAttributes.ContentState(debut: .now, fin: .now.addingTimeInterval(Double(minutes) * 60))
        do {
            session = try Activity.request(
                attributes: attributs,
                content: ActivityContent(state: etat, staleDate: etat.fin.addingTimeInterval(3600)),
                pushType: nil)
            afficher("Session lancée · \(Format.duree(minutes))")
        } catch {
            afficher("Impossible de lancer la session")
        }
    }

    func terminerSession() async {
        for activite in Activity<SessionTravailAttributes>.activities {
            await activite.end(nil, dismissalPolicy: .immediate)
        }
        session = nil
    }
}

extension ISO8601DateFormatter {
    /// Dates du serveur sans fuseau (« 2026-12-19T22:21:28 », heure de Paris).
    static let local: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        f.timeZone = TimeZone(identifier: "Europe/Paris")
        return f
    }()
}
