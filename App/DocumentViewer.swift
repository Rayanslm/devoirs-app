import PDFKit
import QuickLook
import SafariServices
import SwiftUI
import UIKit

/// Ressource (PDF, image, fichier ou lien web) attachée à un devoir par un professeur.
struct RessourceDevoir: Identifiable, Hashable {
    enum Genre: Hashable {
        case pdf
        case image
        case fichier
        case lien
    }

    let id: String
    let titre: String
    let url: URL
    let genre: Genre
    let provenance: String      // "PRONOTE", "Consigne", "Source"

    var icone: String {
        switch genre {
        case .pdf: return "doc.richtext.fill"
        case .image: return "photo.fill"
        case .fichier: return "doc.fill"
        case .lien: return "safari.fill"
        }
    }

    var couleur: Color {
        switch genre {
        case .pdf: return Color(red: 0.85, green: 0.24, blue: 0.24)
        case .image: return Color(red: 0.56, green: 0.30, blue: 0.88)
        case .fichier: return Color(red: 0.90, green: 0.50, blue: 0.12)
        case .lien: return Color.accentColor
        }
    }

    var sousTitre: String {
        let hote = url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
        switch genre {
        case .pdf:
            return hote.isEmpty ? "PDF · Lire dans Scolar" : "PDF · \(hote)"
        case .image:
            return hote.isEmpty ? "Image · Ouvrir dans Scolar" : "Image · \(hote)"
        case .fichier:
            let ext = url.pathExtension.uppercased()
            return ext.isEmpty ? "Fichier · Aperçu intégré" : "\(ext) · Aperçu intégré"
        case .lien:
            return hote.isEmpty ? "Lien · Ouvrir dans Scolar" : "Lien · \(hote)"
        }
    }

    /// Détecte toutes les ressources HTTP(S) uniques d'un devoir (pièces jointes PRONOTE, consigne et sources).
    static func extraire(de devoir: Devoir) -> [RessourceDevoir] {
        var parCle: [String: RessourceDevoir] = [:]
        var ordre: [String] = []

        func enregistrer(_ url: URL, titre: String?, estFichierPronote: Bool, provenance: String) {
            guard let schema = url.scheme?.lowercased(), schema == "http" || schema == "https" else { return }
            let cle = cleCanonique(url)
            let genre = determinerGenre(url: url, nom: titre, estFichierPronote: estFichierPronote)
            let nomPropre = libellePropre(url: url, titre: titre, genre: genre)
            let item = RessourceDevoir(id: cle, titre: nomPropre, url: url, genre: genre, provenance: provenance)

            if let existant = parCle[cle] {
                // On garde l'URL la plus riche (ex. lien Padlet contenant ?pw=...) et un titre explicite
                let nouveauPlusRiche = (url.query?.count ?? 0) > (existant.url.query?.count ?? 0)
                let titreMeilleur = (existant.provenance != "PRONOTE" && provenance == "PRONOTE")
                if nouveauPlusRiche || titreMeilleur {
                    let meilleurURL = nouveauPlusRiche ? url : existant.url
                    let meilleurTitre = titreMeilleur ? nomPropre : existant.titre
                    parCle[cle] = RessourceDevoir(
                        id: cle,
                        titre: meilleurTitre,
                        url: meilleurURL,
                        genre: determinerGenre(url: meilleurURL, nom: meilleurTitre, estFichierPronote: estFichierPronote),
                        provenance: titreMeilleur ? provenance : existant.provenance
                    )
                }
            } else {
                parCle[cle] = item
                ordre.append(cle)
            }
        }

        // 1. Pièces jointes PRONOTE explicites
        for pj in devoir.piecesJointes ?? [] {
            if let u = URL(string: pj.url.trimmingCharacters(in: .whitespacesAndNewlines)) {
                enregistrer(u, titre: pj.nom, estFichierPronote: !pj.estLien, provenance: "PRONOTE")
            }
        }

        // 2. URLs détectées automatiquement dans la consigne
        for u in urlsDansTexte(devoir.consigne) {
            enregistrer(u, titre: nil, estFichierPronote: false, provenance: "Consigne")
        }

        // 3. Sources analysées / trouvées sur Padlet ou le cours
        for s in devoir.sources {
            if let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)) {
                enregistrer(u, titre: nil, estFichierPronote: false, provenance: "Source")
            }
        }

        return ordre.compactMap { parCle[$0] }
    }

    /// Ressource ponctuelle créée depuis un tap sur un lien (MarkdownView, consigne, etc.).
    static func depuisURL(_ url: URL) -> RessourceDevoir {
        let genre = determinerGenre(url: url, nom: nil, estFichierPronote: false)
        return RessourceDevoir(
            id: cleCanonique(url),
            titre: libellePropre(url: url, titre: nil, genre: genre),
            url: url,
            genre: genre,
            provenance: "Lien"
        )
    }

    /// Extrait proprement toutes les URLs HTTP(S) d'un texte grâce à NSDataDetector.
    static func urlsDansTexte(_ texte: String) -> [URL] {
        guard !texte.isEmpty,
              let detecteur = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let plage = NSRange(texte.startIndex..<texte.endIndex, in: texte)
        return detecteur.matches(in: texte, options: [], range: plage).compactMap { match in
            guard let u = match.url, let s = u.scheme?.lowercased(), s == "http" || s == "https" else { return nil }
            return u
        }
    }

    static func cleCanonique(_ url: URL) -> String {
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        c?.query = nil
        c?.fragment = nil
        let brut = c?.string ?? url.absoluteString
        return brut.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
    }

    static func determinerGenre(url: URL, nom: String?, estFichierPronote: Bool) -> Genre {
        let ext = url.pathExtension.lowercased()
        let nomExt = nom.map { URL(fileURLWithPath: $0).pathExtension.lowercased() } ?? ""
        let pathLow = url.path.lowercased()
        let e = ext.isEmpty ? nomExt : ext

        if e == "pdf" || pathLow.contains(".pdf") { return .pdf }
        if ["png", "jpg", "jpeg", "webp", "gif", "heic"].contains(e) { return .image }
        if ["doc", "docx", "ppt", "pptx", "xls", "xlsx", "odt", "ods", "odp", "rtf", "txt", "csv", "zip"].contains(e) {
            return .fichier
        }
        if estFichierPronote && !e.isEmpty { return .fichier }
        return .lien
    }

    private static func libellePropre(url: URL, titre: String?, genre: Genre) -> String {
        if let t = titre?.trimmingCharacters(in: .whitespacesAndNewlines),
           !t.isEmpty, !t.lowercased().hasPrefix("http") {
            return t
        }
        let dernier = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        if genre != .lien && !dernier.isEmpty && dernier != "/" {
            return dernier.replacingOccurrences(of: "_", with: " ")
        }
        let hote = url.host()?.replacingOccurrences(of: "www.", with: "") ?? url.absoluteString
        if hote.contains("padlet") {
            let morceau = url.pathComponents
                .last(where: { $0 != "/" && !$0.isEmpty })?
                .replacingOccurrences(of: "-", with: " ")
                .replacingOccurrences(of: "_", with: " ") ?? "Padlet"
            return morceau.prefix(1).uppercased() + morceau.dropFirst()
        }
        return hote
    }
}

