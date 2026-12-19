import SwiftUI
import WatchConnectivity
import Observation

@main
struct DevoirsWatchApp: App {
    @State private var store = MontreStore()

    var body: some Scene {
        WindowGroup {
            ListeMontre()
                .environment(store)
        }
    }
}

/// Devoirs reçus de l'iPhone (WatchConnectivity) ou, à défaut, lus directement sur le mini-PC.
@MainActor
@Observable
final class MontreStore {
    var devoirs: [Devoir] = []
    var chargement = false
    private let recepteur = Recepteur()

    init() {
        if let cache = DevoirsAPI.enCache() { devoirs = cache.devoirs }
        recepteur.surReception = { [weak self] data in
            Task { @MainActor in self?.appliquer(data) }
        }
        recepteur.activer()
    }

    var aFaire: [Devoir] { devoirs.filter { !$0.fait } }

    var parJour: [(date: Date, devoirs: [Devoir])] {
        Dictionary(grouping: devoirs, by: { $0.echeance })
            .sorted { $0.key < $1.key }
            .map { (date: $0.key, devoirs: $0.value.sorted { $0.matiere < $1.matiere }) }
    }

    func appliquer(_ data: Data) {
        guard let r = try? JSONDecoder().decode(DevoirsResponse.self, from: data) else { return }
        try? data.write(to: DevoirsAPI.fichierCache, options: .atomic)
        withAnimation { devoirs = r.devoirs }
    }

    func actualiser() async {
        guard !chargement else { return }
        chargement = true
        defer { chargement = false }
        if let data = await recepteur.demander() {
            appliquer(data)
        } else if let r = try? await DevoirsAPI.telecharger() {
            withAnimation { devoirs = r.devoirs }
        }
    }
}

final class Recepteur: NSObject, WCSessionDelegate {
    var surReception: ((Data) -> Void)?

    func activer() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func demander() async -> Data? {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return nil }
        return await withCheckedContinuation { suite in
            s.sendMessage(["demande": "devoirs"], replyHandler: { reponse in
                suite.resume(returning: reponse["devoirs"] as? Data)
            }, errorHandler: { _ in
                suite.resume(returning: nil)
            })
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let data = session.receivedApplicationContext["devoirs"] as? Data { surReception?(data) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let data = applicationContext["devoirs"] as? Data { surReception?(data) }
    }
}
