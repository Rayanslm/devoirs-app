import Foundation

/// Avancement noté sur l'iPhone (PRONOTE reste en lecture seule) : devoirs marqués faits et étapes cochées.
enum Suivi {
    private static let cleFaits = "faitsLocaux"
    private static let cleEtapes = "etapesCochees"

    static var faits: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: cleFaits) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: cleFaits) }
    }

    /// Clé du devoir → textes des étapes cochées.
    static var etapes: [String: [String]] {
        get { UserDefaults.standard.dictionary(forKey: cleEtapes) as? [String: [String]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: cleEtapes) }
    }

    /// Ajoute aux devoirs du serveur ceux marqués faits sur l'iPhone.
    static func appliquer(_ devoirs: [Devoir]) -> [Devoir] {
        let faits = Suivi.faits
        return devoirs.map { d in
            guard faits.contains(d.key) else { return d }
            var d = d
            d.fait = true
            return d
        }
    }
}
