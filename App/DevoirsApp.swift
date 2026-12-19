import SwiftUI
import WidgetKit
import ActivityKit
import Observation

@main
struct DevoirsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = DevoirsStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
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
    /// Bandeau discret en bas de l'écran (disparaît tout seul).
    var bandeau: String?
    var dernierBilanRappels: String?
    var session: Activity<SessionTravailAttributes>?

    init() {
        if let cache = DevoirsAPI.enCache() {
            devoirs = cache.devoirs
            misAJour = cache.misAJour
        }
        session = Activity<SessionTravailAttributes>.activities.first
    }

    var aFaire: [Devoir] { devoirs.filter { !$0.fait } }
    var totalMinutes: Int { aFaire.compactMap(\.minutes).reduce(0, +) }
    var nbPrepares: Int { aFaire.filter(\.prepare).count }

    var parJour: [(date: Date, devoirs: [Devoir])] {
        Dictionary(grouping: devoirs, by: { $0.echeance })
            .sorted { $0.key < $1.key }
            .map { (date: $0.key, devoirs: $0.value.sorted { $0.matiere < $1.matiere }) }
    }

    var texteMiseAJour: String {
        guard let misAJour, let date = ISO8601DateFormatter.local.date(from: misAJour) else { return "Pas encore synchronisé" }
        let rel = date.formatted(.relative(presentation: .named).locale(Locale(identifier: "fr_FR")))
        return horsLigne ? "Hors de la maison · données \(rel)" : "Mis à jour \(rel)"
    }

    func actualiser(synchroniserRappels: Bool) async {
        guard !chargement else { return }
        chargement = true
        defer { chargement = false }
        do {
            let r = try await DevoirsAPI.telecharger()
            withAnimation(.snappy) {
                devoirs = r.devoirs
                misAJour = r.misAJour
                horsLigne = false
            }
            WidgetCenter.shared.reloadAllTimelines()
            await Notifs.signalerNouveaux(r.devoirs)
            await Notifs.planifierVeille(r.devoirs)
            PontMontre.shared.envoyer()
        } catch {
            horsLigne = true
        }
        if synchroniserRappels { await synchroniser(silencieux: true) }
    }

    /// silencieux : aucun message si rien n'a changé.
    func synchroniser(silencieux: Bool) async {
        let nom = UserDefaults.standard.string(forKey: "remindersList") ?? ""
        do {
            let b = try await RemindersSync.shared.synchroniser(devoirs, liste: nom.isEmpty ? "Devoirs" : nom)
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

    func commencer(_ devoir: Devoir) async {
        await terminerSession()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            afficher("Active les Activités en direct dans Réglages › Devoirs")
            return
        }
        let minutes = max(devoir.minutes ?? 30, 5)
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
