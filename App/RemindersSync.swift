import EventKit

enum SyncError: LocalizedError {
    case refuse
    case aucuneSource

    var errorDescription: String? {
        switch self {
        case .refuse:
            return "Accès à Rappels refusé. Autorise-le dans Réglages › Apps › Devoirs › Rappels."
        case .aucuneSource:
            return "Impossible de créer la liste de rappels (aucun compte Rappels trouvé)."
        }
    }
}

/// Crée, met à jour et coche les rappels. Un rappel est relié à son devoir par l'identifiant
/// « #DEV-xxxxxxxx » écrit à la fin de sa note.
@MainActor
final class RemindersSync {
    static let shared = RemindersSync()
    private let store = EKEventStore()

    struct Bilan {
        var crees = 0
        var modifies = 0
        var termines = 0
        var doublons = 0
    }

    func synchroniser(_ devoirs: [Devoir], liste: String, rouvrir: String? = nil) async throws -> Bilan {
        guard try await store.requestFullAccessToReminders() else { throw SyncError.refuse }
        let calendrier = try calendrier(nomme: liste)
        let existants = await rappels(dans: calendrier)
        var bilan = Bilan()

        var dejaVus = Set<String>()

        for devoir in devoirs {
            // tous les rappels de ce devoir (son identifiant ou celui d'un doublon PRONOTE fusionné)
            let lies = existants.filter { r in
                let notes = r.notes ?? ""
                return devoir.identifiants.contains { notes.contains($0) }
            }
            .filter { !dejaVus.contains($0.calendarItemIdentifier) }
            .sorted { a, b in
                // on garde de préférence celui qui porte l'identifiant principal
                ((a.notes ?? "").contains(devoir.id) ? 0 : 1) < ((b.notes ?? "").contains(devoir.id) ? 0 : 1)
            }
            lies.forEach { dejaVus.insert($0.calendarItemIdentifier) }

            // doublons : on ne garde qu'un rappel par devoir
            for doublon in lies.dropFirst() {
                try store.remove(doublon, commit: false)
                bilan.doublons += 1
            }

            if let rappel = lies.first {
                var change = false
                if devoir.fait {
                    if !rappel.isCompleted {
                        rappel.isCompleted = true
                        bilan.termines += 1
                        change = true
                    }
                } else {
                    if devoir.key == rouvrir, rappel.isCompleted { rappel.isCompleted = false; change = true }
                    if rappel.title != devoir.titreRappel { rappel.title = devoir.titreRappel; change = true }
                    if rappel.notes != devoir.notesRappel { rappel.notes = devoir.notesRappel; change = true }
                    if rappel.priority != devoir.prioriteRappel { rappel.priority = devoir.prioriteRappel; change = true }
                    let due = devoir.composantsEcheance
                    let actuel = rappel.dueDateComponents
                    if actuel?.year != due.year || actuel?.month != due.month || actuel?.day != due.day {
                        rappel.dueDateComponents = due
                        change = true
                    }
                    if rappel.url == nil, let url = URL(string: devoir.url) { rappel.url = url; change = true }
                    if change { bilan.modifies += 1 }
                }
                if change { try store.save(rappel, commit: false) }
            } else if !devoir.fait {
                let rappel = EKReminder(eventStore: store)
                rappel.calendar = calendrier
                rappel.title = devoir.titreRappel
                rappel.notes = devoir.notesRappel
                rappel.url = URL(string: devoir.url)
                rappel.priority = devoir.prioriteRappel
                rappel.dueDateComponents = devoir.composantsEcheance
                try store.save(rappel, commit: false)
                bilan.crees += 1
            }
        }
        try store.commit()
        return bilan
    }

    private func calendrier(nomme nom: String) throws -> EKCalendar {
        if let existant = store.calendars(for: .reminder).first(where: { $0.title == nom }) {
            return existant
        }
        let nouveau = EKCalendar(for: .reminder, eventStore: store)
        nouveau.title = nom
        nouveau.cgColor = CGColor(red: 0.04, green: 0.52, blue: 1.0, alpha: 1)
        guard let source = store.defaultCalendarForNewReminders()?.source
                ?? store.sources.first(where: { $0.sourceType == .calDAV })
                ?? store.sources.first(where: { $0.sourceType == .local }) else {
            throw SyncError.aucuneSource
        }
        nouveau.source = source
        try store.saveCalendar(nouveau, commit: true)
        return nouveau
    }

    private func rappels(dans calendrier: EKCalendar) async -> [EKReminder] {
        let predicat = store.predicateForReminders(in: [calendrier])
        return await withCheckedContinuation { suite in
            store.fetchReminders(matching: predicat) { resultat in
                suite.resume(returning: resultat ?? [])
            }
        }
    }
}
