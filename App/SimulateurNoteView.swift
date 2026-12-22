import SwiftUI

/// Simulateur temporaire « Et si j'ai… » : ne modifie jamais les vraies notes PRONOTE.
struct SimulateurNoteView: View {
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
        let couleur: Color = abs(delta) < 0.005 ? .secondary : (positif ? Palette.succes : Palette.alerte)
        return Text("\(positif ? "+" : "")\(Format.moyenne(delta))")
            .font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(couleur)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(couleur.opacity(0.14), in: .capsule)
            .contentTransition(.numericText())
    }
}
