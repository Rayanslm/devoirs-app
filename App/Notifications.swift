import Foundation
import UserNotifications
import BackgroundTasks
import WidgetKit
import UIKit

/// Notifications locales de l'app (pas de serveur push : compte Apple gratuit).
/// - « Nouveau devoir » dès qu'un devoir analysé apparaît, avec l'état du brouillon ;
/// - rappel la veille du rendu à 18 h ;
/// - « Nouvelle note » dès qu'une note est publiée ;
/// - « Cours annulé / Prof absent » et « Changement de cours » (salle, horaire, statut).
enum Notifs {
    static var centre: UNUserNotificationCenter { .current() }
    static var nouveauxActives: Bool { UserDefaults.standard.object(forKey: "notifNouveaux") as? Bool ?? true }
    static var veilleActive: Bool { UserDefaults.standard.object(forKey: "notifVeille") as? Bool ?? true }
    static var notesActives: Bool { UserDefaults.standard.object(forKey: "notifNotes") as? Bool ?? true }
    static var coursActifs: Bool { UserDefaults.standard.object(forKey: "notifCours") as? Bool ?? true }
    static var rappelCoursActif: Bool { UserDefaults.standard.object(forKey: "notifRappelCours") as? Bool ?? true }
    static var delaiRappelCours: Int {
        let v = UserDefaults.standard.integer(forKey: "delaiRappelCours")
        return v > 0 ? v : 10
    }

