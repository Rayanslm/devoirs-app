import Foundation
import Network
import Observation
import PDFKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MessageClaude: Identifiable, Hashable, Codable {
    enum Auteur: String, Codable { case eleve, claude }
    let id: UUID
    let auteur: Auteur
    let texte: String
    var imageBase64: String?
    /// IA ayant répondu ("gemini" ou "mentor") ; nil pour les anciens messages.
    var source: String?
    /// Souvenirs enregistrés automatiquement pendant cette réponse.
    var memoiresAjoutees: [String]?
    /// Pièce jointe PDF (texte extrait localement via PDFKit, envoyé uniquement au backend).
    var pdfNom: String?
    var pdfPages: Int?
    var pdfTexte: String?

    init(
        id: UUID = UUID(),
        auteur: Auteur,
        texte: String,
        imageBase64: String? = nil,
        source: String? = nil,
        memoiresAjoutees: [String]? = nil,
        pdfNom: String? = nil,
        pdfPages: Int? = nil,
        pdfTexte: String? = nil
    ) {
        self.id = id
        self.source = source
        self.auteur = auteur
        self.texte = texte
        self.imageBase64 = imageBase64
        self.memoiresAjoutees = memoiresAjoutees
        self.pdfNom = pdfNom
        self.pdfPages = pdfPages
        self.pdfTexte = pdfTexte
    }
}

struct SouvenirMentor: Identifiable, Codable, Hashable {
    let id: String
    let texte: String
    let date: String
}

/// Maintient une tâche arrière-plan UIKit le temps d'un envoi ou d'un sondage.
@MainActor
private final class RelaisArrierePlan {
    private var id: UIBackgroundTaskIdentifier = .invalid

    init(_ nom: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: nom) { [weak self] in
            Task { @MainActor in self?.terminer() }
        }
    }

    func terminer() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Temps de réflexion laissé à Mentor (Gemini).
enum Intelligence: String, CaseIterable, Identifiable {
    case auto, rapide, equilibre, approfondi, maximum

    static let cle = "intelligenceClaude"
    var id: String { rawValue }

    var nom: String {
        switch self {
        case .auto: return "Auto"
        case .rapide: return "Rapide"
        case .equilibre: return "Équilibré"
        case .approfondi: return "Approfondi"
        case .maximum: return "Maximum"
        }
    }

    var detail: String {
        switch self {
        case .auto: return "Rapide ou approfondi selon la tâche"
        case .rapide: return "Questions simples"
        case .equilibre: return "Explications de cours"
        case .approfondi: return "Exercices et corrections"
        case .maximum: return "Problèmes difficiles, plus lent"
        }
    }

    var symbole: String {
        switch self {
        case .auto: return "wand.and.stars"
        case .rapide: return "hare.fill"
        case .equilibre: return "scale.3d"
        case .approfondi: return "brain"
        case .maximum: return "brain.head.profile"
        }
    }
}

/// Conversations avec Mentor (serveur/claude.py), sauvegardées localement en JSON.
@MainActor
@Observable
final class ClaudeStore {
    /// Clé de la conversation générale ; les autres sont les clés des devoirs.
    static let generale = "general"
    private static let maxMessagesParConv = 60
    private static let cleJobs = "mentorJobsEnCours"
    private static let cleFileHorsLigne = "mentorFileHorsLigne"
    private static let dureeMaxJob: TimeInterval = 300
    private static let dureeMaxFileHorsLigne: TimeInterval = 3600

    private struct JobEnCours: Codable {
        let jobId: String
        let debut: Date
        var route: String?
    }

    private struct EnvoiHorsLigne: Codable {
        let cle: String
        let contexte: String
        let date: Date
    }

    private struct ReponseDemarrer: Decodable {
        let job_id: String
        let route: String?
        let niveau: String?
    }

    private struct ReponseJob: Decodable {
        let statut: String
        let route: String?
        let reponse: String?
        let source: String?
        let mode_effectif: String?
        let memoires_ajoutees: [String]?
        let erreur: String?
        let code: Int?
    }

    private struct ReponseMemoires: Decodable {
        let memoires: [SouvenirMentor]
    }

    private(set) var conversations: [String: [MessageClaude]] = [:]
    private(set) var enAttente: Set<String> = []
    /// Route active par conversation ("mentor" ou "gemini"), pour afficher la bonne IA en temps réel.
    private(set) var routesEnCours: [String: String] = [:]
    private(set) var erreurs: [String: String] = [:]
    /// Messages nouvellement reçus pendant cette session (pour l'affichage progressif).
    private(set) var nouveauxIds: Set<UUID> = []

    /// Mémoire persistante partagée avec le mini-PC.
    private(set) var memoires: [SouvenirMentor] = []
    private(set) var chargementMemoires = false
    private(set) var erreurMemoire: String?

    /// Conversations ayant un message en attente de retour du réseau.
    private(set) var enAttenteReseau: Set<String> = []

    private var jobsEnCours: [String: JobEnCours] = [:]
    private var fileHorsLigne: [String: EnvoiHorsLigne] = [:]
    private var tachesPolling: [String: Task<Void, Never>] = [:]
    private let moniteurReseau = NWPathMonitor()

