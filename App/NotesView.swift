import Charts
import SwiftUI

struct NotesView: View {
    @Environment(PronoteStore.self) private var pronote
    @Binding var chemin: NavigationPath
    @Binding var matiereAOuvrir: MoyenneMatiere?
    @State private var recherche = ""

    private var requete: String { recherche.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack(path: $chemin) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    EtatPronote()
                    if let d = pronote.donnees {
                        if d.notes.isEmpty && d.moyennes.matieres.isEmpty {
                            ContentUnavailableView("Aucune note", systemImage: "chart.bar",
                                                   description: Text("Tes notes apparaîtront ici dès leur publication."))
                        } else if !requete.isEmpty {
                            resultatsRecherche(d)
                        } else {
                            CarteMoyenne(donnees: d)
                            if !d.notes.isEmpty {
                                BandeNotes(notes: Array(d.notes.prefix(10))) { note in
                                    if let m = pronote.matiere(pour: note) {
                                        chemin.append(m)
                                    }
                                }
                            }
                            Rubrique(titre: "Matières") {
                                VStack(spacing: 0) {
                                    ForEach(d.moyennes.matieres) { m in
                                        NavigationLink(value: m) { LigneMatiere(matiere: m) }.buttonStyle(.plain)
                                        if m != d.moyennes.matieres.last { Divider() }
                                    }
                                }
                                .padding(.horizontal, 16)
                                .carte()
                            }

                            NavigationLink { VieScolaireView(donnees: d) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "person.badge.clock")
                                        .font(.title3)
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 40, height: 40)
                                        .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 12, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Vie scolaire").font(Typo.titreCarte).foregroundStyle(.primary)
                                        let aJustifier = d.absences.filter { !$0.justifiee }.count + d.retards.filter { !$0.justifie }.count
                                        Text(aJustifier > 0
                                             ? "\(aJustifier) à justifier · \(d.absences.count) abs. · \(d.retards.count) ret."
                                             : "\(d.absences.count) absence\(d.absences.count > 1 ? "s" : "") · \(d.retards.count) retard\(d.retards.count > 1 ? "s" : "")")
                                            .font(.footnote.monospacedDigit())
                                            .foregroundStyle(aJustifier > 0 ? Palette.alerte : Color.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(14)
                                .carte()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Fond(gauche: Matiere.couleur("FRANCAIS"), droite: Matiere.couleur("ANGLAIS LV1")))
            .navigationTitle("Notes")
            .navigationSubtitle(pronote.donnees?.periode ?? "")
            .searchable(text: $recherche, prompt: "Rechercher une matière ou une note")
            .navigationDestination(for: MoyenneMatiere.self) { MatiereView(matiere: $0) }
            .avecReglages()
            .refreshable { await pronote.actualiser() }
            .onAppear { consommerMatiereAOuvrir() }
            .onChange(of: matiereAOuvrir) { _, _ in consommerMatiereAOuvrir() }
        }
    }

    @ViewBuilder
    private func resultatsRecherche(_ d: PronoteReponse) -> some View {
        let matieres = d.moyennes.matieres.filter {
            $0.nom.localizedCaseInsensitiveContains(requete) || $0.code.localizedCaseInsensitiveContains(requete)
        }
        let notes = d.notes.filter {
            $0.matiere.localizedCaseInsensitiveContains(requete)
                || $0.commentaire.localizedCaseInsensitiveContains(requete)
        }
        if matieres.isEmpty && notes.isEmpty {
            ContentUnavailableView.search(text: requete)
        } else {
            if !matieres.isEmpty {
                Rubrique(titre: "Matières (\(matieres.count))") {
                    VStack(spacing: 0) {
                        ForEach(matieres) { m in
                            NavigationLink(value: m) { LigneMatiere(matiere: m) }.buttonStyle(.plain)
                            if m != matieres.last { Divider() }
                        }
                    }
                    .padding(.horizontal, 16)
                    .carte()
                }
            }
            if !notes.isEmpty {
                Rubrique(titre: "Notes (\(notes.count))") {
                    VStack(spacing: 0) {
                        ForEach(notes) { n in
                            Button {
                                if let m = pronote.matiere(pour: n) { chemin.append(m) }
                            } label: {
                                LigneNoteRecherche(note: n)
                            }
                            .buttonStyle(.plain)
                            if n != notes.last { Divider() }
                        }
                    }
                    .padding(.horizontal, 16)
                    .carte()
                }
            }
        }
    }

    private func consommerMatiereAOuvrir() {
        guard let cible = matiereAOuvrir else { return }
        matiereAOuvrir = nil
        chemin = NavigationPath()
        chemin.append(cible)
    }
}

