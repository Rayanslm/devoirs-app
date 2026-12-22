import ActivityKit
import Foundation
import Observation
import SwiftUI
import WidgetKit

/// Notes, cours et absences (fichier généré par serveur/export.py).
struct PronoteReponse: Codable {
    let version: Int
    let misAJour: String
    let periode: String
    let moyennes: Moyennes
    let notes: [Note]
    let cours: [Cours]
    let absences: [Absence]
    let retards: [Retard]
}

struct Moyennes: Codable {
    let generale: Double?
    let generaleClasse: Double?
    let matieres: [MoyenneMatiere]
}

struct MoyenneMatiere: Codable, Identifiable, Hashable {
    let id: String              // code, plus « #n » quand plusieurs profs notent la même matière
    let code: String
    let nom: String
    let moyenne: Double?
    let classe: Double?
    let sur: Double
}

struct Note: Codable, Identifiable, Hashable {
    let id: String
    let code: String
    let groupe: String          // MoyenneMatiere.id
    let matiere: String
    let note: Double?
    let mention: String         // « Absent », « Non noté »… quand il n'y a pas de note
    let sur: Double
    let coef: Double
    let date: String            // AAAA-MM-JJ
    let commentaire: String
    let classe: Double?
    let min: Double?
    let max: Double?

    var jour: Date { Devoir.jourFormatter.date(from: date) ?? .distantPast }
    /// Note ramenée sur 20, pour le graphique.
    var surVingt: Double? { note.map { sur > 0 ? $0 / sur * 20 : $0 } }
}

struct Cours: Codable, Identifiable, Hashable {
    let id: String
    let code: String
    let matiere: String
    let debut: String
    let fin: String
    let salle: String
    let prof: String
    let annule: Bool
    let statut: String

    var dateDebut: Date { HeureServeur.date(debut) ?? .distantPast }
    var dateFin: Date { HeureServeur.date(fin) ?? .distantPast }
}

struct Absence: Codable, Identifiable, Hashable {
    let id: String
    let debut: String
    let fin: String
    let heures: String
    let justifiee: Bool
    let motif: String
}

struct Retard: Codable, Identifiable, Hashable {
    let id: String
    let date: String
    let minutes: Int
    let justifie: Bool
    let motif: String
}

/// Heures du serveur sans fuseau, à l'heure de Paris.
enum HeureServeur {
    static func date(_ s: String) -> Date? { ISO8601DateFormatter.local.date(from: s) }
}

extension Format {
    private static let francais = Locale(identifier: "fr_FR")

    static func note(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...2)).locale(francais))
    }

    static func moyenne(_ v: Double?) -> String {
        v.map { $0.formatted(.number.precision(.fractionLength(2)).locale(francais)) } ?? "–"
    }

    static func heure(_ d: Date) -> String {
        d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(francais))
    }

    static func jourComplet(_ d: Date) -> String {
        let t = d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(francais))
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    static func jourMois(_ d: Date) -> String {
        d.formatted(.dateTime.day().month(.wide).locale(francais))
    }
}

@MainActor
@Observable
final class PronoteStore {
    enum Etat { case ok, nonAutorise, refuse, horsLigne }

    var donnees: PronoteReponse?
    var etat = Etat.ok
    var dernierBilanCalendrier: String?
    var coursEpingleId: String?
    private var chargement = false

