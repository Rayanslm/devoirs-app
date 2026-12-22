import Charts
import SwiftUI

struct NotesView: View {
    @Environment(PronoteStore.self) private var pronote
    @Binding var chemin: NavigationPath
    @Binding var matiereAOuvrir: MoyenneMatiere?

    var body: some View {
        NavigationStack(path: $chemin) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    EtatPronote()
                    if let d = pronote.donnees {
                        if d.notes.isEmpty && d.moyennes.matieres.isEmpty {
                            ContentUnavailableView("Aucune note", systemImage: "chart.bar",
                                                   description: Text("Tes notes apparaîtront ici dès leur publication."))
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
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Fond(gauche: Matiere.couleur("FRANCAIS"), droite: Matiere.couleur("ANGLAIS LV1")))
            .navigationTitle("Notes")
            .navigationSubtitle(pronote.donnees?.periode ?? "")
            .navigationDestination(for: MoyenneMatiere.self) { MatiereView(matiere: $0) }
            .avecReglages()
            .refreshable { await pronote.actualiser() }
            .onAppear { consommerMatiereAOuvrir() }
            .onChange(of: matiereAOuvrir) { _, _ in consommerMatiereAOuvrir() }
        }
    }

    private func consommerMatiereAOuvrir() {
        guard let cible = matiereAOuvrir else { return }
        matiereAOuvrir = nil
        chemin = NavigationPath()
        chemin.append(cible)
    }
}

/// Moyenne générale et sa courbe.
struct CarteMoyenne: View {
    let donnees: PronoteReponse
    private let teinte = Matiere.encre("SC.PHYS.& PHYS.APPLI")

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
                let valeurs = points.map(\.valeur)
                Chart {
                    ForEach(points) { p in
                        LineMark(x: .value("Date", p.id), y: .value("Moyenne", p.valeur))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    }
                    PointMark(x: .value("Date", dernier.id), y: .value("Moyenne", dernier.valeur)).symbolSize(150)
                }
                .foregroundStyle(teinte)
                .chartYScale(domain: max((valeurs.min() ?? 0) - 1, 0)...min((valeurs.max() ?? 20) + 1, 20))
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 96)
                .accessibilityLabel("Évolution estimée de la moyenne")
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(Format.moyenne(donnees.moyennes.generale))
                            .font(.system(size: 42, weight: .bold).monospacedDigit())
                            .contentTransition(.numericText())
                        Text("/20").font(.title3.weight(.semibold))
                    }
                    .foregroundStyle(teinte)
                    Text("Moyenne générale").font(.subheadline.weight(.semibold))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    if let g = donnees.moyennes.generale, let c = donnees.moyennes.generaleClasse {
                        let diff = g - c
                        let signe = diff >= 0 ? "+" : ""
                        Text("\(signe)\(diff.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR")))) vs classe")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(diff >= 0 ? .green : .orange)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background((diff >= 0 ? Color.green : Color.orange).opacity(0.14), in: .capsule)
                    }
                    Text("Classe \(Format.moyenne(donnees.moyennes.generaleClasse))").font(.subheadline.weight(.medium).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            if points.count > 2 {
                Text("Courbe estimée à partir de tes notes").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }
}

/// Dernières notes, à faire défiler et cliquables vers la matière.
struct BandeNotes: View {
    let notes: [Note]
    var onSelect: ((Note) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(notes) { n in
                    let carteNote = VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Matiere.encre(n.code))
                                .frame(width: 8, height: 8)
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
    let matiere: MoyenneMatiere

    var body: some View {
        HStack(spacing: 12) {
            TuileEmoji(code: matiere.code)
            VStack(alignment: .leading, spacing: 1) {
                Text(matiere.nom).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                Text("Classe \(matiere.classe.map(Format.note) ?? "–")").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(matiere.moyenne.map(Format.note) ?? "–")
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(Matiere.encre(matiere.code))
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
    let matiere: MoyenneMatiere
    @State private var selection: Date?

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
                        VStack(alignment: .leading, spacing: 2) {
                            Text(matiere.nom).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                            Text("\(notes.count) note\(notes.count > 1 ? "s" : "")").font(.subheadline)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(matiere.moyenne.map(Format.note) ?? "–").font(.system(size: 46, weight: .bold).monospacedDigit())
                            Text("Classe \(matiere.classe.map(Format.note) ?? "–")").font(.subheadline)
                        }
                    }
                    if tracees.count > 1 { evolution }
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
        .background(Color(.systemGroupedBackground))
        .navigationTitle(matiere.nom)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    /// Bas de l'axe : le multiple de 5 sous la plus petite valeur.
    private var plancher: Double {
        let valeurs = tracees.compactMap(\.surVingt) + [classeSurVingt].compactMap { $0 }
        return max(((valeurs.min() ?? 0) / 5).rounded(.down) * 5, 0)
    }

    private var classeSurVingt: Double? {
        guard let classe = matiere.classe, matiere.sur > 0 else { return nil }
        return classe / matiere.sur * 20
    }

    private var evolution: some View {
        VStack(alignment: .leading, spacing: 10) {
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
