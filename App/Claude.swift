import Foundation
import Observation
import PhotosUI
import SwiftUI
import UIKit

struct MessageClaude: Identifiable, Hashable, Codable {
    enum Auteur: String, Codable { case eleve, claude }
    let id: UUID
    let auteur: Auteur
    let texte: String
    var imageBase64: String?

    init(id: UUID = UUID(), auteur: Auteur, texte: String, imageBase64: String? = nil) {
        self.id = id
        self.auteur = auteur
        self.texte = texte
        self.imageBase64 = imageBase64
    }
}

/// Temps de réflexion laissé à Mentor (Gemini).
enum Intelligence: String, CaseIterable, Identifiable {
    case rapide, equilibre, approfondi, maximum

    static let cle = "intelligenceClaude"
    var id: String { rawValue }

    var nom: String {
        switch self {
        case .rapide: return "Rapide"
        case .equilibre: return "Équilibré"
        case .approfondi: return "Approfondi"
        case .maximum: return "Maximum"
        }
    }

    var detail: String {
        switch self {
        case .rapide: return "Questions simples"
        case .equilibre: return "Explications de cours"
        case .approfondi: return "Exercices et corrections"
        case .maximum: return "Problèmes difficiles, plus lent"
        }
    }

    var symbole: String {
        switch self {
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

    private(set) var conversations: [String: [MessageClaude]] = [:]
    private(set) var enAttente: Set<String> = []
    private(set) var erreurs: [String: String] = [:]
    /// Messages nouvellement reçus pendant cette session (pour l'affichage progressif).
    private(set) var nouveauxIds: Set<UUID> = []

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
    }

    func messages(_ cle: String) -> [MessageClaude] { conversations[cle] ?? [] }

    func marquerAnime(_ id: UUID) {
        nouveauxIds.remove(id)
    }

    func envoyer(_ texte: String, imageBase64: String? = nil, cle: String, contexte: String) async {
        let question = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!question.isEmpty || imageBase64 != nil), !enAttente.contains(cle) else { return }
        let msg = MessageClaude(auteur: .eleve, texte: question, imageBase64: imageBase64)
        withAnimation(.snappy) {
            conversations[cle, default: []].append(msg)
            tronquer(cle)
        }
        sauvegarder()
        await demander(cle: cle, contexte: contexte)
    }

    /// Redemande une réponse au dernier message, après une erreur.
    func demander(cle: String, contexte: String) async {
        guard !enAttente.contains(cle), messages(cle).last?.auteur == .eleve else { return }
        erreurs[cle] = nil
        enAttente.insert(cle)
        defer { enAttente.remove(cle) }
        do {
            let reponse = try await appeler(messages(cle), contexte: contexte)
            let msg = MessageClaude(auteur: .claude, texte: reponse)
            nouveauxIds.insert(msg.id)
            withAnimation(.snappy) {
                conversations[cle, default: []].append(msg)
                tronquer(cle)
            }
            sauvegarder()
        } catch let erreur as ErreurClaude {
            erreurs[cle] = erreur.message
        } catch {
            erreurs[cle] = "Mini-PC injoignable. Vérifie ta connexion, puis réessaie."
        }
    }

