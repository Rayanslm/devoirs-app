import Foundation
import Observation
import Security
import SwiftUI

/// Réponse de http://<minipc>:8791/api/pronote.json (générée par serveur/export.py).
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

/// Code d'accès du mini-PC, gardé dans le trousseau.
enum CodeAcces {
    private static let requete: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.rayanslm.devoirs.code",
        kSecAttrAccount as String: "minipc",
    ]

    static var valeur: String {
        get {
            var r = requete
            r[kSecReturnData as String] = true
            var resultat: CFTypeRef?
            guard SecItemCopyMatching(r as CFDictionary, &resultat) == errSecSuccess,
                  let data = resultat as? Data else { return "" }
            return String(decoding: data, as: UTF8.self)
        }
        set {
            SecItemDelete(requete as CFDictionary)
            let code = newValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !code.isEmpty else { return }
            var r = requete
            r[kSecValueData as String] = Data(code.utf8)
            r[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(r as CFDictionary, nil)
        }
    }
}

@MainActor
@Observable
final class PronoteStore {
    enum Etat { case ok, sansCode, codeRefuse, horsLigne }

    var donnees: PronoteReponse?
    var etat = Etat.ok
    private var chargement = false

    private static var fichier: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "pronote.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fichier) {
            donnees = try? JSONDecoder().decode(PronoteReponse.self, from: data)
        }
        if CodeAcces.valeur.isEmpty { etat = .sansCode }
    }

    func actualiser() async {
        guard !chargement else { return }
        let code = CodeAcces.valeur
        guard !code.isEmpty else { etat = .sansCode; return }
        chargement = true
        defer { chargement = false }
        guard var adresse = URLComponents(string: DevoirsAPI.serveur) else { etat = .horsLigne; return }
        adresse.port = 8791
        adresse.path = "/api/pronote.json"
        guard let url = adresse.url else { etat = .horsLigne; return }
        var requete = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        requete.setValue("Bearer \(code)", forHTTPHeaderField: "Authorization")
        do {
            let (data, reponse) = try await URLSession.shared.data(for: requete)
            let statut = (reponse as? HTTPURLResponse)?.statusCode
            if statut == 401 { etat = .codeRefuse; return }
            guard statut == 200 else { etat = .horsLigne; return }
            let recu = try JSONDecoder().decode(PronoteReponse.self, from: data)
            try? data.write(to: Self.fichier, options: [.atomic, .completeFileProtection])
            withAnimation(.snappy) { donnees = recu }
            etat = .ok
        } catch {
            etat = .horsLigne
        }
    }

    // MARK: Lecture

    func notes(_ matiere: MoyenneMatiere) -> [Note] { (donnees?.notes ?? []).filter { $0.groupe == matiere.id } }

    var joursDeCours: [Date] {
        Set((donnees?.cours ?? []).map { Calendar.current.startOfDay(for: $0.dateDebut) }).sorted()
    }

    func cours(le jour: Date) -> [Cours] {
        (donnees?.cours ?? []).filter { Calendar.current.isDate($0.dateDebut, inSameDayAs: jour) }
    }

    func coursActuel(_ maintenant: Date) -> Cours? {
        (donnees?.cours ?? []).first { !$0.annule && $0.dateDebut <= maintenant && maintenant < $0.dateFin }
    }

    /// Cours restants aujourd'hui, sinon ceux du prochain jour de classe.
    var prochainsCours: (jour: Date, cours: [Cours])? {
        let restants = (donnees?.cours ?? []).filter { $0.dateFin > .now }
        guard let premier = restants.first(where: { !$0.annule }) ?? restants.first else { return nil }
        let jour = Calendar.current.startOfDay(for: premier.dateDebut)
        return (jour, restants.filter { Calendar.current.isDate($0.dateDebut, inSameDayAs: jour) })
    }
}