/// Carte compacte et élégante pour ouvrir un PDF, une image, un fichier ou un lien de prof.
struct LigneRessourceDevoir: View {
    let ressource: RessourceDevoir
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: ressource.icone)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(ressource.couleur)
                    .frame(width: 40, height: 40)
                    .background(ressource.couleur.opacity(0.13), in: .rect(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ressource.titre)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text(ressource.sousTitre)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .carte()
            .contentShape(.rect)
        }
        .buttonStyle(StyleBoutonRebond())
    }
}

/// Routeur unique : ouvre chaque ressource directement dans Scolar (PDF, image, QuickLook ou SFSafariViewController).
struct VisionneuseRessourceSheet: View {
    let ressource: RessourceDevoir
    var devoir: Devoir? = nil

    var body: some View {
        switch ressource.genre {
        case .pdf:
            LecteurPDFView(titre: ressource.titre, url: ressource.url, devoir: devoir)
        case .image:
            VisionneuseImageDistantView(titre: ressource.titre, url: ressource.url)
        case .fichier:
            ChargeurFichierQuickLookView(titre: ressource.titre, url: ressource.url)
        case .lien:
            NavigateurScolarView(url: ressource.url)
                .ignoresSafeArea()
        }
    }
}

// MARK: - Navigateur intégré (SFSafariViewController)

struct NavigateurScolarView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        config.barCollapsingEnabled = true
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.dismissButtonStyle = .done
        return vc
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

// MARK: - Lecteur PDF natif intégré (PDFKit)

struct LecteurPDFView: View {
    @Environment(\.dismiss) private var dismiss
    let titre: String
    let url: URL
    var devoir: Devoir? = nil

    @State private var etat: EtatChargement = .chargement
    @State private var pageActuelle = 1
    @State private var totalPages = 0
    @State private var safariFallback = false
    @State private var mentorOuvert = false
    @State private var texteExtraitPDF = ""
    @State private var alerteScan = false