    static func demanderAutorisation() async {
        _ = try? await centre.requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func sousTitre(_ d: Devoir) -> String {
        (d.prepare ? "✅ Brouillon prêt" : "🙋 À faire toi-même") + " · " + d.dureeTexte
    }

    /// Prévient des devoirs jamais vus, une fois analysés. Au tout premier passage, tout est marqué comme vu.
    static func signalerNouveaux(_ devoirs: [Devoir]) async {
        let defaults = UserDefaults.standard
        var vus = Set(defaults.stringArray(forKey: "devoirsNotifies") ?? [])
        let initialise = defaults.bool(forKey: "notifsInitialisees")
        let nouveaux = devoirs.filter { d in
            !d.fait && d.analyse && !d.identifiants.contains(where: { vus.contains($0) })
        }
        for d in devoirs where d.analyse || d.fait { vus.formUnion(d.identifiants) }
        defaults.set(Array(vus), forKey: "devoirsNotifies")
        defaults.set(true, forKey: "notifsInitialisees")
        guard initialise, nouveauxActives, !nouveaux.isEmpty else { return }

        if nouveaux.count > 4 {
            let c = UNMutableNotificationContent()
            let prets = nouveaux.filter(\.prepare).count
            c.title = "📚 \(nouveaux.count) nouveaux devoirs"
            c.subtitle = "✅ \(prets) brouillon\(prets > 1 ? "s" : "") prêt\(prets > 1 ? "s" : "")"
            c.body = nouveaux.map { "\($0.matiere) · \(Format.jourCourt($0.echeance))" }.joined(separator: "\n")
            c.sound = .default
            c.threadIdentifier = "nouveaux"
            try? await centre.add(UNNotificationRequest(identifier: "nouveaux-\(Date.now.timeIntervalSince1970)", content: c, trigger: nil))
            return
        }
        for d in nouveaux {
            let c = UNMutableNotificationContent()
            c.title = "📚 \(d.matiere) · pour \(Format.jourCourt(d.echeance).lowercased())"
            c.subtitle = sousTitre(d)
            c.body = [d.titre, d.prepare ? d.resume : d.raisonNonFaisable].filter { !$0.isEmpty }.joined(separator: "\n")
            c.sound = .default
            c.threadIdentifier = "nouveaux"
            c.userInfo = ["key": d.key]
            try? await centre.add(UNNotificationRequest(identifier: "nouveau-\(d.key)", content: c, trigger: nil))
        }
    }

    /// Prévient des nouvelles notes publiées dans PRONOTE. Au tout premier passage, tout est marqué comme vu.
    static func signalerNouvellesNotes(_ notes: [Note]) async {
        let defaults = UserDefaults.standard
        var vues = Set(defaults.stringArray(forKey: "notesNotifiees") ?? [])
        let initialise = defaults.bool(forKey: "notifsNotesInitialisees")
        let nouvelles = notes.filter { !vues.contains($0.id) }
        for n in notes { vues.insert(n.id) }
        defaults.set(Array(vues), forKey: "notesNotifiees")
        defaults.set(true, forKey: "notifsNotesInitialisees")
        guard initialise, notesActives, !nouvelles.isEmpty else { return }

        if nouvelles.count > 4 {
            let c = UNMutableNotificationContent()
            c.title = "📊 \(nouvelles.count) nouvelles notes"
            c.body = nouvelles.prefix(5).map { n in
                let val = n.note.map { "\(Format.note($0))/\(Format.note(n.sur))" } ?? n.mention
                return "\(n.matiere) : \(val)"
            }.joined(separator: "\n")
            c.sound = .default
            c.threadIdentifier = "notes"
            c.userInfo = ["onglet": "notes"]
            try? await centre.add(UNNotificationRequest(identifier: "notes-\(Date.now.timeIntervalSince1970)", content: c, trigger: nil))
            return
        }
        for n in nouvelles {
            let c = UNMutableNotificationContent()
            c.title = "📊 Nouvelle note · \(n.matiere)"
            let valeur = n.note.map { "\(Format.note($0))/\(Format.note(n.sur))" } ?? n.mention
            c.body = n.commentaire.isEmpty ? valeur : "\(valeur) — \(n.commentaire)"
            c.sound = .default
            c.threadIdentifier = "notes"
            c.userInfo = ["onglet": "notes"]
            try? await centre.add(UNNotificationRequest(identifier: "note-\(n.id)", content: c, trigger: nil))
        }
    }

    private struct EtatCoursCache: Codable {
        let annule: Bool
        let salle: String
        let debut: String
        let fin: String
        let statut: String
    }

    /// Prévient quand un cours à venir est annulé (prof absent) ou change de salle/horaire/statut.
    static func signalerChangementsCours(_ cours: [Cours]) async {
        let defaults = UserDefaults.standard
        let cleCache = "coursNotifiesCache"
        let cleInit = "notifsCoursInitialisees"
        let initialise = defaults.bool(forKey: cleInit)
        let ancien: [String: EtatCoursCache] = defaults.data(forKey: cleCache)
            .flatMap { try? JSONDecoder().decode([String: EtatCoursCache].self, from: $0) } ?? [:]

        let aVenir = cours.filter { $0.dateFin > .now }
        var nouveauCache: [String: EtatCoursCache] = [:]
        for c in aVenir {
            nouveauCache[c.id] = EtatCoursCache(annule: c.annule, salle: c.salle, debut: c.debut, fin: c.fin, statut: c.statut)
        }
        if let encoded = try? JSONEncoder().encode(nouveauCache) {
            defaults.set(encoded, forKey: cleCache)
        }
        defaults.set(true, forKey: cleInit)
        guard initialise, coursActifs else { return }

        var envoyees = 0
        for c in aVenir {
            guard envoyees < 6, let avant = ancien[c.id] else { continue }
            let estAnnule = c.annule
                || c.statut.localizedCaseInsensitiveContains("annul")
                || c.statut.localizedCaseInsensitiveContains("absent")
            let etaitAnnule = avant.annule
                || avant.statut.localizedCaseInsensitiveContains("annul")
                || avant.statut.localizedCaseInsensitiveContains("absent")

            let horaire = "\(Format.jourCourt(c.dateDebut)) · \(Format.heure(c.dateDebut))–\(Format.heure(c.dateFin))"

            if !etaitAnnule && estAnnule {
                let contenu = UNMutableNotificationContent()
                let profAbsent = c.statut.localizedCaseInsensitiveContains("absent")
                contenu.title = profAbsent ? "🚫 Prof absent · \(c.matiere)" : "🚫 Cours annulé · \(c.matiere)"
                let detail = [horaire, c.statut.isEmpty ? c.prof : c.statut].filter { !$0.isEmpty }.joined(separator: " — ")
                contenu.body = detail
                contenu.sound = .default
                contenu.threadIdentifier = "cours"
                contenu.userInfo = ["onglet": "cours"]
                try? await centre.add(UNNotificationRequest(identifier: "cours-annule-\(c.id)", content: contenu, trigger: nil))
                envoyees += 1
                continue
            }

            var changements: [String] = []
            if avant.salle != c.salle && (!avant.salle.isEmpty || !c.salle.isEmpty) {
                let de = avant.salle.isEmpty ? "?" : avant.salle
                let vers = c.salle.isEmpty ? "?" : c.salle
                changements.append("Salle \(de) → \(vers)")
            }
            if avant.debut != c.debut || avant.fin != c.fin {
                let ancienDebut = HeureServeur.date(avant.debut).map(Format.heure) ?? "?"
                changements.append("\(ancienDebut) → \(Format.heure(c.dateDebut))–\(Format.heure(c.dateFin))")
            }
            if avant.statut != c.statut && !c.statut.isEmpty {
                changements.append(c.statut)
            }
            if !changements.isEmpty {
                let contenu = UNMutableNotificationContent()
                contenu.title = "🔄 Changement de cours · \(c.matiere)"
                contenu.body = "\(Format.jourCourt(c.dateDebut)) · " + changements.joined(separator: " · ")
                contenu.sound = .default
                contenu.threadIdentifier = "cours"
                contenu.userInfo = ["onglet": "cours"]
                try? await centre.add(UNNotificationRequest(
                    identifier: "cours-modif-\(c.id)-\(Int(Date.now.timeIntervalSince1970))",
                    content: contenu,
                    trigger: nil
                ))
                envoyees += 1
            }
        }
    }


    /// Planifie des rappels locaux 5–15 min avant les prochains cours (max 20 sur 48 h pour rester sous la limite iOS de 64).
    static func planifierRappelsCours(_ cours: [Cours]) async {
        let enAttente = await centre.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix("rappel-cours-") }
        centre.removePendingNotificationRequests(withIdentifiers: enAttente)
        guard rappelCoursActif else { return }

        let delai = delaiRappelCours
        let maintenant = Date.now
        let horizon = maintenant.addingTimeInterval(48 * 3600)
        let prochains = cours
            .filter { !$0.annule && $0.dateDebut > maintenant && $0.dateDebut <= horizon }
            .sorted { $0.dateDebut < $1.dateDebut }
            .prefix(20)

        let cal = Calendar.current
        for c in prochains {
            let dateRappel = c.dateDebut.addingTimeInterval(-Double(delai) * 60)
            guard dateRappel > maintenant else { continue }
            let quand = cal.dateComponents([.year, .month, .day, .hour, .minute], from: dateRappel)
            let contenu = UNMutableNotificationContent()
            contenu.title = "🕒 \(c.matiere) dans \(delai) min"
            var details: [String] = []
            if !c.salle.isEmpty { details.append("Salle \(c.salle)") }
            details.append("\(Format.heure(c.dateDebut))–\(Format.heure(c.dateFin))")
            contenu.body = details.joined(separator: " · ")
            contenu.sound = .default
            contenu.threadIdentifier = "rappel-cours"
            contenu.userInfo = ["onglet": "cours"]
            try? await centre.add(UNNotificationRequest(
                identifier: "rappel-cours-\(c.id)",
                content: contenu,
                trigger: UNCalendarNotificationTrigger(dateMatching: quand, repeats: false)
            ))
        }
    }

