import Charts
import SwiftUI

struct NotesView: View {
    @Environment(PronoteStore.self) private var pronote
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    EtatPronote()
                    if let d = pronote.donnees {
                        if d.notes.isEmpty && d.moyennes.matieres.isEmpty {
                            ContentUnavailableView("Aucune note", systemImage: "chart.bar",
                                                   description: Text("Tes notes apparaîtront ici dès leur publication."))
                        } else {
                            Cadran(moyenne: d.moyennes.generale, classe: d.moyennes.generaleClasse)
                            LazyVGrid(columns: colonnes, spacing: 12) {
                                ForEach(d.moyennes.matieres) { m in
                                    NavigationLink(value: m) { TuileMatiere(matiere: m) }.buttonStyle(.plain)
                                }
                            }
                            if !d.notes.isEmpty {
                                Rubrique(titre: "Dernières notes") {
                                    ListeNotes(notes: Array(d.notes.prefix(10)), titreMatiere: true)
                                }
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
        }
    }

    private var colonnes: [GridItem] {
        taille.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible())]
    }
}

/// Moyenne générale en demi-cercle ; le repère marque la moyenne de la classe.
struct Cadran: View {
    let moyenne: Double?
    let classe: Double?
    private let diametre: CGFloat = 230

    var body: some View {
        ZStack(alignment: .top) {
            arc(1).stroke(Color(.tertiarySystemFill), style: trait).rotationEffect(.degrees(180))
            arc(part(moyenne)).stroke(Color.blue, style: trait).rotationEffect(.degrees(180))
        }
        .frame(width: diametre, height: diametre)
        .overlay {
            if classe != nil {
                Capsule().fill(Color.primary)
                    .frame(width: 3, height: 28)
                    .offset(y: -diametre / 2)
                    .rotationEffect(.degrees(180 * part(classe) - 90))
            }
        }
        .frame(height: diametre / 2 + 12, alignment: .top)
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                Text(Format.moyenne(moyenne))
                    .font(.system(size: 54, weight: .heavy))
                    .contentTransition(.numericText())
                Text("Classe \(Format.moyenne(classe))").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 26)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 30, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Moyenne générale")
        .accessibilityValue("\(Format.moyenne(moyenne)) sur 20, classe \(Format.moyenne(classe))")
    }

    private var trait: StrokeStyle { StrokeStyle(lineWidth: 16, lineCap: .round) }

    private func arc(_ part: Double) -> some Shape { Circle().trim(from: 0, to: part / 2) }

    private func part(_ v: Double?) -> Double { min(max((v ?? 0) / 20, 0), 1) }
}

struct TuileMatiere: View {
    let matiere: MoyenneMatiere

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(matiere.nom).font(.headline).lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Text(matiere.moyenne.map(Format.note) ?? "–").font(.largeTitle.weight(.heavy))
            Text("Classe \(matiere.classe.map(Format.note) ?? "–")").font(.subheadline)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        .background(alignment: .topTrailing) { Filigrane(code: matiere.code, taille: 76).offset(x: 14, y: -8) }
        .background(Matiere.couleur(matiere.code))
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct ListeNotes: View {
    let notes: [Note]
    /// true : la matière en titre ; false : l'intitulé du contrôle.
    let titreMatiere: Bool

    var body: some View {
        VStack(spacing: 0) {
            ForEach(notes) { n in
                LigneNote(note: n, titreMatiere: titreMatiere)
                if n != notes.last { Divider() }
            }
        }
        .padding(.horizontal, 16)
        .carte()
    }
}

struct LigneNote: View {
    let note: Note
    let titreMatiere: Bool

    private var titre: String {
        titreMatiere ? note.matiere : (note.commentaire.isEmpty ? "Contrôle" : note.commentaire)
    }

    private var detail: String {
        var parties = [Format.jourMois(note.jour)]
        if titreMatiere, !note.commentaire.isEmpty { parties.append(note.commentaire) }
        if note.coef != 1 { parties.append("coef. \(Format.note(note.coef))") }
        return parties.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            if titreMatiere { TuileIcone(code: note.code, taille: 40) }
            VStack(alignment: .leading, spacing: 2) {
                Text(titre).font(.body.weight(.semibold)).lineLimit(2)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let valeur = note.note {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(Format.note(valeur)).font(.title3.bold().monospacedDigit())
                        Text("/\(Format.note(note.sur))").font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    Text(note.mention).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                if let classe = note.classe {
                    Text("classe \(Format.note(classe))").font(.footnote).foregroundStyle(.secondary)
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
                            Text(matiere.nom).font(.largeTitle.weight(.heavy)).accessibilityAddTraits(.isHeader)
                            Text("\(notes.count) note\(notes.count > 1 ? "s" : "")").font(.subheadline)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(matiere.moyenne.map(Format.note) ?? "–").font(.system(size: 50, weight: .heavy))
                            Text("Classe \(matiere.classe.map(Format.note) ?? "–")").font(.subheadline)
                        }
                    }
                    if tracees.count > 1 { evolution }
                }
                Rubrique(titre: "Toutes les notes") {
                    if notes.isEmpty {
                        Text("Aucune note pour cette période.").foregroundStyle(.secondary)
                    } else {
                        ListeNotes(notes: notes, titreMatiere: false)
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
