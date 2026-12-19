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