    private static var fichierHistorique: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "mentor-conversations.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fichierHistorique),
           let charge = try? JSONDecoder().decode([String: [MessageClaude]].self, from: data) {
            conversations = charge
        }
        if let data = UserDefaults.standard.data(forKey: Self.cleJobs),
           let jobs = try? JSONDecoder().decode([String: JobEnCours].self, from: data) {
            let maintenant = Date.now
            jobsEnCours = jobs.filter { maintenant.timeIntervalSince($0.value.debut) < Self.dureeMaxJob }
            sauvegarderJobs()
            for (cle, job) in jobsEnCours {
                enAttente.insert(cle)
                if let r = job.route { routesEnCours[cle] = r }
            }
            if !jobsEnCours.isEmpty {
                Task { @MainActor in
                    self.reprendreEnCours()
                }
            }
        }
        if let data = UserDefaults.standard.data(forKey: Self.cleFileHorsLigne),
           let file = try? JSONDecoder().decode([String: EnvoiHorsLigne].self, from: data) {
            let maintenant = Date.now
            fileHorsLigne = file.filter { maintenant.timeIntervalSince($0.value.date) < Self.dureeMaxFileHorsLigne }
            sauvegarderFileHorsLigne()
            enAttenteReseau = Set(fileHorsLigne.keys)
        }
        moniteurReseau.pathUpdateHandler = { [weak self] path in
            let satisfait = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                guard let self, satisfait else { return }
                if !self.fileHorsLigne.isEmpty || !self.jobsEnCours.isEmpty {
                    self.reprendreEnCours()
                }
            }
        }
        moniteurReseau.start(queue: DispatchQueue(label: "com.rayanslm.devoirs.reseau-mentor", qos: .utility))
    }

    func messages(_ cle: String) -> [MessageClaude] { conversations[cle] ?? [] }

    func marquerAnime(_ id: UUID) {
        nouveauxIds.remove(id)
    }

    /// Reprend le suivi des réponses IA lancées avant un passage en arrière-plan ou un redémarrage.
    func reprendreEnCours() {
        let maintenant = Date.now
        for (cle, job) in jobsEnCours {
            if maintenant.timeIntervalSince(job.debut) >= Self.dureeMaxJob {
                retirerJob(cle)
                enAttente.remove(cle)
                erreurs[cle] = "Mentor a mis trop de temps à répondre. Réessaie."
                continue
            }
            erreurs[cle] = nil
            enAttente.insert(cle)
            if tachesPolling[cle] == nil {
                lancerPolling(cle: cle, job: job)
            }
        }
        for (cle, envoi) in fileHorsLigne {
            if maintenant.timeIntervalSince(envoi.date) >= Self.dureeMaxFileHorsLigne {
                retirerFileHorsLigne(cle)
                continue
            }
            guard !enAttente.contains(cle) else { continue }
            Task { @MainActor [weak self] in
                await self?.demander(cle: cle, contexte: envoi.contexte)
            }
        }
    }

    func envoyer(
        _ texte: String,
        imageBase64: String? = nil,
        pdfNom: String? = nil,
        pdfPages: Int? = nil,
        pdfTexte: String? = nil,
        cle: String,
        contexte: String
    ) async {
        let question = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!question.isEmpty || imageBase64 != nil || pdfTexte != nil), !enAttente.contains(cle) else { return }
        let msg = MessageClaude(
            auteur: .eleve,
            texte: question,
            imageBase64: imageBase64,
            pdfNom: pdfNom,
            pdfPages: pdfPages,
            pdfTexte: pdfTexte
        )
        withAnimation(.snappy) {
            conversations[cle, default: []].append(msg)
            tronquer(cle)
        }
        sauvegarder()
        await demander(cle: cle, contexte: contexte)
    }

    /// Supprime la réponse IA visée (et ce qui suit) puis relance la question précédente avec l'autre IA.
    func regenererAvec(messageId: UUID, autreRoute: String, cle: String, contexte: String) async {
        guard !enAttente.contains(cle), let liste = conversations[cle],
              let idx = liste.firstIndex(where: { $0.id == messageId }), idx > 0 else { return }
        withAnimation(.snappy) {
            conversations[cle] = Array(liste.prefix(idx))
        }
        sauvegarder()
        await demander(cle: cle, contexte: contexte, forcerRoute: autreRoute)
    }

    /// Modifie un message élève (tronque les réponses suivantes) et renvoie la question.
    func modifierEtRenvoyer(messageId: UUID, nouveauTexte: String, cle: String, contexte: String) async {
        let propre = nouveauTexte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !enAttente.contains(cle), !propre.isEmpty, var liste = conversations[cle],
              let idx = liste.firstIndex(where: { $0.id == messageId && $0.auteur == .eleve }) else { return }
        let ancien = liste[idx]
        let remplace = MessageClaude(
            id: ancien.id,
            auteur: .eleve,
            texte: propre,
            imageBase64: ancien.imageBase64,
            pdfNom: ancien.pdfNom,
            pdfPages: ancien.pdfPages,
            pdfTexte: ancien.pdfTexte
        )
        liste[idx] = remplace
        withAnimation(.snappy) {
            conversations[cle] = Array(liste.prefix(idx + 1))
        }
        sauvegarder()
        await demander(cle: cle, contexte: contexte)
    }

    /// Redemande une réponse au dernier message, après une erreur (ou reprend le job déjà lancé s'il est encore frais).
    func demander(cle: String, contexte: String, forcerRoute: String? = nil) async {
        guard !enAttente.contains(cle), messages(cle).last?.auteur == .eleve else { return }
        erreurs[cle] = nil

        // Si un job récent existe déjà pour cette conversation (et pas de forçage explicite), on reprend son suivi.
        if forcerRoute == nil, let job = jobsEnCours[cle], Date.now.timeIntervalSince(job.debut) < Self.dureeMaxJob {
            enAttente.insert(cle)
            if let r = job.route { routesEnCours[cle] = r }
            let tache = lancerPolling(cle: cle, job: job)
            await tache.value
            return
        }

        enAttente.insert(cle)
        if let forcerRoute { routesEnCours[cle] = forcerRoute }
        let relais = RelaisArrierePlan("MentorDemarrer")
        defer { relais.terminer() }

        do {
            let question = try preparerPayload(messages(cle), contexte: contexte, forcerRoute: forcerRoute)
            let statut: Int, data: Data
            do {
                (statut, data) = try await Liaison.demander("claude/demarrer", corps: question, delai: 20)
            } catch Liaison.Erreur.nonAutorise {
                throw ErreurClaude(message: "Autorise d'abord cet iPhone dans Réglages.")
            } catch Liaison.Erreur.refuse {
                throw ErreurClaude(message: "Cet iPhone n'est plus autorisé. Autorise-le à nouveau dans Réglages.")
            }

            switch statut {
            case 202:
                retirerFileHorsLigne(cle)
                let rep = try JSONDecoder().decode(ReponseDemarrer.self, from: data)
                let job = JobEnCours(jobId: rep.job_id, debut: .now, route: rep.route ?? forcerRoute)
                jobsEnCours[cle] = job
                if let r = job.route { routesEnCours[cle] = r }
                sauvegarderJobs()
                let tache = lancerPolling(cle: cle, job: job)
                await tache.value
            case 404:
                retirerFileHorsLigne(cle)
                // Secours propre si le mini-PC tourne sur une ancienne version sans endpoint asynchrone.
                let (reponse, source) = try await appelerSynchrone(question)
                enregistrerReponse(cle: cle, reponse: reponse, source: source, memoiresAjoutees: nil)
                enAttente.remove(cle)
                routesEnCours.removeValue(forKey: cle)
            case 413:
                throw ErreurClaude(message: "Le message ou la pièce jointe est trop lourd. Essaie avec un fichier plus léger ou une nouvelle conversation.")
            case 429:
                throw ErreurClaude(message: "Mentor répond déjà à une autre question. Réessaie dans un instant.")
            default:
                throw ErreurClaude(message: "Mentor n'a pas pu répondre. Réessaie.")
            }
        } catch let erreur as ErreurClaude {
            retirerFileHorsLigne(cle)
            enAttente.remove(cle)
            routesEnCours.removeValue(forKey: cle)
            erreurs[cle] = erreur.message
        } catch is CancellationError {
            // Interrompu proprement
        } catch {
            // Coupure réseau avant même d'obtenir un job_id : on met en file hors-ligne
            enAttente.remove(cle)
            routesEnCours.removeValue(forKey: cle)
            fileHorsLigne[cle] = EnvoiHorsLigne(cle: cle, contexte: contexte, date: .now)
            enAttenteReseau.insert(cle)
            sauvegarderFileHorsLigne()
        }
    }

    @discardableResult
    private func lancerPolling(cle: String, job: JobEnCours) -> Task<Void, Never> {
        if let existante = tachesPolling[cle] { return existante }
        let tache = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.surveillerJob(cle: cle, job: job)
            if self.tachesPolling[cle] != nil {
                self.tachesPolling[cle] = nil
            }
        }
        tachesPolling[cle] = tache
        return tache
    }

    private func surveillerJob(cle: String, job: JobEnCours) async {
        let relais = RelaisArrierePlan("MentorPolling")
        defer { relais.terminer() }

        let corpsRequete = (try? JSONSerialization.data(withJSONObject: ["job_id": job.jobId])) ?? Data()
        var echecsReseau = 0
        var premierTour = true

        while jobsEnCours[cle]?.jobId == job.jobId {
            if Date.now.timeIntervalSince(job.debut) >= Self.dureeMaxJob {
                retirerJob(cle)
                enAttente.remove(cle)
                erreurs[cle] = "Mentor a mis trop de temps à répondre. Réessaie."
                return
            }

            // Au retour d'arrière-plan (job lancé depuis > 2 s), on sonde tout de suite sans attendre.
            let doitAttendre = !premierTour || Date.now.timeIntervalSince(job.debut) < 1.5
            premierTour = false
            if doitAttendre {
                do {
                    try await Task.sleep(for: .milliseconds(1050))
                } catch {
                    return
                }
            }

            guard jobsEnCours[cle]?.jobId == job.jobId else { return }

            do {
                let (statut, data) = try await Liaison.demander("claude/resultat", corps: corpsRequete, delai: 12)
                echecsReseau = 0
                switch statut {
                case 200:
                    let rep = try JSONDecoder().decode(ReponseJob.self, from: data)
                    switch rep.statut {
                    case "en_cours":
                        if let r = rep.route, routesEnCours[cle] != r {
                            routesEnCours[cle] = r
                        }
                        continue
                    case "termine":
                        retirerJob(cle)
                        let texteFinal = rep.reponse ?? ""
                        let ajouts = (rep.memoires_ajoutees?.isEmpty == false) ? rep.memoires_ajoutees : nil
                        enregistrerReponse(cle: cle, reponse: texteFinal, source: rep.source, memoiresAjoutees: ajouts)
                        enAttente.remove(cle)
                        if UIApplication.shared.applicationState != .active {
                            Task { await Notifs.signalerReponseIA(source: rep.source, reponse: texteFinal, cle: cle) }
                        }
                        return
                    case "erreur":
                        retirerJob(cle)
                        enAttente.remove(cle)
                        erreurs[cle] = rep.erreur ?? "Mentor n'a pas pu répondre. Réessaie."
                        return
                    default:
                        continue
                    }
                case 404:
                    retirerJob(cle)
                    enAttente.remove(cle)
                    erreurs[cle] = "La réponse n'est plus disponible. Réessaie."
                    return
                default:
                    echecsReseau += 1
                    if echecsReseau >= 4 {
                        retirerJob(cle)
                        enAttente.remove(cle)
                        erreurs[cle] = "Mentor n'a pas pu répondre. Réessaie."
                        return
                    }
                }
            } catch Liaison.Erreur.nonAutorise {
                retirerJob(cle)
                enAttente.remove(cle)
                erreurs[cle] = "Autorise d'abord cet iPhone dans Réglages."
                return
            } catch Liaison.Erreur.refuse {
                retirerJob(cle)
                enAttente.remove(cle)
                erreurs[cle] = "Cet iPhone n'est plus autorisé. Autorise-le à nouveau dans Réglages."
                return
            } catch is CancellationError {
                return
            } catch {
                // Si l'app est en arrière-plan ou inactive, iOS coupe la connexion : on suspend sans erreur
                // et reprendreEnCours() relancera automatiquement le suivi au retour au premier plan.
                if UIApplication.shared.applicationState != .active {
                    return
                }
                echecsReseau += 1
                if echecsReseau >= 4 {
                    enAttente.remove(cle)
                    erreurs[cle] = "Mini-PC injoignable. Vérifie ta connexion, puis réessaie."
                    return
                }
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
    }

    private func enregistrerReponse(cle: String, reponse: String, source: String?, memoiresAjoutees: [String]?) {
        let msg = MessageClaude(auteur: .claude, texte: reponse, source: source, memoiresAjoutees: memoiresAjoutees)
        nouveauxIds.insert(msg.id)
        withAnimation(.snappy) {
            conversations[cle, default: []].append(msg)
            tronquer(cle)
        }
        sauvegarder()
    }

    private func retirerJob(_ cle: String) {
        jobsEnCours.removeValue(forKey: cle)
        routesEnCours.removeValue(forKey: cle)
        sauvegarderJobs()
    }

    private func sauvegarderJobs() {
        if jobsEnCours.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.cleJobs)
        } else if let data = try? JSONEncoder().encode(jobsEnCours) {
            UserDefaults.standard.set(data, forKey: Self.cleJobs)
        }
    }

    func annulerEnvoiHorsLigne(_ cle: String) {
        retirerFileHorsLigne(cle)
        erreurs[cle] = nil
    }

    private func retirerFileHorsLigne(_ cle: String) {
        fileHorsLigne.removeValue(forKey: cle)
        enAttenteReseau.remove(cle)
        sauvegarderFileHorsLigne()
    }

    private func sauvegarderFileHorsLigne() {
        if fileHorsLigne.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.cleFileHorsLigne)
        } else if let data = try? JSONEncoder().encode(fileHorsLigne) {
            UserDefaults.standard.set(data, forKey: Self.cleFileHorsLigne)
        }
    }

    // MARK: - Mémoire persistante

    func chargerMemoires() async {
        chargementMemoires = true
        erreurMemoire = nil
        defer { chargementMemoires = false }
        do {
            let (statut, data) = try await Liaison.demander("memoire/lister", delai: 12)
            guard statut == 200 else {
                erreurMemoire = "Impossible de charger la mémoire."
                return
            }
            let rep = try JSONDecoder().decode(ReponseMemoires.self, from: data)
            memoires = rep.memoires
        } catch Liaison.Erreur.nonAutorise {
            erreurMemoire = "Autorise d'abord cet iPhone dans Réglages."
        } catch Liaison.Erreur.refuse {
            erreurMemoire = "Cet iPhone n'est plus autorisé. Autorise-le à nouveau dans Réglages."
        } catch {
            erreurMemoire = "Mini-PC injoignable."
        }
    }

    @discardableResult
    func ajouterMemoire(_ texte: String) async -> Bool {
        let propre = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return false }
        erreurMemoire = nil
        do {
            let corps = try JSONSerialization.data(withJSONObject: ["texte": propre])
            let (statut, data) = try await Liaison.demander("memoire/ajouter", corps: corps, delai: 12)
            guard statut == 200 else {
                erreurMemoire = "Impossible d'enregistrer ce souvenir."
                return false
            }
            let rep = try JSONDecoder().decode(ReponseMemoires.self, from: data)
            withAnimation(.snappy) { memoires = rep.memoires }
            return true
        } catch {
            erreurMemoire = "Mini-PC injoignable."
            return false
        }
    }

    func supprimerMemoire(_ id: String) async {
        erreurMemoire = nil
        do {
            let corps = try JSONSerialization.data(withJSONObject: ["id": id])
            let (statut, data) = try await Liaison.demander("memoire/supprimer", corps: corps, delai: 12)
            guard statut == 200 else {
                erreurMemoire = "Impossible de supprimer ce souvenir."
                return
            }
            let rep = try JSONDecoder().decode(ReponseMemoires.self, from: data)
            withAnimation(.snappy) { memoires = rep.memoires }
        } catch {
            erreurMemoire = "Mini-PC injoignable."
        }
    }

    @discardableResult
    func modifierMemoire(id: String, texte: String) async -> Bool {
        let propre = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return false }
        erreurMemoire = nil
        do {
            let corps = try JSONSerialization.data(withJSONObject: ["id": id, "texte": propre])
            let (statut, data) = try await Liaison.demander("memoire/modifier", corps: corps, delai: 12)
            guard statut == 200 else {
                erreurMemoire = "Impossible de modifier ce souvenir."
                return false
            }
            let rep = try JSONDecoder().decode(ReponseMemoires.self, from: data)
            withAnimation(.snappy) { memoires = rep.memoires }
            return true
        } catch {
            erreurMemoire = "Mini-PC injoignable."
            return false
        }
    }

    /// Annule un souvenir ajouté automatiquement dans une bulle (supprime côté serveur + retire de la bulle).
    func supprimerMemoireParTexte(_ texte: String, messageId: UUID, cle: String) async {
        if memoires.isEmpty {
            await chargerMemoires()
        }
        let cible = texte.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let match = memoires.first(where: { $0.texte.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cible }) {
            await supprimerMemoire(match.id)
        }
        if var liste = conversations[cle], let idx = liste.firstIndex(where: { $0.id == messageId }) {
            let restants = (liste[idx].memoiresAjoutees ?? []).filter { $0 != texte }
            liste[idx].memoiresAjoutees = restants.isEmpty ? nil : restants
            withAnimation(.snappy) { conversations[cle] = liste }
            sauvegarder()
        }
    }

    func effacer(_ cle: String) {
        guard !enAttente.contains(cle) else { return }
        withAnimation(.snappy) { conversations[cle] = nil }
        erreurs[cle] = nil
        retirerJob(cle)
        retirerFileHorsLigne(cle)
        sauvegarder()
    }

    func effacerTout() {
        let actives = enAttente
        withAnimation(.snappy) {
            conversations = conversations.filter { actives.contains($0.key) }
        }
        erreurs = erreurs.filter { actives.contains($0.key) }
        jobsEnCours = jobsEnCours.filter { actives.contains($0.key) }
        fileHorsLigne = fileHorsLigne.filter { actives.contains($0.key) }
        enAttenteReseau = Set(fileHorsLigne.keys)
        sauvegarderJobs()
        sauvegarderFileHorsLigne()
        sauvegarder()
    }

    struct ResumeConversation: Identifiable {
        let cle: String
        let messages: [MessageClaude]
        var id: String { cle }
    }

    /// Liste des conversations non vides (générale en premier, puis devoirs).
    var resumeConversations: [ResumeConversation] {
        conversations
            .filter { !$0.value.isEmpty }
            .sorted { a, b in
                if a.key == Self.generale { return true }
                if b.key == Self.generale { return false }
                return a.value.count > b.value.count
            }
            .map { ResumeConversation(cle: $0.key, messages: $0.value) }
    }

    private func tronquer(_ cle: String) {
        guard let liste = conversations[cle], liste.count > Self.maxMessagesParConv else { return }
        conversations[cle] = Array(liste.suffix(Self.maxMessagesParConv))
    }

    private func sauvegarder() {
        guard let data = try? JSONEncoder().encode(conversations) else { return }
        try? data.write(to: Self.fichierHistorique, options: [.atomic, .completeFileProtection])
    }

    private struct ErreurClaude: Error { let message: String }

    private func preparerPayload(_ messages: [MessageClaude], contexte: String, forcerRoute: String? = nil) throws -> Data {
        let recents = Array(messages.suffix(20))
        let payloadMessages: [[String: Any]] = recents.enumerated().map { idx, m in
            var texteFinal = m.texte
            if let pdf = m.pdfTexte, !pdf.isEmpty {
                let nom = m.pdfNom ?? "document.pdf"
                if idx >= recents.count - 2 {
                    let intro = texteFinal.isEmpty ? "Analyse ce document PDF." : texteFinal
                    texteFinal = "\(intro)\n\n[Contenu extrait du PDF « \(nom) » :]\n\(pdf)"
                } else {
                    texteFinal = texteFinal.isEmpty ? "[PDF joint précédemment : \(nom)]" : "\(texteFinal) [PDF : \(nom)]"
                }
            }
            var obj: [String: Any] = ["role": m.auteur.rawValue, "texte": texteFinal]
            if let src = m.source {
                obj["source"] = src
            }
            if let img = m.imageBase64, idx >= recents.count - 3 {
                obj["image"] = img
            }
            return obj
        }
        var payload: [String: Any] = [
            "contexte": contexte,
            "niveau": UserDefaults.standard.string(forKey: Intelligence.cle) ?? Intelligence.auto.rawValue,
            "messages": payloadMessages,
        ]
        if let forcerRoute {
            payload["forcer_route"] = forcerRoute
        }
        return try JSONSerialization.data(withJSONObject: payload)
    }

    private func appelerSynchrone(_ question: Data) async throws -> (String, String?) {
        let statut: Int, data: Data
        do {
            (statut, data) = try await Liaison.demander("claude", corps: question, delai: 310)
        } catch Liaison.Erreur.nonAutorise {
            throw ErreurClaude(message: "Autorise d'abord cet iPhone dans Réglages.")
        } catch Liaison.Erreur.refuse {
            throw ErreurClaude(message: "Cet iPhone n'est plus autorisé. Autorise-le à nouveau dans Réglages.")
        }
        switch statut {
        case 200:
            let objet = try JSONDecoder().decode([String: String].self, from: data)
            return (objet["reponse"] ?? "", objet["source"])
        case 413:
            throw ErreurClaude(message: "Le message ou la photo est trop lourd. Essaie avec une image plus légère ou une nouvelle conversation.")
        case 429:
            throw ErreurClaude(message: "Mentor répond déjà à une autre question. Réessaie dans un instant.")
        default:
            throw ErreurClaude(message: "Mentor n'a pas pu répondre. Réessaie.")
        }
    }
}

