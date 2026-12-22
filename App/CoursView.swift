import SwiftUI

struct CoursView: View {
    @Environment(PronoteStore.self) private var pronote
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Binding var jourDemande: Date?
    @Namespace private var selecteurJour
    @State private var choix: Date?

    init(jourDemande: Binding<Date?> = .constant(nil)) {
        _jourDemande = jourDemande
    }

    private var jours: [Date] { pronote.joursDeCours }

    private var jourParDefaut: Date? {
        pronote.prochainsCours?.jour ?? jours.last
    }

    /// Jour choisi, sinon aujourd'hui ou le prochain jour de classe.
    private var jour: Date? {
        if let choix, jours.contains(choix) { return choix }
        return jourParDefaut
    }

    private var indexJourActif: Int? {
        guard let jour else { return nil }
        return jours.firstIndex(of: jour)
    }

    private var peutAllerPrecedent: Bool {
        guard let idx = indexJourActif else { return false }
        return idx > 0
    }

    private var peutAllerSuivant: Bool {
        guard let idx = indexJourActif else { return false }
        return idx < jours.count - 1
    }

    private var peutRevenirParDefaut: Bool {
        guard let jour, let defaut = jourParDefaut else { return false }
        return jour != defaut
    }

    private var sousTitreJour: String {
        guard let jour else { return "" }
        let dateTexte = Format.jourComplet(jour).capitalized
        let cal = Calendar.current
        if cal.isDateInToday(jour) {
            return "Aujourd'hui · \(dateTexte)"
        } else if cal.isDateInTomorrow(jour) {
            return "Demain · \(dateTexte)"
        } else if cal.isDateInYesterday(jour) {
            return "Hier · \(dateTexte)"
        }
        return dateTexte
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    EtatPronote()

                    if let actif = jour {
                        bandeJours(actif)

                        let coursDuJour = pronote.cours(le: actif)
                        if coursDuJour.isEmpty {
                            ContentUnavailableView(
                                "Aucun cours ce jour",
                                systemImage: "calendar",
                                description: Text("Rien de prévu pour cette journée.")
                            )
                            .padding(.top, 28)
                        } else {
                            ListeCours(cours: coursDuJour)
                                .id(actif)
                                .transition(.opacity)
                        }
                    } else if pronote.donnees != nil {
                        ContentUnavailableView(
                            "Aucun cours",
                            systemImage: "calendar",
                            description: Text("Rien de prévu dans les trois prochaines semaines.")
                        )
                        .padding(.top, 32)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .simultaneousGesture(gesteChangementJour)
            .refreshable { await pronote.actualiser() }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Cours")
            .navigationSubtitle(sousTitreJour)
            .toolbar {
                if peutRevenirParDefaut, let defaut = jourParDefaut {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(Calendar.current.isDateInToday(defaut) ? "Aujourd'hui" : "Prochain") {
                            selectionner(defaut)
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .avecReglages()
            .sensoryFeedback(.selection, trigger: jour)
            .onAppear { consommerJourDemande() }
            .onChange(of: jourDemande) { _, _ in consommerJourDemande() }
        }
    }

    private var gesteChangementJour: some Gesture {
        DragGesture(minimumDistance: 30, coordinateSpace: .local)
            .onEnded { valeur in
                let dx = valeur.translation.width
                let dy = valeur.translation.height
                guard abs(dx) > 65, abs(dx) > abs(dy) * 2.2 else { return }
                allerAuJour(decalage: dx < 0 ? 1 : -1)
            }
    }

    private func allerAuJour(decalage: Int) {
        guard let idx = indexJourActif else { return }
        let cible = idx + decalage
        guard jours.indices.contains(cible) else { return }
        selectionner(jours[cible])
    }

    private func consommerJourDemande() {
        guard let cible = jourDemande else { return }
        jourDemande = nil
        let debut = Calendar.current.startOfDay(for: cible)
        if let match = jours.first(where: { Calendar.current.isDate($0, inSameDayAs: debut) }) {
            selectionner(match)
        }
    }

    private func selectionner(_ nouveau: Date) {
        withAnimation(.snappy(duration: 0.25)) {
            choix = nouveau
        }
    }

    private func libelleMoisSemaine(_ date: Date) -> String {
        let mois = date.formatted(.dateTime.month(.wide).locale(Locale(identifier: "fr_FR"))).capitalized
        let semaine = Calendar(identifier: .iso8601).component(.weekOfYear, from: date)
        return "\(mois) · S\(semaine)"
    }

    private func bandeJours(_ actif: Date) -> some View {
        let coursDuJour = pronote.cours(le: actif)
        let nbActifs = coursDuJour.filter { !$0.annule }.count
        let nbAnnules = coursDuJour.count - nbActifs

        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(libelleMoisSemaine(actif))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    Text(nbActifs == 0 ? "Libre" : (nbActifs == 1 ? "1 cours" : "\(nbActifs) cours"))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                    if nbAnnules > 0 {
                        Text("· \(nbAnnules) annulé\(nbAnnules > 1 ? "s" : "")")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Palette.danger)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color(.tertiarySystemFill), in: .capsule)

                HStack(spacing: 4) {
                    Button {
                        allerAuJour(decalage: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .frame(width: 28, height: 28)
                            .background(Color(.tertiarySystemFill), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(peutAllerPrecedent ? Color.primary : Color(.quaternaryLabel))
                    .disabled(!peutAllerPrecedent)
                    .accessibilityLabel("Jour précédent")

                    Button {
                        allerAuJour(decalage: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .frame(width: 28, height: 28)
                            .background(Color(.tertiarySystemFill), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(peutAllerSuivant ? Color.primary : Color(.quaternaryLabel))
                    .disabled(!peutAllerSuivant)
                    .accessibilityLabel("Jour suivant")
                }
            }
            .padding(.horizontal, 14)

            if horizontalSizeClass == .regular && jours.count <= 10 {
                HStack(spacing: 8) {
                    ForEach(jours, id: \.self) { j in
                        piluleJour(j, actif: actif, largeur: 56)
                    }
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
            } else {
                ScrollViewReader { defilement in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(jours, id: \.self) { j in
                                piluleJour(j, actif: actif, largeur: 48)
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .onAppear { defilement.scrollTo(actif, anchor: .center) }
                    .onChange(of: actif) { _, nouveau in
                        withAnimation(.snappy(duration: 0.25)) {
                            defilement.scrollTo(nouveau, anchor: .center)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color(.separator).opacity(0.22), lineWidth: 0.5)
        }
    }

    private func piluleJour(_ j: Date, actif: Date, largeur: CGFloat) -> some View {
        let choisi = j == actif
        let aujourdhui = Calendar.current.isDateInToday(j)
        let aDesCours = pronote.cours(le: j).contains { !$0.annule }

        return Button { selectionner(j) } label: {
            VStack(spacing: 5) {
                Text(j.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "fr_FR"))).replacingOccurrences(of: ".", with: "").uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.4)
                    .foregroundStyle(choisi || aujourdhui ? Color.accentColor : Color.secondary)

                Text(j.formatted(.dateTime.day()))
                    .font(.callout.weight(choisi || aujourdhui ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(choisi ? Color.white : (aujourdhui ? Color.accentColor : Color.primary))
                    .frame(width: 34, height: 34)
                    .background {
                        if choisi {
                            Circle()
                                .fill(Color.accentColor)
                                .matchedGeometryEffect(id: "jourActif", in: selecteurJour)
                        } else if aujourdhui {
                            Circle()
                                .fill(Color.accentColor.opacity(0.14))
                        }
                    }

                Circle()
                    .fill(aDesCours ? (choisi ? Color.accentColor : Color(.tertiaryLabel)) : Color.clear)
                    .frame(width: 4, height: 4)
            }
            .frame(width: largeur)
            .padding(.vertical, 3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Format.jour(j))
        .accessibilityAddTraits(choisi ? .isSelected : [])
        .id(j)
    }
}

/// Cours de la journée, avec les pauses et créneaux libres entre deux cours.
struct ListeCours: View {
    let cours: [Cours]
    var pauses = true

    var body: some View {
        TimelineView(.everyMinute) { temps in
            VStack(spacing: 10) {
                ForEach(Array(cours.enumerated()), id: \.element.id) { i, c in
                    if pauses, let trou = pause(avant: i) {
                        LignePause(debut: trou.debut, fin: trou.fin, minutes: trou.minutes)
                    }
                    LigneCours(
                        cours: c,
                        enCours: !c.annule && c.dateDebut <= temps.date && temps.date < c.dateFin,
                        maintenant: temps.date
                    )
                }
            }
        }
    }

    /// Trou d'au moins 30 minutes avant le cours i.
    private func pause(avant i: Int) -> (debut: Date, fin: Date, minutes: Int)? {
        guard let fin = cours[..<i].map(\.dateFin).max() else { return nil }
        let debutSuivant = cours[i].dateDebut
        let minutes = Int(debutSuivant.timeIntervalSince(fin) / 60)
        return minutes >= 30 ? (fin, debutSuivant, minutes) : nil
    }
}

/// Séparateur de pause ou permanence inspiré de Papillon, aligné avec la colonne horaire.
struct LignePause: View {
    let debut: Date
    let fin: Date
    let minutes: Int

    private var heureDebut: Int {
        Calendar.current.component(.hour, from: debut)
    }

    private var icone: String {
        if heureDebut < 11 { return "sunrise.fill" }
        if (11...13).contains(heureDebut) { return "fork.knife" }
        return minutes >= 50 ? "book.closed.fill" : "cup.and.saucer.fill"
    }

    private var libelle: String {
        if heureDebut < 11 { return "Pause du matin" }
        if (11...13).contains(heureDebut) { return "Pause déjeuner" }
        return minutes >= 50 ? "Permanence" : "Pause"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .center, spacing: 2) {
                Text(Format.heure(debut))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                Text(Format.heure(fin))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.quaternary)
            }
            .frame(width: 50)

            HStack(spacing: 8) {
                Image(systemName: icone)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(libelle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(Format.duree(minutes))
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(Color(.separator).opacity(0.22), lineWidth: 0.5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Carte de cours inspirée de Papillon : colonne horaire à gauche, surface teintée avec barre de matière,
/// badges compacts salle/prof/statut, progression en direct et encart dédié pour les cours annulés.
struct LigneCours: View {
    @Environment(PronoteStore.self) private var pronote
    @Environment(DevoirsStore.self) private var store
    @Environment(\.colorScheme) private var mode
    let cours: Cours
    let enCours: Bool
    var maintenant: Date = .now

    private var imminent: Bool {
        !cours.annule && !enCours && cours.dateDebut > maintenant && cours.dateDebut.timeIntervalSince(maintenant) <= 30 * 60
    }

    private var estEpingle: Bool { pronote.coursEpingleId == cours.id }

    private var progression: Double {
        let total = cours.dateFin.timeIntervalSince(cours.dateDebut)
        guard total > 0 else { return 0 }
        let ecoule = maintenant.timeIntervalSince(cours.dateDebut)
        return min(max(ecoule / total, 0), 1)
    }

    private var libelleDuree: String {
        if enCours {
            let restant = max(1, Int(cours.dateFin.timeIntervalSince(maintenant) / 60))
            return "Reste \(Format.duree(restant))"
        }
        let total = max(1, Int(cours.dateFin.timeIntervalSince(cours.dateDebut) / 60))
        return Format.duree(total)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .center, spacing: 3) {
                Text(Format.heure(cours.dateDebut))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(enCours ? Matiere.encre(cours.code) : (cours.annule ? .secondary : .primary))
                Text(Format.heure(cours.dateFin))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(cours.annule ? .tertiary : .secondary)
            }
            .frame(width: 50)

            if cours.annule {
                carteAnnulee
            } else {
                carteActive
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var carteActive: some View {
        let accent = Matiere.encre(cours.code)
        let teinte = Matiere.couleur(cours.code)
        let forme = RoundedRectangle(cornerRadius: 22, style: .continuous)

        return HStack(spacing: 11) {
            Capsule()
                .fill(accent)
                .frame(width: 5)

            VStack(alignment: .leading, spacing: 6) {
                // Titre de la matière + indicateur Maintenant
                HStack(alignment: .center, spacing: 7) {
                    Image(systemName: Matiere.symbole(cours.code))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(width: 22, height: 22)
                        .background(accent.opacity(mode == .dark ? 0.22 : 0.14), in: .circle)

                    Text(cours.matiere)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(accent)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    if enCours {
                        HStack(spacing: 5) {
                            PastilleEnCours(couleur: accent)
                            Text("Maintenant")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(accent)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(.systemBackground).opacity(mode == .dark ? 0.55 : 0.85), in: .capsule)
                    }
                }

                // Salle | Professeur (séparateur vertical façon Papillon)
                if !(cours.salle.isEmpty && cours.prof.isEmpty) {
                    HStack(spacing: 0) {
                        if !cours.salle.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.caption.weight(.semibold))
                                Text(cours.salle)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(accent.opacity(0.92))
                            .layoutPriority(1)
                        }

                        if !cours.salle.isEmpty && !cours.prof.isEmpty {
                            Capsule()
                                .fill(accent.opacity(0.35))
                                .frame(width: 2, height: 14)
                                .padding(.horizontal, 8)
                        }

                        if !cours.prof.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "person.fill")
                                    .font(.caption.weight(.medium))
                                Text(cours.prof)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(accent.opacity(0.82))
                        }

                        Spacer(minLength: 0)
                    }
                }

                // Statut (pilule contrastée) + durée + action Écran verrouillé
                HStack(spacing: 7) {
                    if !cours.statut.isEmpty {
                        Text(cours.statut)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Color(.systemBackground).opacity(mode == .dark ? 0.65 : 0.90), in: .capsule)
                    }

                    Text(libelleDuree)
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(accent.opacity(enCours ? 0.95 : 0.72))

                    if enCours || imminent {
                        Spacer(minLength: 4)
                        Button {
                            Task {
                                if estEpingle {
                                    await pronote.desepinglerCours()
                                    store.afficher("Retiré de l'écran verrouillé")
                                } else if let msg = await pronote.epinglerCours(cours) {
                                    store.afficher(msg)
                                }
                            }
                        } label: {
                            Label(
                                estEpingle ? "Épinglé" : "Écran verrouillé",
                                systemImage: estEpingle ? "pin.fill" : "pin"
                            )
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                estEpingle
                                    ? accent.opacity(mode == .dark ? 0.30 : 0.20)
                                    : Color(.systemBackground).opacity(mode == .dark ? 0.55 : 0.80),
                                in: .capsule
                            )
                            .foregroundStyle(estEpingle ? accent : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Barre de progression en direct quand le cours est en cours
                if enCours {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(accent.opacity(mode == .dark ? 0.24 : 0.16))
                            Capsule()
                                .fill(accent)
                                .frame(width: max(6, geo.size.width * progression))
                        }
                    }
                    .frame(height: 4)
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                forme.fill(Color(.secondarySystemGroupedBackground))
                forme.fill(
                    LinearGradient(
                        colors: mode == .dark
                            ? [teinte.opacity(0.26), teinte.opacity(0.14)]
                            : [teinte.opacity(0.10), teinte.opacity(0.20)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .overlay {
            forme.strokeBorder(
                accent.opacity(enCours ? 0.70 : (mode == .dark ? 0.32 : 0.22)),
                lineWidth: enCours ? 1.5 : 0.8
            )
        }
    }

    private var carteAnnulee: some View {
        let formeExterne = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let formeInterne = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return VStack(alignment: .leading, spacing: 0) {
            // Bandeau d'alerte façon Papillon
            HStack(spacing: 6) {
                Image(systemName: "xmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.danger)
                Text(cours.statut.isEmpty ? "Cours annulé" : cours.statut)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.danger)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)

            // Carte interne atténuée avec la matière barrée
            HStack(spacing: 11) {
                Capsule()
                    .fill(Color(.tertiaryLabel))
                    .frame(width: 5)

                VStack(alignment: .leading, spacing: 3) {
                    Text(cours.matiere)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .strikethrough(true, color: .secondary)
                        .lineLimit(1)

                    if !(cours.salle.isEmpty && cours.prof.isEmpty) {
                        HStack(spacing: 8) {
                            if !cours.salle.isEmpty {
                                Label(cours.salle, systemImage: "mappin.and.ellipse")
                            }
                            if !cours.prof.isEmpty {
                                Label(cours.prof, systemImage: "person")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color(.secondarySystemGroupedBackground), in: formeInterne)
            .padding(3)
        }
        .background(Palette.danger.opacity(mode == .dark ? 0.22 : 0.13), in: formeExterne)
        .overlay {
            formeExterne.strokeBorder(Palette.danger.opacity(mode == .dark ? 0.40 : 0.28), lineWidth: 0.8)
        }
    }
}
