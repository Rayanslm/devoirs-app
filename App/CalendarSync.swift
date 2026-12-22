import EventKit

enum CalendarSyncError: LocalizedError {
    case refuse
    case aucuneSource

    var errorDescription: String? {
        switch self {
        case .refuse:
            return "Accès à Calendrier refusé. Autorise-le dans Réglages › Apps › Scolar › Calendriers."
        case .aucuneSource:
            return "Aucun calendrier modifiable trouvé sur cet iPhone."
        }
    }
}

/// Option affichée dans Réglages pour choisir un calendrier cible.
struct OptionCalendrier: Identifiable, Hashable {
    let id: String
    let titre: String
    let source: String

    var libelle: String {
        source.isEmpty ? titre : "\(titre) (\(source))"
    }
}

/// Synchronise les cours PRONOTE dans un calendrier dédié ou existant.
/// Chaque événement porte l'identifiant « #COURS-<id> » à la fin de ses notes pour éviter les doublons
/// et ne jamais toucher aux événements personnels de l'utilisateur.
@MainActor
final class CalendarSync {
    static let shared = CalendarSync()
    private let store = EKEventStore()
    private static let marqueur = "#COURS-"

    struct Bilan {
        var crees = 0
        var modifies = 0
        var supprimes = 0
        var nomCalendrier = ""
    }

    /// Liste les calendriers modifiables de l'iPhone. Ne demande pas la permission si `demanderAcces` est faux.
    func calendriersModifiables(demanderAcces: Bool = false) async -> [OptionCalendrier] {
        let statut = EKEventStore.authorizationStatus(for: .event)
        if statut != .fullAccess {
            guard demanderAcces, (try? await store.requestFullAccessToEvents()) == true else {
                return []
            }
        }
        return store.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
            .map { OptionCalendrier(id: $0.calendarIdentifier, titre: $0.title, source: $0.source.title) }
    }

    func synchroniser(_ cours: [Cours], nomCalendrier: String, identifiantCalendrier: String = "") async throws -> Bilan {
        guard try await store.requestFullAccessToEvents() else { throw CalendarSyncError.refuse }
        let nom = nomCalendrier.trimmingCharacters(in: .whitespacesAndNewlines)
        let cal = try calendrier(nomme: nom.isEmpty ? "Cours" : nom, identifiant: identifiantCalendrier)

        let valides = cours.filter { $0.dateDebut > .distantPast && $0.dateFin > $0.dateDebut }
        guard let premier = valides.map(\.dateDebut).min(),
              let dernier = valides.map(\.dateFin).max() else {
            return Bilan(nomCalendrier: cal.title)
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

        var bilan = Bilan(nomCalendrier: cal.title)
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

    private func calendrier(nomme nom: String, identifiant: String) throws -> EKCalendar {
        // 1. Calendrier explicitement choisi par l'utilisateur dans Réglages
        if !identifiant.isEmpty,
           let choisi = store.calendar(withIdentifier: identifiant),
           choisi.allowsContentModifications {
            return choisi
        }

        let modifiables = store.calendars(for: .event).filter(\.allowsContentModifications)

        // 2. Calendrier existant portant déjà le nom souhaité
        if let existant = modifiables.first(where: { $0.title.localizedCaseInsensitiveCompare(nom) == .orderedSame }) {
            return existant
        }

        // 3. Essayer de créer le calendrier dédié sur les comptes qui l'autorisent (iCloud > local > autres CalDAV)
        var candidates: [EKSource] = []
        var vus = Set<String>()
        func ajouter(_ sources: [EKSource]) {
            for s in sources where s.sourceType != .subscribed && s.sourceType != .birthdays {
                if vus.insert(s.sourceIdentifier).inserted {
                    candidates.append(s)
                }
            }
        }
        ajouter(store.sources.filter { $0.sourceType == .calDAV && $0.title.localizedCaseInsensitiveContains("icloud") })
        ajouter(store.sources.filter { $0.sourceType == .local })
        ajouter(store.sources.filter { $0.sourceType == .calDAV })
        if let defaut = store.defaultCalendarForNewEvents?.source {
            ajouter([defaut])
        }
        ajouter(store.sources)

        for source in candidates {
            let nouveau = EKCalendar(for: .event, eventStore: store)
            nouveau.title = nom
            nouveau.cgColor = CGColor(red: 0.23, green: 0.35, blue: 0.85, alpha: 1)
            nouveau.source = source
            do {
                try store.saveCalendar(nouveau, commit: true)
                return nouveau
            } catch {
                // Certains comptes (Google, Exchange) refusent la création de calendriers : on tente le suivant.
                continue
            }
        }

        // 4. Repli sûr : calendrier par défaut modifiable (ou premier modifiable).
        // Les événements sont balisés #COURS-<id>, donc les événements personnels ne sont jamais touchés.
        if let defaut = store.defaultCalendarForNewEvents, defaut.allowsContentModifications {
            return defaut
        }
        if let premier = modifiables.first {
            return premier
        }
        throw CalendarSyncError.aucuneSource
    }
}