    /// Replanifie les rappels « pour demain » (veille du rendu, 18 h).
    static func planifierVeille(_ devoirs: [Devoir]) async {
        let enAttente = await centre.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("veille-") }
        centre.removePendingNotificationRequests(withIdentifiers: enAttente)
        let aFaire = devoirs.filter { !$0.fait }
        try? await centre.setBadgeCount(aFaire.filter { $0.joursRestants <= 1 }.count)
        guard veilleActive else { return }
        let cal = Calendar.current
        for d in aFaire {
            guard let veille = cal.date(byAdding: .day, value: -1, to: d.echeance) else { continue }
            var quand = cal.dateComponents([.year, .month, .day], from: veille)
            quand.hour = 18
            guard let date = cal.date(from: quand), date > .now else { continue }
            let c = UNMutableNotificationContent()
            c.title = "⏰ Pour demain · \(d.matiere)"
            c.subtitle = sousTitre(d)
            c.body = d.titre
            c.sound = .default
            c.threadIdentifier = "veille"
            c.userInfo = ["key": d.key]
            try? await centre.add(UNNotificationRequest(identifier: "veille-\(d.key)", content: c,
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: quand, repeats: false)))
        }
    }

    /// Prévient l'élève lorsqu'une réponse IA se termine pendant que Scolar est en arrière-plan.
    static func signalerReponseIA(source: String?, reponse: String, cle: String) async {
        let c = UNMutableNotificationContent()
        c.title = source == "mentor" ? "Mentor a répondu" : "Gemini a répondu"
        let propre = reponse
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        c.body = propre.count > 120 ? String(propre.prefix(119)) + "…" : (propre.isEmpty ? "Ta réponse est prête." : propre)
        c.sound = .default
        c.threadIdentifier = "mentor-reponse"
        c.userInfo = ["onglet": "claude", "cle": cle]
        try? await centre.add(UNNotificationRequest(identifier: "mentor-\(UUID().uuidString)", content: c, trigger: nil))
    }
}

