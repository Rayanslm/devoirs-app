import SwiftUI

/// Halo de couleur en haut de l'écran : c'est lui que le verre des barres laisse transparaître.
struct Fond: View {
    let gauche: Color
    let droite: Color

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            ZStack {
                RadialGradient(colors: [gauche.opacity(0.34), .clear], center: .topLeading, startRadius: 0, endRadius: 360)
                RadialGradient(colors: [droite.opacity(0.28), .clear], center: .topTrailing, startRadius: 0, endRadius: 340)
            }
            .frame(height: 460)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Icône blanche sur la couleur de la matière.
struct TuileIcone: View {
    let code: String
    var taille: CGFloat = 44

    var body: some View {
        Image(systemName: Matiere.symbole(code))
            .font(.system(size: taille * 0.44, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: taille, height: taille)
            .background(Matiere.couleur(code), in: .rect(cornerRadius: taille * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Grand symbole en transparence dans le coin d'une carte de couleur.
struct Filigrane: View {
    let code: String
    let taille: CGFloat

    var body: some View {
        Image(systemName: Matiere.symbole(code))
            .font(.system(size: taille, weight: .regular))
            .foregroundStyle(.white.opacity(0.18))
            .accessibilityHidden(true)
    }
}

/// Étapes cochées, en anneau.
struct Anneau: View {
    let faites: Int
    let total: Int
    let couleur: Color

    var body: some View {
        ZStack {
            Circle().stroke(Color(.tertiarySystemFill), lineWidth: 6)
            Circle()
                .trim(from: 0, to: total > 0 ? Double(faites) / Double(total) : 0)
                .stroke(couleur, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(faites)/\(total)").font(.footnote.bold()).minimumScaleFactor(0.6).padding(8)
        }
        .frame(width: 50, height: 50)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(faites) étapes sur \(total)")
    }
}

/// En-tête de couleur d'un écran de détail ; la couleur continue sous la barre de navigation.
struct EnTeteCouleur<Contenu: View>: View {
    let code: String
    @ViewBuilder let contenu: Contenu

    var body: some View {
        VStack(alignment: .leading, spacing: 16) { contenu }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous)
                    .fill(Matiere.couleur(code))
                    .padding(.top, -1000)
            }
    }
}

struct Pastille: View {
    let texte: String

    var body: some View {
        Text(texte)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: .capsule)
    }
}
