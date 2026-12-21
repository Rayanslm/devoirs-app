import Foundation
import WatchConnectivity

/// Envoie les devoirs à l'app Apple Watch (sans les brouillons HTML, trop lourds).
final class PontMontre: NSObject, WCSessionDelegate {
    static let shared = PontMontre()

    func activer() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    static func donnees() -> Data? {
        guard let data = try? Data(contentsOf: DevoirsAPI.fichierCache),
              var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let devoirs = json["devoirs"] as? [[String: Any]] else { return nil }
        let faits = Suivi.faits
        json["devoirs"] = devoirs.map { d -> [String: Any] in
            var d = d
            d["brouillonHTML"] = nil
            if let cle = d["key"] as? String, faits.contains(cle) { d["fait"] = true }
            return d
        }
        return try? JSONSerialization.data(withJSONObject: json)
    }

    func envoyer() {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled, let data = PontMontre.donnees() else { return }
        try? s.updateApplicationContext(["devoirs": data])
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated { envoyer() }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }

    /// La montre demande les devoirs quand on ouvre l'app.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler(PontMontre.donnees().map { ["devoirs": $0] } ?? [:])
    }
}
