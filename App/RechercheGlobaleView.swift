import SwiftUI

/// Recherche globale instantanée dans les devoirs, notes, matières, cours à venir et conversations Mentor.
struct RechercheGlobaleSheet: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(PronoteStore.self) private var pronote
    @Environment(ClaudeStore.self) private var claude
    @Environment(\.dismiss) private var dismiss

    let onOuvrirDevoir: (Devoir) -> Void
    let onOuvrirMatiere: (MoyenneMatiere) -> Void
    let onOuvrirCoursLe: (Date) -> Void
    let onOuvrirMentor: (Devoir?) -> Void

    @State private var texte = ""

    private var requete: String {
        texte.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var devoirsTrouves: [Devoir] {
        guard !requete.isEmpty else { return [] }
        return store.devoirs.filter {
            $0.titre.localizedCaseInsensitiveContains(requete)
                || $0.matiere.localizedCaseInsensitiveContains(requete)
                || $0.resume.localizedCaseInsensitiveContains(requete)
                || $0.consigne.localizedCaseInsensitiveContains(requete)
        }.prefix(8).map { $0 }
    }

    private var matieresTrouvees: [MoyenneMatiere] {
        guard !requete.isEmpty, let matieres = pronote.donnees?.moyennes.matieres else { return [] }
        return matieres.filter {
            $0.nom.localizedCaseInsensitiveContains(requete)
                || $0.code.localizedCaseInsensitiveContains(requete)
        }.prefix(6).map { $0 }
    }

    private var notesTrouvees: [Note] {
        guard !requete.isEmpty, let notes = pronote.donnees?.notes else { return [] }
        return notes.filter {
            $0.matiere.localizedCaseInsensitiveContains(requete)
                || $0.commentaire.localizedCaseInsensitiveContains(requete)
        }.prefix(8).map { $0 }
    }

    private var coursTrouves: [Cours] {
        guard !requete.isEmpty, let cours = pronote.donnees?.cours else { return [] }
        return cours.filter {
            $0.dateFin >= .now && (
                $0.matiere.localizedCaseInsensitiveContains(requete)
                || $0.salle.localizedCaseInsensitiveContains(requete)
                || $0.prof.localizedCaseInsensitiveContains(requete)
            )
        }.sorted { $0.dateDebut < $1.dateDebut }.prefix(8).map { $0 }
    }

    private struct ResultatMentor: Identifiable {
        let id: String
        let cle: String
        let titre: String
        let extrait: String
        let devoir: Devoir?
    }

    private var mentorTrouves: [ResultatMentor] {
        guard !requete.isEmpty else { return [] }
        var resultats: [ResultatMentor] = []
        for item in claude.resumeConversations {
            let matches = item.messages.filter { $0.texte.localizedCaseInsensitiveContains(requete) }
            guard let premier = matches.last else { continue }
            let devoir = item.cle == ClaudeStore.generale ? nil : store.devoirs.first { $0.key == item.cle }
            let titre = item.cle == ClaudeStore.generale ? "Discussion générale" : (devoir?.titre ?? "Discussion archivée")
            let propre = premier.texte
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "**", with: "")
            resultats.append(ResultatMentor(
                id: item.cle,
                cle: item.cle,
                titre: titre,
                extrait: propre,
                devoir: devoir
            ))
        }
        return Array(resultats.prefix(6))
    }

    private var aucunResultat: Bool {
        devoirsTrouves.isEmpty && matieresTrouvees.isEmpty && notesTrouvees.isEmpty && coursTrouves.isEmpty && mentorTrouves.isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                if requete.isEmpty {
                    raccourcisRapides
                } else if aucunResultat {
                    ContentUnavailableView.search(text: requete)
                        .listRowBackground(Color.clear)
                } else {
                    if !devoirsTrouves.isEmpty {
                        Section("Devoirs") {
                            ForEach(devoirsTrouves) { d in
                                Button {
                                    dismiss()
                                    onOuvrirDevoir(d)
                                } label: {
                                    HStack(spacing: 12) {
                                        TuileEmoji(code: d.matierePronote)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(d.titre)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text("\(d.matiere) · \(Format.jour(d.echeance))")
                                                .font(.caption)
                                                .foregroundStyle(d.fait ? Palette.succes : .secondary)
                                        }
                                        Spacer()
                                        if d.fait {
                                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.succes)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !matieresTrouvees.isEmpty {
                        Section("Matières") {
                            ForEach(matieresTrouvees) { m in
                                Button {
                                    dismiss()
                                    onOuvrirMatiere(m)
                                } label: {
                                    HStack(spacing: 12) {
                                        TuileEmoji(code: m.code)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(m.nom)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Text("Classe \(m.classe.map(Format.note) ?? "–")")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(m.moyenne.map(Format.note) ?? "–")
                                            .font(.headline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(Matiere.encre(m.code))
                                    }
                                }
                            }
                        }
                    }

                    if !notesTrouvees.isEmpty {
                        Section("Notes") {
                            ForEach(notesTrouvees) { n in
                                Button {
                                    dismiss()
                                    if let m = pronote.matiere(pour: n) { onOuvrirMatiere(m) }
                                } label: {
                                    HStack(spacing: 12) {
                                        TuileEmoji(code: n.code)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(n.commentaire.isEmpty ? n.matiere : n.commentaire)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text("\(n.matiere) · \(Format.jourMois(n.jour))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if let v = n.note {
                                            Text("\(Format.note(v))/\(Format.note(n.sur))")
                                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                                .foregroundStyle(Matiere.encre(n.code))
                                        } else {
                                            Text(n.mention)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !coursTrouves.isEmpty {
                        Section("Cours à venir") {
                            ForEach(coursTrouves) { c in
                                Button {
                                    dismiss()
                                    onOuvrirCoursLe(Calendar.current.startOfDay(for: c.dateDebut))
                                } label: {
                                    HStack(spacing: 12) {
                                        TuileEmoji(code: c.code)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(c.matiere)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .strikethrough(c.annule)
                                            Text("\(Format.jour(c.dateDebut)) · \(Format.heure(c.dateDebut))–\(Format.heure(c.dateFin))\(c.salle.isEmpty ? "" : " · Salle \(c.salle)")")
                                                .font(.caption)
                                                .foregroundStyle(c.annule ? Palette.danger : .secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !mentorTrouves.isEmpty {
                        Section("Conversations Mentor") {
                            ForEach(mentorTrouves) { r in
                                Button {
                                    dismiss()
                                    onOuvrirMentor(r.devoir)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Label(r.titre, systemImage: "sparkles")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Color.claude)
                                        Text(r.extrait)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $texte, placement: .navigationBarDrawer(displayMode: .always), prompt: "Devoirs, notes, matières, cours, Mentor…")
            .navigationTitle("Recherche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var raccourcisRapides: some View {
        if let d = store.prioritaire {
            Section("Accès rapide") {
                Button {
                    dismiss()
                    onOuvrirDevoir(d)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Devoir prioritaire").font(.caption).foregroundStyle(.secondary)
                            Text(d.titre).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                        }
                    } icon: {
                        Image(systemName: "checklist").foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
        if let derniere = pronote.donnees?.notes.first, let m = pronote.matiere(pour: derniere) {
            Section {
                Button {
                    dismiss()
                    onOuvrirMatiere(m)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Dernière note").font(.caption).foregroundStyle(.secondary)
                            Text("\(derniere.matiere) · \(derniere.note.map(Format.note) ?? derniere.mention)/\(Format.note(derniere.sur))")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        }
                    } icon: {
                        Image(systemName: "chart.bar.fill").foregroundStyle(Matiere.encre(derniere.code))
                    }
                }
            }
        }
        Section("Suggestions") {
            let pistes = ["Maths", "Français", "Anglais", "Contrôle", "Stage"]
            ForEach(pistes, id: \.self) { mot in
                Button {
                    texte = mot
                } label: {
                    Label(mot, systemImage: "magnifyingglass")
                        .foregroundStyle(.primary)
                }
            }
        }
    }
}
