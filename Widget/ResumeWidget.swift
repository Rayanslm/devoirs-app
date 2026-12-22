import WidgetKit
import SwiftUI

// MARK: - 4. Widget Résumé du jour (Tableau de bord)

struct ResumeJourEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let aPronote: Bool
}

struct ResumeJourProvider: TimelineProvider {
    func placeholder(in context: Context) -> ResumeJourEntry {
        ResumeJourEntry(date: .now, snapshot: .exemple, aPronote: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (ResumeJourEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            completion(construire(a: .now, depuis: WidgetStore.lire(), devoirsFallback: DevoirsAPI.enCache()?.devoirs))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ResumeJourEntry>) -> Void) {
        Task {
            let frais = try? await DevoirsAPI.telecharger()
            if let frais { WidgetStore.enregistrerDevoirs(frais.devoirs) }
            let snap = WidgetStore.lire()
            let entry = construire(a: .now, depuis: snap, devoirsFallback: frais?.devoirs ?? DevoirsAPI.enCache()?.devoirs)
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
        }
    }

    private func construire(a date: Date, depuis snap: WidgetSnapshot?, devoirsFallback: [Devoir]?) -> ResumeJourEntry {
        var s = snap ?? WidgetSnapshot(
            misAJour: date, periode: "", moyenneGenerale: nil, moyenneClasse: nil,
            notes: [], cours: [], devoirs: devoirsFallback ?? [], absencesNonJustifiees: 0
        )
        if s.devoirs.isEmpty, let fallback = devoirsFallback { s.devoirs = fallback }
        let aPronote = s.moyenneGenerale != nil || !s.cours.isEmpty || !s.notes.isEmpty
        return ResumeJourEntry(date: date, snapshot: s, aPronote: aPronote)
    }
}

struct ResumeJourWidgetView: View {
    @Environment(\.widgetFamily) private var famille
    let entry: ResumeJourEntry

    private var aFaire: [Devoir] { entry.snapshot.aFaire }
    private var totalMinutes: Int { aFaire.compactMap(\.minutes).reduce(0, +) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // En-tête Scolar
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(WidgetFormat.jourComplet(entry.date))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Scolar")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                }
                Spacer()
                if let m = entry.snapshot.moyenneGenerale {
                    Link(destination: URL(string: "devoirs://onglet/notes")!) {
                        Text("\(WidgetFormat.moyenne(m))/20")
                            .font(.caption.bold())
                            .foregroundStyle(Matiere.teinte(0x1D2B7A))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.92), in: .capsule)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                LinearGradient(colors: [Matiere.teinte(0x1D2B7A), Matiere.teinte(0x3B3FC0), Matiere.teinte(0x6A4BD8)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: 14, style: .continuous)
            )

            // 2 colonnes : Prochain cours + Devoirs prioritaires
            HStack(alignment: .top, spacing: 10) {
                Link(destination: URL(string: "devoirs://onglet/cours")!) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Cours", systemImage: "calendar")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.indigo)
                        if let c = entry.snapshot.prochainCours(a: entry.date) {
                            Text(c.matiere).font(.footnote.weight(.bold)).foregroundStyle(.primary).lineLimit(1)
                            Text("\(WidgetFormat.heure(c.debut)) – \(WidgetFormat.heure(c.fin))")
                                .font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                            if !c.salle.isEmpty {
                                Text(c.salle).font(.caption2.weight(.bold)).foregroundStyle(Matiere.couleur(c.code)).lineLimit(1)
                            }
                        } else {
                            Text(entry.aPronote ? "Journée finie" : "Synchroniser")
                                .font(.footnote.weight(.bold)).foregroundStyle(.primary)
                            Text(entry.aPronote ? "Aucun cours" : "Ouvre l'app")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12, style: .continuous))
                }

                Link(destination: aFaire.first.flatMap { URL(string: "devoirs://devoir/\($0.key)") } ?? URL(string: "devoirs://onglet/devoirs")!) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Devoirs", systemImage: "checklist")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                        if let d = aFaire.first {
                            Text(d.titre).font(.footnote.weight(.bold)).foregroundStyle(.primary).lineLimit(1)
                            Text("\(aFaire.count) à faire · \(Format.duree(totalMinutes))")
                                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                            Text("\(d.matiere) · \(d.texteJoursRestants)")
                                .font(.caption2.weight(.bold)).foregroundStyle(d.joursRestants <= 1 ? .red : d.couleurMatiere).lineLimit(1)
                        } else {
                            Text("Tout est fait 🎉").font(.footnote.weight(.bold)).foregroundStyle(.green)
                            Text("Aucun devoir").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12, style: .continuous))
                }
            }

            if famille == .systemLarge {
                // Dernières notes + accès rapide Mentor
                if !entry.snapshot.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Dernières notes").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach(entry.snapshot.notes.prefix(3)) { n in
                                Link(destination: URL(string: "devoirs://onglet/notes")!) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(Matiere.emoji(n.code)) \(n.matiere)")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(n.note.map { "\(WidgetFormat.note($0))/\(WidgetFormat.note(n.sur))" } ?? n.mention)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(Matiere.couleur(n.code))
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(Matiere.couleur(n.code).opacity(0.11), in: .rect(cornerRadius: 11, style: .continuous))
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                Link(destination: URL(string: "devoirs://onglet/mentor")!) {
                    HStack {
                        Image(systemName: "sparkles").foregroundStyle(.orange)
                        Text("Poser une question à Mentor")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12, style: .continuous))
                }
            }
        }
        
        .containerBackground(for: .widget) { Color(.systemBackground) }
        .widgetURL(URL(string: "devoirs://onglet/accueil"))
    }
}

struct ResumeJourWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ResumeJourWidget", provider: ResumeJourProvider()) { entry in
            ResumeJourWidgetView(entry: entry)
        }
        .configurationDisplayName("Résumé du jour")
        .description("Tableau de bord complet : prochain cours, devoirs prioritaires, moyenne et Mentor.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
