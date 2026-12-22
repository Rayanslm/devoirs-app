import SwiftUI

/// Fond système propre et natif, sans halo ni bande parasite.
struct Fond: View {
    let gauche: Color
    let droite: Color

    var body: some View {
        Color(.systemGroupedBackground)
            .ignoresSafeArea()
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
            .foregroundStyle(.white.opacity(0.16))
            .accessibilityHidden(true)
    }
}

extension Matiere {
    /// Couleur de la matière pour les accents et le texte : contrastée en mode clair et en mode sombre.
    static func encre(_ code: String) -> Color {
        let h = hex(code)
        let parts = [h >> 16 & 0xFF, h >> 8 & 0xFF, h & 0xFF].map { CGFloat($0) / 255 }
        return Color(uiColor: UIColor { mode in
            let p = mode.userInterfaceStyle == .dark ? parts.map { $0 + (1 - $0) * 0.55 } : parts
            return UIColor(red: p[0], green: p[1], blue: p[2], alpha: 1)
        })
    }
}

extension Color {
    /// Terre cuite, réservée à Mentor.
    static let claude = Color(uiColor: UIColor { mode in
        mode.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.69, blue: 0.56, alpha: 1)
                                         : UIColor(red: 0.69, green: 0.29, blue: 0.157, alpha: 1)
    })
}

/// Surface de carte native iOS avec bordure discrète (sans fond pastel criard).
struct CartePastel: ViewModifier {
    @Environment(\.colorScheme) private var mode
    let code: String
    var rayon: CGFloat = 18

    func body(content: Content) -> some View {
        let forme = RoundedRectangle(cornerRadius: rayon, style: .continuous)
        content
            .background(Color(.secondarySystemGroupedBackground), in: forme)
            .overlay {
                forme.strokeBorder(Color(.separator).opacity(mode == .dark ? 0.35 : 0.22), lineWidth: 0.5)
            }
    }
}

extension View {
    func pastel(_ code: String, rayon: CGFloat = 18) -> some View { modifier(CartePastel(code: code, rayon: rayon)) }

    /// Apparition douce et légèrement décalée d'une section ou d'une carte.
    func apparitionSection(index: Int) -> some View { modifier(ApparitionSection(index: index)) }
}

/// Apparition échelonnée discrète pour les sections d'écran.
struct ApparitionSection: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduire
    let index: Int
    @State private var apparu = false

    func body(content: Content) -> some View {
        content
            .opacity(apparu ? 1 : 0)
            .onAppear {
                guard !apparu else { return }
                let delai = reduire ? 0 : min(Double(index) * 0.04, 0.18)
                let anim: Animation = .easeOut(duration: reduire ? 0.14 : 0.24).delay(delai)
                withAnimation(anim) { apparu = true }
            }
    }
}

/// Bouton avec léger retour tactile au toucher (pour les tuiles et raccourcis).
struct StyleBoutonRebond: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduire

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduire ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// Pastille animée pour signaler un cours actuellement en cours.
struct PastilleEnCours: View {
    @Environment(\.accessibilityReduceMotion) private var reduire
    let couleur: Color
    @State private var pulse = false

    var body: some View {
        ZStack {
            if !reduire {
                Circle()
                    .fill(couleur.opacity(0.35))
                    .frame(width: 14, height: 14)
                    .scaleEffect(pulse ? 1.45 : 0.85)
                    .opacity(pulse ? 0 : 0.8)
            }
            Circle()
                .fill(couleur)
                .frame(width: 7, height: 7)
        }
        .onAppear {
            guard !reduire else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}

/// Emoji de la matière dans un carré légèrement teinté.
struct TuileEmoji: View {
    let code: String

    var body: some View {
        Text(Matiere.emoji(code))
            .font(.title3)
            .frame(width: 40, height: 40)
            .background(Matiere.couleur(code).opacity(0.13), in: .rect(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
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
            .background(alignment: .topTrailing) { Filigrane(code: code, taille: 150).offset(x: 24, y: -10) }
            .background {
                UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32, style: .continuous)
                    .fill(Matiere.couleur(code))
                    .padding(.top, -1000)
            }
    }
}
