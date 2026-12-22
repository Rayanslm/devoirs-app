import EventKit

enum CalendarSyncError: LocalizedError {
    case refuse
    case aucuneSource

    var errorDescription: String? {
        switch self {
        case .refuse:
            return "Accès à Calendrier refusé. Autorise-le dans Réglages › Apps › Mon Pronote › Calendriers."
        case .aucuneSource:
            return "Impossible de créer le calendrier (aucun compte Calendrier trouvé)."
        }
    }
}

/// Synchronise les cours PRONOTE dans un calendrier dédié.
/// Chaque événement porte l'identifiant « #COURS-<id> » à la fin de ses notes pour éviter les doublons.
@MainActor
final class CalendarSync {
    static let shared = CalendarSync()
    private let store = EKEventStore()
    private static let marqueur = "#COURS-"

    struct Bilan {
        var crees = 0
        var modifies = 0
        var supprimes = 0
    }

    func synchroniser(_ cours: [Cours], nomCalendrier: String) async throws -> Bilan {
        guard try await store.requestFullAccessToEvents() else { throw CalendarSyncError.refuse }
        let nom = nomCalendrier.trimmingCharacters(in: .whitespacesAndNewlines)
        let cal = try calendrier(nomme: nom.isEmpty ? "Cours" : nom)

        let valides = cours.filter { $0.dateDebut > .distantPast && $0.dateFin > $0.dateDebut }
        guard let premier = valides.map(\.dateDebut).min(),
              let dernier = valides.map(\.dateFin).max() else {
            return Bilan()
        }

        let debutFenetre = Calendar.current.startOfDay(for: premier)
        let finFenetre = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: dernier)) ?? dernier
        let predicat = store.predicateForEvents(withStart: debutFenetre, end: finFenetre, calendars: [cal])
        let existants = store.events(matching: predicat)

        var parCle: [String: [EKEvent]] = [:]
        for ev in existants {
            if let cle = identifiantCours(dans: ev.notes) {
                parCle[cle, default: []].append(ev)
            }
        }

        var bilan = Bilan()
        var clesActives = Set<String>()

        for c in valides {
            clesActives.insert(c.id)
            let titre = c.annule ? "[Annulé] \(c.matiere)" : c.matiere
            let lieu: String? = c.salle.isEmpty ? nil : c.salle
            let notes = construireNotes(c)
            let dispo: EKEventAvailability = c.annule ? .free : .busy

            let trouves = parCle[c.id] ?? []
            for doublon in trouves.dropFirst() {
                try store.remove(doublon, span: .thisEvent, commit: false)
                bilan.supprimes += 1
            }

            if let ev = trouves.first {
                var change = false
                if ev.title != titre { ev.title = titre; change = true }
                if (ev.location ?? "") != (lieu ?? "") { ev.location = lieu; change = true }
                if ev.startDate != c.dateDebut { ev.startDate = c.dateDebut; change = true }
                if ev.endDate != c.dateFin { ev.endDate = c.dateFin; change = true }
                if (ev.notes ?? "") != notes { ev.notes = notes; change = true }
                if ev.availability != dispo { ev.availability = dispo; change = true }
                if change {
                    try store.save(ev, span: .thisEvent, commit: false)
                    bilan.modifies += 1
                }
            } else {
                let ev = EKEvent(eventStore: store)
                ev.calendar = cal
                ev.title = titre
                ev.location = lieu
                ev.startDate = c.dateDebut
                ev.endDate = c.dateFin
                ev.notes = notes
                ev.availability = dispo
                try store.save(ev, span: .thisEvent, commit: false)
                bilan.crees += 1
            }
        }

        // Supprimer les anciens cours qui ne figurent plus dans l'emploi du temps sur cette période
        for (cle, events) in parCle where !clesActives.contains(cle) {
            for ev in events {
                try store.remove(ev, span: .thisEvent, commit: false)
                bilan.supprimes += 1
            }
        }

        try store.commit()
        return bilan
    }

    private func construireNotes(_ c: Cours) -> String {
        var lignes: [String] = []
        if !c.prof.isEmpty { lignes.append("Professeur : \(c.prof)") }
        if !c.statut.isEmpty { lignes.append("Statut : \(c.statut)") }
        lignes.append("\(Self.marqueur)\(c.id)")
        return lignes.joined(separator: "\n")
    }

    private func identifiantCours(dans notes: String?) -> String? {
        guard let notes, let range = notes.range(of: Self.marqueur) else { return nil }
        let reste = notes[range.upperBound...]
        let fin = reste.firstIndex(where: \.isNewline) ?? reste.endIndex
        let id = String(reste[..<fin]).trimmingCharacters(in: .whitespaces)
        return id.isEmpty ? nil : id
    }

    private func calendrier(nomme nom: String) throws -> EKCalendar {
        if let existant = store.calendars(for: .event).first(where: { $0.title == nom && $0.allowsContentModifications }) {
            return existant
        }
        let nouveau = EKCalendar(for: .event, eventStore: store)
        nouveau.title = nom
        nouveau.cgColor = CGColor(red: 0.23, green: 0.35, blue: 0.85, alpha: 1)
        guard let source = store.defaultCalendarForNewEvents?.source
                ?? store.sources.first(where: { $0.sourceType == .calDAV })
                ?? store.sources.first(where: { $0.sourceType == .local }) else {
            throw CalendarSyncError.aucuneSource
        }
        nouveau.source = source
        try store.saveCalendar(nouveau, commit: true)
        return nouveau
    }
}
