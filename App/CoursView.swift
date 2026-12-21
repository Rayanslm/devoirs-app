import SwiftUI

struct CoursView: View {
    @Environment(PronoteStore.self) private var pronote
    @State private var choix: Date?

    private var jours: [Date] { pronote.joursDeCours }

    /// Jour choisi, sinon aujourd'hui ou le prochain jour de classe.
    private var jour: Date? {
        if let choix, jours.contains(choix) { return choix }
        return pronote.prochainsCours?.jour ?? jours.last
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EtatPronote()
                    if let jour {
                        bandeJours(jour)
                        Rubrique(titre: Format.jour(jour)) { ListeCours(cours: pronote.cours(le: jour)) }
                    } else if pronote.donnees != nil {
                        ContentUnavailableView("Aucun cours", systemImage: "calendar",
                                               description: Text("Rien de prévu dans les trois prochaines semaines."))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Cours")
            .avecReglages()
            .refreshable { await pronote.actualiser() }
        }
    }

    private func bandeJours(_ actif: Date) -> some View {
        ScrollViewReader { defilement in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(jours, id: \.self) { j in
                        let choisi = j == actif
                        Button { withAnimation(.snappy) { choix = j } } label: {
                            VStack(spacing: 2) {
                                Text(j.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "fr_FR")))).font(.footnote)
                                Text(j.formatted(.dateTime.day())).font(.headline)
                            }
                            .foregroundStyle(choisi ? Color.white : Color.primary)
                            .frame(minWidth: 62, minHeight: 58)
                            .background(choisi ? Color.blue : Color.clear, in: .rect(cornerRadius: 18, style: .continuous))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Format.jour(j))
                        .accessibilityAddTraits(choisi ? .isSelected : [])
                        .id(j)
                    }
                }
            }
            .onAppear { defilement.scrollTo(actif, anchor: .center) }
        }
    }
}

struct ListeCours: View {
    let cours: [Cours]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(cours) { c in
                LigneCours(cours: c)
                if c != cours.last { Divider() }
            }
        }
        .padding(.horizontal, 16)
        .carte()
    }
}

struct LigneCours: View {
    let cours: Cours

    private var info: String {
        if cours.annule { return cours.statut.isEmpty ? "Cours annulé" : cours.statut }
        return [cours.salle.isEmpty ? "" : "Salle \(cours.salle)", cours.prof, cours.statut]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.heure(cours.dateDebut)).fontWeight(.semibold)
                Text(Format.heure(cours.dateFin)).foregroundStyle(.secondary)
            }
            .font(.subheadline.monospacedDigit())
            Capsule()
                .fill(cours.annule ? Color(.tertiarySystemFill) : Matiere.couleur(cours.code))
                .frame(width: 4, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(cours.matiere).font(.body.weight(.semibold)).strikethrough(cours.annule)
                if !info.isEmpty {
                    Text(info).font(.subheadline).foregroundStyle(cours.annule ? Color.orange : Color.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}
