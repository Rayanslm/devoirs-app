import Foundation
import Observation
import SwiftUI

/// Tendance calculée sur les dernières notes d'une matière (ramenées sur 20).
enum TendanceNotes: Equatable {
    case hausse(Double)
    case baisse(Double)
    case stable
    case insuffisant

    var symbole: String {
        switch self {
        case .hausse: return "arrow.up.right"
        case .baisse: return "arrow.down.right"
        case .stable: return "arrow.right"
        case .insuffisant: return ""
        }
    }

    var couleur: Color {
        switch self {
        case .hausse: return Palette.succes
        case .baisse: return Palette.alerte
        case .stable: return .secondary
        case .insuffisant: return .secondary
        }
    }

    var libelle: String {
        switch self {
        case .hausse(let delta): return "+\(Format.moyenne(delta))"
        case .baisse(let delta): return Format.moyenne(delta)
        case .stable: return "Stable"
        case .insuffisant: return ""
        }
    }
}

/// Objectifs de moyenne (global et par matière), persistés localement en UserDefaults.
@MainActor
@Observable
final class ObjectifsStore {
    private static let cleGlobal = "scolarObjectifGlobal"
    private static let cleMatieres = "scolarObjectifsMatieres"

    var objectifGlobal: Double? {
        didSet { sauvegarderGlobal() }
    }

    /// Clé : `MoyenneMatiere.id`.
    var objectifsMatieres: [String: Double] = [:] {
        didSet { sauvegarderMatieres() }
    }

    init() {
        let d = UserDefaults.standard
        if d.object(forKey: Self.cleGlobal) != nil {
            let val = d.double(forKey: Self.cleGlobal)
            if (1...20).contains(val) { objectifGlobal = val }
        }
        if let data = d.data(forKey: Self.cleMatieres),
           let dict = try? JSONDecoder().decode([String: Double].self, from: data) {
            objectifsMatieres = dict
        }
    }

    func objectif(pour matiereId: String) -> Double? {
        objectifsMatieres[matiereId]
    }

    func definirObjectif(_ valeur: Double?, pour matiereId: String) {
        if let valeur {
            objectifsMatieres[matiereId] = min(20, max(1, (valeur * 2).rounded() / 2))
        } else {
            objectifsMatieres.removeValue(forKey: matiereId)
        }
    }

    func definirObjectifGlobal(_ valeur: Double?) {
        if let valeur {
            objectifGlobal = min(20, max(1, (valeur * 2).rounded() / 2))
        } else {
            objectifGlobal = nil
        }
    }

    private func sauvegarderGlobal() {
        let d = UserDefaults.standard
        if let objectifGlobal {
            d.set(objectifGlobal, forKey: Self.cleGlobal)
        } else {
            d.removeObject(forKey: Self.cleGlobal)
        }
    }

    private func sauvegarderMatieres() {
        let d = UserDefaults.standard
        if objectifsMatieres.isEmpty {
            d.removeObject(forKey: Self.cleMatieres)
        } else if let data = try? JSONEncoder().encode(objectifsMatieres) {
            d.set(data, forKey: Self.cleMatieres)
        }
    }

    // MARK: - Calculs pédagogiques

    /// Calcule la tendance entre la première et la seconde moitié des notes notées (ramenées sur 20).
    static func tendance(notes: [Note]) -> TendanceNotes {
        let chronologiques = notes
            .filter { $0.surVingt != nil }
            .sorted { $0.jour < $1.jour }
        guard chronologiques.count >= 2 else { return .insuffisant }

        let recentes = chronologiques.suffix(min(2, max(1, chronologiques.count / 2)))
        let precedentes = chronologiques.dropLast(recentes.count)
        guard !recentes.isEmpty, !precedentes.isEmpty else { return .insuffisant }

        let moyRecentes = recentes.compactMap(\.surVingt).reduce(0, +) / Double(recentes.count)
        let moyPrecedentes = precedentes.compactMap(\.surVingt).reduce(0, +) / Double(precedentes.count)
        let delta = moyRecentes - moyPrecedentes
        if delta >= 0.35 { return .hausse(delta) }
        if delta <= -0.35 { return .baisse(delta) }
        return .stable
    }

