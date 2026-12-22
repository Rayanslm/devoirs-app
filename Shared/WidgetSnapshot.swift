import Foundation
import SwiftUI

/// Cours simplifié partagé entre l'app et les widgets iOS.
struct WidgetCours: Codable, Identifiable, Hashable {
    let id: String
    let code: String
    let matiere: String
    let debut: Date
    let fin: Date
    let salle: String
    let prof: String
    let annule: Bool
    let statut: String

    var dureeMinutes: Int { max(0, Int(fin.timeIntervalSince(debut) / 60)) }
}

/// Note simplifiée partagée entre l'app et les widgets iOS.
struct WidgetNote: Codable, Identifiable, Hashable {
    let id: String
    let code: String
    let matiere: String
    let note: Double?
    let mention: String
    let sur: Double
    let date: Date
    let commentaire: String

    var surVingt: Double? { note.map { sur > 0 ? $0 / sur * 20 : $0 } }
}

/// Instantané des données PRONOTE et Devoirs partagé avec les widgets.
struct WidgetSnapshot: Codable {
    var misAJour: Date
    var periode: String
    var moyenneGenerale: Double?
    var moyenneClasse: Double?
    var notes: [WidgetNote]
    var cours: [WidgetCours]
    var devoirs: [Devoir]
    var absencesNonJustifiees: Int

    var aFaire: [Devoir] {
        let debutJour = Calendar.current.startOfDay(for: .now)
        return devoirs
            .filter { !$0.fait && $0.echeance >= debutJour }
            .sorted { ($0.echeance, -($0.minutes ?? 0)) < ($1.echeance, -($1.minutes ?? 0)) }
    }

    /// Cours en cours ou prochain cours non annulé (sinon le premier restant).
    func prochainCours(a date: Date = .now) -> WidgetCours? {
        let restants = cours.filter { $0.fin > date }.sorted { $0.debut < $1.debut }
        return restants.first(where: { !$0.annule }) ?? restants.first
    }

    /// Cours du jour du prochain cours (aujourd'hui s'il en reste, sinon le prochain jour de classe).
    func coursDuProchainJour(a date: Date = .now) -> (jour: Date, cours: [WidgetCours])? {
        let restants = cours.filter { $0.fin > date }.sorted { $0.debut < $1.debut }
        guard let premier = restants.first(where: { !$0.annule }) ?? restants.first else { return nil }
        let jour = Calendar.current.startOfDay(for: premier.debut)
        let duJour = restants.filter { Calendar.current.isDate($0.debut, inSameDayAs: jour) }
        return (jour, duJour)
    }

    static var exemple: WidgetSnapshot {
        let cal = Calendar.current
        let debut = cal.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
        return WidgetSnapshot(
            misAJour: .now,
            periode: "Trimestre 2",
            moyenneGenerale: 15.84,
            moyenneClasse: 13.42,
            notes: [
                WidgetNote(id: "n1", code: "MATHEMATIQUES", matiere: "Mathématiques", note: 17.5, mention: "", sur: 20, date: .now, commentaire: "DS Fonctions"),
                WidgetNote(id: "n2", code: "FRANCAIS", matiere: "Français", note: 15, mention: "", sur: 20, date: .now.addingTimeInterval(-86_400), commentaire: "Commentaire"),
                WidgetNote(id: "n3", code: "SC.PHYS.& PHYS.APPLI", matiere: "Physique-Chimie", note: 16, mention: "", sur: 20, date: .now.addingTimeInterval(-172_800), commentaire: "TP Optique"),
            ],
            cours: [
                WidgetCours(id: "c1", code: "MATHEMATIQUES", matiere: "Mathématiques", debut: debut, fin: debut.addingTimeInterval(3600), salle: "B204", prof: "M. Martin", annule: false, statut: ""),
                WidgetCours(id: "c2", code: "SC.PHYS.& PHYS.APPLI", matiere: "Physique-Chimie", debut: debut.addingTimeInterval(3900), fin: debut.addingTimeInterval(7500), salle: "Labo 2", prof: "Mme Petit", annule: false, statut: ""),
                WidgetCours(id: "c3", code: "ANGLAIS LV1", matiere: "Anglais LV1", debut: debut.addingTimeInterval(10800), fin: debut.addingTimeInterval(14400), salle: "A108", prof: "M. Smith", annule: false, statut: ""),
            ],
            devoirs: Devoir.exemples,
            absencesNonJustifiees: 0
        )
    }
}

/// Stockage partagé App Group (avec compatibilité SideStore ALTAppGroups et repli cache local).
enum WidgetStore {
    private static let groupesCandidats: [String] = {
        var liste: [String] = []
        if let alt = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            liste.append(contentsOf: alt)
        }
        liste.append("group.com.rayanslm.devoirs.D9U8KQLD9B")
        liste.append("group.com.rayanslm.devoirs")
        return liste
    }()

    /// Dossier partagé entre l'app et l'extension Widget quand l'App Group est disponible, sinon cache local.
    static var dossierPartage: URL {
        for id in groupesCandidats {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
                return url
            }
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    private static var fichier: URL { dossierPartage.appending(path: "widget-snapshot.json") }

    static func lire() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: fichier) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func enregistrerDevoirs(_ devoirs: [Devoir]) {
        var courant = lire() ?? WidgetSnapshot(
            misAJour: .now, periode: "", moyenneGenerale: nil, moyenneClasse: nil,
            notes: [], cours: [], devoirs: [], absencesNonJustifiees: 0
        )
        courant.devoirs = devoirs
        courant.misAJour = .now
        ecrire(courant)
    }

    static func enregistrerPronote(
        periode: String,
        moyenneGenerale: Double?,
        moyenneClasse: Double?,
        notes: [WidgetNote],
        cours: [WidgetCours],
        absencesNonJustifiees: Int
    ) {
        var courant = lire() ?? WidgetSnapshot(
            misAJour: .now, periode: "", moyenneGenerale: nil, moyenneClasse: nil,
            notes: [], cours: [], devoirs: [], absencesNonJustifiees: 0
        )
        courant.periode = periode
        courant.moyenneGenerale = moyenneGenerale
        courant.moyenneClasse = moyenneClasse
        courant.notes = notes
        courant.cours = cours
        courant.absencesNonJustifiees = absencesNonJustifiees
        courant.misAJour = .now
        ecrire(courant)
    }

    static func effacerPronote() {
        guard var courant = lire() else { return }
        courant.periode = ""
        courant.moyenneGenerale = nil
        courant.moyenneClasse = nil
        courant.notes = []
        courant.cours = []
        courant.absencesNonJustifiees = 0
        courant.misAJour = .now
        ecrire(courant)
    }

    private static func ecrire(_ snapshot: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fichier, options: .atomic)
    }
}