    private enum EtatChargement {
        case chargement
        case pdf(PDFDocument, URL)
        case autreFichier(URL)
        case estWeb
        case erreur(String)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch etat {
                case .chargement:
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.large)
                        Text("Ouverture du PDF…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))

                case .pdf(let doc, let fichierLocal):
                    ZStack(alignment: .bottom) {
                        PDFKitRepresentable(
                            document: doc,
                            onPageChange: { courante, total in
                                pageActuelle = courante
                                totalPages = total
                            }
                        )
                        .ignoresSafeArea(edges: .bottom)

                        if totalPages > 0 {
                            HStack(spacing: 12) {
                                Text("Page \(pageActuelle) / \(totalPages)")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.primary)
                                Button {
                                    ouvrirMentorAvecPDF(doc)
                                } label: {
                                    Label("Demander à Mentor", systemImage: "sparkles")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.claude)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .glassEffect(.regular, in: .capsule)
                            .padding(.bottom, 16)
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            ShareLink(item: fichierLocal) {
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                    }

                case .autreFichier(let fichierLocal):
                    VisionneuseQuickLook(url: fichierLocal)
                        .ignoresSafeArea(edges: .bottom)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                ShareLink(item: fichierLocal) {
                                    Image(systemName: "square.and.arrow.up")
                                }
                            }
                        }

                case .estWeb:
                    NavigateurScolarView(url: url)
                        .ignoresSafeArea()
                        .toolbar(.hidden, for: .navigationBar)

                case .erreur(let message):
                    VStack(spacing: 16) {
                        ContentUnavailableView(
                            "Impossible d'ouvrir ce PDF",
                            systemImage: "doc.badge.exclamationmark",
                            description: Text(message)
                        )
                        Button {
                            safariFallback = true
                        } label: {
                            Label("Ouvrir dans le navigateur intégré", systemImage: "safari")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(20)
                    .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle(titre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
            .sheet(isPresented: $safariFallback) {
                NavigateurScolarView(url: url)
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $mentorOuvert) {
                ClaudePDFSheet(
                    titrePDF: titre,
                    textePDF: texteExtraitPDF,
                    devoir: devoir
                )
            }
            .alert("PDF non lisible en texte", isPresented: $alerteScan) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Ce PDF semble être une image scannée sans texte sélectionnable. Tu peux faire une capture d'écran et l'envoyer en photo à Mentor.")
            }
            .task { await chargerDocument() }
        }
    }

    private func chargerDocument() async {
        // Fichier déjà local
        if url.isFileURL {
            if let doc = PDFDocument(url: url) {
                totalPages = doc.pageCount
                pageActuelle = 1
                etat = .pdf(doc, url)
            } else {
                etat = .autreFichier(url)
            }
            return
        }

        do {
            let local = try await TelechargeurDocument.telecharger(url: url, nomSuggerer: titre)
            if let doc = PDFDocument(url: local.url) {
                totalPages = doc.pageCount
                pageActuelle = 1
                etat = .pdf(doc, local.url)
            } else if local.estHTML {
                etat = .estWeb
            } else {
                etat = .autreFichier(local.url)
            }
        } catch {
            etat = .erreur("Vérifie ta connexion ou ouvre le lien dans le navigateur intégré (certains sites demandent une connexion).")
        }
    }

    private func ouvrirMentorAvecPDF(_ doc: PDFDocument) {
        var pages: [String] = []
        let limite = min(doc.pageCount, 12)
        for i in 0..<limite {
            if let t = doc.page(at: i)?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                pages.append("--- Page \(i + 1) ---\n\(t)")
            }
        }
        let brut = pages.joined(separator: "\n\n")
        guard !brut.isEmpty else {
            alerteScan = true
            return
        }
        texteExtraitPDF = brut.count > 14_000 ? String(brut.prefix(14_000)) + "\n\n[Suite tronquée]" : brut
        mentorOuvert = true
    }
}

private struct PDFKitRepresentable: UIViewRepresentable {
    let document: PDFDocument
    let onPageChange: (Int, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPageChange: onPageChange) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = UIColor.secondarySystemBackground
        context.coordinator.attacher(view)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document !== document {
            uiView.document = document
        }
    }

    final class Coordinator: NSObject {
        private let onPageChange: (Int, Int) -> Void
        private var observer: NSObjectProtocol?

        init(onPageChange: @escaping (Int, Int) -> Void) {
            self.onPageChange = onPageChange
        }

        func attacher(_ view: PDFView) {
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: view,
                queue: .main
            ) { [weak view, onPageChange] _ in
                guard let view, let doc = view.document, let page = view.currentPage else { return }
                let idx = doc.index(for: page)
                onPageChange(idx + 1, doc.pageCount)
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}

// MARK: - Téléchargeur local sécurisé (cache temporaire)

private enum TelechargeurDocument {
    struct Resultat {
        let url: URL
        let estHTML: Bool
    }