    /// Note minimale sur 20 au prochain contrôle (de coefficient `coef`) pour atteindre `objectif`.
    static func noteNecessaire(objectif: Double, notes: [Note], matiere: MoyenneMatiere, coef: Double = 1) -> Double? {
        guard coef > 0 else { return nil }
        let valides = notes.filter { $0.surVingt != nil && $0.coef > 0 }
        let total: Double
        let coefs: Double
        if !valides.isEmpty {
            total = valides.reduce(0.0) { $0 + ($1.surVingt ?? 0) * $1.coef }
            coefs = valides.reduce(0.0) { $0 + $1.coef }
        } else if let m = matiere.moyenne {
            total = matiere.sur > 0 ? m / matiere.sur * 20 : m
            coefs = 1
        } else {
            return objectif
        }
        return (objectif * (coefs + coef) - total) / coef
    }

    /// Moyenne actuelle d'une matière ramenée sur 20.
    static func moyenneSurVingt(_ matiere: MoyenneMatiere, notes: [Note]) -> Double? {
        if let m = matiere.moyenne {
            return matiere.sur > 0 ? m / matiere.sur * 20 : m
        }
        let valides = notes.filter { $0.surVingt != nil && $0.coef > 0 }
        let coefs = valides.reduce(0.0) { $0 + $1.coef }
        guard coefs > 0 else { return nil }
        return valides.reduce(0.0) { $0 + ($1.surVingt ?? 0) * $1.coef } / coefs
    }
}

/// Pastille discrète de tendance (hausse / baisse / stable).
struct BadgeTendance: View {
    let tendance: TendanceNotes
    var surFondSombre = false

