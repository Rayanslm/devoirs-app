import SwiftUI

struct CoursView: View {
    @Environment(PronoteStore.self) private var pronote
    @Environment(\.accessibilityReduceMotion) private var reduire
    @Namespace private var selecteurJour
    @State private var choix: Date?
    @State private var avance = true

    private var jours: [Date] { pronote.joursDeCours }

    private var jourParDefaut: Date? {
        pronote.prochainsCours?.jour ?? jours.last
    }

    /// Jour choisi, sinon aujourd'hui ou le prochain jour de classe.
    private var jour: Date? {
        if let choix, jours.contains(choix) { return choix }
        return jourParDefaut
    }

    private var peutRevenirParDefaut: Bool {
        guard let jour, let defaut = jourParDefaut else { return false }
        return jour != defaut
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    EtatPronote()
                    if let jour {
                        bandeJours(jour)
                        ListeCours(cours: pronote.cours(le: jour))
                            .id(jour)
                            .transition(transitionJour)
                    } else if pronote.donnees != nil {
                        ContentUnavailableView("Aucun cours", systemImage: "calendar",
                                               description: Text("Rien de prévu dans les trois prochaines semaines."))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .animation(.spring(duration: 0.34, bounce: 0.14), value: jour)
            }
            .background(Fond(gauche: Matiere.couleur("SC.PHYS.& PHYS.APPLI"), droite: Matiere.couleur("MATHEMATIQUES")))
            .navigationTitle("Cours")
            .navigationSubtitle(jour.map(Format.jourComplet) ?? "")
            .toolbar {
                if peutRevenirParDefaut, let defaut = jourParDefaut {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(Calendar.current.isDateInToday(defaut) ? "Aujourd'hui" : "Prochain") {
                            selectionner(defaut)
                        }
                        .font(.subheadline.weight(.bold))
                    }
                }
            }
            .avecReglages()
            .sensoryFeedback(.selection, trigger: choix)
            .refreshable { await pronote.actualiser() }
        }
    }

    private var transitionJour: AnyTransition {
        if reduire { return .opacity }
        return .asymmetric(
            insertion: .move(edge: avance ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: avance ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private func selectionner(_ nouveau: Date) {
        if let courant = jour { avance = nouveau >= courant }
        withAnimation(.spring(duration: 0.34, bounce: 0.16)) {
            choix = nouveau
        }
    }

    private func bandeJours(_ actif: Date) -> some View {
        ScrollViewReader { defilement in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(jours, id: \.self) { j in
                        let choisi = j == actif
                        Button { selectionner(j) } label: {
                            VStack(spacing: 2) {
                                Text(j.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "fr_FR")))).font(.footnote)
                                Text(j.formatted(.dateTime.day())).font(.title3.weight(.heavy))
                            }
                            .foregroundStyle(choisi ? Color.white : Color.primary)
                            .frame(minWidth: 62, minHeight: 58)
                            .background {
                                if choisi {
                                    RoundedRectangle(cornerRadius: 21, style: .continuous)
                                        .fill(Color.indigo)
                                        .matchedGeometryEffect(id: "jourActif", in: selecteurJour)
                                }
                            }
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
            .onChange(of: actif) { _, nouveau in
                withAnimation(.snappy) { defilement.scrollTo(nouveau, anchor: .center) }
            }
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
                    LigneCours(cours: c, enCours: !c.annule && c.dateDebut <= temps.date && temps.date < c.dateFin, maintenant: temps.date)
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
    var maintenant: Date = .now

    private var duree: String {
        let total = Format.duree(Int(cours.dateFin.timeIntervalSince(cours.dateDebut) / 60))
        var parties: [String] = []
        if enCours {
            let restant = max(1, Int(cours.dateFin.timeIntervalSince(maintenant) / 60))
            parties.append("Reste \(Format.duree(restant))")
        } else {
            parties.append(total)
        }
        if !cours.statut.isEmpty { parties.append(cours.statut) }
        return parties.joined(separator: " · ")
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
                HStack(spacing: 6) {
                    Text(cours.matiere).font(.headline.weight(.heavy))
                    if enCours {
                        PastilleEnCours(couleur: Matiere.encre(cours.code))
                    }
                }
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