    static func telecharger(url: URL, nomSuggerer: String) async throws -> Resultat {
        let (data, response) = try await URLSession.shared.data(from: url)
        let http = response as? HTTPURLResponse
        let contentType = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let estPDF = contentType.contains("application/pdf") || data.prefix(4) == Data("%PDF".utf8)
        let estHTML = contentType.contains("text/html") && !estPDF

        let dossier = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "scolar-docs", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)

        let extOrig = url.pathExtension
        let ext = estPDF ? "pdf" : (extOrig.isEmpty ? "bin" : extOrig)
        let baseNettoyee = nomSuggerer
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let nomBase = baseNettoyee.isEmpty ? "document" : String(baseNettoyee.prefix(50))
        let nomFichier = nomBase.lowercased().hasSuffix(".\(ext.lowercased())") ? nomBase : "\(nomBase).\(ext)"
        let destination = dossier.appending(path: nomFichier)
        try data.write(to: destination, options: .atomic)
        return Resultat(url: destination, estHTML: estHTML)
    }
}

// MARK: - Fallback QuickLook (docx, pptx, xlsx, odt…)

struct ChargeurFichierQuickLookView: View {
    @Environment(\.dismiss) private var dismiss
    let titre: String
    let url: URL

    @State private var fichierLocal: URL?
    @State private var erreur = false
    @State private var safariFallback = false

    var body: some View {
        NavigationStack {
            Group {
                if let fichierLocal {
                    VisionneuseQuickLook(url: fichierLocal)
                        .ignoresSafeArea(edges: .bottom)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                ShareLink(item: fichierLocal) {
                                    Image(systemName: "square.and.arrow.up")
                                }
                            }
                        }
                } else if erreur {
                    VStack(spacing: 16) {
                        ContentUnavailableView(
                            "Aperçu indisponible",
                            systemImage: "doc.badge.exclamationmark",
                            description: Text("Impossible de télécharger ce fichier.")
                        )
                        Button("Ouvrir dans le navigateur intégré") {
                            safariFallback = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(20)
                } else {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text("Téléchargement du fichier…").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(titre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
            .sheet(isPresented: $safariFallback) {
                NavigateurScolarView(url: url).ignoresSafeArea()
            }
            .task {
                if url.isFileURL {
                    fichierLocal = url
                    return
                }
                do {
                    let res = try await TelechargeurDocument.telecharger(url: url, nomSuggerer: titre)
                    if res.estHTML {
                        safariFallback = true
                    } else {
                        fichierLocal = res.url
                    }
                } catch {
                    erreur = true
                }
            }
        }
    }
}

struct VisionneuseQuickLook: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let vc = QLPreviewController()
        vc.dataSource = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        context.coordinator.url = url
        uiViewController.reloadData()
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

// MARK: - Visionneuse image distante (zoomable + partage)

struct VisionneuseImageDistantView: View {
    @Environment(\.dismiss) private var dismiss
    let titre: String
    let url: URL

    @State private var image: UIImage?
    @State private var erreur = false

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    PhotoZoomView(image: image)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                ShareLink(item: Image(uiImage: image), preview: SharePreview(titre, image: Image(uiImage: image))) {
                                    Image(systemName: "square.and.arrow.up")
                                }
                            }
                        }
                } else if erreur {
                    ContentUnavailableView(
                        "Image inaccessible",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text("Impossible de charger cette image pour le moment.")
                    )
                } else {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        ProgressView().tint(.white).controlSize(.large)
                    }
                }
            }
            .navigationTitle(titre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
            .task {
                do {
                    let (data, _) = try await URLSession.shared.data(from: url)
                    if let img = UIImage(data: data) {
                        image = img
                    } else {
                        erreur = true
                    }
                } catch {
                    erreur = true
                }
            }
        }
    }
}

// MARK: - Mentor contextualisé avec le texte d'un PDF de professeur

struct ClaudePDFSheet: View {
    @Environment(DevoirsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let titrePDF: String
    let textePDF: String
    let devoir: Devoir?

    private var cleConversation: String {
        let propre = titrePDF.lowercased().filter { $0.isLetter || $0.isNumber }
        let suffixe = propre.isEmpty ? "doc" : String(propre.prefix(40))
        return "pdf-\(suffixe)"
    }

    var body: some View {
        NavigationStack {
            ConversationClaude(
                cle: cleConversation,
                suggestions: [
                    "Résume ce document",
                    "Explique-moi les points clés",
                    "Aide-moi sur les exercices",
                    "Interroge-moi dessus"
                ],
                contexte: {
                    var parties = [
                        "Date du jour : \(Format.jourComplet(.now))",
                        "Document PDF du professeur : \(titrePDF)",
                    ]
                    if let devoir {
                        parties.append(ContexteClaude.devoir(devoir, store: store))
                    }
                    parties.append("Contenu extrait du PDF :\n\(textePDF)")
                    return parties.joined(separator: "\n\n")
                }
            )
            .navigationTitle(titrePDF)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}
