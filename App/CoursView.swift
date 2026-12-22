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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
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
                            .padding(.top, 24)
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
                        .padding(.top, 28)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .simultaneousGesture(gesteChangementJour)
            .refreshable { await pronote.actualiser() }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Cours")
            .navigationSubtitle(jour.map { Format.jourComplet($0).capitalized } ?? "")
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

    private func bandeJours(_ actif: Date) -> some View {
        let nbActifs = pronote.cours(le: actif).filter { !$0.annule }.count

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    allerAuJour(decalage: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .background(Color(.tertiarySystemFill), in: .circle)
                }
                .buttonStyle(.plain)
                .foregroundStyle(peutAllerPrecedent ? Color.primary : Color(.quaternaryLabel))
                .disabled(!peutAllerPrecedent)
                .accessibilityLabel("Jour précédent")

                Spacer(minLength: 4)

                Text(nbActifs == 0 ? "Aucun cours" : (nbActifs == 1 ? "1 cours" : "\(nbActifs) cours"))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(.tertiarySystemFill), in: .capsule)

                Spacer(minLength: 4)

                Button {
                    allerAuJour(decalage: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .background(Color(.tertiarySystemFill), in: .circle)
                }
                .buttonStyle(.plain)
                .foregroundStyle(peutAllerSuivant ? Color.primary : Color(.quaternaryLabel))
                .disabled(!peutAllerSuivant)
                .accessibilityLabel("Jour suivant")
            }
            .padding(.horizontal, 12)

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
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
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
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Format.jour(j))
        .accessibilityAddTraits(choisi ? .isSelected : [])
        .id(j)
    }
}

/// Cours de la journée, avec les pauses entre deux cours.
struct ListeCours: View {
    let cours: [Cours]
    var pauses = true

    var body: some View {
        TimelineView(.everyMinute) { temps in
            VStack(spacing: 10) {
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
        HStack(spacing: 6) {
            Image(systemName: midi ? "fork.knife" : "cup.and.saucer")
                .font(.caption)
            Text(midi ? "Pause déjeuner" : "Pause")
            Spacer()
            Text(Format.duree(minutes))
                .monospacedDigit()
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(.tertiarySystemGroupedBackground), in: .rect(cornerRadius: 12, style: .continuous))
        .padding(.leading, 58)
    }
}

struct LigneCours: View {
    @Environment(PronoteStore.self) private var pronote
    @Environment(DevoirsStore.self) private var store
    let cours: Cours
    let enCours: Bool
    var maintenant: Date = .now

    private var imminent: Bool {
        !cours.annule && !enCours && cours.dateDebut > maintenant && cours.dateDebut.timeIntervalSince(maintenant) <= 30 * 60
    }

    private var estEpingle: Bool { pronote.coursEpingleId == cours.id }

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
        HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.heure(cours.dateDebut))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(enCours ? Matiere.encre(cours.code) : .primary)
                Text(Format.heure(cours.dateFin))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(width: 48, alignment: .trailing)
            if cours.annule { annule } else { carte }
        }
        .accessibilityElement(children: .combine)
    }

    private var carte: some View {
        let accent = Matiere.encre(cours.code)
        return HStack(spacing: 12) {
            Capsule()
                .fill(accent)
                .frame(width: 3.5)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(cours.matiere)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if enCours {
                        PastilleEnCours(couleur: accent)
                    }
                }
                if !(cours.salle.isEmpty && cours.prof.isEmpty) {
                    HStack(spacing: 12) {
                        if !cours.salle.isEmpty {
                            Label(cours.salle, systemImage: "mappin.and.ellipse")
                        }
                        if !cours.prof.isEmpty {
                            Label(cours.prof, systemImage: "person")
                        }
                    }
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                HStack(spacing: 8) {
                    Text(duree)
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(enCours ? accent : .secondary)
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
                            Label(estEpingle ? "Épinglé" : "Écran verrouillé",
                                  systemImage: estEpingle ? "pin.fill" : "pin")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(estEpingle ? accent.opacity(0.18) : Color(.tertiarySystemFill), in: .capsule)
                                .foregroundStyle(estEpingle ? accent : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(enCours ? accent.opacity(0.65) : Color(.separator).opacity(0.22), lineWidth: enCours ? 1.5 : 0.5)
        }
    }

    private var annule: some View {
        HStack(spacing: 12) {
            Capsule()
                .fill(Palette.danger.opacity(0.75))
                .frame(width: 3.5)
            VStack(alignment: .leading, spacing: 3) {
                Text(cours.statut.isEmpty ? "Cours annulé" : cours.statut)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.danger)
                Text(cours.matiere)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .strikethrough()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.danger.opacity(0.25), lineWidth: 0.75)
        }
    }
}
