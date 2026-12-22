import Foundation
import WatchConnectivity

/// Envoie les devoirs et les prochains cours à l'app Apple Watch (sans les brouillons HTML, trop lourds).
final class PontMontre: NSObject, WCSessionDelegate {
    static let shared = PontMontre()

    func activer() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    static func donneesDevoirs() -> Data? {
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

    static func donneesCours() -> Data? {
        guard let snap = WidgetStore.charger() else { return nil }
        let aVenir = Array(snap.cours.filter { $0.fin > .now }.sorted { $0.debut < $1.debut }.prefix(15))
        return try? JSONEncoder().encode(aVenir)
    }

    static func chargeComplete() -> [String: Any] {
        var ctx: [String: Any] = [:]
        if let d = donneesDevoirs() { ctx["devoirs"] = d }
        if let c = donneesCours() { ctx["cours"] = c }
        return ctx
    }

    func envoyer() {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        let ctx = PontMontre.chargeComplete()
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled, !ctx.isEmpty else { return }
        try? s.updateApplicationContext(ctx)
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated { envoyer() }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }

    /// La montre demande les devoirs et les cours quand on ouvre l'app.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler(PontMontre.chargeComplete())
    }
}
