import Foundation
import UserNotifications
import BackgroundTasks
import WidgetKit
import UIKit

/// Notifications locales de l'app (pas de serveur push : compte Apple gratuit).
/// - « Nouveau devoir » dès qu'un devoir analysé apparaît, avec l'état du brouillon ;
/// - rappel la veille du rendu à 18 h.
enum Notifs {
    static var centre: UNUserNotificationCenter { .current() }
    static var nouveauxActives: Bool { UserDefaults.standard.object(forKey: "notifNouveaux") as? Bool ?? true }
    static var veilleActive: Bool { UserDefaults.standard.object(forKey: "notifVeille") as? Bool ?? true }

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
}

/// Vérification en arrière-plan (quand iOS le décide, et seulement sur le Wi-Fi de la maison).
enum Rafraichissement {
    static let identifiant = "com.rayanslm.devoirs.refresh"

    static func programmer() {
        let requete = BGAppRefreshTaskRequest(identifier: identifiant)
        requete.earliestBeginDate = .now.addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(requete)
    }

    static func executer() async {
        programmer()
        guard let r = try? await DevoirsAPI.telecharger() else { return }
        let devoirs = Suivi.appliquer(r.devoirs)
        await Notifs.signalerNouveaux(devoirs)
        await Notifs.planifierVeille(devoirs)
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

    /// Toucher la notification ouvre le devoir.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let key = response.notification.request.content.userInfo["key"] as? String
        DispatchQueue.main.async {
            if let key, let url = URL(string: "devoirs://devoir/\(key)") {
                UIApplication.shared.open(url)
            }
            completionHandler()
        }
    }
}
