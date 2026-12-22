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
                    .foregroundStyle(diff >= 0 ? .green : .orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background((diff >= 0 ? Color.green : Color.orange).opacity(0.14), in: .capsule)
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

                SimulateurNoteView(matiere: matiere, notes: notes)
                    .padding(.horizontal, 20)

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

/// Simulateur temporaire « Et si j'ai… » : ne modifie jamais les vraies notes PRONOTE.
private struct SimulateurNoteView: View {
    @Environment(PronoteStore.self) private var pronote
    let matiere: MoyenneMatiere
    let notes: [Note]

    private struct NoteSimulee: Identifiable {
        let id = UUID()
        let valeur: Double
        let sur: Double
        let coef: Double
        var surVingt: Double { sur > 0 ? valeur / sur * 20 : valeur }
    }

    @State private var ouvert = false
    @State private var valeur: Double = 15
    @State private var sur: Double = 20
    @State private var coef: Double = 1
    @State private var simulees: [NoteSimulee] = []

    private var baseReelle: (total: Double, coefs: Double) {
        let valides = notes.filter { $0.surVingt != nil && $0.coef > 0 }
        let total = valides.reduce(0.0) { $0 + ($1.surVingt ?? 0) * $1.coef }
        let coefs = valides.reduce(0.0) { $0 + $1.coef }
        if coefs > 0 { return (total, coefs) }
        if let m = matiere.moyenne {
            let surVingt = matiere.sur > 0 ? m / matiere.sur * 20 : m
            return (surVingt, 1)
        }
        return (0, 0)
    }

    private var moyenneActuelle: Double? {
        if let m = matiere.moyenne {
            return matiere.sur > 0 ? m / matiere.sur * 20 : m
        }
        let b = baseReelle
        return b.coefs > 0 ? b.total / b.coefs : nil
    }

    /// Notes simulées actives : la liste ajoutée, ou aperçu en direct du curseur si la liste est vide.
    private var actives: [NoteSimulee] {
        simulees.isEmpty ? [NoteSimulee(valeur: valeur, sur: sur, coef: coef)] : simulees
    }

    private var moyenneSimulee: Double? {
        var total = baseReelle.total
        var coefs = baseReelle.coefs
        for s in actives {
            total += s.surVingt * s.coef
            coefs += s.coef
        }
        return coefs > 0 ? total / coefs : nil
    }

    private var impactGenerale: (nouvelle: Double, delta: Double)? {
        guard let sim = moyenneSimulee, let matieres = pronote.donnees?.moyennes.matieres else { return nil }
        var avant: [Double] = []
        var apres: [Double] = []
        var trouve = false
        for m in matieres {
            let mVingt = m.moyenne.map { m.sur > 0 ? $0 / m.sur * 20 : $0 }
            if m.id == matiere.id {
                trouve = true
                if let mVingt { avant.append(mVingt) }
                apres.append(sim)
            } else if let mVingt {
                avant.append(mVingt)
                apres.append(mVingt)
            }
        }
        if !trouve { apres.append(sim) }
        guard !avant.isEmpty, !apres.isEmpty else { return nil }
        let moyAvant = avant.reduce(0, +) / Double(avant.count)
        let moyApres = apres.reduce(0, +) / Double(apres.count)
        return (moyApres, moyApres - moyAvant)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(.spring(duration: 0.3, bounce: 0.15)) { ouvert.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Matiere.encre(matiere.code))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Simuler une note")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(ouvert ? "Temporaire · ne modifie pas PRONOTE" : "Teste l'impact d'un prochain contrôle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(ouvert ? 90 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if ouvert {
                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Note simulée")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(Format.note(valeur))/\(Format.note(sur))")
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(Matiere.encre(matiere.code))
                            .contentTransition(.numericText())
                    }
                    Slider(value: $valeur, in: 0...sur, step: 0.5)
                        .tint(Matiere.encre(matiere.code))

                    HStack(spacing: 10) {
                        Picker("Barème", selection: $sur) {
                            Text("/20").tag(20.0)
                            Text("/10").tag(10.0)
                            Text("/40").tag(40.0)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: sur) { _, nouveauSur in
                            valeur = min(valeur, nouveauSur)
                        }
                    }

                    HStack {
                        Text("Coefficient")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Coefficient", selection: $coef) {
                            Text("0,5").tag(0.5)
                            Text("1").tag(1.0)
                            Text("2").tag(2.0)
                            Text("3").tag(3.0)
                            Text("4").tag(4.0)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 230)
                    }

                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.snappy) {
                                simulees.append(NoteSimulee(valeur: valeur, sur: sur, coef: coef))
                            }
                        } label: {
                            Label("Ajouter", systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Matiere.encre(matiere.code))

                        if !simulees.isEmpty {
                            Button("Réinitialiser", role: .destructive) {
                                withAnimation(.snappy) { simulees.removeAll() }
                            }
                            .font(.subheadline.weight(.medium))
                            .buttonStyle(.bordered)
                        }
                    }
                }

                if !simulees.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(simulees) { s in
                                HStack(spacing: 5) {
                                    Text("\(Format.note(s.valeur))/\(Format.note(s.sur)) (×\(Format.note(s.coef)))")
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                    Button {
                                        withAnimation(.snappy) { simulees.removeAll { $0.id == s.id } }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color(.tertiarySystemFill), in: .capsule)
                            }
                        }
                    }
                }

                if let sim = moyenneSimulee {
                    Divider()
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Moyenne \(matiere.nom)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(Format.moyenne(sim))/20")
                                    .font(.title3.bold().monospacedDigit())
                                    .contentTransition(.numericText())
                                if let actuelle = moyenneActuelle {
                                    badgeDelta(sim - actuelle)
                                }
                            }
                        }
                        Spacer()
                        if let gen = impactGenerale {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Moyenne générale")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(Format.moyenne(gen.nouvelle))
                                        .font(.title3.bold().monospacedDigit())
                                        .contentTransition(.numericText())
                                    badgeDelta(gen.delta)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .carte()
    }

    private func badgeDelta(_ delta: Double) -> some View {
        let positif = delta >= 0
        let couleur: Color = abs(delta) < 0.005 ? .secondary : (positif ? .green : .orange)
        return Text("\(positif ? "+" : "")\(Format.moyenne(delta))")
            .font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(couleur)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(couleur.opacity(0.14), in: .capsule)
            .contentTransition(.numericText())
    }
}
