import SwiftUI

struct FicheRevision: Codable, Identifiable, Hashable {
    var id = UUID()
    let question: String
    let reponse: String
    let indice: String?

    enum CodingKeys: String, CodingKey { case question, reponse, indice }
}

struct QuestionQCM: Codable, Identifiable, Hashable {
    var id = UUID()
    let question: String
    let choix: [String]
    let indexBonneReponse: Int
    let explication: String

    enum CodingKeys: String, CodingKey { case question, choix, indexBonneReponse, explication }
}

struct PackRevision: Codable {
    let titre: String
    let flashcards: [FicheRevision]
    let quiz: [QuestionQCM]
}

/// Fiches de révision (flashcards retournables) et QCM interactif générés par Mentor.
struct RevisionView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case flashcards = "Flashcards"
        case quiz = "Quiz"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduire

    let titre: String
    let matiereCode: String
    let contexte: String

    @State private var mode: Mode = .flashcards
    @State private var pack: PackRevision?
    @State private var chargement = false
    @State private var erreur: String?

    // Flashcards state
    @State private var indexCarte = 0
    @State private var retournee = false
    @State private var indiceVisible = false
    @State private var maitrisees: Set<UUID> = []
    @State private var aRevoir: Set<UUID> = []

    // Quiz state
    @State private var indexQuestion = 0
    @State private var choixSelectionne: Int?
    @State private var bonnesReponses = 0
    @State private var quizTermine = false
    @State private var haptiqueOk = 0
    @State private var haptiqueKo = 0

    private var accent: Color { Matiere.encre(matiereCode) }

    var body: some View {
        NavigationStack {
            Group {
                if chargement {
                    vueChargement
                } else if let erreur {
                    vueErreur(erreur)
                } else if let pack {
                    VStack(spacing: 16) {
                        Picker("Mode", selection: $mode.animation(.snappy)) {
                            ForEach(Mode.allCases) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)

                        if mode == .flashcards {
                            vueFlashcards(pack.flashcards)
                        } else {
                            vueQuiz(pack.quiz)
                        }
                    }
                } else {
                    vueChargement
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Révision")
            .navigationSubtitle(titre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if pack != nil {
                        Button("Régénérer", systemImage: "arrow.clockwise") {
                            Task { await generer() }
                        }
                        .disabled(chargement)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: haptiqueOk)
            .sensoryFeedback(.error, trigger: haptiqueKo)
            .task {
                if pack == nil { await generer() }
            }
        }
    }

    private var vueChargement: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles")
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(Color.claude)
                .symbolEffect(.pulse)
            Text("Mentor prépare tes fiches…")
                .font(Typo.titreCarte)
            Text("Création de flashcards et d'un mini-quiz sur mesure.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            ProgressView()
                .padding(.top, 4)
        }
        .padding(32)
    }

    private func vueErreur(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Impossible de générer la révision", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Réessayer") { Task { await generer() } }
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - Flashcards

    @ViewBuilder
    private func vueFlashcards(_ cartes: [FicheRevision]) -> some View {
        if cartes.isEmpty {
            ContentUnavailableView("Aucune flashcard", systemImage: "rectangle.stack")
        } else if indexCarte >= cartes.count {
            VStack(spacing: 16) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.green)
                Text("Série terminée !")
                    .font(Typo.titreSection)
                HStack(spacing: 16) {
                    Label("\(maitrisees.count) maîtrisée\(maitrisees.count > 1 ? "s" : "")", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    if !aRevoir.isEmpty {
                        Label("\(aRevoir.count) à revoir", systemImage: "arrow.counterclockwise")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.subheadline.weight(.medium))
                HStack(spacing: 12) {
                    Button("Recommencer") {
                        withAnimation(.snappy) {
                            indexCarte = 0
                            retournee = false
                            indiceVisible = false
                            maitrisees = []
                            aRevoir = []
                        }
                    }
                    .buttonStyle(.bordered)
                    Button("Passer au Quiz") {
                        withAnimation(.snappy) { mode = .quiz }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 8)
            }
            .padding(28)
        } else {
            let carte = cartes[indexCarte]
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 6) {
                        HStack {
                            Text("Carte \(indexCarte + 1) sur \(cartes.count)")
                                .font(.footnote.weight(.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(maitrisees.count) maîtrisée\(maitrisees.count > 1 ? "s" : "")")
                                .font(.footnote.weight(.medium).monospacedDigit())
                                .foregroundStyle(.green)
                        }
                        ProgressView(value: Double(indexCarte), total: Double(cartes.count))
                            .tint(accent)
                    }

                    Button {
                        withAnimation(reduire ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.16)) {
                            retournee.toggle()
                        }
                    } label: {
                        ZStack {
                            faceCarte(
                                etiquette: "QUESTION",
                                texte: carte.question,
                                pied: "Touche la carte pour voir la réponse",
                                couleurEtiquette: accent
                            )
                            .opacity(retournee ? 0 : 1)

                            faceCarte(
                                etiquette: "RÉPONSE",
                                texte: carte.reponse,
                                pied: "Touche pour revenir à la question",
                                couleurEtiquette: .green
                            )
                            .rotation3DEffect(.degrees(reduire ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                            .opacity(retournee ? 1 : 0)
                        }
                        .rotation3DEffect(.degrees(retournee && !reduire ? 180 : 0), axis: (x: 0, y: 1, z: 0))
                    }
                    .buttonStyle(.plain)

                    if let indice = carte.indice, !indice.isEmpty, !retournee {
                        if indiceVisible {
                            HStack(spacing: 8) {
                                Image(systemName: "lightbulb.fill").foregroundStyle(.orange)
                                Text(indice)
                                    .font(.subheadline)
                                    .lineSpacing(2.5)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .carte()
                        } else {
                            Button("Afficher un indice", systemImage: "lightbulb") {
                                withAnimation(.snappy) { indiceVisible = true }
                            }
                            .font(.subheadline.weight(.medium))
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            aRevoir.insert(carte.id)
                            carteSuivante()
                        } label: {
                            Label("À revoir", systemImage: "arrow.counterclockwise")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)

                        Button {
                            maitrisees.insert(carte.id)
                            haptiqueOk += 1
                            carteSuivante()
                        } label: {
                            Label("Maîtrisé", systemImage: "checkmark")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
        }
    }

    private func faceCarte(etiquette: String, texte: String, pied: String, couleurEtiquette: Color) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(etiquette)
                .font(.caption.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(couleurEtiquette)
            Spacer(minLength: 8)
            Text(texte)
                .font(.title3.weight(.medium))
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            Text(pied)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(22)
        .frame(maxWidth: .infinity, minHeight: 240, alignment: .leading)
        .carte()
    }

    private func carteSuivante() {
        withAnimation(.snappy) {
            retournee = false
            indiceVisible = false
            indexCarte += 1
        }
    }

    // MARK: - Quiz (QCM)

    @ViewBuilder
    private func vueQuiz(_ questions: [QuestionQCM]) -> some View {
        if questions.isEmpty {
            ContentUnavailableView("Aucune question", systemImage: "questionmark.circle")
        } else if quizTermine || indexQuestion >= questions.count {
            let ratio = Double(bonnesReponses) / Double(max(1, questions.count))
            VStack(spacing: 16) {
                Image(systemName: ratio >= 0.75 ? "trophy.fill" : "sparkles")
                    .font(.system(size: 50))
                    .foregroundStyle(ratio >= 0.75 ? Color.orange : accent)
                Text("Score : \(bonnesReponses) / \(questions.count)")
                    .font(Typo.titreEcran.monospacedDigit())
                Text(ratio >= 0.75 ? "Excellent travail, tu maîtrises bien le sujet !" : "Bon entraînement ! Revois les fiches puis retente le quiz.")
                    .font(.subheadline)
                    .lineSpacing(3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Refaire le quiz") {
                    withAnimation(.snappy) {
                        indexQuestion = 0
                        choixSelectionne = nil
                        bonnesReponses = 0
                        quizTermine = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
            }
            .padding(28)
        } else {
            let q = questions[indexQuestion]
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 6) {
                        HStack {
                            Text("Question \(indexQuestion + 1) sur \(questions.count)")
                                .font(.footnote.weight(.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("Score : \(bonnesReponses)")
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .foregroundStyle(accent)
                        }
                        ProgressView(value: Double(indexQuestion), total: Double(questions.count))
                            .tint(accent)
                    }

                    Text(q.question)
                        .font(.title3.weight(.semibold))
                        .lineSpacing(3.5)
                        .padding(.top, 4)

                    VStack(spacing: 10) {
                        ForEach(Array(q.choix.enumerated()), id: \.offset) { idx, option in
                            boutonChoix(option, index: idx, question: q)
                        }
                    }

                    if let choisi = choixSelectionne {
                        let juste = choisi == q.indexBonneReponse
                        VStack(alignment: .leading, spacing: 6) {
                            Label(juste ? "Bonne réponse !" : "Pas tout à fait", systemImage: juste ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(juste ? Color.green : Color.red)
                            if !q.explication.isEmpty {
                                Text(q.explication)
                                    .font(.subheadline)
                                    .lineSpacing(3)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .carte()

                        Button {
                            withAnimation(.snappy) {
                                if indexQuestion + 1 >= questions.count {
                                    quizTermine = true
                                } else {
                                    indexQuestion += 1
                                    choixSelectionne = nil
                                }
                            }
                        } label: {
                            Text(indexQuestion + 1 >= questions.count ? "Voir mon score" : "Question suivante")
                                .font(.headline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
        }
    }

    private func boutonChoix(_ texte: String, index: Int, question: QuestionQCM) -> some View {
        let repondu = choixSelectionne != nil
        let estSelectionne = choixSelectionne == index
        let estCorrect = index == question.indexBonneReponse

        let bordure: Color = {
            guard repondu else { return Color(.separator).opacity(0.25) }
            if estCorrect { return .green }
            if estSelectionne { return .red }
            return Color(.separator).opacity(0.2)
        }()

        let fond: Color = {
            guard repondu else { return Color(.secondarySystemGroupedBackground) }
            if estCorrect { return Palette.succes.opacity(0.12) }
            if estSelectionne { return Palette.danger.opacity(0.12) }
            return Color(.secondarySystemGroupedBackground)
        }()

        return Button {
            guard !repondu else { return }
            withAnimation(.snappy) {
                choixSelectionne = index
                if estCorrect {
                    bonnesReponses += 1
                    haptiqueOk += 1
                } else {
                    haptiqueKo += 1
                }
            }
        } label: {
            HStack(spacing: 12) {
                Text(["A", "B", "C", "D"][safe: index] ?? "\(index + 1)")
                    .font(.caption.weight(.semibold))
                    .frame(width: 26, height: 26)
                    .background(bordure.opacity(repondu && (estCorrect || estSelectionne) ? 0.25 : 0.15), in: .circle)
                    .foregroundStyle(repondu && (estCorrect || estSelectionne) ? bordure : Color.primary)
                Text(texte)
                    .font(.body)
                    .lineSpacing(2)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if repondu && estCorrect {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.succes)
                } else if repondu && estSelectionne {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.danger)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fond, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(bordure, lineWidth: repondu && (estCorrect || estSelectionne) ? 1.5 : 0.5)
            }
        }
        .buttonStyle(.plain)
        .disabled(repondu)
    }

    // MARK: - Génération via Mentor

    private func generer() async {
        chargement = true
        erreur = nil
        indexCarte = 0
        retournee = false
        indiceVisible = false
        maitrisees = []
        aRevoir = []
        indexQuestion = 0
        choixSelectionne = nil
        bonnesReponses = 0
        quizTermine = false
        defer { chargement = false }

        let prompt = """
        Génère un pack de révision en français pour un élève de lycée professionnel sur le sujet fourni dans <donnees>.
        Réponds UNIQUEMENT par un objet JSON valide, sans texte avant ni après, sans balises Markdown, au format exact :
        {
          "titre": "Titre court de la révision",
          "flashcards": [
            {"question": "Question claire ?", "reponse": "Réponse concise et précise", "indice": "Petit indice optionnel"}
          ],
          "quiz": [
            {"question": "Question QCM ?", "choix": ["Option A", "Option B", "Option C", "Option D"], "indexBonneReponse": 0, "explication": "Courte explication"}
          ]
        }
        Contraintes : 5 flashcards utiles et 4 questions QCM avec exactement 4 choix chacune et indexBonneReponse entre 0 et 3.
        """

        do {
            let corps = try JSONSerialization.data(withJSONObject: [
                "contexte": contexte,
                "niveau": Intelligence.equilibre.rawValue,
                "messages": [["role": "eleve", "texte": prompt]],
            ])
            let (statut, data) = try await Liaison.demander("claude", corps: corps, delai: 120)
            guard statut == 200,
                  let brut = try JSONDecoder().decode([String: String].self, from: data)["reponse"] else {
                erreur = "Mentor n'a pas pu générer la révision. Réessaie dans un instant."
                return
            }
            pack = try Self.decoderPack(brut)
        } catch Liaison.Erreur.nonAutorise {
            erreur = "Autorise d'abord cet iPhone dans Réglages."
        } catch Liaison.Erreur.refuse {
            erreur = "Cet iPhone n'est plus autorisé. Autorise-le dans Réglages."
        } catch {
            erreur = "Impossible de lire les fiches générées. Appuie sur Réessayer."
        }
    }

    private static func decoderPack(_ brut: String) throws -> PackRevision {
        var texte = brut.trimmingCharacters(in: .whitespacesAndNewlines)
        if texte.hasPrefix("```") {
            if let saut = texte.firstIndex(of: "\n") {
                texte = String(texte[texte.index(after: saut)...])
            }
            if let fin = texte.range(of: "```", options: .backwards) {
                texte = String(texte[..<fin.lowerBound])
            }
        }
        if let debut = texte.firstIndex(of: "{"), let fin = texte.lastIndex(of: "}") {
            texte = String(texte[debut...fin])
        }
        guard let jsonData = texte.data(using: .utf8) else {
            throw URLError(.cannotParseResponse)
        }
        return try JSONDecoder().decode(PackRevision.self, from: jsonData)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
