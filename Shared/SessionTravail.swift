import ActivityKit
import Foundation
import SwiftUI

/// Live Activity « session de travail » : minuteur sur l'écran verrouillé et la Dynamic Island.
struct SessionTravailAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var debut: Date
        var fin: Date          // début + temps estimé
    }

    let devoirKey: String
    let matiere: String
    let titre: String
    let symbole: String
    let categorie: String      // COURT / MOYEN / LONG
    let minutes: Int
    let prepare: Bool
}

extension SessionTravailAttributes {
    var couleur: Color {
        switch categorie {
        case "COURT": return .green
        case "MOYEN": return .orange
        case "LONG": return .red
        default: return .blue
        }
    }
}

/// Live Activity « cours en cours » : temps restant, salle et prochain cours sur l'écran verrouillé et la Dynamic Island.
struct CoursEnCoursAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var debut: Date
        var fin: Date
        var prochainCours: String
        var prochaineSalle: String
    }

    let coursId: String
    let matiere: String
    let code: String
    let salle: String
    let prof: String
    let symbole: String
}

extension CoursEnCoursAttributes {
    var couleur: Color { Matiere.couleur(code) }
}
