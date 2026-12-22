import Foundation
import SwiftUI

/// Réponse de http://<minipc>:8790/api/devoirs.json (générée par /opt/devoirs-ia/analyse.py).
struct DevoirsResponse: Codable {
    let version: Int
    let misAJour: String
    let devoirs: [Devoir]
}

/// Pièce jointe (PDF, fichier ou lien) attachée par un professeur dans PRONOTE.
struct PieceJointe: Codable, Identifiable, Hashable {
    let nom: String
    let url: String
    let type: String?           // "lien" ou "fichier"

    var id: String { url }
    var estLien: Bool { (type ?? "").lowercased() == "lien" }
}

struct Devoir: Codable, Identifiable, Hashable {
    let id: String              // « #DEV-xxxxxxxx », sert aussi à retrouver le rappel
    let key: String
    let matiere: String
    let matierePronote: String
    let titre: String
    let pourLe: String          // AAAA-MM-JJ
    let consigne: String
    var fait: Bool              // PRONOTE, ou marqué fait sur l'iPhone (voir Suivi)
    let analyse: Bool
    let minutes: Int?
    let categorie: String?      // COURT / MOYEN / LONG
    let faisable: Bool?
    let resume: String
    let raisonNonFaisable: String
    let brouillonHTML: String?
    let sources: [String]
    let url: String
    let brouillonMarkdown: String?
    let alias: [String]?        // identifiants des doublons PRONOTE fusionnés dans ce devoir
    let piecesJointes: [PieceJointe]?
}

extension Devoir {
    static let jourFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var echeance: Date { Devoir.jourFormatter.date(from: pourLe) ?? .distantFuture }

    var dureeTexte: String { minutes.map(Format.duree) ?? "?" }

    var pastille: String {
        switch categorie {
        case "COURT": return "🟢"
        case "MOYEN": return "🟠"
        case "LONG": return "🔴"
        default: return "⚪"
        }
    }

    var couleur: Color {
        switch categorie {
        case "COURT": return .green
        case "MOYEN": return .orange
        case "LONG": return .red
        default: return .gray
        }
    }

    /// Couleur de la matière (`couleur` dépend, elle, de la durée).
    var couleurMatiere: Color { Matiere.couleur(matierePronote) }

    /// Minutes à faire chaque jour d'ici la veille du rendu, arrondies à 5 min.
    /// nil quand répartir n'a pas de sens (devoir court ou à rendre demain).
    var minutesParJour: Int? {
        guard let minutes, minutes > 20, joursRestants > 1 else { return nil }
        return Int((Double(minutes) / Double(joursRestants) / 5).rounded(.up)) * 5
    }

    var symbole: String { Matiere.symbole(matierePronote) }

    /// Tous les identifiants qui désignent ce devoir (doublons compris).
    var identifiants: [String] { [id] + (alias ?? []) }

    var prepare: Bool { analyse && faisable == true }

    var statut: (texte: String, symbole: String, couleur: Color) {
        if fait { return ("Fait", "checkmark.circle.fill", .green) }
        if !analyse { return ("Analyse en cours", "hourglass", .gray) }
        return faisable == true
            ? ("Brouillon prêt", "sparkles", .blue)
            : ("À faire toi-même", "person.fill", .orange)
    }

    var joursRestants: Int {
        Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: echeance).day ?? 0
    }

    var texteJoursRestants: String {
        switch joursRestants {
        case ..<0: return "En retard"
        case 0: return "Aujourd'hui"
        case 1: return "Demain"
        default: return "Dans \(joursRestants) j"
        }
    }

    var etat: String {
        if fait { return "✔ Fait" }
        if !analyse { return "⏳ Analyse en cours" }
        return faisable == true ? "🤖 Brouillon prêt" : "🙋 À faire toi-même"
    }

    // MARK: Rappels

    var titreRappel: String { "⏱️ \(dureeTexte) \(pastille) \(matiere) — \(titre)" }

    var notesRappel: String {
        [resume, "\(etat) : \(url)", "Consigne PRONOTE : \(consigne)", id]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Priorité EventKit : 1 = haute, 5 = moyenne, 9 = basse, 0 = aucune.
    var prioriteRappel: Int {
        switch categorie {
        case "LONG": return 1
        case "MOYEN": return 5
        case "COURT": return 9
        default: return 0
        }
    }

    var composantsEcheance: DateComponents {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: echeance)
        return DateComponents(calendar: Calendar.current, year: c.year, month: c.month, day: c.day)
    }

    static let exemples: [Devoir] = [
        Devoir(id: "#DEV-exemple1", key: "exemple1", matiere: "Français", matierePronote: "FRANCAIS",
               titre: "Recueil de poésie Baudelaire", pourLe: "2027-01-04", consigne: "Faire le recueil de poésie",
               fait: false, analyse: true, minutes: 150, categorie: "LONG", faisable: true,
               resume: "Construire un recueil avec 4 poèmes, une préface et un poème personnel.",
               raisonNonFaisable: "", brouillonHTML: nil, sources: [], url: "", brouillonMarkdown: nil, alias: nil, piecesJointes: nil),
        Devoir(id: "#DEV-exemple2", key: "exemple2", matiere: "Maths", matierePronote: "MATHEMATIQUES",
               titre: "Exercices 12 à 15 p. 84", pourLe: "2027-01-05", consigne: "Ex 12 à 15 p 84",
               fait: false, analyse: true, minutes: 30, categorie: "MOYEN", faisable: true,
               resume: "Quatre exercices sur les fonctions affines.", raisonNonFaisable: "",
               brouillonHTML: nil, sources: [], url: "", brouillonMarkdown: nil, alias: nil, piecesJointes: nil),
    ]
}

