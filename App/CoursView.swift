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
                        ListeCours(cours: pronote.cours(le: jour))
                    } else if pronote.donnees != nil {
                        ContentUnavailableView("Aucun cours", systemImage: "calendar",
                                               description: Text("Rien de prévu dans les trois prochaines semaines."))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Fond(gauche: Matiere.couleur("SC.PHYS.& PHYS.APPLI"), droite: Matiere.couleur("MATHEMATIQUES")))
            .navigationTitle("Cours")
            .navigationSubtitle(jour.map(Format.jourComplet) ?? "")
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
                                Text(j.formatted(.dateTime.day())).font(.title3.weight(.heavy))
                            }
                            .foregroundStyle(choisi ? Color.white : Color.primary)
                            .frame(minWidth: 62, minHeight: 58)
                            .background(choisi ? Color.indigo : Color.clear, in: .rect(cornerRadius: 21, style: .continuous))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Format.jour(j))
                        .accessibilityAddTraits(choisi ? .isSelected : [])
                        .id(j)
                    }
                }
            }
            .padding(4)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 25, style: .continuous))
            .onAppear { defilement.scrollTo(actif, anchor: .center) }
        }
    }
}

/// Cours de la journée, avec les pauses entre deux cours.
struct ListeCours: View {
    let cours: [Cours]
    var pauses = true

    var body: some View {
        TimelineView(.everyMinute) { temps in
            VStack(spacing: 8) {
                ForEach(Array(cours.enumerated()), id: \.element.id) { i, c in
                    if pauses, let trou = pause(avant: i) { LignePause(debut: trou.debut, minutes: trou.minutes) }
                    LigneCours(cours: c, enCours: !c.annule && c.dateDebut <= temps.date && temps.date < c.dateFin)
                }
            }
        }
    }

    /// Trou d'au moins 30 minutes avant le cours i.
    private func pause(avant i: Int) -> (debut: Date, minutes: Int)? {
        guard let fin = cours[..<i].map(\.dateFin).max() else { return nil }
        let minutes = Int(cours[i].dateDebut.timeIntervalSince(fin) / 60)
        return minutes >= 30 ? (fin, minutes) : nil
    }
}

struct LignePause: View {
    let debut: Date
    let minutes: Int

    private var midi: Bool { (11...13).contains(Calendar.current.component(.hour, from: debut)) }

    var body: some View {
        HStack {
            Text(midi ? "🍽️ Pause de midi" : "☕️ Pause")
            Spacer()
            Text(Format.duree(minutes))
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .carte()
        .padding(.leading, 62)
    }
}

struct LigneCours: View {
    let cours: Cours
    let enCours: Bool

    private var duree: String {
        let total = Format.duree(Int(cours.dateFin.timeIntervalSince(cours.dateDebut) / 60))
        return [enCours ? "En cours" : "", total, cours.statut].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 1) {
                Text(Format.heure(cours.dateDebut)).fontWeight(.heavy)
                Text(Format.heure(cours.dateFin)).font(.footnote).foregroundStyle(.secondary)
            }
            .font(.subheadline.monospacedDigit())
            .frame(minWidth: 50)
            if cours.annule { annule } else { carte }
        }
        .accessibilityElement(children: .combine)
    }

    private var carte: some View {
        HStack(spacing: 12) {
            Capsule().frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(cours.matiere).font(.headline.weight(.heavy))
                if !(cours.salle.isEmpty && cours.prof.isEmpty) {
                    HStack(spacing: 12) {
                        if !cours.salle.isEmpty { Label(cours.salle, systemImage: "mappin.and.ellipse") }
                        if !cours.prof.isEmpty { Label(cours.prof, systemImage: "person.fill") }
                    }
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                }
                Text(duree).font(.subheadline.weight(.semibold))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Matiere.encre(cours.code))
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .fixedSize(horizontal: false, vertical: true)
        .pastel(cours.code, rayon: 20)
        .overlay {
            if enCours {
                RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Matiere.encre(cours.code), lineWidth: 2)
            }
        }
    }

    private var annule: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(cours.statut.isEmpty ? "Cours annulé" : cours.statut).font(.headline.weight(.heavy)).foregroundStyle(.red)
            Text(cours.matiere).font(.subheadline.weight(.semibold)).strikethrough()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.12), in: .rect(cornerRadius: 20, style: .continuous))
    }
}