private struct LigneNoteRecherche: View {
    let note: Note

    var body: some View {
        HStack(spacing: 12) {
            TuileEmoji(code: note.code)
            VStack(alignment: .leading, spacing: 2) {
                Text(note.commentaire.isEmpty ? note.matiere : note.commentaire)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("\(note.matiere) · \(Format.jourMois(note.jour))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let v = note.note {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(Format.note(v)).font(.title3.bold().monospacedDigit())
                    Text("/\(Format.note(note.sur))").font(.footnote.weight(.medium).monospacedDigit())
                }
                .foregroundStyle(Matiere.encre(note.code))
            } else {
                Text(note.mention).font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
    }
}

/// Moyenne générale et sa courbe.
struct CarteMoyenne: View {
    @Environment(ObjectifsStore.self) private var objectifs
    let donnees: PronoteReponse
    private let teinte = Matiere.encre("SC.PHYS.& PHYS.APPLI")
    @State private var editionObjectif = false

    private struct Point: Identifiable {
        let id: Date
        let valeur: Double
    }

    /// Moyenne recalculée après chaque journée de notes : moyenne des matières, notes pondérées par leur coefficient.
    private var points: [Point] {
        var sommes: [String: (total: Double, coefs: Double)] = [:]
        var resultat: [Point] = []
        let parJour = Dictionary(grouping: donnees.notes.filter { $0.surVingt != nil && $0.coef > 0 }, by: \.jour)
        for (jour, notes) in parJour.sorted(by: { $0.key < $1.key }) {
            for n in notes {
                let s = sommes[n.groupe] ?? (0, 0)
                sommes[n.groupe] = (s.total + (n.surVingt ?? 0) * n.coef, s.coefs + n.coef)
            }
            let moyennes = sommes.values.map { $0.total / $0.coefs }
            resultat.append(Point(id: jour, valeur: moyennes.reduce(0, +) / Double(moyennes.count)))
        }
        return resultat
    }

    var body: some View {
        let points = points
        VStack(alignment: .leading, spacing: 10) {
            if points.count > 2, let dernier = points.last {
                let ecart = dernier.valeur - points[0].valeur
                let signe = ecart >= 0 ? "+" : ""
                Text("Évolution de la période : \(signe)\(Format.moyenne(ecart))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Format.moyenne(donnees.moyennes.generale))
                    .font(.system(size: 46, weight: .bold).monospacedDigit())
                    .foregroundStyle(teinte)
                    .contentTransition(.numericText())
                Text("/20").font(.title3.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                if let gen = donnees.moyennes.generale, let classe = donnees.moyennes.generaleClasse {
                    let diff = gen - classe
                    HStack(spacing: 4) {
                        Image(systemName: diff >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.caption.weight(.bold))
                        Text("\(diff >= 0 ? "+" : "")\(Format.moyenne(diff))")
                            .font(.caption.weight(.bold).monospacedDigit())
                    }
                    .foregroundStyle(diff >= 0 ? Palette.succes : Palette.alerte)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background((diff >= 0 ? Palette.succes : Palette.alerte).opacity(0.14), in: .capsule)
                }
            }
            if points.count > 1 {
                let plancher = max(0, floor((points.map(\.valeur).min() ?? 0) - 2))
                Chart {
                    if let classe = donnees.moyennes.generaleClasse {
                        RuleMark(y: .value("Classe", classe))
                            .foregroundStyle(.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
                            .annotation(position: .bottom, alignment: .trailing) {
                                Text("Classe \(Format.moyenne(classe))").font(.caption).foregroundStyle(.secondary)
                            }
                    }
                    ForEach(points) { p in
                        AreaMark(x: .value("Date", p.id), yStart: .value("Plancher", plancher), yEnd: .value("Moyenne", p.valeur))
                            .foregroundStyle(LinearGradient(colors: [teinte.opacity(0.24), .clear], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Date", p.id), y: .value("Moyenne", p.valeur))
                            .foregroundStyle(teinte)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }
                }
                .chartYScale(domain: plancher...20)
                .chartYAxis { AxisMarks(position: .leading, values: .stride(by: 5)) }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) {
                        AxisValueLabel(format: .dateTime.month(.abbreviated).locale(Locale(identifier: "fr_FR")))
                    }
                }
                .frame(height: 150)
            } else {
                Text("Classe \(Format.moyenne(donnees.moyennes.generaleClasse))").font(.subheadline).foregroundStyle(.secondary)
            }
            Divider()
            Button { editionObjectif = true } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(
                            objectifs.objectifGlobal.map { "Objectif général : \(Format.moyenne($0))/20" } ?? "Fixer un objectif de moyenne générale",
                            systemImage: "target"
                        )
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(teinte)
                        Spacer()
                        if let obj = objectifs.objectifGlobal, let gen = donnees.moyennes.generale {
                            let ecart = gen - obj
                            Text(ecart >= 0 ? "Atteint" : "\(Format.moyenne(ecart)) pt")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(ecart >= 0 ? Palette.succes : .secondary)
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    if let obj = objectifs.objectifGlobal, let gen = donnees.moyennes.generale {
                        ProgressView(value: min(1, max(0, gen / obj)))
                            .tint(gen >= obj ? Palette.succes : teinte)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $editionObjectif) {
                EditionObjectifSheet(
                    titre: "Objectif général",
                    sousTitre: "Moyenne générale visée sur 20",
                    valeurActuelle: objectifs.objectifGlobal,
                    moyenneActuelle: donnees.moyennes.generale,
                    couleur: teinte
                ) { nouvelle in
                    objectifs.definirObjectifGlobal(nouvelle)
                }
            }
        }
        .padding(18)
        .carte()
    }
}

/// Dernières notes, en cartes horizontales.
struct BandeNotes: View {
    let notes: [Note]
    var onSelect: ((Note) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(notes) { n in
                    let carteNote = VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Text(Matiere.emoji(n.code)).font(.subheadline)
                            Text(n.matiere)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Matiere.encre(n.code))
                            Spacer(minLength: 4)
                            if onSelect != nil {
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        Text(n.commentaire.isEmpty ? Format.jourMois(n.jour) : n.commentaire)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.primary)
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            if let v = n.note {
                                Text(Format.note(v))
                                    .font(.title2.bold().monospacedDigit())
                                    .foregroundStyle(Matiere.encre(n.code))
                                Text("/\(Format.note(n.sur))")
                                    .font(.footnote.weight(.medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(n.mention)
                                    .font(.headline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .lineLimit(1)
                    .padding(14)
                    .frame(width: 172, alignment: .leading)
                    .pastel(n.code, rayon: 16)
                    .accessibilityElement(children: .combine)

                    if let onSelect {
                        Button { onSelect(n) } label: { carteNote }
                            .buttonStyle(StyleBoutonRebond())
                    } else {
                        carteNote
                    }
                }
            }
        }
        .scrollClipDisabled()
    }
}

struct LigneMatiere: View {
    @Environment(PronoteStore.self) private var pronote
    @Environment(ObjectifsStore.self) private var objectifs
    let matiere: MoyenneMatiere

    var body: some View {
        let tendance = ObjectifsStore.tendance(notes: pronote.notes(matiere))
        let aObjectif = objectifs.objectif(pour: matiere.id) != nil
        HStack(spacing: 12) {
            TuileEmoji(code: matiere.code)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(matiere.nom).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    if aObjectif {
                        Image(systemName: "target")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Matiere.encre(matiere.code))
                    }
                }
                Text("Classe \(matiere.classe.map(Format.note) ?? "–")").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(matiere.moyenne.map(Format.note) ?? "–")
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(Matiere.encre(matiere.code))
                BadgeTendance(tendance: tendance)
            }
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct ListeNotes: View {
    let notes: [Note]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(notes) { n in
                LigneNote(note: n)
                if n != notes.last { Divider() }
            }
        }
        .padding(.horizontal, 16)
        .carte()
    }
}

struct LigneNote: View {
    let note: Note

    private var detail: String {
        let coef = note.coef == 1 ? "" : " · coef. \(Format.note(note.coef))"
        return Format.jourMois(note.jour) + coef
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.commentaire.isEmpty ? "Contrôle" : note.commentaire).font(.body.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let valeur = note.note {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(Format.note(valeur)).font(.title3.bold().monospacedDigit())
                        Text("/\(Format.note(note.sur))").font(.footnote.weight(.medium).monospacedDigit())
                    }
                    .foregroundStyle(Matiere.encre(note.code))
                } else {
                    Text(note.mention).font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
                }
                if let classe = note.classe {
                    Text("Classe \(Format.note(classe))").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

struct MatiereView: View {
    @Environment(PronoteStore.self) private var pronote
    @Environment(ObjectifsStore.self) private var objectifs
    let matiere: MoyenneMatiere
    @State private var selection: Date?
    @State private var revisionOuverte = false
    @State private var mentorOuvert = false

    private var notes: [Note] { pronote.notes(matiere) }
    private var tracees: [Note] { notes.filter { $0.note != nil }.sorted { $0.date < $1.date } }

    /// Note la plus proche du doigt, sinon la dernière.
    private var choisie: Note? {
        guard let selection else { return tracees.last }
        return tracees.min { abs($0.jour.timeIntervalSince(selection)) < abs($1.jour.timeIntervalSince(selection)) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                EnTeteCouleur(code: matiere.code) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(matiere.nom).font(Typo.titreEcran).accessibilityAddTraits(.isHeader)
                            HStack(spacing: 8) {
                                Text("\(notes.count) note\(notes.count > 1 ? "s" : "")").font(.subheadline)
                                BadgeTendance(tendance: ObjectifsStore.tendance(notes: notes), surFondSombre: true)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(matiere.moyenne.map(Format.note) ?? "–").font(Typo.chiffreHero)
                            Text("Classe \(matiere.classe.map(Format.note) ?? "–")").font(.subheadline)
                        }
                    }
                    if tracees.count > 1 { evolution }
                }

                ObjectifMatiereCard(matiere: matiere, notes: notes)
                    .padding(.horizontal, 20)

                SimulateurNoteView(matiere: matiere, notes: notes)
                    .padding(.horizontal, 20)

                Button { mentorOuvert = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.title3)
                            .foregroundStyle(Color.claude)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Demander à Mentor").font(Typo.titreCarte).foregroundStyle(Color.claude)
                            Text("Plan concret pour progresser en \(matiere.nom)").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .background(Color.claude.opacity(0.11), in: .rect(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .sheet(isPresented: $mentorOuvert) {
                    ClaudeMatiereView(
                        matiere: matiere,
                        notes: notes,
                        objectif: objectifs.objectif(pour: matiere.id)
                    )
                }

                Button { revisionOuverte = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.stack.fill")
                            .font(.title3)
                            .foregroundStyle(Matiere.encre(matiere.code))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Réviser cette matière").font(Typo.titreCarte).foregroundStyle(.primary)
                            Text("Flashcards & QCM générés par Mentor").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .carte()
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .sheet(isPresented: $revisionOuverte) {
                    let contexteMatiere = "Matière : \(matiere.nom)\nMoyenne actuelle : \(Format.moyenne(matiere.moyenne))/20\nNotes récentes :\n" +
                        notes.prefix(10).map { "- \($0.date) : \($0.note.map(Format.note) ?? $0.mention)/\(Format.note($0.sur)) \($0.commentaire)" }.joined(separator: "\n")
                    RevisionView(titre: matiere.nom, matiereCode: matiere.code, contexte: contexteMatiere)
                }

                Rubrique(titre: "Toutes les notes") {
                    if notes.isEmpty {
                        Text("Aucune note pour cette période.").foregroundStyle(.secondary)
                    } else {
                        ListeNotes(notes: notes)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var evolution: some View {
        let valeurs = tracees.compactMap(\.surVingt)
        let plancher = max(0, floor((valeurs.min() ?? 0) - 2))
        let classeSurVingt = matiere.classe.map { matiere.sur > 0 ? $0 / matiere.sur * 20 : $0 }
        return VStack(alignment: .leading, spacing: 10) {
            if let n = choisie, let v = n.surVingt {
                Text("\(Format.jourMois(n.jour)) : \(Format.note(v))/20").font(.subheadline.weight(.semibold))
            }
            Chart {
                if let classeSurVingt {
                    RuleMark(y: .value("Classe", classeSurVingt))
                        .foregroundStyle(Color.white)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
                        .annotation(position: .bottom, alignment: .trailing) {
                            Text("Classe").font(.caption).foregroundStyle(.white)
                        }
                }
                ForEach(tracees) { n in
                    LineMark(x: .value("Date", n.jour), y: .value("Note", n.surVingt ?? 0))
                        .foregroundStyle(Color.white)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Date", n.jour), y: .value("Note", n.surVingt ?? 0))
                        .foregroundStyle(Color.white)
                        .symbolSize(n == choisie ? 170 : 80)
                }
            }
            .chartYScale(domain: plancher...20)
            .chartYAxis {
                AxisMarks(position: .leading, values: .stride(by: 5)) { _ in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.25))
                    AxisValueLabel().foregroundStyle(Color.white)
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).locale(Locale(identifier: "fr_FR")))
                        .foregroundStyle(Color.white)
                }
            }
            .chartXSelection(value: $selection)
            .frame(height: 180)
            Text("Notes ramenées sur 20").font(.footnote)
        }
    }
}