/// Ce que Mentor reçoit avec la question. Les absences et les retards ne sont jamais envoyés.
@MainActor
enum ContexteClaude {
    static func devoir(_ d: Devoir, store: DevoirsStore) -> String {
        var parties = [
            "Date du jour : \(Format.jourComplet(.now))",
            "Devoir de \(d.matiere) : \(d.titre)",
            "Pour le \(Format.jourComplet(d.echeance)), temps estimé \(d.dureeTexte)",
            "Consigne PRONOTE : \(d.consigne)",
            "Résumé : \(d.resume)",
        ]
        let etapes = d.etapes.map { (store.estCochee($0, d.key) ? "[fait] " : "[à faire] ") + $0 }
        if !etapes.isEmpty { parties.append("Étapes :\n" + etapes.joined(separator: "\n")) }
        if let brouillon = d.brouillonMarkdown, !brouillon.isEmpty {
            parties.append("Brouillon ou conseils déjà préparés :\n" + String(brouillon.prefix(30_000)))
        }
        return parties.joined(separator: "\n\n")
    }

    static func matiere(_ matiere: MoyenneMatiere, notes: [Note], objectif: Double?) -> String {
        var parties = [
            "Date du jour : \(Format.jourComplet(.now))",
            "Matière : \(matiere.nom)",
            "Moyenne actuelle : \(Format.moyenne(matiere.moyenne))/20 (classe : \(Format.moyenne(matiere.classe))/20)",
        ]
        if let objectif {
            parties.append("Objectif de moyenne fixé par l'élève : \(Format.moyenne(objectif))/20")
        }
        let tendance = ObjectifsStore.tendance(notes: notes)
        if tendance != .insuffisant {
            parties.append("Tendance récente : \(tendance.libelle)")
        }
        if !notes.isEmpty {
            parties.append("Notes de cette matière :\n" + notes.prefix(15).map {
                "- \($0.date) : \($0.note.map(Format.note) ?? $0.mention)/\(Format.note($0.sur)) coef. \(Format.note($0.coef)) \($0.commentaire)"
            }.joined(separator: "\n"))
        }
        return parties.joined(separator: "\n\n")
    }