    func effacer(_ cle: String) {
        guard !enAttente.contains(cle) else { return }
        withAnimation(.snappy) { conversations[cle] = nil }
        erreurs[cle] = nil
        sauvegarder()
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

    private func appeler(_ messages: [MessageClaude], contexte: String) async throws -> String {
        let recents = Array(messages.suffix(20))
        let payloadMessages: [[String: Any]] = recents.enumerated().map { idx, m in
            var obj: [String: Any] = ["role": m.auteur.rawValue, "texte": m.texte]
            if let img = m.imageBase64, idx >= recents.count - 3 {
                obj["image"] = img
            }
            return obj
        }
        let question = try JSONSerialization.data(withJSONObject: [
            "contexte": contexte,
            "niveau": UserDefaults.standard.string(forKey: Intelligence.cle) ?? Intelligence.approfondi.rawValue,
            "messages": payloadMessages,
        ])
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
            return try JSONDecoder().decode([String: String].self, from: data)["reponse"] ?? ""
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

    var body: some View {
        NavigationStack {
            ConversationClaude(cle: ClaudeStore.generale,
                               suggestions: ["Organise ma semaine", "Que réviser en priorité ?", "Interroge-moi", "Explique-moi une notion"],
                               contexte: { ContexteClaude.general(store: store, pronote: pronote) })
                .navigationTitle("Mentor")
                .toolbar(.visible, for: .tabBar)
                .avecReglages()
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
    @AppStorage(Intelligence.cle) private var niveau = Intelligence.approfondi
    @State private var texte = ""
    @State private var compteurEnvois = 0
    @State private var photoSelection: PhotosPickerItem?
    @State private var photoBase64: String?
    @State private var photoApercu: UIImage?
    @FocusState private var saisie: Bool

    private var attend: Bool { claude.enAttente.contains(cle) }
    private var peutEnvoyer: Bool {
        (!texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || photoBase64 != nil) && !attend
    }

    var body: some View {
        ScrollViewReader { defilement in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if claude.messages(cle).isEmpty { accueil }
                    ForEach(claude.messages(cle)) { msg in
                        BulleClaude(
                            message: msg,
                            animer: claude.nouveauxIds.contains(msg.id),
                            finAnimation: { claude.marquerAnime(msg.id) }
                        )
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .opacity
                        ))
                    }
                    if attend {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Color.claude)
                                .symbolEffect(.pulse)
                            Text("Mentor réfléchit…")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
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
        .background(Fond(gauche: .orange, droite: Color.claude))
        .safeAreaInset(edge: .bottom) { barre }
        .sensoryFeedback(.impact(weight: .light), trigger: compteurEnvois)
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
            Text("Pose ta question").font(.title2.bold())
            Text("Gemini · Texte & photos d'exercices").font(.subheadline.weight(.semibold)).foregroundStyle(Color.claude)
            Text("Mentor t'explique, t'interroge et relit ton travail ou une photo d'exercice. Il peut se tromper : vérifie les points importants.")
                .font(.subheadline)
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
                .carte(rayon: 16)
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
                PhotosPicker(selection: $photoSelection, matching: .images) {
                    Image(systemName: photoApercu == nil ? "photo.badge.plus" : "photo.fill")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Color.claude)
                        .frame(width: 40, height: 44)
                }
                .disabled(attend)
                .accessibilityLabel("Joindre une photo d'exercice")

                TextField("Pose ta question", text: $texte, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($saisie)
                    .padding(.vertical, 11)

                Button("Envoyer", systemImage: "arrow.up") { envoyer(texte) }
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .foregroundStyle(Color(.systemBackground))
                    .frame(width: 44, height: 44)
                    .background(Color.claude, in: .circle)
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
        texte = ""
        photoBase64 = nil
        photoApercu = nil
        saisie = false
        compteurEnvois += 1
        Task { await claude.envoyer(question, imageBase64: img, cle: cle, contexte: contexte()) }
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
    @Environment(\.accessibilityReduceMotion) private var reduireAnimations
    let message: MessageClaude
    let animer: Bool
    let finAnimation: () -> Void

    @State private var texteVisible = ""
    @State private var copie = false

    private var imageJointe: UIImage? {
        guard let b64 = message.imageBase64, let data = Data(base64Encoded: b64) else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        if message.auteur == .eleve {
            VStack(alignment: .trailing, spacing: 8) {
                if let img = imageJointe {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: 210, maxHeight: 210)
                        .clipShape(.rect(cornerRadius: 16))
                }
                if !message.texte.isEmpty {
                    Text(message.texte)
                        .foregroundStyle(Color(.systemBackground))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 11)
                        .background(Color.claude, in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 6, topTrailingRadius: 22))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 50)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                MarkdownView(animer && !reduireAnimations ? texteVisible : message.texte, cle: "claude")
                    .textSelection(.enabled)
                HStack {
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
                            .foregroundStyle(copie ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color(.secondarySystemGroupedBackground),
                        in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 6, bottomTrailingRadius: 22, topTrailingRadius: 22))
            .padding(.trailing, 24)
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
