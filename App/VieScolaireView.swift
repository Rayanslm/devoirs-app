import SwiftUI

/// Écran dédié Absences & Retards (Vie scolaire).
struct VieScolaireView: View {
    private enum Filtre: String, CaseIterable, Identifiable {
        case tout = "Tout"
        case absences = "Absences"
        case retards = "Retards"
        var id: String { rawValue }
    }

    let donnees: PronoteReponse
    @State private var filtre: Filtre = .tout

    private var nbNonJustifiees: Int {
        donnees.absences.filter { !$0.justifiee }.count + donnees.retards.filter { !$0.justifie }.count
    }

    private var estVide: Bool {
        switch filtre {
        case .tout: return donnees.absences.isEmpty && donnees.retards.isEmpty
        case .absences: return donnees.absences.isEmpty
        case .retards: return donnees.retards.isEmpty
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                resumeCartes

                if !(donnees.absences.isEmpty && donnees.retards.isEmpty) {
                    Picker("Filtre", selection: $filtre.animation(.snappy)) {
                        ForEach(Filtre.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if estVide {
                    ContentUnavailableView(
                        filtre == .retards ? "Aucun retard" : (filtre == .absences ? "Aucune absence" : "Aucune absence ni retard"),
                        systemImage: "checkmark.seal",
                        description: Text("Tout est impeccable pour cette période.")
                    )
                    .padding(.top, 32)
                } else {
                    if (filtre == .tout || filtre == .absences) && !donnees.absences.isEmpty {
                        Rubrique(titre: "Absences (\(donnees.absences.count))") {
                            VStack(spacing: 10) {
                                ForEach(donnees.absences) { a in
                                    carteAbsence(a)
                                }
                            }
                        }
                    }
                    if (filtre == .tout || filtre == .retards) && !donnees.retards.isEmpty {
                        Rubrique(titre: "Retards (\(donnees.retards.count))") {
                            VStack(spacing: 10) {
                                ForEach(donnees.retards) { r in
                                    carteRetard(r)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Vie scolaire")
        .navigationBarTitleDisplayMode(.large)
    }

    private var resumeCartes: some View {
        HStack(spacing: 10) {
            carteCompteur(
                titre: "Absences",
                valeur: donnees.absences.count,
                icone: "calendar.badge.exclamationmark",
                couleur: donnees.absences.isEmpty ? .secondary : Color.accentColor
            )
            carteCompteur(
                titre: "À justifier",
                valeur: nbNonJustifiees,
                icone: nbNonJustifiees == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                couleur: nbNonJustifiees == 0 ? Palette.succes : Palette.alerte
            )
            carteCompteur(
                titre: "Retards",
                valeur: donnees.retards.count,
                icone: "clock.badge.exclamationmark",
                couleur: donnees.retards.isEmpty ? .secondary : Palette.cobalt
            )
        }
    }

    private func carteCompteur(titre: String, valeur: Int, icone: String, couleur: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icone)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(couleur)
            Text("\(valeur)")
                .font(.title2.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
            Text(titre)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .carte()
    }

    private func carteAbsence(_ a: Absence) -> some View {
        let debutDate = HeureServeur.date(a.debut)
        let finDate = HeureServeur.date(a.fin)
        let titreDate: String = {
            if let d = debutDate {
                return Format.jourComplet(d)
            }
            return a.debut
        }()
        let plageHoraire: String = {
            if let d = debutDate, let f = finDate {
                if Calendar.current.isDate(d, inSameDayAs: f) {
                    return "\(Format.heure(d)) – \(Format.heure(f))"
                }
                return "Du \(Format.jourMois(d)) au \(Format.jourMois(f))"
            }
            return ""
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(titreDate)
                        .font(Typo.titreCarte)
                    HStack(spacing: 8) {
                        if !plageHoraire.isEmpty {
                            Text(plageHoraire)
                                .monospacedDigit()
                        }
                        if !a.heures.isEmpty {
                            Text("· \(a.heures)")
                                .monospacedDigit()
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                pastilleStatut(justifie: a.justifiee, label: a.justifiee ? "Justifiée" : "À justifier")
            }
            if !a.motif.isEmpty {
                Text(a.motif)
                    .font(.subheadline)
                    .lineSpacing(2.5)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte()
    }

    private func carteRetard(_ r: Retard) -> some View {
        let date = HeureServeur.date(r.date)
        let titreDate = date.map(Format.jourComplet) ?? r.date
        let heure = date.map(Format.heure) ?? ""

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(titreDate)
                        .font(Typo.titreCarte)
                    HStack(spacing: 8) {
                        if !heure.isEmpty {
                            Text(heure).monospacedDigit()
                        }
                        Text("· \(r.minutes) min de retard")
                            .monospacedDigit()
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                pastilleStatut(justifie: r.justifie, label: r.justifie ? "Justifié" : "À justifier")
            }
            if !r.motif.isEmpty {
                Text(r.motif)
                    .font(.subheadline)
                    .lineSpacing(2.5)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte()
    }

    private func pastilleStatut(justifie: Bool, label: String) -> some View {
        let couleur: Color = justifie ? Palette.succes : Palette.alerte
        return Label(label, systemImage: justifie ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(couleur)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(couleur.opacity(0.14), in: .capsule)
    }
}
