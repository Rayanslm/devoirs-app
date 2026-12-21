import SwiftUI

struct AccueilView: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(PronoteStore.self) private var pronote
    @AppStorage("autoSyncReminders") private var autoSync = true
    @Binding var onglet: Onglet

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    EtatPronote()
                    if let prochains = pronote.prochainsCours {
                        Rubrique(titre: titreCours(prochains.jour), voirTout: { onglet = .cours }) {
                            ListeCours(cours: Array(prochains.cours.prefix(4)))
                        }
                    }
                    if let devoir = store.prioritaire {
                        Rubrique(titre: "À commencer en premier", voirTout: { onglet = .devoirs }) {
                            PrioriteCarte(devoir: devoir)
                        }
                    }
                    if let notes = pronote.donnees?.notes, !notes.isEmpty {
                        Rubrique(titre: "Dernières notes", voirTout: { onglet = .notes }) {
                            ListeNotes(notes: Array(notes.prefix(3)), titreMatiere: true)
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
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Aujourd'hui")
            .navigationDestination(for: Devoir.self) { DevoirDetailView(devoir: $0) }
            .avecReglages()
            .refreshable {
                await pronote.actualiser()
                await store.actualiser(synchroniserRappels: autoSync)
            }
        }
    }

    private func titreCours(_ jour: Date) -> String {
        Calendar.current.isDateInToday(jour) ? "Prochains cours" : "Cours · " + Format.jour(jour).lowercased()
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
