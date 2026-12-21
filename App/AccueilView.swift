import SwiftUI

struct AccueilView: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(PronoteStore.self) private var pronote
    @AppStorage("autoSyncReminders") private var autoSync = true
    @Environment(\.dynamicTypeSize) private var taille
    @Binding var onglet: Onglet

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    EtatPronote()
                    TimelineView(.everyMinute) { temps in journee(temps.date) }
                    if let devoir = store.prioritaire {
                        Rubrique(titre: "À commencer", voirTout: { onglet = .devoirs }) {
                            CarteDevoir(devoir: devoir, detaillee: false)
                        }
                    }
                    if let notes = pronote.donnees?.notes, !notes.isEmpty {
                        Rubrique(titre: "Dernières notes", voirTout: { onglet = .notes }) {
                            LazyVGrid(columns: colonnes, spacing: 12) {
                                ForEach(notes.prefix(4)) { TuileNote(note: $0) }
                            }
                        }
                    }
                    if let d = pronote.donnees, !(d.absences.isEmpty && d.retards.isEmpty) {
                        NavigationLink {
                            VieScolaireView(donnees: d)
                        } label: {
                            HStack {
                                Label("Absences et retards", systemImage: "person.crop.circle.badge.clock")
                                Spacer()
                                Text("\(d.absences.count + d.retards.count)").foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                            }
                            .padding(16)
                            .carte()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Fond(gauche: Matiere.couleur("MATHEMATIQUES"), droite: Matiere.couleur("FRANCAIS")))
            .navigationTitle("Aujourd'hui")
            .navigationSubtitle(Format.jourComplet(.now))
            .navigationDestination(for: Devoir.self) { DevoirDetailView(devoir: $0) }
            .avecReglages()
            .refreshable {
                await pronote.actualiser()
                await store.actualiser(synchroniserRappels: autoSync)
            }
        }
    }

    private var colonnes: [GridItem] {
        taille.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible())]
    }

    /// Le cours en cours (ou le prochain) en grand, puis les deux suivants.
    @ViewBuilder
    private func journee(_ maintenant: Date) -> some View {
        if let prochains = pronote.prochainsCours {
            let actifs = prochains.cours.filter { !$0.annule }
            let vedette = pronote.coursActuel(maintenant) ?? actifs.first
            VStack(spacing: 12) {
                if let vedette {
                    Button { onglet = .cours } label: { CarteCours(cours: vedette, maintenant: maintenant) }
                        .buttonStyle(.plain)
                }
                let suite = actifs.filter { $0 != vedette }.prefix(2)
                if !suite.isEmpty {
                    LazyVGrid(columns: colonnes, spacing: 12) {
                        ForEach(suite) { TuileCours(cours: $0) }
                    }
                }
                ForEach(prochains.cours.filter(\.annule)) { c in
                    Label("\(c.matiere) à \(Format.heure(c.dateDebut)) : cours annulé", systemImage: "calendar.badge.minus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .carte()
                }
            }
        }
    }
}

struct CarteCours: View {
    let cours: Cours
    let maintenant: Date

    private var enCours: Bool { cours.dateDebut <= maintenant && maintenant < cours.dateFin }

    private var moment: String {
        if enCours { return "En cours" }
        return Calendar.current.isDateInToday(cours.dateDebut) ? "Prochain cours" : Format.jour(cours.dateDebut)
    }

    private var reste: String {
        if enCours { return "Encore \(Format.duree(Int((cours.dateFin.timeIntervalSince(maintenant) / 60).rounded(.up))))" }
        let minutes = Int((cours.dateDebut.timeIntervalSince(maintenant) / 60).rounded(.up))
        return minutes < 120 ? "Dans \(Format.duree(max(minutes, 0)))" : cours.prof
    }

    private var part: Double {
        let duree = cours.dateFin.timeIntervalSince(cours.dateDebut)
        return duree > 0 ? min(max(maintenant.timeIntervalSince(cours.dateDebut) / duree, 0), 1) : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(moment)
                Spacer()
                if !cours.salle.isEmpty { Text("Salle \(cours.salle)") }
            }
            .font(.subheadline.weight(.semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text(cours.matiere)
                    .font(.largeTitle.weight(.heavy))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.leading)
                if !reste.isEmpty { Text(reste) }
            }
            VStack(spacing: 6) {
                if enCours { ProgressView(value: part).tint(.white) }
                HStack {
                    Text(Format.heure(cours.dateDebut))
                    Spacer()
                    Text(Format.heure(cours.dateFin))
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(alignment: .bottomTrailing) { Filigrane(code: cours.code, taille: 150).offset(x: 24, y: 30) }
        .background(Matiere.couleur(cours.code))
        .clipShape(.rect(cornerRadius: 30, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct TuileCours: View {
    let cours: Cours

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TuileIcone(code: cours.code, taille: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(Format.heure(cours.dateDebut)).font(.subheadline).foregroundStyle(.secondary)
                Text(cours.matiere).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                Text(cours.salle.isEmpty ? " " : "Salle \(cours.salle)").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .carte()
        .accessibilityElement(children: .combine)
    }
}

struct TuileNote: View {
    let note: Note

    var body: some View {
        HStack(spacing: 12) {
            TuileIcone(code: note.code, taille: 40)
            VStack(alignment: .leading, spacing: 1) {
                if let valeur = note.note {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(Format.note(valeur)).font(.title2.weight(.heavy))
                        if note.sur != 20 { Text("/\(Format.note(note.sur))").font(.footnote).foregroundStyle(.secondary) }
                    }
                } else {
                    Text(note.mention).font(.headline)
                }
                Text(note.matiere).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .carte()
        .accessibilityElement(children: .combine)
    }
}

struct VieScolaireView: View {
    let donnees: PronoteReponse

    var body: some View {
        List {
            if !donnees.absences.isEmpty {
                Section("Absences") {
                    ForEach(donnees.absences) { a in
                        ligne(a.debut, a.heures.isEmpty ? "" : a.heures, a.motif, a.justifiee ? "Justifiée" : "À justifier", a.justifiee)
                    }
                }
            }
            if !donnees.retards.isEmpty {
                Section("Retards") {
                    ForEach(donnees.retards) { r in
                        ligne(r.date, "\(r.minutes) min", r.motif, r.justifie ? "Justifié" : "À justifier", r.justifie)
                    }
                }
            }
        }
        .navigationTitle("Vie scolaire")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func ligne(_ quand: String, _ duree: String, _ motif: String, _ etat: String, _ regle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(HeureServeur.date(quand).map(Format.jour) ?? quand).font(.headline)
                Spacer()
                Text(duree).foregroundStyle(.secondary)
            }
            if !motif.isEmpty { Text(motif).font(.subheadline).foregroundStyle(.secondary) }
            Label(etat, systemImage: regle ? "checkmark.circle" : "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(regle ? Color.secondary : Color.orange)
        }
    }
}
