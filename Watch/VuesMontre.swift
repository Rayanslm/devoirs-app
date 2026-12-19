import SwiftUI

struct ListeMontre: View {
    @Environment(MontreStore.self) private var store

    var body: some View {
        NavigationStack {
            List {
                if store.devoirs.isEmpty {
                    Text(store.chargement ? "Chargement…" : "Aucun devoir. Ouvre Devoirs sur l'iPhone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    let minutes = store.aFaire.compactMap(\.minutes).reduce(0, +)
                    LabeledContent {
                        Text(Format.duree(minutes))
                    } label: {
                        Text("\(store.aFaire.count) à faire")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                ForEach(store.parJour, id: \.date) { groupe in
                    Section(Format.jour(groupe.date)) {
                        ForEach(groupe.devoirs) { devoir in
                            NavigationLink(value: devoir) { LigneMontre(devoir: devoir) }
                        }
                    }
                }
            }
            .navigationTitle("Devoirs")
            .navigationDestination(for: Devoir.self) { DetailMontre(devoir: $0) }
        }
        .task { await store.actualiser() }
    }
}

struct LigneMontre: View {
    let devoir: Devoir

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(devoir.matiere, systemImage: devoir.symbole)
                .font(.caption2)
                .foregroundStyle(devoir.couleur)
            Text(devoir.titre)
                .font(.headline)
                .lineLimit(2)
                .strikethrough(devoir.fait)
            Label("\(devoir.statut.texte) · \(devoir.dureeTexte)", systemImage: devoir.statut.symbole)
                .font(.caption2)
                .foregroundStyle(devoir.statut.couleur)
        }
        .padding(.vertical, 2)
    }
}

struct DetailMontre: View {
    let devoir: Devoir

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Label(devoir.matiere, systemImage: devoir.symbole)
                    .font(.caption)
                    .foregroundStyle(devoir.couleur)
                Text(devoir.titre)
                    .font(.title3.bold())
                Label(Format.jour(devoir.echeance), systemImage: "calendar")
                    .font(.footnote)
                Label(devoir.dureeTexte, systemImage: "timer")
                    .font(.footnote)
                Label(devoir.statut.texte, systemImage: devoir.statut.symbole)
                    .font(.footnote)
                    .foregroundStyle(devoir.statut.couleur)
                if !devoir.resume.isEmpty {
                    Text(devoir.resume).font(.footnote)
                }
                if devoir.analyse && devoir.faisable != true && !devoir.raisonNonFaisable.isEmpty {
                    Text(devoir.raisonNonFaisable)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let brouillon = devoir.brouillonMarkdown, !brouillon.isEmpty {
                    Divider()
                    Text(devoir.prepare ? "Brouillon" : "Conseils")
                        .font(.headline)
                    ForEach(Array(lignes(brouillon).enumerated()), id: \.offset) { _, ligne in
                        Text(ligne.texte)
                            .font(ligne.titre ? .footnote.bold() : .footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .navigationTitle(devoir.matiere)
    }

    /// Markdown simplifié pour le petit écran : titres en gras, puces, tableaux aplatis.
    private func lignes(_ markdown: String) -> [(texte: AttributedString, titre: Bool)] {
        markdown.components(separatedBy: "\n").compactMap { brut in
            var l = brut.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty, l != "---", !(l.hasPrefix("|") && l.contains("--")) else { return nil }
            var titre = false
            while l.hasPrefix("#") { l.removeFirst(); titre = true }
            l = l.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("- ") || l.hasPrefix("* ") { l = "• " + l.dropFirst(2) }
            if l.hasPrefix(">") { l = String(l.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if l.hasPrefix("|") {
                l = l.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " · ")
            }
            let texte = (try? AttributedString(markdown: l, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(l)
            return (texte, titre)
        }
    }
}
