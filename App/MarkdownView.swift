import SwiftUI

/// Affichage natif du brouillon (Markdown produit par Claude) : titres, paragraphes, listes,
/// cases à cocher, citations, tableaux et encadrés 💡 ✏️ ⚠️ ✅.
struct MarkdownView: View {
    private let blocs: [Bloc]
    private let cle: String

    /// cle : devoir auquel rattacher les cases cochées.
    init(_ texte: String, cle: String) {
        blocs = Bloc.analyser(texte)
        self.cle = cle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(blocs.indices, id: \.self) { i in
                BlocView(bloc: blocs[i], cle: cle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ElementListe {
    let marque: String      // « • » ou « 1. »
    let texte: String
    let niveau: Int
    let tache: Bool?        // nil = pas une case à cocher
}

enum Bloc {
    case titre(Int, String)
    case paragraphe(String)
    case liste([ElementListe])
    case citation(String)
    case tableau([[String]])
    case separateur

    static func analyser(_ source: String) -> [Bloc] {
        var blocs: [Bloc] = []
        var paragraphe: [String] = []
        var liste: [ElementListe] = []
        var tableau: [[String]] = []
        var citation: [String] = []

        func viderParagraphe() {
            if !paragraphe.isEmpty { blocs.append(.paragraphe(paragraphe.joined(separator: "\n"))); paragraphe = [] }
        }
        func viderListe() {
            if !liste.isEmpty { blocs.append(.liste(liste)); liste = [] }
        }
        func viderTableau() {
            if !tableau.isEmpty { blocs.append(.tableau(tableau)); tableau = [] }
        }
        func viderCitation() {
            if !citation.isEmpty { blocs.append(.citation(citation.joined(separator: "\n"))); citation = [] }
        }
        func toutVider() { viderParagraphe(); viderListe(); viderTableau(); viderCitation() }

        for brute in source.components(separatedBy: "\n") {
            let ligne = brute.trimmingCharacters(in: .whitespaces)
            let retrait = brute.prefix(while: { $0 == " " || $0 == "\t" }).count

            if ligne.isEmpty { toutVider(); continue }

            if ligne.hasPrefix("#") {
                toutVider()
                let niveau = ligne.prefix(while: { $0 == "#" }).count
                blocs.append(.titre(min(niveau, 3), String(ligne.dropFirst(niveau)).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if ligne.count >= 3, Set(ligne).count == 1, let c = ligne.first, "-*_".contains(c) {
                toutVider(); blocs.append(.separateur); continue
            }
            if ligne.hasPrefix("|") {
                viderParagraphe(); viderListe(); viderCitation()
                var cellules = ligne.split(separator: "|", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                if cellules.first == "" { cellules.removeFirst() }
                if cellules.last == "" { cellules.removeLast() }
                let separation = cellules.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-:".contains($0) } }
                if !separation { tableau.append(cellules) }
                continue
            }
            if ligne.hasPrefix(">") {
                viderParagraphe(); viderListe(); viderTableau()
                citation.append(String(ligne.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            if let element = elementDeListe(ligne, retrait: retrait) {
                viderParagraphe(); viderTableau(); viderCitation()
                liste.append(element)
                continue
            }
            // suite d'un élément de liste (ligne en retrait)
            if retrait >= 2, let dernier = liste.popLast() {
                liste.append(ElementListe(marque: dernier.marque, texte: dernier.texte + "\n" + ligne,
                                          niveau: dernier.niveau, tache: dernier.tache))
                continue
            }
            viderListe(); viderTableau(); viderCitation()
            paragraphe.append(ligne)
        }
        toutVider()
        return blocs
    }

    private static func elementDeListe(_ ligne: String, retrait: Int) -> ElementListe? {
        var marque: String
        var reste: Substring
        if let c = ligne.first, "-*+".contains(c), ligne.dropFirst().first == " " {
            marque = "•"
            reste = ligne.dropFirst(2)
        } else {
            let chiffres = ligne.prefix(while: \.isNumber)
            let apres = ligne.dropFirst(chiffres.count)
            guard !chiffres.isEmpty, chiffres.count <= 3, let p = apres.first, ".)".contains(p),
                  apres.dropFirst().first == " " else { return nil }
            marque = String(chiffres) + "."
            reste = apres.dropFirst(2)
        }
        var tache: Bool?
        if reste.hasPrefix("[ ] ") { tache = false; reste = reste.dropFirst(4) }
        else if reste.hasPrefix("[x] ") || reste.hasPrefix("[X] ") { tache = true; reste = reste.dropFirst(4) }
        if tache != nil { marque = "" }
        return ElementListe(marque: marque, texte: String(reste), niveau: retrait / 2, tache: tache)
    }
}

/// Texte Markdown « en ligne » : gras, italique, liens cliquables.
func enLigne(_ s: String) -> AttributedString {
    (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
        ?? AttributedString(s)
}

struct BlocView: View {
    let bloc: Bloc
    let cle: String

    var body: some View {
        switch bloc {
        case .titre(let niveau, let texte):
            Text(enLigne(texte))
                .font(niveau == 1 ? .title2.bold() : niveau == 2 ? .title3.bold() : .headline)
                .padding(.top, niveau == 1 ? 0 : 6)

        case .paragraphe(let texte):
            if let style = Encadre(texte) {
                Text(enLigne(texte))
                    .font(.callout)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(style.couleur.opacity(0.12), in: .rect(cornerRadius: 14, style: .continuous))
            } else {
                Text(enLigne(texte))
            }

        case .liste(let elements):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(elements.indices, id: \.self) { i in
                    let e = elements[i]
                    Group {
                        if e.tache != nil {
                            EtapeLigne(texte: e.texte, cle: cle)
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(e.marque)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .frame(minWidth: 14, alignment: .trailing)
                                Text(enLigne(e.texte))
                            }
                        }
                    }
                    .padding(.leading, CGFloat(e.niveau) * 18)
                }
            }

        case .citation(let texte):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(.tint).frame(width: 3)
                Text(enLigne(texte)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)

        case .tableau(let lignes):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    ForEach(lignes.indices, id: \.self) { r in
                        GridRow {
                            ForEach(lignes[r].indices, id: \.self) { c in
                                Text(enLigne(lignes[r][c]))
                                    .font(r == 0 ? .subheadline.weight(.semibold) : .subheadline)
                                    .frame(maxWidth: 260, alignment: .leading)
                            }
                        }
                        if r == 0 { Divider() }
                    }
                }
                .padding(12)
            }
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))

        case .separateur:
            Divider().padding(.vertical, 4)
        }
    }
}

/// Paragraphes qui commencent par 💡 ✏️ ⚠️ ✅ : affichés dans un encadré coloré.
struct Encadre {
    let couleur: Color

    init?(_ texte: String) {
        switch texte.unicodeScalars.first?.value ?? 0 {
        case 0x1F4A1: couleur = .blue      // 💡
        case 0x270F: couleur = .orange     // ✏️
        case 0x26A0: couleur = .yellow     // ⚠️
        case 0x2705: couleur = .green      // ✅
        default: return nil
        }
    }
}

extension Devoir {
    /// Cases à cocher du brouillon (ou des conseils), sans répétition.
    var etapes: [String] {
        var vues = Set<String>()
        return Bloc.analyser(brouillonMarkdown ?? "").flatMap { bloc -> [String] in
            guard case .liste(let elements) = bloc else { return [] }
            return elements.filter { $0.tache != nil }.map(\.texte)
        }
        .filter { vues.insert($0).inserted }
    }
}

/// Étape à cocher ; l'état est gardé sur l'iPhone.
struct EtapeLigne: View {
    @Environment(DevoirsStore.self) private var store
    let texte: String
    let cle: String

    var body: some View {
        let cochee = store.estCochee(texte, cle)
        Button { store.basculer(texte, cle) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: cochee ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(cochee ? Color.green : Color.secondary)
                Text(enLigne(texte))
                    .strikethrough(cochee)
                    .foregroundStyle(cochee ? .secondary : .primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: cochee)
        .accessibilityAddTraits(cochee ? .isSelected : [])
    }
}
