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

extension Matiere {
    /// Couleur de la matière pour du texte : foncée en mode clair, éclaircie en mode sombre.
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

/// Carte pastel dans la couleur de la matière.
struct CartePastel: ViewModifier {
    @Environment(\.colorScheme) private var mode
    let code: String
    var rayon: CGFloat = 22

    func body(content: Content) -> some View {
        let c = Matiere.couleur(code)
        let sombre = mode == .dark
        let forme = RoundedRectangle(cornerRadius: rayon, style: .continuous)
        content
            .background(LinearGradient(colors: [c.opacity(sombre ? 0.30 : 0.09), c.opacity(sombre ? 0.46 : 0.20)],
                                       startPoint: .top, endPoint: .bottom), in: forme)
            .background(Color(.secondarySystemGroupedBackground), in: forme)
            .overlay { forme.strokeBorder(c.opacity(sombre ? 0.55 : 0.22)) }
    }
}

extension View {
    func pastel(_ code: String, rayon: CGFloat = 22) -> some View { modifier(CartePastel(code: code, rayon: rayon)) }

    /// Animation fluide lors du changement d'onglet / de page (respecte Réduire les animations).
    func transitionPage(actif: Bool) -> some View { modifier(TransitionPage(actif: actif)) }

    /// Apparition douce et légèrement décalée d'une section ou d'une carte.
    func apparitionSection(index: Int) -> some View { modifier(ApparitionSection(index: index)) }
}

/// Animation de transition de page lors du passage d'un onglet à un autre.
struct TransitionPage: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduire
    let actif: Bool
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: (visible || reduire) ? 0 : 12)
            .scaleEffect((visible || reduire) ? 1 : 0.985)
            .onAppear {
                if actif { animerEntree() } else { visible = false }
            }
            .onChange(of: actif) { _, nouveau in
                if nouveau {
                    visible = false
                    animerEntree()
                } else {
                    visible = false
                }
            }
    }

    private func animerEntree() {
        if reduire {
            withAnimation(.easeOut(duration: 0.16)) { visible = true }
        } else {
            withAnimation(.spring(duration: 0.36, bounce: 0.16)) { visible = true }
        }
    }
}

/// Apparition échelonnée discrète pour les sections d'écran.
struct ApparitionSection: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduire
    let index: Int
    @State private var apparu = false

    func body(content: Content) -> some View {
        content
            .opacity(apparu ? 1 : 0)
            .offset(y: (apparu || reduire) ? 0 : 14)
            .onAppear {
                guard !apparu else { return }
                let delai = reduire ? 0 : min(Double(index) * 0.045, 0.22)
                let anim: Animation = reduire ? .easeOut(duration: 0.15) : .spring(duration: 0.42, bounce: 0.14).delay(delai)
                withAnimation(anim) { apparu = true }
            }
    }
}

/// Bouton avec léger rebond tactile au toucher (pour les tuiles et raccourcis).
struct StyleBoutonRebond: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduire

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduire ? 0.965 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.22, bounce: 0.25), value: configuration.isPressed)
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

/// Emoji de la matière dans un carré pastel.
struct TuileEmoji: View {
    let code: String

    var body: some View {
        Text(Matiere.emoji(code))
            .font(.title3)
            .frame(width: 42, height: 42)
            .pastel(code, rayon: 14)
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
                UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous)
                    .fill(Matiere.couleur(code))
                    .padding(.top, -1000)
            }
    }
}
