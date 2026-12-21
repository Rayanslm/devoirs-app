import SwiftUI

struct CoursView: View {
    @Environment(PronoteStore.self) private var pronote
    @Environment(\.dynamicTypeSize) private var taille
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
                        if taille.isAccessibilitySize {
                            ListeCours(cours: pronote.cours(le: jour))
                        } else {
                            Frise(cours: pronote.cours(le: jour))
                        }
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
                            .foregroundStyle(choisi ? Color(.systemBackground) : Color.primary)
                            .frame(minWidth: 62, minHeight: 58)
                            .background(choisi ? Color.primary : Color.clear, in: .rect(cornerRadius: 21, style: .continuous))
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

/// Journée à l'échelle : la hauteur d'un cours suit sa durée, les trous restent visibles.
struct Frise: View {
    let cours: [Cours]
    private let hauteurHeure: CGFloat = 62
    private let marge: CGFloat = 52

    private struct Place: Identifiable {
        let cours: Cours
        let colonne: Int
        let colonnes: Int
        var id: String { cours.id }
    }

    private var debut: Date {
        let premier = cours.map(\.dateDebut).min() ?? .now
        return Calendar.current.dateInterval(of: .hour, for: premier)?.start ?? premier
    }

    private var fin: Date { cours.map(\.dateFin).max() ?? debut }

    /// Deux cours à la même heure (un annulé et son remplaçant, par exemple) sont mis côte à côte.
    private var places: [Place] {
        var resultat: [Place] = []
        var bloc: [(cours: Cours, colonne: Int)] = []
        var finsColonnes: [Date] = []

        func vider() {
            resultat += bloc.map { Place(cours: $0.cours, colonne: $0.colonne, colonnes: finsColonnes.count) }
            bloc = []
            finsColonnes = []
        }

        for c in cours.sorted(by: { $0.dateDebut < $1.dateDebut }) {
            if let derniere = finsColonnes.max(), derniere <= c.dateDebut { vider() }
            if let libre = finsColonnes.firstIndex(where: { $0 <= c.dateDebut }) {
                finsColonnes[libre] = c.dateFin
                bloc.append((c, libre))
            } else {
                finsColonnes.append(c.dateFin)
                bloc.append((c, finsColonnes.count - 1))
            }
        }
        vider()
        return resultat
    }

    var body: some View {
        TimelineView(.everyMinute) { temps in
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    ForEach(heures, id: \.self) { h in
                        if abs(h.timeIntervalSince(temps.date)) > 25 * 60 {
                            Text(Format.heure(h))
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .offset(y: y(h) - 8)
                                .accessibilityHidden(true)
                        }
                    }
                    ForEach(places) { p in
                        let largeur = (g.size.width - marge) / CGFloat(p.colonnes)
                        BlocCours(cours: p.cours, serre: p.colonnes > 1)
                            .frame(width: max(largeur - (p.colonnes > 1 ? 4 : 0), 0),
                                   height: max(y(p.cours.dateFin) - y(p.cours.dateDebut) - 4, 40))
                            .offset(x: marge + largeur * CGFloat(p.colonne), y: y(p.cours.dateDebut))
                    }
                    if temps.date >= debut, temps.date <= fin {
                        Text(Format.heure(temps.date))
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color(red: 0.776, green: 0.149, blue: 0.18), in: .capsule)
                            .offset(y: y(temps.date) - 10)
                            .accessibilityLabel("Maintenant, \(Format.heure(temps.date))")
                    }
                }
            }
            .frame(height: y(fin) + 12)
        }
    }

    private var heures: [Date] {
        Array(stride(from: debut, through: fin, by: 3600))
    }

    private func y(_ d: Date) -> CGFloat { CGFloat(d.timeIntervalSince(debut) / 3600) * hauteurHeure }
}

struct BlocCours: View {
    let cours: Cours
    let serre: Bool

    private var detail: String {
        if cours.annule { return "Annulé" }
        return cours.salle.isEmpty ? cours.statut : "Salle \(cours.salle)"
    }

    var body: some View {
        HStack(spacing: 12) {
            if !serre { Image(systemName: Matiere.symbole(cours.code)).font(.body.weight(.semibold)).frame(width: 24) }
            VStack(alignment: .leading, spacing: 0) {
                Text(cours.matiere).font(.headline).strikethrough(cours.annule)
                if !detail.isEmpty { Text(detail).font(.subheadline) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            if !serre {
                Text(Format.duree(Int(cours.dateFin.timeIntervalSince(cours.dateDebut) / 60)))
                    .font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(cours.annule ? Color.primary : Color.white)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(cours.annule ? Color(.secondarySystemGroupedBackground) : Matiere.couleur(cours.code),
                    in: .rect(cornerRadius: 18, style: .continuous))
        .overlay {
            if cours.annule {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(cours.matiere), de \(Format.heure(cours.dateDebut)) à \(Format.heure(cours.dateFin)), \(detail)")
    }
}

/// Même journée en liste, pour les très grandes tailles de texte.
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
