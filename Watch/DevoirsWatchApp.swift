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

/// Devoirs et cours reçus de l'iPhone (WatchConnectivity) ou, à défaut, lus directement sur le mini-PC.
@MainActor
@Observable
final class MontreStore {
    var devoirs: [Devoir] = []
    var cours: [WidgetCours] = []
    var chargement = false
    private let recepteur = Recepteur()

    private static var fichierCours: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "cours-watch.json")
    }

    init() {
        if let cache = DevoirsAPI.enCache() { devoirs = cache.devoirs }
        if let data = try? Data(contentsOf: Self.fichierCours),
           let c = try? JSONDecoder().decode([WidgetCours].self, from: data) {
            cours = c
        }
        recepteur.surReception = { [weak self] payload in
            let devoirsData = payload["devoirs"] as? Data
            let coursData = payload["cours"] as? Data
            Task { @MainActor in self?.appliquer(devoirsData: devoirsData, coursData: coursData) }
        }
        recepteur.activer()
    }

    var aFaire: [Devoir] { devoirs.filter { !$0.fait } }

    var prochainCours: WidgetCours? {
        let restants = cours.filter { $0.fin > .now }.sorted { $0.debut < $1.debut }
        return restants.first(where: { !$0.annule }) ?? restants.first
    }

    var parJour: [(date: Date, devoirs: [Devoir])] {
        Dictionary(grouping: devoirs, by: { $0.echeance })
            .sorted { $0.key < $1.key }
            .map { (date: $0.key, devoirs: $0.value.sorted { $0.matiere < $1.matiere }) }
    }

    func appliquer(devoirsData: Data?, coursData: Data?) {
        if let data = devoirsData, let r = try? JSONDecoder().decode(DevoirsResponse.self, from: data) {
            try? data.write(to: DevoirsAPI.fichierCache, options: .atomic)
            withAnimation { devoirs = r.devoirs }
        }
        if let data = coursData, let c = try? JSONDecoder().decode([WidgetCours].self, from: data) {
            try? data.write(to: Self.fichierCours, options: .atomic)
            withAnimation { cours = c }
        }
    }

    func actualiser() async {
        guard !chargement else { return }
        chargement = true
        defer { chargement = false }
        if let payload = await recepteur.demander() {
            appliquer(devoirsData: payload["devoirs"] as? Data, coursData: payload["cours"] as? Data)
        } else if let r = try? await DevoirsAPI.telecharger() {
            withAnimation { devoirs = r.devoirs }
        }
    }
}

final class Recepteur: NSObject, WCSessionDelegate {
    var surReception: (([String: Any]) -> Void)?

    func activer() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func demander() async -> [String: Any]? {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return nil }
        return await withCheckedContinuation { suite in
            s.sendMessage(["demande": "devoirs"], replyHandler: { reponse in
                suite.resume(returning: reponse.isEmpty ? nil : reponse)
            }, errorHandler: { _ in
                suite.resume(returning: nil)
            })
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let ctx = session.receivedApplicationContext
        if !ctx.isEmpty { surReception?(ctx) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if !applicationContext.isEmpty { surReception?(applicationContext) }
    }
}