/// Vérification en arrière-plan, quand iOS le décide.
enum Rafraichissement {
    static let identifiant = "com.rayanslm.devoirs.refresh"

    static func programmer() {
        let requete = BGAppRefreshTaskRequest(identifier: identifiant)
        requete.earliestBeginDate = .now.addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(requete)
    }

    static func executer() async {
        programmer()
        if let r = try? await Liaison.devoirs() {
            let devoirs = Suivi.appliquer(r.devoirs)
            await Notifs.signalerNouveaux(devoirs)
            await Notifs.planifierVeille(devoirs)
            WidgetStore.enregistrerDevoirs(devoirs)
        }
        if Liaison.autorise,
           let (statut, data) = try? await Liaison.demander("pronote"),
           statut == 200,
           let recu = try? JSONDecoder().decode(PronoteReponse.self, from: data) {
            try? data.write(to: PronoteStore.fichierCache, options: [.atomic, .completeFileProtection])
            PronoteStore.enregistrerWidgets(recu)
            await Notifs.signalerNouvellesNotes(recu.notes)
            await Notifs.signalerChangementsCours(recu.cours)
            await Notifs.planifierRappelsCours(recu.cours)
            if UserDefaults.standard.bool(forKey: "autoSyncCalendar") {
                let nom = UserDefaults.standard.string(forKey: "calendarName") ?? ""
                let idCal = UserDefaults.standard.string(forKey: "calendarIdentifier") ?? ""
                _ = try? await CalendarSync.shared.synchroniser(
                    recu.cours,
                    nomCalendrier: nom.isEmpty ? "Cours" : nom,
                    identifiantCalendrier: idCal
                )
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
        PontMontre.shared.envoyer()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        PontMontre.shared.activer()
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// Toucher la notification ouvre le devoir ou l'onglet correspondant (notes / cours).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let key = info["key"] as? String
        let cleMentor = info["cle"] as? String
        let onglet = info["onglet"] as? String
        DispatchQueue.main.async {
            if onglet == "claude", let cleMentor, !cleMentor.isEmpty, cleMentor != "general",
               let url = URL(string: "devoirs://mentor/\(cleMentor)") {
                UIApplication.shared.open(url)
            } else if let key, let url = URL(string: "devoirs://devoir/\(key)") {
                UIApplication.shared.open(url)
            } else if let onglet, let url = URL(string: "devoirs://onglet/\(onglet)") {
                UIApplication.shared.open(url)
            }
            completionHandler()
        }
    }
}