    nonisolated static var fichierCache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "pronote.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fichierCache) {
            donnees = try? JSONDecoder().decode(PronoteReponse.self, from: data)
        }
        coursEpingleId = Activity<CoursEnCoursAttributes>.activities.first?.attributes.coursId
        if !Liaison.autorise { etat = .nonAutorise }
    }

    func actualiser() async {
        guard !chargement else { return }
        guard Liaison.autorise else { etat = .nonAutorise; return }
        chargement = true
        defer { chargement = false }
        do {
            let (statut, data) = try await Liaison.demander("pronote")
            guard statut == 200 else { etat = .horsLigne; return }
            let recu = try JSONDecoder().decode(PronoteReponse.self, from: data)
            try? data.write(to: Self.fichierCache, options: [.atomic, .completeFileProtection])
            withAnimation(.snappy) { donnees = recu }
            Self.enregistrerWidgets(recu)
            WidgetCenter.shared.reloadAllTimelines()
            PontMontre.shared.envoyer()
            etat = .ok
            await Notifs.signalerNouvellesNotes(recu.notes)
            await Notifs.signalerChangementsCours(recu.cours)
            await Notifs.planifierRappelsCours(recu.cours)
            await verifierCoursLiveAutomatique()
            if UserDefaults.standard.bool(forKey: "autoSyncCalendar") {
                await synchroniserCalendrier(silencieux: true)
            }
        } catch Liaison.Erreur.nonAutorise {
            etat = .nonAutorise
        } catch Liaison.Erreur.refuse {
            etat = .refuse
        } catch {
            etat = .horsLigne
        }
    }

    /// Synchronise les cours dans l'app Calendrier d'iOS.
    @discardableResult
    func synchroniserCalendrier(silencieux: Bool) async -> String? {
        let cours = donnees?.cours ?? []
        guard !cours.isEmpty else {
            let msg = "Aucun cours à synchroniser"
            if !silencieux { dernierBilanCalendrier = msg }
            return silencieux ? nil : msg
        }
        let nom = UserDefaults.standard.string(forKey: "calendarName") ?? ""
        let idCal = UserDefaults.standard.string(forKey: "calendarIdentifier") ?? ""
        do {
            let b = try await CalendarSync.shared.synchroniser(
                cours,
                nomCalendrier: nom.isEmpty ? "Cours" : nom,
                identifiantCalendrier: idCal
            )
            var parties: [String] = []
            if b.crees > 0 { parties.append("\(b.crees) ajouté\(b.crees > 1 ? "s" : "")") }
            if b.modifies > 0 { parties.append("\(b.modifies) mis à jour") }
            if b.supprimes > 0 { parties.append("\(b.supprimes) supprimé\(b.supprimes > 1 ? "s" : "")") }
            let cible = b.nomCalendrier.isEmpty ? "Calendrier" : "Calendrier « \(b.nomCalendrier) »"
            let msg = parties.isEmpty ? "\(cible) à jour" : "\(cible) : " + parties.joined(separator: ", ")
            dernierBilanCalendrier = msg
            return (!parties.isEmpty || !silencieux) ? msg : nil
        } catch {
            dernierBilanCalendrier = error.localizedDescription
            return error.localizedDescription
        }
    }

    /// Efface l'autorisation et les notes gardées sur l'iPhone.
    func oublier() {
        Liaison.oublier()
        try? FileManager.default.removeItem(at: Self.fichierCache)
        donnees = nil
        WidgetStore.effacerPronote()
        WidgetCenter.shared.reloadAllTimelines()
        etat = .nonAutorise
    }

    nonisolated static func enregistrerWidgets(_ d: PronoteReponse) {
        let notes = d.notes.prefix(12).map {
            WidgetNote(id: $0.id, code: $0.code, matiere: $0.matiere, note: $0.note,
                       mention: $0.mention, sur: $0.sur, date: $0.jour, commentaire: $0.commentaire)
        }
        let cours = d.cours.map {
            WidgetCours(id: $0.id, code: $0.code, matiere: $0.matiere, debut: $0.dateDebut,
                        fin: $0.dateFin, salle: $0.salle, prof: $0.prof, annule: $0.annule, statut: $0.statut)
        }
        let aJustifier = d.absences.filter { !$0.justifiee }.count + d.retards.filter { !$0.justifie }.count
        WidgetStore.enregistrerPronote(
            periode: d.periode,
            moyenneGenerale: d.moyennes.generale,
            moyenneClasse: d.moyennes.generaleClasse,
            notes: Array(notes),
            cours: cours,
            absencesNonJustifiees: aJustifier
        )
    }


    // MARK: Live Activity du cours en cours

    /// Épingle un cours (en cours ou imminent) sur l'écran verrouillé et la Dynamic Island.
    @discardableResult
    func epinglerCours(_ cours: Cours) async -> String? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return "Active les Activités en direct dans Réglages › Scolar"
        }
        await desepinglerCours()
        let suivant = prochainCoursApres(cours)
        let debutEffectif = min(cours.dateDebut, .now)
        let attributs = CoursEnCoursAttributes(
            coursId: cours.id,
            matiere: cours.matiere,
            code: cours.code,
            salle: cours.salle,
            prof: cours.prof,
            symbole: Matiere.symbole(cours.code)
        )
        let etat = CoursEnCoursAttributes.ContentState(
            debut: debutEffectif,
            fin: cours.dateFin,
            prochainCours: suivant?.matiere ?? "",
            prochaineSalle: suivant?.salle ?? ""
        )
        do {
            _ = try Activity.request(
                attributes: attributs,
                content: ActivityContent(state: etat, staleDate: cours.dateFin.addingTimeInterval(300)),
                pushType: nil
            )
            coursEpingleId = cours.id
            return "Cours épinglé sur l'écran verrouillé"
        } catch {
            return "Impossible d'épingler le cours"
        }
    }

    func desepinglerCours() async {
        for activite in Activity<CoursEnCoursAttributes>.activities {
            await activite.end(nil, dismissalPolicy: .immediate)
        }
        coursEpingleId = nil
    }

    func verifierCoursLiveAutomatique() async {
        let autoActif = UserDefaults.standard.object(forKey: "autoLiveActivityCours") as? Bool ?? true
        guard autoActif, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let maintenant = Date.now
        if let actif = (donnees?.cours ?? []).first(where: { !$0.annule && $0.dateDebut <= maintenant && maintenant < $0.dateFin }) {
            if coursEpingleId != actif.id {
                _ = await epinglerCours(actif)
            }
        } else if coursEpingleId != nil {
            await desepinglerCours()
        }
    }

    private func prochainCoursApres(_ cours: Cours) -> Cours? {
        let cal = Calendar.current
        return (donnees?.cours ?? [])
            .filter { !$0.annule && $0.id != cours.id && $0.dateDebut >= cours.dateFin && cal.isDate($0.dateDebut, inSameDayAs: cours.dateDebut) }
            .sorted { $0.dateDebut < $1.dateDebut }
            .first
    }

    // MARK: Lecture

    func notes(_ matiere: MoyenneMatiere) -> [Note] { (donnees?.notes ?? []).filter { $0.groupe == matiere.id } }

    func matiere(pour note: Note) -> MoyenneMatiere? {
        guard let matieres = donnees?.moyennes.matieres else { return nil }
        return matieres.first(where: { $0.id == note.groupe })
            ?? matieres.first(where: { $0.code == note.code })
            ?? matieres.first(where: { $0.nom == note.matiere })
    }

    var joursDeCours: [Date] {
        Set((donnees?.cours ?? []).map { Calendar.current.startOfDay(for: $0.dateDebut) }).sorted()
    }

    func cours(le jour: Date) -> [Cours] {
        (donnees?.cours ?? []).filter { Calendar.current.isDate($0.dateDebut, inSameDayAs: jour) }
    }

    /// Cours restants aujourd'hui, sinon ceux du prochain jour de classe.
    var prochainsCours: (jour: Date, cours: [Cours])? {
        let restants = (donnees?.cours ?? []).filter { $0.dateFin > .now }
        guard let premier = restants.first(where: { !$0.annule }) ?? restants.first else { return nil }
        let jour = Calendar.current.startOfDay(for: premier.dateDebut)
        return (jour, restants.filter { Calendar.current.isDate($0.dateDebut, inSameDayAs: jour) })
    }
}