    static func general(store: DevoirsStore, pronote: PronoteStore) -> String {
        var parties = ["Date du jour : \(Format.jourComplet(.now))"]
        parties.append("Devoirs à faire :\n" + store.aFaire.map {
            "- \($0.matiere), pour le \(Format.jourComplet($0.echeance)) : \($0.titre) (\($0.dureeTexte)). \($0.resume)"
        }.joined(separator: "\n"))
        if let d = pronote.donnees {
            parties.append("Moyenne générale \(Format.moyenne(d.moyennes.generale)), classe \(Format.moyenne(d.moyennes.generaleClasse))\n"
                + d.moyennes.matieres.map { "- \($0.nom) : \(Format.moyenne($0.moyenne)), classe \(Format.moyenne($0.classe))" }.joined(separator: "\n"))
            parties.append("Notes, de la plus récente à la plus ancienne :\n" + d.notes.prefix(30).map {
                "- \($0.date) \($0.matiere) : \($0.note.map(Format.note) ?? $0.mention)/\(Format.note($0.sur)) coef. \(Format.note($0.coef)) \($0.commentaire)"
            }.joined(separator: "\n"))
            parties.append("Prochains cours :\n" + d.cours.filter { $0.dateFin > .now }.prefix(30).map {
                "- \($0.debut) à \(Format.heure($0.dateFin)) \($0.matiere) \($0.salle)\($0.annule ? " ANNULÉ" : "")"
            }.joined(separator: "\n"))
        }
        return parties.joined(separator: "\n\n")
    }
}

