import SwiftUI

/// Style typographique global configurable dans Réglages › Apparence.
enum StylePolice: String, CaseIterable, Identifiable {
    case systeme, editorial, douce, technique

    static let cle = "stylePolice"
    var id: String { rawValue }

    var nom: String {
        switch self {
        case .systeme: return "SF Pro"
        case .editorial: return "New York"
        case .douce: return "SF Rounded"
        case .technique: return "SF Mono"
        }
    }

    var detail: String {
        switch self {
        case .systeme: return "Classique iOS"
        case .editorial: return "Éditorial serif"
        case .douce: return "Douce et arrondie"
        case .technique: return "Précise et technique"
        }
    }

    var design: Font.Design {
        switch self {
        case .systeme: return .default
        case .editorial: return .serif
        case .douce: return .rounded
        case .technique: return .monospaced
        }
    }
}

/// Couleur d'accent globale configurable dans Réglages › Apparence.
enum CouleurAccent: String, CaseIterable, Identifiable {
    case indigo, bleu, emeraude, corail, violet, graphite

    static let cle = "couleurAccent"
    var id: String { rawValue }

    var nom: String {
        switch self {
        case .indigo: return "Indigo"
        case .bleu: return "Bleu"
        case .emeraude: return "Émeraude"
        case .corail: return "Corail"
        case .violet: return "Violet"
        case .graphite: return "Graphite"
        }
    }

    var couleur: Color {
        switch self {
        case .indigo: return Palette.indigo
        case .bleu: return Palette.cobalt
        case .emeraude: return Palette.succes
        case .corail: return Color(uiColor: UIColor { mode in
            mode.userInterfaceStyle == .dark ? UIColor(red: 0.95, green: 0.53, blue: 0.43, alpha: 1)
                                             : UIColor(red: 0.82, green: 0.34, blue: 0.25, alpha: 1)
        })
        case .violet: return Palette.mentor
        case .graphite: return Color(uiColor: UIColor { mode in
            mode.userInterfaceStyle == .dark ? UIColor(red: 0.63, green: 0.67, blue: 0.74, alpha: 1)
                                             : UIColor(red: 0.34, green: 0.38, blue: 0.46, alpha: 1)
        })
        }
    }
}

/// Échelle typographique cohérente pour toute l'app (hiérarchie optique nette, chiffres alignés).
enum Typo {
    static let titreEcran: Font = .largeTitle.weight(.semibold)
    static let titreSection: Font = .title3.weight(.semibold)
    static let titreCarte: Font = .headline.weight(.semibold)
    static let sousTitre: Font = .subheadline
    static let corps: Font = .body
    static let meta: Font = .footnote.weight(.medium)
    static let etiquette: Font = .caption.weight(.semibold)
    static let chiffreHero: Font = .system(size: 46, weight: .semibold).monospacedDigit()
    static let chiffre: Font = .title3.weight(.semibold).monospacedDigit()
}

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

/// Palette sémantique unifiée de Scolar, équilibrée en mode clair et mode sombre.
enum Palette {
    /// Indigo signature de Scolar.
    static let indigo = Color(uiColor: UIColor { mode in
        mode.userInterfaceStyle == .dark ? UIColor(red: 0.49, green: 0.55, blue: 1.00, alpha: 1)
                                         : UIColor(red: 0.27, green: 0.33, blue: 0.84, alpha: 1)
    })

    /// Iris-violet subtil réservé à Mentor (harmonisé avec l'indigo Scolar).
    static let mentor = Color(uiColor: UIColor { mode in
        mode.userInterfaceStyle == .dark ? UIColor(red: 0.64, green: 0.58, blue: 1.00, alpha: 1)
                                         : UIColor(red: 0.39, green: 0.33, blue: 0.82, alpha: 1)
    })

    /// Fond plein pour les bulles utilisateur et le bouton d'envoi de Mentor (contraste blanc AA+).
    static let bulleMentor = Color(uiColor: UIColor { mode in
        mode.userInterfaceStyle == .dark ? UIColor(red: 0.38, green: 0.32, blue: 0.82, alpha: 1)
                                         : UIColor(red: 0.36, green: 0.30, blue: 0.80, alpha: 1)
    })

    /// Bleu cobalt secondaire (informations, retards, dégradé IA).
    static let cobalt = Color(uiColor: UIColor { mode in
        mode.userInterfaceStyle == .dark ? UIColor(red: 0.38, green: 0.62, blue: 1.00, alpha: 1)
                                         : UIColor(red: 0.14, green: 0.40, blue: 0.80, alpha: 1)
    })

    /// Vert sauge/émeraude (objectifs atteints, devoirs terminés, tendances positives).
    static let succes = Color(uiColor: UIColor { mode in
        mode.userInterfaceStyle == .dark ? UIColor(red: 0.28, green: 0.78, blue: 0.54, alpha: 1)
                                         : UIColor(red: 0.12, green: 0.54, blue: 0.36, alpha: 1)
    })

    /// Ambre doux (alertes modérées, baisses, éléments à justifier).
    static let alerte = Color(uiColor: UIColor { mode in
        mode.userInterfaceStyle == .dark ? UIColor(red: 0.94, green: 0.67, blue: 0.31, alpha: 1)
                                         : UIColor(red: 0.72, green: 0.42, blue: 0.08, alpha: 1)
    })

    /// Carmin net (cours annulés, urgences J-1, erreurs).
    static let danger = Color(uiColor: UIColor { mode in
        mode.userInterfaceStyle == .dark ? UIColor(red: 0.95, green: 0.42, blue: 0.42, alpha: 1)
                                         : UIColor(red: 0.78, green: 0.22, blue: 0.22, alpha: 1)
    })
}

extension Color {
    /// Accent de Mentor (iris-violet harmonisé avec la palette Scolar).
    static let mentor = Palette.mentor
    /// Alias historique conservé pour compatibilité interne.
    static let claude = Palette.mentor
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

    /// Texte de lecture confortable avec interlignage aéré.
    func lectureAeree() -> some View {
        self.font(Typo.corps).lineSpacing(3.5)
    }

    /// Étiquette de catégorie discrète avec léger crénage.
    func etiquetteMeta() -> some View {
        self.font(Typo.meta).tracking(0.25)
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
