import SwiftUI
import WidgetKit
import Observation

@main
struct DevoirsApp: App {
    @State private var store = DevoirsStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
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
    var messageSynchro: String?

    init() {
        if let cache = DevoirsAPI.enCache() {
            devoirs = cache.devoirs
            misAJour = cache.misAJour
        }
    }

    var aFaire: [Devoir] { devoirs.filter { !$0.fait } }
    var totalMinutes: Int { aFaire.compactMap(\.minutes).reduce(0, +) }

    /// Devoirs groupés par date de rendu.
    var parJour: [(date: Date, devoirs: [Devoir])] {
        Dictionary(grouping: devoirs, by: { $0.echeance })
            .sorted { $0.key < $1.key }
            .map { (date: $0.key, devoirs: $0.value.sorted { $0.matiere < $1.matiere }) }
    }

    var texteMiseAJour: String {
        guard let misAJour, let date = ISO8601DateFormatter.local.date(from: misAJour) else { return "Jamais synchronisé" }
        let rel = date.formatted(.relative(presentation: .named).locale(Locale(identifier: "fr_FR")))
        return horsLigne ? "Hors de la maison · données de \(rel)" : "Mis à jour \(rel)"
    }

    func actualiser(synchroniserRappels: Bool) async {
        chargement = true
        defer { chargement = false }
        do {
            let r = try await DevoirsAPI.telecharger()
            devoirs = r.devoirs
            misAJour = r.misAJour
            horsLigne = false
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            horsLigne = true
        }
        if synchroniserRappels { await synchroniser() }
    }

    func synchroniser() async {
        let liste = UserDefaults.standard.string(forKey: "remindersList") ?? "Devoirs"
        do {
            let b = try await RemindersSync.shared.synchroniser(devoirs, liste: liste.isEmpty ? "Devoirs" : liste)
            if b.crees + b.modifies + b.termines == 0 {
                messageSynchro = "Rappels déjà à jour"
            } else {
                messageSynchro = "Rappels : \(b.crees) ajouté(s), \(b.modifies) mis à jour, \(b.termines) terminé(s)"
            }
        } catch {
            messageSynchro = error.localizedDescription
        }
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
