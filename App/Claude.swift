import Foundation
import Observation
import SwiftUI

struct MessageClaude: Identifiable, Hashable {
    enum Auteur: String { case eleve, claude }
    let id = UUID()
    let auteur: Auteur
    let texte: String
}

/// Temps de réflexion laissé à Claude (Opus 5.6 dans tous les cas).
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

/// Conversations avec Claude, qui tourne sur le mini-PC (serveur/claude.py). Rien n'est gardé après la fermeture de l'app.
@MainActor
@Observable
final class ClaudeStore {
    /// Clé de la conversation générale ; les autres sont les clés des devoirs.
    static let generale = "general"

    private(set) var conversations: [String: [MessageClaude]] = [:]
    private(set) var enAttente: Set<String> = []
    private(set) var erreurs: [String: String] = [:]

    func messages(_ cle: String) -> [MessageClaude] { conversations[cle] ?? [] }

    func envoyer(_ texte: String, cle: String, contexte: String) async {
        let question = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !enAttente.contains(cle) else { return }
        withAnimation(.snappy) { conversations[cle, default: []].append(MessageClaude(auteur: .eleve, texte: question)) }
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
            withAnimation(.snappy) { conversations[cle, default: []].append(MessageClaude(auteur: .claude, texte: reponse)) }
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
    }

    private struct ErreurClaude: Error { let message: String }

    private func appeler(_ messages: [MessageClaude], contexte: String) async throws -> String {
        let question = try JSONSerialization.data(withJSONObject: [
            "contexte": contexte,
            "niveau": UserDefaults.standard.string(forKey: Intelligence.cle) ?? Intelligence.approfondi.rawValue,
            "messages": messages.suffix(20).map { ["role": $0.auteur.rawValue, "texte": $0.texte] },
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
            throw ErreurClaude(message: "La conversation est trop longue. Commence-en une nouvelle.")
        case 429:
            throw ErreurClaude(message: "Mentor répond déjà à une autre question. Réessaie dans un instant.")
        default:
            throw ErreurClaude(message: "Mentor n'a pas pu répondre. Réessaie.")
        }
    }
}

/// Ce que Claude reçoit avec la question. Les absences et les retards ne sont jamais envoyés.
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
    @FocusState private var saisie: Bool

    private var attend: Bool { claude.enAttente.contains(cle) }
    private var vide: Bool { texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollViewReader { defilement in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if claude.messages(cle).isEmpty { accueil }
                    ForEach(claude.messages(cle)) { msg in
                        BulleClaude(message: msg)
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
            Text("Gemini").font(.subheadline.weight(.semibold)).foregroundStyle(Color.claude)
            Text("Mentor t'explique, t'interroge et relit ton travail. Il peut se tromper : vérifie les points importants.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var barre: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    choixNiveau
                    ForEach(suggestions, id: \.self) { s in
                        // « Vérifie ma réponse » attend un texte : on remplit le champ au lieu d'envoyer.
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
                    .opacity(vide || attend ? 0.4 : 1)
                    .disabled(vide || attend)
            }
            .padding(.leading, 18)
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
        texte = ""
        saisie = false
        compteurEnvois += 1
        Task { await claude.envoyer(question, cle: cle, contexte: contexte()) }
    }
}

struct BulleClaude: View {
    let message: MessageClaude

    var body: some View {
        if message.auteur == .eleve {
            Text(message.texte)
                .foregroundStyle(Color(.systemBackground))
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .background(Color.claude, in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 6, topTrailingRadius: 22))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 50)
        } else {
            MarkdownView(message.texte, cle: "claude")
                .textSelection(.enabled)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color(.secondarySystemGroupedBackground),
                            in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 6, bottomTrailingRadius: 22, topTrailingRadius: 22))
                .padding(.trailing, 24)
        }
    }
}