struct ClaudeView: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(PronoteStore.self) private var pronote
    @Environment(ClaudeStore.self) private var claude
    @Binding var devoirAOuvrirExterne: Devoir?
    @State private var historiqueOuvert = false
    @State private var memoireOuverte = false
    @State private var devoirAOuvrir: Devoir?

    init(devoirAOuvrirExterne: Binding<Devoir?> = .constant(nil)) {
        _devoirAOuvrirExterne = devoirAOuvrirExterne
    }

    var body: some View {
        NavigationStack {
            ConversationClaude(cle: ClaudeStore.generale,
                               suggestions: ["Organise ma semaine", "Que réviser en priorité ?", "Interroge-moi", "Explique-moi une notion"],
                               contexte: { ContexteClaude.general(store: store, pronote: pronote) })
                .navigationTitle("Mentor")
                .toolbar(.visible, for: .tabBar)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        if !claude.resumeConversations.isEmpty {
                            Button("Historique", systemImage: "clock.arrow.circlepath") {
                                historiqueOuvert = true
                            }
                        }
                        Button("Mémoire", systemImage: "brain.head.profile") {
                            memoireOuverte = true
                        }
                    }
                }
                .avecReglages()
                .sheet(isPresented: $historiqueOuvert) {
                    HistoriqueMentorSheet { devoir in
                        historiqueOuvert = false
                        if let devoir {
                            devoirAOuvrir = devoir
                        }
                    }
                }
                .sheet(isPresented: $memoireOuverte) {
                    MemoireMentorSheet()
                }
                .sheet(item: $devoirAOuvrir) { d in
                    ClaudeDevoirView(devoir: d)
                }
                .onAppear { consommerDevoirExterne() }
                .onChange(of: devoirAOuvrirExterne) { _, _ in consommerDevoirExterne() }
        }
    }

    private func consommerDevoirExterne() {
        guard let cible = devoirAOuvrirExterne else { return }
        devoirAOuvrirExterne = nil
        devoirAOuvrir = cible
    }
}

/// Conversation contextuelle liée à une matière (depuis l'onglet Notes).
struct ClaudeMatiereView: View {
    @Environment(\.dismiss) private var dismiss
    let matiere: MoyenneMatiere
    let notes: [Note]
    let objectif: Double?

    var body: some View {
        NavigationStack {
            ConversationClaude(
                cle: "matiere-\(matiere.id)",
                suggestions: [
                    "Comment remonter ma moyenne ?",
                    "Analyse mes points faibles",
                    "Plan de révision sur 7 jours",
                    "Interroge-moi"
                ],
                contexte: { ContexteClaude.matiere(matiere, notes: notes, objectif: objectif) }
            )
            .navigationTitle("Mentor · \(matiere.nom)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}

/// Conversation à propos d'un devoir, ouverte depuis sa fiche.
struct ClaudeDevoirView: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let devoir: Devoir

    var body: some View {
        NavigationStack {
            ConversationClaude(cle: devoir.key,
                               suggestions: ["Explique la consigne", "Par quoi commencer ?", "Interroge-moi", "Vérifie ma réponse", "Plus simple"],
                               contexte: { ContexteClaude.devoir(devoir, store: store) })
                .navigationTitle(devoir.titre)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fermer", systemImage: "xmark") { dismiss() }
                    }
                }
        }
    }
}

struct ConversationClaude: View {
    @Environment(ClaudeStore.self) private var claude
    let cle: String
    let suggestions: [String]
    let contexte: () -> String
    @AppStorage(Intelligence.cle) private var niveau = Intelligence.auto
    @State private var texte = ""
    @State private var compteurEnvois = 0
    @State private var photoSelection: PhotosPickerItem?
    @State private var photothequeOuverte = false
    @State private var cameraOuverte = false
    @State private var photoBase64: String?
    @State private var photoApercu: UIImage?
    @State private var importPDFOuvert = false
    @State private var pdfNom: String?
    @State private var pdfPages: Int?
    @State private var pdfTexte: String?
    @State private var erreurPDF: String?
    @State private var messageAModifier: MessageClaude?
    @State private var texteEdition = ""
    @FocusState private var saisie: Bool

    private var attend: Bool { claude.enAttente.contains(cle) }
    private var routeActive: String? { claude.routesEnCours[cle] }
    private var libelleAttente: String {
        switch routeActive {
        case "mentor": return "@Mentor travaille dessus…"
        case "gemini": return "Gemini réfléchit…"
        default: return "Mentor réfléchit…"
        }
    }
    private var enAttenteReseau: Bool { claude.enAttenteReseau.contains(cle) }
    private var peutEnvoyer: Bool {
        (!texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || photoBase64 != nil || pdfTexte != nil) && !attend && !enAttenteReseau
    }

