import SwiftUI
import WebKit

struct DevoirDetailView: View {
    let devoir: Devoir
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: devoir.symbole)
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(devoir.couleur.gradient, in: .rect(cornerRadius: 10))
                    VStack(alignment: .leading) {
                        Text(devoir.matiere).font(.headline)
                        Text("Pour \(Format.jour(devoir.echeance).lowercased())")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(devoir.pastille) \(devoir.dureeTexte)")
                        .font(.title3.weight(.bold))
                }
                if !devoir.resume.isEmpty {
                    Text(devoir.resume).font(.callout)
                }
                Text(devoir.etat).font(.footnote.weight(.semibold))
                if devoir.faisable == false, !devoir.raisonNonFaisable.isEmpty {
                    Text(devoir.raisonNonFaisable).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(devoir.couleur.opacity(0.12)), in: .rect(cornerRadius: 26))
            .padding(.horizontal)
            .padding(.bottom, 8)

            HTMLView(html: pageHTML)
                .ignoresSafeArea(edges: .bottom)
        }
        .background(FondDegrade())
        .navigationTitle(devoir.titre)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: devoir.titre + "\n\n" + devoir.resume)
            }
            if let lien = URL(string: devoir.url), !devoir.url.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { openURL(lien) } label: { Label("Ouvrir dans Safari", systemImage: "safari") }
                }
            }
        }
    }

    private var pageHTML: String {
        let consigne = devoir.consigne
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
        let corps = devoir.brouillonHTML.isEmpty
            ? "<p class=\"vide\">Le brouillon n'est pas encore prêt. Il apparaîtra ici après l'analyse.</p>"
            : devoir.brouillonHTML
        let sources = devoir.sources.map { "<a href=\"\($0)\">\(URL(string: $0)?.host() ?? $0)</a>" }.joined(separator: " · ")
        return """
        <!DOCTYPE html><html lang="fr"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        :root { color-scheme: light dark; }
        body { font: -apple-system-body; margin: 0; padding: 6px 20px 60px; background: transparent; line-height: 1.5; -webkit-text-size-adjust: 100%; }
        .bloc { background: rgba(255,255,255,.72); border-radius: 22px; padding: 4px 18px 10px; margin-bottom: 14px; }
        @media (prefers-color-scheme: dark) { .bloc { background: rgba(28,28,30,.72); } }
        h1 { font-size: 1.35em; } h2 { font-size: 1.15em; margin-top: 1.4em; } h3 { font-size: 1.02em; }
        blockquote { border-left: 3px solid #0a84ff; margin: 10px 0; padding: 2px 12px; opacity: .85; }
        table { border-collapse: collapse; width: 100%; font-size: .92em; } td, th { border: 1px solid #8884; padding: 6px; }
        a { color: #0a84ff; word-break: break-word; } .petit { font-size: .85em; opacity: .7; } .vide { opacity: .7; }
        code { font-family: ui-monospace; }
        </style></head><body>
        <div class="bloc"><p class="petit">Consigne PRONOTE</p><p>\(consigne)</p></div>
        <div class="bloc">\(corps)</div>
        \(sources.isEmpty ? "" : "<p class=\"petit\">Sources : \(sources)</p>")
        <p class="petit">Brouillon préparé par Claude : relis-le, comprends-le et refais-le avec tes mots.</p>
        </body></html>
        """
    }
}

/// Affiche le brouillon (HTML généré par le mini-PC) ; les liens s'ouvrent dans Safari.
struct HTMLView: UIViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let vue = WKWebView()
        vue.isOpaque = false
        vue.backgroundColor = .clear
        vue.scrollView.backgroundColor = .clear
        vue.navigationDelegate = context.coordinator
        return vue
    }

    func updateUIView(_ vue: WKWebView, context: Context) {
        guard context.coordinator.dernierHTML != html else { return }
        context.coordinator.dernierHTML = html
        vue.loadHTMLString(html, baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var dernierHTML = ""

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }
    }
}
