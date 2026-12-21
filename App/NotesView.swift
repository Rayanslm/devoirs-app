import Charts
import SwiftUI

struct NotesView: View {
    @Environment(PronoteStore.self) private var pronote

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
                            generale(d)
                            Rubrique(titre: "Matières") { matieres(d.moyennes.matieres) }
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
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Notes")
            .navigationDestination(for: MoyenneMatiere.self) { MatiereView(matiere: $0) }
            .avecReglages()
            .refreshable { await pronote.actualiser() }
        }
    }

    private func generale(_ d: PronoteReponse) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(Format.moyenne(d.moyennes.generale)).font(.system(size: 52, weight: .bold))
                    Text("/20").font(.title3).foregroundStyle(.secondary)
                }
                Text("Moyenne générale · \(d.periode)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.moyenne(d.moyennes.generaleClasse)).font(.title3.weight(.semibold))
                Text("Classe").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func matieres(_ liste: [MoyenneMatiere]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                ForEach(liste) { m in
                    NavigationLink(value: m) { LigneMatiere(matiere: m) }.buttonStyle(.plain)
                    if m != liste.last { Divider() }
                }
            }
            .padding(.horizontal, 16)
            .carte()
            Text("Le trait vertical indique la moyenne de la classe.").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct LigneMatiere: View {
    let matiere: MoyenneMatiere

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(matiere.nom).font(.body.weight(.semibold))
                Spacer()
                Text(matiere.moyenne.map(Format.note) ?? "–").font(.body.bold().monospacedDigit())
            }
            Jauge(valeur: matiere.moyenne, repere: matiere.classe, sur: matiere.sur)
        }
        .padding(.vertical, 13)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(matiere.nom)
        .accessibilityValue("Moyenne \(matiere.moyenne.map(Format.note) ?? "absente"), classe \(matiere.classe.map(Format.note) ?? "inconnue")")
        .accessibilityAddTraits(.isButton)
    }
}

/// Moyenne sur le barème, avec la moyenne de la classe en repère.
struct Jauge: View {
    let valeur: Double?
    let repere: Double?
    let sur: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill)).frame(height: 6)
                Capsule().fill(Color.blue).frame(width: g.size.width * part(valeur), height: 6)
                if repere != nil {
                    Rectangle().fill(Color.primary)
                        .frame(width: 2, height: 14)
                        .padding(.horizontal, 2)
                        .background(Color(.secondarySystemGroupedBackground))
                        .offset(x: g.size.width * part(repere) - 3)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 14)
    }

    private func part(_ v: Double?) -> Double {
        guard let v, sur > 0 else { return 0 }
        return min(max(v / sur, 0), 1)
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
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(Format.moyenne(matiere.moyenne)).font(.largeTitle.bold())
                    Text("/\(Format.note(matiere.sur))").font(.title3).foregroundStyle(.secondary)
                    Spacer()
                    Text("Classe \(Format.moyenne(matiere.classe))").font(.subheadline).foregroundStyle(.secondary)
                }
                if tracees.count > 1 { evolution }
                Rubrique(titre: "Notes") {
                    if notes.isEmpty {
                        Text("Aucune note pour cette période.").foregroundStyle(.secondary)
                    } else {
                        ListeNotes(notes: notes, titreMatiere: false)
                    }
                }
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(matiere.nom)
    }

    private var evolution: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let n = choisie, let v = n.surVingt {
                Text("\(Format.jourMois(n.jour)) : \(Format.note(v))/20").font(.subheadline.weight(.semibold))
            }
            Chart {
                if let classe = matiere.classe, matiere.sur > 0 {
                    RuleMark(y: .value("Classe", classe / matiere.sur * 20))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .bottom, alignment: .trailing) {
                            Text("Classe").font(.caption).foregroundStyle(.secondary)
                        }
                }
                ForEach(tracees) { n in
                    LineMark(x: .value("Date", n.jour), y: .value("Note", n.surVingt ?? 0))
                        .foregroundStyle(Color.blue)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(x: .value("Date", n.jour), y: .value("Note", n.surVingt ?? 0))
                        .foregroundStyle(Color.blue)
                        .symbolSize(n == choisie ? 130 : 60)
                }
            }
            .chartYScale(domain: 0...20)
            .chartYAxis { AxisMarks(position: .leading, values: [0, 10, 20]) }
            .chartXSelection(value: $selection)
            .frame(height: 190)
            Text("Notes ramenées sur 20.").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(18)
        .carte()
    }
}