    var body: some View {
        if tendance != .insuffisant {
            let fg: Color = surFondSombre ? .white : tendance.couleur
            let bg: Color = surFondSombre ? Color.white.opacity(0.20) : tendance.couleur.opacity(0.14)
            HStack(spacing: 3) {
                Image(systemName: tendance.symbole)
                    .font(.caption2.weight(.bold))
                Text(tendance.libelle)
                    .font(.caption2.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(bg, in: .capsule)
        }
    }
}

/// Feuille rapide pour définir ou supprimer un objectif de moyenne (global ou matière).
struct EditionObjectifSheet: View {
    @Environment(\.dismiss) private var dismiss
    let titre: String
    let sousTitre: String
    let valeurActuelle: Double?
    let moyenneActuelle: Double?
    let couleur: Color
    let onEnregistrer: (Double?) -> Void

    @State private var cible: Double = 14

    init(
        titre: String,
        sousTitre: String,
        valeurActuelle: Double?,
        moyenneActuelle: Double?,
        couleur: Color,
        onEnregistrer: @escaping (Double?) -> Void
    ) {
        self.titre = titre
        self.sousTitre = sousTitre
        self.valeurActuelle = valeurActuelle
        self.moyenneActuelle = moyenneActuelle
        self.couleur = couleur
        self.onEnregistrer = onEnregistrer
        let base = valeurActuelle ?? min(20, max(10, ((moyenneActuelle ?? 12) + 1.5).rounded()))
        _cible = State(initialValue: base)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 6) {
                    Text(sousTitre)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Format.moyenne(cible))
                            .font(.system(size: 48, weight: .semibold).monospacedDigit())
                            .foregroundStyle(couleur)
                            .contentTransition(.numericText())
                        Text("/20")
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    if let actuelle = moyenneActuelle {
                        let ecart = cible - actuelle
                        Text(ecart > 0.05
                             ? "+\(Format.moyenne(ecart)) pt au-dessus de ta moyenne actuelle"
                             : "Objectif déjà atteint (actuelle : \(Format.moyenne(actuelle))/20)")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(ecart > 0.05 ? Color.secondary : Palette.succes)
                    }
                }
                .padding(.top, 12)

                VStack(spacing: 14) {
                    Slider(value: $cible, in: 5...20, step: 0.5)
                        .tint(couleur)

                    HStack(spacing: 8) {
                        ForEach([10.0, 12.0, 14.0, 16.0, 18.0], id: \.self) { palier in
                            let actif = abs(cible - palier) < 0.01
                            Button(Format.note(palier)) {
                                withAnimation(.snappy) { cible = palier }
                            }
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(actif ? .white : .primary)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(actif ? couleur : Color(.tertiarySystemFill), in: .capsule)
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
                .carte()

                Spacer()

                VStack(spacing: 10) {
                    Button {
                        onEnregistrer(cible)
                        dismiss()
                    } label: {
                        Text("Enregistrer l'objectif")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(couleur)

                    if valeurActuelle != nil {
                        Button("Retirer l'objectif", role: .destructive) {
                            onEnregistrer(nil)
                            dismiss()
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 38)
                    }
                }
            }
            .padding(20)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(titre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

/// Carte compacte « Objectif de moyenne » dans le détail d'une matière.
struct ObjectifMatiereCard: View {
    @Environment(ObjectifsStore.self) private var objectifs
    let matiere: MoyenneMatiere
    let notes: [Note]

    @State private var editionOuverte = false
    @State private var coefCible: Double = 1

    private var objectif: Double? { objectifs.objectif(pour: matiere.id) }
    private var actuelle: Double? { ObjectifsStore.moyenneSurVingt(matiere, notes: notes) }
    private var encre: Color { Matiere.encre(matiere.code) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "target")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(encre)
                VStack(alignment: .leading, spacing: 1) {
                    Text(objectif.map { "Objectif : \(Format.moyenne($0))/20" } ?? "Définir un objectif")
                        .font(.headline.weight(.semibold))
                    Text(objectif == nil ? "Calcule la note nécessaire au prochain contrôle" : "Ajuste le coefficient du prochain contrôle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(objectif == nil ? "Fixer" : "Modifier") {
                    editionOuverte = true
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(encre)
            }

            if let obj = objectif {
                if let moy = actuelle {
                    let ratio = min(1, max(0, moy / obj))
                    ProgressView(value: ratio)
                        .tint(moy >= obj ? Palette.succes : encre)
                }

                HStack {
                    Text("Coef. prochain contrôle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Coefficient", selection: $coefCible) {
                        Text("0,5").tag(0.5)
                        Text("1").tag(1.0)
                        Text("2").tag(2.0)
                        Text("3").tag(3.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 190)
                }

                if let requise = ObjectifsStore.noteNecessaire(objectif: obj, notes: notes, matiere: matiere, coef: coefCible) {
                    messageCalcul(objectif: obj, requise: requise)
                }
            }
        }
        .padding(16)
        .carte()
        .sheet(isPresented: $editionOuverte) {
            EditionObjectifSheet(
                titre: "Objectif · \(matiere.nom)",
                sousTitre: "Moyenne visée sur 20",
                valeurActuelle: objectif,
                moyenneActuelle: actuelle,
                couleur: encre
            ) { nouvelle in
                objectifs.definirObjectif(nouvelle, pour: matiere.id)
            }
        }
    }

    @ViewBuilder
    private func messageCalcul(objectif: Double, requise: Double) -> some View {
        let coefTexte = Format.note(coefCible)
        if requise <= 0 {
            Label("Même avec 0/20, tu restes au-dessus de \(Format.moyenne(objectif))/20.", systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.succes)
        } else if requise > 20 {
            Label("Pour atteindre \(Format.moyenne(objectif))/20 en un seul contrôle (coef. \(coefTexte)), il faudrait \(Format.moyenne(requise))/20. Vise plusieurs contrôles ou un plus gros coef.", systemImage: "info.circle.fill")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Palette.alerte)
        } else if let moy = actuelle, moy >= objectif {
            Label("Objectif atteint ! Maintiens au moins \(Format.moyenne(requise))/20 (coef. \(coefTexte)) pour rester à \(Format.moyenne(objectif))/20.", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.succes)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "flag.checkered")
                    .foregroundStyle(encre)
                Text("Pour atteindre \(Format.moyenne(objectif))/20, il te faut au moins **\(Format.moyenne(requise))/20** (coef. \(coefTexte)) au prochain contrôle.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