    var body: some View {
        ScrollViewReader { defilement in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if claude.messages(cle).isEmpty { accueil }
                    ForEach(claude.messages(cle)) { msg in
                        BulleClaude(
                            cle: cle,
                            message: msg,
                            animer: claude.nouveauxIds.contains(msg.id),
                            finAnimation: { claude.marquerAnime(msg.id) },
                            desactiverActions: attend,
                            onRelancerAvec: { autreRoute in
                                Task {
                                    await claude.regenererAvec(
                                        messageId: msg.id,
                                        autreRoute: autreRoute,
                                        cle: cle,
                                        contexte: contexte()
                                    )
                                }
                            },
                            onModifier: {
                                texteEdition = msg.texte
                                messageAModifier = msg
                            }
                        )
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .opacity
                        ))
                    }
                    if attend {
                        HStack(spacing: 10) {
                            if routeActive == "gemini" {
                                Image(systemName: "sparkle")
                                    .font(.body.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                                    .symbolEffect(.pulse)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.body.weight(.bold))
                                    .foregroundStyle(Color.claude)
                                    .symbolEffect(.pulse)
                            }
                            Text(libelleAttente)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .carte()
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                    if enAttenteReseau {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("En attente de réseau…", systemImage: "wifi.slash")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("Ton message sera envoyé automatiquement dès que la connexion reviendra.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button("Réessayer") { Task { await claude.demander(cle: cle, contexte: contexte()) } }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Button("Annuler", role: .destructive) { claude.annulerEnvoiHorsLigne(cle) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .carte()
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                    if let erreur = claude.erreurs[cle] {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(erreur, systemImage: "exclamationmark.triangle.fill")
                            Button("Réessayer") { Task { await claude.demander(cle: cle, contexte: contexte()) } }
                                .buttonStyle(.bordered)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .carte()
                    }
                    Color.clear.frame(height: 1).id("fin")
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .animation(.spring(duration: 0.34, bounce: 0.14), value: claude.messages(cle).count)
                .animation(.snappy, value: attend)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: claude.messages(cle).count) { withAnimation { defilement.scrollTo("fin", anchor: .bottom) } }
            .onChange(of: attend) { withAnimation { defilement.scrollTo("fin", anchor: .bottom) } }
        }
        .background(Fond(gauche: Color.accentColor, droite: Palette.mentor))
        .safeAreaInset(edge: .bottom) { barre }
        .sensoryFeedback(.impact(weight: .light), trigger: compteurEnvois)
        .photosPicker(isPresented: $photothequeOuverte, selection: $photoSelection, matching: .images)
        .fileImporter(isPresented: $importPDFOuvert, allowedContentTypes: [.pdf]) { resultat in
            gererImportPDF(resultat)
        }
        .alert("PDF non lisible", isPresented: Binding(get: { erreurPDF != nil }, set: { if !$0 { erreurPDF = nil } })) {
            Button("OK", role: .cancel) { erreurPDF = nil }
        } message: {
            Text(erreurPDF ?? "")
        }
        .sheet(item: $messageAModifier) { msg in
            NavigationStack {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Modifie ta question puis renvoie-la. Les messages suivants seront remplacés.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $texteEdition)
                        .font(.body)
                        .padding(10)
                        .frame(minHeight: 160)
                        .carte()
                    Spacer()
                }
                .padding(20)
                .background(Color(.systemGroupedBackground))
                .navigationTitle("Modifier le message")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Annuler") { messageAModifier = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Renvoyer") {
                            let cible = msg
                            let nouveau = texteEdition
                            messageAModifier = nil
                            Task {
                                await claude.modifierEtRenvoyer(
                                    messageId: cible.id,
                                    nouveauTexte: nouveau,
                                    cle: cle,
                                    contexte: contexte()
                                )
                            }
                        }
                        .disabled(texteEdition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $cameraOuverte) {
            CameraPicker { image in
                cameraOuverte = false
                if let data = image?.jpegData(compressionQuality: 0.9),
                   let (b64, apercu) = Self.compresserPhoto(data) {
                    withAnimation(.snappy) {
                        photoBase64 = b64
                        photoApercu = apercu
                    }
                }
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoSelection) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let (b64, apercu) = Self.compresserPhoto(data) {
                    withAnimation(.snappy) {
                        photoBase64 = b64
                        photoApercu = apercu
                    }
                }
                photoSelection = nil
            }
        }
        .toolbar {
            if !claude.messages(cle).isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Nouvelle conversation", systemImage: "square.and.pencil") { claude.effacer(cle) }.disabled(attend)
                }
            }
            if saisie {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer le clavier", systemImage: "keyboard.chevron.compact.down") { saisie = false }
                }
            }
        }
    }

    private var accueil: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.claude.opacity(0.14))
                    .frame(width: 84, height: 84)
                Image(systemName: "sparkles")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(Color.claude)
                    .symbolEffect(.breathe)
            }
            Text("Pose ta question").font(Typo.titreSection)
            Text("Gemini & @Mentor · Texte, photos & PDF").font(.footnote.weight(.medium)).tracking(0.2).foregroundStyle(Color.claude)
            Text("Mentor t'explique, t'interroge et analyse tes devoirs, photos d'exercices ou cours en PDF. Il peut se tromper : vérifie les points importants.")
                .font(.subheadline)
                .lineSpacing(3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var barre: some View {
        VStack(spacing: 10) {
            if let apercu = photoApercu {
                HStack(spacing: 10) {
                    Image(uiImage: apercu)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(.rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Photo d'exercice prête")
                            .font(.subheadline.weight(.semibold))
                        Text("Sera envoyée à Mentor avec ta question")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        withAnimation(.snappy) {
                            photoApercu = nil
                            photoBase64 = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Retirer la photo")
                }
                .padding(10)
                .carte()
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let nom = pdfNom {
                HStack(spacing: 10) {
                    Image(systemName: "doc.richtext.fill")
                        .font(.title3)
                        .foregroundStyle(Color.claude)
                        .frame(width: 44, height: 44)
                        .background(Color.claude.opacity(0.12), in: .rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nom)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(pdfPages.map { "\($0) page\($0 > 1 ? "s" : "") · Texte extrait prêt à envoyer" } ?? "PDF prêt à envoyer")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        withAnimation(.snappy) {
                            pdfNom = nil
                            pdfPages = nil
                            pdfTexte = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Retirer le PDF")
                }
                .padding(10)
                .carte()
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    choixNiveau
                    ForEach(suggestions, id: \.self) { s in
                        Button(s) { if s == "Vérifie ma réponse" { texte = s + " : "; saisie = true } else { envoyer(s) } }
                            .font(.subheadline.weight(.medium))
                            .buttonStyle(.glass)
                            .controlSize(.large)
                            .disabled(attend)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollClipDisabled()

            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Prendre une photo", systemImage: "camera") {
                            saisie = false
                            cameraOuverte = true
                        }
                    }
                    Button("Photothèque", systemImage: "photo.on.rectangle") {
                        saisie = false
                        photothequeOuverte = true
                    }
                    Button("Importer un PDF", systemImage: "doc.text") {
                        saisie = false
                        importPDFOuvert = true
                    }
                } label: {
                    Image(systemName: (photoApercu == nil && pdfNom == nil) ? "plus.circle.fill" : (pdfNom != nil ? "doc.fill" : "photo.fill"))
                        .font(.title2.weight(.medium))
                        .foregroundStyle(Color.claude)
                        .frame(width: 40, height: 44)
                }
                .disabled(attend)
                .accessibilityLabel("Joindre ou prendre une photo d'exercice")

                TextField("Pose ta question", text: $texte, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($saisie)
                    .padding(.vertical, 11)

                Button("Envoyer", systemImage: "arrow.up") { envoyer(texte) }
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Palette.bulleMentor, in: .circle)
                    .buttonStyle(.plain)
                    .opacity(peutEnvoyer ? 1 : 0.4)
                    .disabled(!peutEnvoyer)
            }
            .padding(.leading, 8)
            .padding(6)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
    }

    private var choixNiveau: some View {
        Menu {
            Picker("Intelligence", selection: $niveau) {
                ForEach(Intelligence.allCases) { n in
                    Label {
                        Text(n.nom)
                        Text(n.detail)
                    } icon: {
                        Image(systemName: n.symbole)
                    }
                    .tag(n)
                }
            }
        } label: {
            Label(niveau.nom, systemImage: niveau.symbole)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.claude)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .disabled(attend)
        .accessibilityLabel("Intelligence de Mentor : \(niveau.nom)")
    }

    private func envoyer(_ question: String) {
        let img = photoBase64
        let pNom = pdfNom
        let pPages = pdfPages
        let pTexte = pdfTexte
        texte = ""
        photoBase64 = nil
        photoApercu = nil
        pdfNom = nil
        pdfPages = nil
        pdfTexte = nil
        saisie = false
        compteurEnvois += 1
        Task {
            await claude.envoyer(
                question,
                imageBase64: img,
                pdfNom: pNom,
                pdfPages: pPages,
                pdfTexte: pTexte,
                cle: cle,
                contexte: contexte()
            )
        }
    }

    private func gererImportPDF(_ resultat: Result<URL, Error>) {
        guard case .success(let url) = resultat else { return }
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        guard let doc = PDFDocument(url: url) else {
            erreurPDF = "Impossible d'ouvrir ce fichier PDF."
            return
        }
        var extraits: [String] = []
        let limitePages = min(doc.pageCount, 12)
        for i in 0..<limitePages {
            if let page = doc.page(at: i), let txt = page.string?.trimmingCharacters(in: .whitespacesAndNewlines), !txt.isEmpty {
                extraits.append("--- Page \(i + 1) ---\n\(txt)")
            }
        }
        let combine = extraits.joined(separator: "\n\n")
        if combine.isEmpty {
            erreurPDF = "Ce PDF ne contient pas de texte sélectionnable (ex. document scanné). Envoie plutôt une photo des pages."
            return
        }
        let coupe = combine.count > 14_000 ? String(combine.prefix(14_000)) + "\n\n[Suite tronquée]" : combine
        withAnimation(.snappy) {
            pdfNom = url.lastPathComponent
            pdfPages = doc.pageCount
            pdfTexte = coupe
        }
    }

    /// Redimensionne à max 1024 px et compresse en JPEG (~80-220 Ko) pour un envoi rapide.
    private static func compresserPhoto(_ data: Data) -> (String, UIImage)? {
        guard let original = UIImage(data: data) else { return nil }
        let maxCote: CGFloat = 1024
        let taille = original.size
        let facteur = min(1, maxCote / max(taille.width, taille.height, 1))
        let cible = CGSize(width: max(1, (taille.width * facteur).rounded()), height: max(1, (taille.height * facteur).rounded()))
        let rendu = UIGraphicsImageRenderer(size: cible).image { _ in
            original.draw(in: CGRect(origin: .zero, size: cible))
        }
        var jpeg = rendu.jpegData(compressionQuality: 0.68)
        if let d = jpeg, d.count > 240_000 {
            jpeg = rendu.jpegData(compressionQuality: 0.48)
        }
        guard let final = jpeg else { return nil }
        return (final.base64EncodedString(), rendu)
    }
}

struct BulleClaude: View {
    @Environment(ClaudeStore.self) private var claude
    @Environment(\.accessibilityReduceMotion) private var reduireAnimations
    let cle: String
    let message: MessageClaude
    let animer: Bool
    let finAnimation: () -> Void
    var desactiverActions = false
    var onRelancerAvec: ((String) -> Void)? = nil
    var onModifier: (() -> Void)? = nil

    @State private var texteVisible = ""
    @State private var copie = false
    @State private var memoiresOuvertes = false
    @State private var zoomPhotoOuvert = false

    private var imageJointe: UIImage? {
        guard let b64 = message.imageBase64, let data = Data(base64Encoded: b64) else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        if message.auteur == .eleve {
            VStack(alignment: .trailing, spacing: 8) {
                if let img = imageJointe {
                    Button { zoomPhotoOuvert = true } label: {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: 210, maxHeight: 210)
                            .clipShape(.rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Agrandir la photo d'exercice")
                    .fullScreenCover(isPresented: $zoomPhotoOuvert) {
                        PhotoZoomView(image: img)
                    }
                }
                if let nom = message.pdfNom {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.richtext.fill")
                            .font(.subheadline)
                        Text(nom)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        if let p = message.pdfPages {
                            Text("· \(p) p.")
                                .font(.caption2.monospacedDigit())
                                .opacity(0.85)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Palette.bulleMentor.opacity(0.9), in: .capsule)
                }
                if !message.texte.isEmpty {
                    Text(message.texte)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 11)
                        .background(Palette.bulleMentor, in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 6, topTrailingRadius: 22))
                }
            }
            .contentShape(.rect)
            .contextMenu {
                if !message.texte.isEmpty {
                    Button("Copier", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = message.texte
                    }
                    if let onModifier, !desactiverActions {
                        Button("Modifier et renvoyer", systemImage: "pencil") {
                            onModifier()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 50)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let source = message.source {
                    BadgeSourceIA(source: source)
                }
                MarkdownView(animer && !reduireAnimations ? texteVisible : message.texte, cle: "claude")
                    .textSelection(.enabled)
                HStack {
                    if let ajouts = message.memoiresAjoutees, !ajouts.isEmpty {
                        Button {
                            memoiresOuvertes = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "brain.head.profile")
                                Text(ajouts.count == 1 ? "Mémorisé" : "\(ajouts.count) mémorisés")
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.claude)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.claude.opacity(0.12), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Voir ce que Mentor a mémorisé")
                    }
                    if let source = message.source, let onRelancerAvec, !desactiverActions {
                        let autre = source == "mentor" ? "gemini" : "mentor"
                        let libelle = autre == "mentor" ? "@Mentor" : "Gemini"
                        Button {
                            onRelancerAvec(autre)
                        } label: {
                            Label(libelle, systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(autre == "mentor" ? "Relancer avec @Mentor" : "Relancer avec Gemini")
                    }
                    Spacer()
                    Button {
                        UIPasteboard.general.string = message.texte
                        withAnimation(.snappy) { copie = true }
                        Task {
                            try? await Task.sleep(for: .seconds(1.6))
                            withAnimation(.snappy) { copie = false }
                        }
                    } label: {
                        Label(copie ? "Copié" : "Copier", systemImage: copie ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(copie ? Palette.succes : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color(.secondarySystemGroupedBackground),
                        in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 6, bottomTrailingRadius: 22, topTrailingRadius: 22))
            .padding(.trailing, 24)
            .sheet(isPresented: $memoiresOuvertes) {
                NavigationStack {
                    List {
                        Section {
                            ForEach(message.memoiresAjoutees ?? [], id: \.self) { fait in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(fait)
                                        .font(.subheadline)
                                    Spacer(minLength: 8)
                                    Button("Annuler", role: .destructive) {
                                        Task {
                                            await claude.supprimerMemoireParTexte(fait, messageId: message.id, cle: cle)
                                            if (claude.messages(cle).first(where: { $0.id == message.id })?.memoiresAjoutees ?? []).isEmpty {
                                                memoiresOuvertes = false
                                            }
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                .padding(.vertical, 2)
                            }
                        } header: {
                            Text("Retenu dans cette réponse")
                        } footer: {
                            Text("Tu peux annuler un souvenir ici ou gérer toute ta mémoire depuis le bouton cerveau en haut.")
                        }
                    }
                    .navigationTitle("Mémorisé")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fermer", systemImage: "xmark") { memoiresOuvertes = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .task(id: message.id) {
                guard animer && !reduireAnimations else {
                    texteVisible = message.texte
                    if animer { finAnimation() }
                    return
                }
                let mots = message.texte.split(separator: " ", omittingEmptySubsequences: false)
                guard mots.count > 4 else {
                    texteVisible = message.texte
                    finAnimation()
                    return
                }
                let pas = max(2, mots.count / 26)
                var index = 0
                texteVisible = ""
                while index < mots.count {
                    let fin = min(mots.count, index + pas)
                    texteVisible = mots[0..<fin].joined(separator: " ")
                    index = fin
                    try? await Task.sleep(for: .milliseconds(26))
                }
                texteVisible = message.texte
                finAnimation()
            }
        }
    }
}


// MARK: - Visionneuse photo plein écran (pinch-to-zoom + double tap)

struct PhotoZoomView: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage

    @State private var echelle: CGFloat = 1
    @State private var derniereEchelle: CGFloat = 1
    @State private var decalage: CGSize = .zero
    @State private var dernierDecalage: CGSize = .zero

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(echelle)
                .offset(decalage)
                .gesture(
                    MagnifyGesture()
                        .onChanged { val in
                            echelle = min(5, max(1, derniereEchelle * val.magnification))
                        }
                        .onEnded { _ in
                            if echelle <= 1.05 {
                                withAnimation(.snappy) {
                                    echelle = 1
                                    decalage = .zero
                                }
                                dernierDecalage = .zero
                            }
                            derniereEchelle = echelle
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { val in
                            guard echelle > 1.05 else { return }
                            decalage = CGSize(
                                width: dernierDecalage.width + val.translation.width,
                                height: dernierDecalage.height + val.translation.height
                            )
                        }
                        .onEnded { _ in
                            dernierDecalage = decalage
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.spring(duration: 0.3, bounce: 0.15)) {
                        if echelle > 1.2 {
                            echelle = 1
                            derniereEchelle = 1
                            decalage = .zero
                            dernierDecalage = .zero
                        } else {
                            echelle = 2.5
                            derniereEchelle = 2.5
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(20)
            }
            .accessibilityLabel("Fermer la photo")
        }
    }
}

// MARK: - Appareil photo direct pour exercices

struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCapture: onCapture) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onCapture: (UIImage?) -> Void
        init(onCapture: @escaping (UIImage?) -> Void) { self.onCapture = onCapture }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            onCapture(image)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCapture(nil)
        }
    }
}

// MARK: - Historique des discussions Mentor

struct HistoriqueMentorSheet: View {
    @Environment(ClaudeStore.self) private var claude
    @Environment(DevoirsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let onOuvrirDevoir: (Devoir?) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if claude.resumeConversations.isEmpty {
                    ContentUnavailableView(
                        "Aucune discussion enregistrée",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text("Tes échanges avec Mentor sont sauvegardés automatiquement ici.")
                    )
                } else {
                    List {
                        ForEach(claude.resumeConversations) { item in
                            let estGenerale = item.cle == ClaudeStore.generale
                            let devoir = estGenerale ? nil : store.devoirs.first { $0.key == item.cle }
                            let titre = estGenerale ? "Discussion générale" : (devoir?.titre ?? "Devoir archivé")
                            let dernier = item.messages.last?.texte ?? ""
                            let apercu = dernier.isEmpty ? "📷 Photo d'exercice" : dernier

                            Button {
                                if estGenerale {
                                    onOuvrirDevoir(nil)
                                } else if let devoir {
                                    onOuvrirDevoir(devoir)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Label(titre, systemImage: estGenerale ? "sparkles" : "doc.text")
                                            .font(Typo.titreCarte)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer(minLength: 8)
                                        Text("\(item.messages.count) msg")
                                            .font(.caption.weight(.medium).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    if let matiere = devoir?.matiere {
                                        Text(matiere)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(Color.claude)
                                    }
                                    Text(apercu)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                .padding(.vertical, 2)
                            }
                            .swipeActions(edge: .trailing) {
                                Button("Supprimer", systemImage: "trash", role: .destructive) {
                                    claude.effacer(item.cle)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Discussions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !claude.resumeConversations.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Tout effacer", role: .destructive) {
                            claude.effacerTout()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}


// MARK: - Mémoire persistante de Mentor

struct MemoireMentorSheet: View {
    @Environment(ClaudeStore.self) private var claude
    @Environment(\.dismiss) private var dismiss
    @State private var nouveauTexte = ""
    @State private var ajoutEnCours = false
    @State private var souvenirAEditer: SouvenirMentor?
    @State private var texteEdition = ""
    @State private var editionEnCours = false

    private static let parseurISO: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private func formaterDate(_ brute: String) -> String? {
        guard let date = Self.parseurISO.date(from: brute) else { return nil }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .center, spacing: 10) {
                        TextField("Ex. : Je préfère des explications courtes avec des exemples", text: $nouveauTexte, axis: .vertical)
                            .lineLimit(1...3)
                        Button {
                            let texte = nouveauTexte
                            ajoutEnCours = true
                            Task {
                                let ok = await claude.ajouterMemoire(texte)
                                ajoutEnCours = false
                                if ok { nouveauTexte = "" }
                            }
                        } label: {
                            if ajoutEnCours {
                                ProgressView()
                            } else {
                                Text("Ajouter")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(nouveauTexte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || ajoutEnCours)
                    }
                } header: {
                    Text("Ajouter un souvenir")
                } footer: {
                    Text("Mentor retient aussi automatiquement ce que tu lui demandes (« Retiens que… ») et l'utilise dans toutes tes discussions.")
                }

                if let erreur = claude.erreurMemoire {
                    Section {
                        HStack {
                            Label(erreur, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(Palette.alerte)
                            Spacer()
                            Button("Réessayer") {
                                Task { await claude.chargerMemoires() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }

                Section {
                    if claude.chargementMemoires && claude.memoires.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Chargement de la mémoire…")
                                .foregroundStyle(.secondary)
                        }
                    } else if claude.memoires.isEmpty {
                        ContentUnavailableView(
                            "Aucun souvenir enregistré",
                            systemImage: "brain.head.profile",
                            description: Text("Ajoute une préférence ci-dessus ou dis simplement « Retiens que… » à Mentor.")
                        )
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(claude.memoires.reversed()) { souvenir in
                            HStack(alignment: .top, spacing: 10) {
                                Button {
                                    texteEdition = souvenir.texte
                                    souvenirAEditer = souvenir
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(souvenir.texte)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .multilineTextAlignment(.leading)
                                        if let date = formaterDate(souvenir.date) {
                                            Text(date)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                Button {
                                    texteEdition = souvenir.texte
                                    souvenirAEditer = souvenir
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Modifier ce souvenir")
                                Button(role: .destructive) {
                                    Task { await claude.supprimerMemoire(souvenir.id) }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Supprimer ce souvenir")
                            }
                            .padding(.vertical, 2)
                            .swipeActions(edge: .trailing) {
                                Button("Supprimer", systemImage: "trash", role: .destructive) {
                                    Task { await claude.supprimerMemoire(souvenir.id) }
                                }
                                Button("Modifier", systemImage: "pencil") {
                                    texteEdition = souvenir.texte
                                    souvenirAEditer = souvenir
                                }
                                .tint(Palette.mentor)
                            }
                        }
                    }
                } header: {
                    if !claude.memoires.isEmpty {
                        Text("Souvenirs (\(claude.memoires.count))")
                    }
                }
            }
            .navigationTitle("Mémoire")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
            .task { await claude.chargerMemoires() }
            .refreshable { await claude.chargerMemoires() }
            .sheet(item: $souvenirAEditer) { souvenir in
                NavigationStack {
                    Form {
                        Section("Modifier le souvenir") {
                            TextField("Souvenir", text: $texteEdition, axis: .vertical)
                                .lineLimit(2...6)
                        }
                    }
                    .navigationTitle("Modifier")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Annuler") { souvenirAEditer = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Enregistrer") {
                                let nouveau = texteEdition
                                editionEnCours = true
                                Task {
                                    let ok = await claude.modifierMemoire(id: souvenir.id, texte: nouveau)
                                    editionEnCours = false
                                    if ok { souvenirAEditer = nil }
                                }
                            }
                            .fontWeight(.semibold)
                            .disabled(texteEdition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || editionEnCours)
                        }
                    }
                }
                .presentationDetents([.height(240), .medium])
                .presentationDragIndicator(.visible)
            }
        }
    }
}

/// Étoile à 4 branches façon logo Gemini.
struct EtoileGemini: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
        p.closeSubpath()
        return p
    }
}

/// Pastille indiquant quelle IA a répondu (Gemini ou @Mentor).
struct BadgeSourceIA: View {
    let source: String

    private var estMentor: Bool { source == "mentor" }

    var body: some View {
        HStack(spacing: 5) {
            if estMentor {
                Image(systemName: "brain.head.profile")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.claude)
            } else {
                EtoileGemini()
                    .fill(LinearGradient(colors: [Palette.cobalt, Palette.mentor], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 11, height: 11)
            }
            Text(estMentor ? "Mentor" : "Gemini")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color(.tertiarySystemFill), in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(estMentor ? "Réponse de Mentor" : "Réponse de Gemini")
    }
}