/// Couleur, symbole et emoji de chaque matière. Les couleurs sont assez foncées pour porter du texte blanc.
enum Matiere {
    static func couleur(_ code: String) -> Color { teinte(hex(code)) }

    static func hex(_ code: String) -> UInt32 {
        switch code.uppercased() {
        case "FRANCAIS", "CO INTER FRANÇAIS": return 0x5B4BDB
        case "MATHEMATIQUES", "CO INTER MATHS": return 0x0B6FB0
        case "ANGLAIS LV1": return 0xA8327F
        case "SC.PHYS.& PHYS.APPLI": return 0x0C7862
        case "HIST.GEO.EN.MOR.CIV.": return 0xA84B0C
        case "ECONOMIE-GESTION": return 0x7D5A00
        case "ED.PHYSIQUE & SPORT.": return 0x2C7A33
        case "PREVENT.-SANTE-ENV.": return 0xB3303C
        case "ARTS APPL.CULT.ARTIS": return 0x8A3FB0
        default: return 0x44546F
        }
    }

    static func emoji(_ code: String) -> String {
        switch code.uppercased() {
        case "FRANCAIS", "CO INTER FRANÇAIS": return "📚"
        case "MATHEMATIQUES", "CO INTER MATHS": return "📐"
        case "ANGLAIS LV1": return "🌍"
        case "HIST.GEO.EN.MOR.CIV.": return "🗺️"
        case "SC.PHYS.& PHYS.APPLI": return "🧪"
        case "ECONOMIE-GESTION": return "💼"
        case "ED.PHYSIQUE & SPORT.": return "🏃"
        case "ENS.TECHNOL.PROFESS.": return "🛠️"
        case "PREVENT.-SANTE-ENV.": return "🩺"
        case "ARTS APPL.CULT.ARTIS": return "🎨"
        default: return "🎓"
        }
    }

    static func symbole(_ code: String) -> String {
        switch code.uppercased() {
        case "FRANCAIS", "CO INTER FRANÇAIS": return "book.closed.fill"
        case "MATHEMATIQUES", "CO INTER MATHS": return "function"
        case "ANGLAIS LV1": return "globe.europe.africa.fill"
        case "HIST.GEO.EN.MOR.CIV.": return "map.fill"
        case "SC.PHYS.& PHYS.APPLI": return "flask.fill"
        case "ECONOMIE-GESTION": return "chart.bar.fill"
        case "ED.PHYSIQUE & SPORT.": return "figure.run"
        case "ENS.TECHNOL.PROFESS.": return "wrench.and.screwdriver.fill"
        case "PREVENT.-SANTE-ENV.": return "cross.case.fill"
        case "ARTS APPL.CULT.ARTIS": return "paintpalette.fill"
        default: return "graduationcap.fill"
        }
    }

    static func teinte(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

enum Format {
    static func duree(_ m: Int) -> String {
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(String(format: "%02d", m % 60))"
    }

    static func jour(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Aujourd'hui" }
        if cal.isDateInTomorrow(d) { return "Demain" }
        let texte = d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR")))
        return texte.prefix(1).uppercased() + texte.dropFirst()
    }

    static func jourCourt(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Auj." }
        if cal.isDateInTomorrow(d) { return "Demain" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().locale(Locale(identifier: "fr_FR")))
    }
}
