import WidgetKit
import SwiftUI

struct DevoirsEntry: TimelineEntry {
    let date: Date
    let devoirs: [Devoir]      // à faire, triés par date
    let horsLigne: Bool

    var totalMinutes: Int { devoirs.compactMap(\.minutes).reduce(0, +) }
}

struct DevoirsProvider: TimelineProvider {
    func placeholder(in context: Context) -> DevoirsEntry {
        DevoirsEntry(date: .now, devoirs: Devoir.exemples, horsLigne: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (DevoirsEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            completion(entree(depuis: DevoirsAPI.enCache(), horsLigne: true))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DevoirsEntry>) -> Void) {
        Task {
            let entry: DevoirsEntry
            if let frais = try? await DevoirsAPI.telecharger() {
                entry = entree(depuis: frais, horsLigne: false)
            } else {
                entry = entree(depuis: DevoirsAPI.enCache(), horsLigne: true)
            }
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(45 * 60))))
        }
    }

    private func entree(depuis reponse: DevoirsResponse?, horsLigne: Bool) -> DevoirsEntry {
        let debutJour = Calendar.current.startOfDay(for: .now)
        let liste = (reponse?.devoirs ?? [])
            .filter { !$0.fait && $0.echeance >= debutJour }
            .sorted { $0.echeance < $1.echeance }
        return DevoirsEntry(date: .now, devoirs: liste, horsLigne: horsLigne)
    }
}

// MARK: - Vues

struct DevoirsWidgetView: View {
    @Environment(\.widgetFamily) private var famille
    let entry: DevoirsEntry

    var body: some View {
        switch famille {
        case .accessoryInline:
            Text("📚 \(entry.devoirs.count) devoir\(entry.devoirs.count > 1 ? "s" : "") · \(Format.duree(entry.totalMinutes))")
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "book.closed.fill").font(.caption)
                Text("\(entry.devoirs.count)").font(.title2.weight(.bold))
            }
            .widgetAccentable()
            .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("📚 \(entry.devoirs.count) · \(Format.duree(entry.totalMinutes))")
                    .font(.headline)
                    .widgetAccentable()
                if let d = entry.devoirs.first {
                    Text(d.titre).font(.caption).lineLimit(1)
                    Text("\(Format.jourCourt(d.echeance)) · \(d.dureeTexte)").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("Rien à faire 🎉").font(.caption)
                }
            }
            .containerBackground(for: .widget) { Color.clear }
        case .systemSmall:
            PetitWidget(entry: entry)
                .containerBackground(for: .widget) { FondWidget() }
        default:
            ListeWidget(entry: entry, limite: famille == .systemLarge ? 6 : 3)
                .containerBackground(for: .widget) { FondWidget() }
        }
    }
}

struct PetitWidget: View {
    let entry: DevoirsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(entry.devoirs.count)").font(.system(size: 34, weight: .bold, design: .rounded))
                Spacer()
                Image(systemName: entry.horsLigne ? "wifi.slash" : "book.closed.fill").foregroundStyle(.secondary)
            }
            Text("≈ \(Format.duree(entry.totalMinutes))").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if let d = entry.devoirs.first {
                Text(d.matiere).font(.caption2.weight(.semibold)).foregroundStyle(d.couleur)
                Text(d.titre).font(.footnote.weight(.semibold)).lineLimit(2)
                Text("\(Format.jourCourt(d.echeance)) · \(d.pastille) \(d.dureeTexte)").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Aucun devoir 🎉").font(.footnote.weight(.semibold))
            }
        }
        .widgetURL(entry.devoirs.first.flatMap { URL(string: "devoirs://devoir/\($0.key)") })
    }
}

struct ListeWidget: View {
    let entry: DevoirsEntry
    let limite: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("📚 Devoirs").font(.headline)
                Spacer()
                Text("\(entry.devoirs.count) · \(Format.duree(entry.totalMinutes))")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            if entry.devoirs.isEmpty {
                Spacer()
                Text("Aucun devoir à venir 🎉").font(.subheadline).frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(entry.devoirs.prefix(limite)) { d in
                    Link(destination: URL(string: "devoirs://devoir/\(d.key)")!) {
                        HStack(spacing: 8) {
                            Image(systemName: d.symbole)
                                .font(.caption)
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(d.couleur.gradient, in: .rect(cornerRadius: 7))
                            VStack(alignment: .leading, spacing: 0) {
                                Text(d.titre).font(.caption.weight(.semibold)).lineLimit(1)
                                Text("\(d.matiere) · \(Format.jourCourt(d.echeance))").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(d.pastille) \(d.dureeTexte)").font(.caption.weight(.bold))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct FondWidget: View {
    var body: some View {
        LinearGradient(colors: [.blue.opacity(0.25), .purple.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Déclaration

struct DevoirsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DevoirsWidget", provider: DevoirsProvider()) { entry in
            DevoirsWidgetView(entry: entry)
        }
        .configurationDisplayName("Devoirs")
        .description("Tes prochains devoirs et le temps de travail estimé.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct DevoirsWidgetBundle: WidgetBundle {
    var body: some Widget {
        DevoirsWidget()
    }
}
