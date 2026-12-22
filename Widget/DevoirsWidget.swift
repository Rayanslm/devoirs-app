import WidgetKit
import SwiftUI

// MARK: - 1. Widget Devoirs

struct DevoirsEntry: TimelineEntry {
    let date: Date
    let devoirs: [Devoir]      // à faire, triés par date
    let horsLigne: Bool

    var totalMinutes: Int { devoirs.compactMap(\.minutes).reduce(0, +) }
    var nbPrepares: Int { devoirs.filter(\.prepare).count }
}

struct DevoirsProvider: TimelineProvider {
    func placeholder(in context: Context) -> DevoirsEntry {
        DevoirsEntry(date: .now, devoirs: Devoir.exemples, horsLigne: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (DevoirsEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else if let snap = WidgetStore.lire(), !snap.devoirs.isEmpty {
            completion(DevoirsEntry(date: .now, devoirs: snap.aFaire, horsLigne: false))
        } else {
            completion(entree(depuis: DevoirsAPI.enCache(), horsLigne: true))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DevoirsEntry>) -> Void) {
        Task {
            let entry: DevoirsEntry
            if let frais = try? await DevoirsAPI.telecharger() {
                WidgetStore.enregistrerDevoirs(frais.devoirs)
                entry = entree(depuis: frais, horsLigne: false)
            } else if let snap = WidgetStore.lire(), !snap.devoirs.isEmpty {
                entry = DevoirsEntry(date: .now, devoirs: snap.aFaire, horsLigne: true)
            } else {
                entry = entree(depuis: DevoirsAPI.enCache(), horsLigne: true)
            }
            let minuit = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
            completion(Timeline(entries: [entry], policy: .after(min(.now.addingTimeInterval(45 * 60), minuit))))
        }
    }

    private func entree(depuis reponse: DevoirsResponse?, horsLigne: Bool) -> DevoirsEntry {
        let debutJour = Calendar.current.startOfDay(for: .now)
        let liste = (reponse?.devoirs ?? [])
            .filter { !$0.fait && $0.echeance >= debutJour }
            .sorted { ($0.echeance, -($0.minutes ?? 0)) < ($1.echeance, -($1.minutes ?? 0)) }
        return DevoirsEntry(date: .now, devoirs: liste, horsLigne: horsLigne)
    }
}

struct DevoirsWidgetView: View {
    @Environment(\.widgetFamily) private var famille
    let entry: DevoirsEntry

    var body: some View {
        switch famille {
        case .accessoryInline:
            if let d = entry.devoirs.first {
                Label("\(d.matiere) \(d.texteJoursRestants.lowercased()) · \(d.dureeTexte)", systemImage: "checklist")
            } else {
                Label("Aucun devoir", systemImage: "checkmark.circle")
            }
        case .accessoryCircular:
            Gauge(value: Double(entry.nbPrepares), in: 0...Double(max(entry.devoirs.count, 1))) {
                Image(systemName: "checklist")
            } currentValueLabel: {
                Text("\(entry.devoirs.count)")
                    .font(.system(.body, design: .rounded, weight: .bold))
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                if let d = entry.devoirs.first {
                    Label("\(d.matiere) · \(d.texteJoursRestants)", systemImage: d.statut.symbole)
                        .font(.caption.weight(.semibold))
                        .widgetAccentable()
                        .lineLimit(1)
                    Text(d.titre).font(.headline).lineLimit(1)
                    Text("\(d.dureeTexte) · \(entry.devoirs.count) à faire").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Label("Devoirs", systemImage: "checkmark.seal.fill").font(.headline).widgetAccentable()
                    Text("Rien à faire 🎉").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
        case .systemSmall:
            PetitDevoirsWidget(entry: entry)
                
                .containerBackground(for: .widget) {
                    fondDevoirs(couleur: entry.devoirs.first?.couleurMatiere ?? .indigo)
                }
        case .systemLarge:
            ListeDevoirsWidget(entry: entry, limite: 5, detaille: true)
                
                .containerBackground(for: .widget) {
                    fondDevoirs(couleur: entry.devoirs.first?.couleurMatiere ?? .indigo)
                }
        default:
            ListeDevoirsWidget(entry: entry, limite: 3, detaille: false)
                
                .containerBackground(for: .widget) {
                    fondDevoirs(couleur: entry.devoirs.first?.couleurMatiere ?? .indigo)
                }
        }
    }

    private func fondDevoirs(couleur: Color) -> some View {
        ZStack(alignment: .topLeading) {
            Color(.systemBackground)
            LinearGradient(colors: [couleur.opacity(0.14), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

struct PetitDevoirsWidget: View {
    let entry: DevoirsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let d = entry.devoirs.first {
                HStack(spacing: 6) {
                    Text(Matiere.emoji(d.matierePronote))
                        .font(.callout)
                        .frame(width: 28, height: 28)
                        .background(d.couleurMatiere.opacity(0.18), in: .rect(cornerRadius: 9, style: .continuous))
                    Spacer(minLength: 4)
                    Text(d.texteJoursRestants)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(d.joursRestants <= 1 ? .white : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(d.joursRestants <= 1 ? Color.red : Color.secondary.opacity(0.14), in: .capsule)
                }
                Text(d.matiere)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(d.couleurMatiere)
                    .lineLimit(1)
                Text(d.titre)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(3)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Label(d.dureeTexte, systemImage: "clock.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if d.prepare {
                        Image(systemName: "sparkles")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.blue)
                    }
                    if entry.devoirs.count > 1 {
                        Text("+\(entry.devoirs.count - 1)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(d.couleurMatiere, in: .capsule)
                    }
                }
            } else {
                Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(.green)
                Spacer()
                Text("Tout est fait !").font(.headline.weight(.bold))
                Text("Aucun devoir à venir").font(.caption).foregroundStyle(.secondary)
            }
        }
        .widgetURL(entry.devoirs.first.flatMap { URL(string: "devoirs://devoir/\($0.key)") } ?? URL(string: "devoirs://onglet/devoirs"))
    }
}

struct ListeDevoirsWidget: View {
    let entry: DevoirsEntry
    let limite: Int
    let detaille: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: detaille ? 11 : 8) {
            HStack(alignment: .center) {
                Label("Devoirs", systemImage: "checklist")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if !entry.devoirs.isEmpty {
                    Text("\(entry.devoirs.count) · \(Format.duree(entry.totalMinutes))")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12), in: .capsule)
                }
            }
            if entry.devoirs.isEmpty {
                Spacer()
                VStack(spacing: 4) {
                    Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(.green)
                    Text("Aucun devoir à venir").font(.subheadline.weight(.bold))
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(entry.devoirs.prefix(limite)) { d in
                    Link(destination: URL(string: "devoirs://devoir/\(d.key)")!) {
                        LigneDevoirWidget(devoir: d, detaille: detaille)
                    }
                }
                Spacer(minLength: 0)
                if entry.horsLigne {
                    Label("Dernière version connue", systemImage: "wifi.slash")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .widgetURL(URL(string: "devoirs://onglet/devoirs"))
    }
}

struct LigneDevoirWidget: View {
    let devoir: Devoir
    let detaille: Bool

    var body: some View {
        HStack(alignment: detaille ? .top : .center, spacing: 9) {
            Text(Matiere.emoji(devoir.matierePronote))
                .font(.caption)
                .frame(width: 28, height: 28)
                .background(devoir.couleurMatiere.opacity(0.16), in: .rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(devoir.titre).font(.footnote.weight(.bold)).foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(devoir.texteJoursRestants)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(devoir.joursRestants <= 1 ? .red : .secondary)
                }
                HStack(spacing: 5) {
                    Text(devoir.matiere).foregroundStyle(devoir.couleurMatiere).fontWeight(.semibold)
                    Text("·").foregroundStyle(.tertiary)
                    Text(devoir.dureeTexte).foregroundStyle(.secondary)
                    if devoir.prepare {
                        Text("·").foregroundStyle(.tertiary)
                        Label("Prêt", systemImage: "sparkles").foregroundStyle(.blue)
                    }
                }
                .font(.caption2)
                .lineLimit(1)
                if detaille, !devoir.resume.isEmpty {
                    Text(devoir.resume)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }
}

struct DevoirsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DevoirsWidget", provider: DevoirsProvider()) { entry in
            DevoirsWidgetView(entry: entry)
        }
        .configurationDisplayName("Devoirs")
        .description("Tes prochains devoirs : temps estimé, jours restants et brouillons prêts.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}
