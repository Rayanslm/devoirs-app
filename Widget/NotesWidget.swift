import WidgetKit
import SwiftUI

// MARK: - 3. Widget Moyenne & Notes

struct NotesEntry: TimelineEntry {
    let date: Date
    let periode: String
    let moyenneGenerale: Double?
    let moyenneClasse: Double?
    let notes: [WidgetNote]
    let synchronise: Bool
}

struct NotesProvider: TimelineProvider {
    func placeholder(in context: Context) -> NotesEntry {
        let ex = WidgetSnapshot.exemple
        return NotesEntry(date: .now, periode: ex.periode, moyenneGenerale: ex.moyenneGenerale,
                          moyenneClasse: ex.moyenneClasse, notes: ex.notes, synchronise: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (NotesEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            completion(construire(depuis: WidgetStore.lire()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NotesEntry>) -> Void) {
        let entry = construire(depuis: WidgetStore.lire())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(60 * 60))))
    }

    private func construire(depuis snap: WidgetSnapshot?) -> NotesEntry {
        guard let snap, snap.moyenneGenerale != nil || !snap.notes.isEmpty else {
            return NotesEntry(date: .now, periode: "", moyenneGenerale: nil, moyenneClasse: nil, notes: [], synchronise: false)
        }
        return NotesEntry(date: .now, periode: snap.periode, moyenneGenerale: snap.moyenneGenerale,
                          moyenneClasse: snap.moyenneClasse, notes: snap.notes, synchronise: true)
    }
}

struct NotesWidgetView: View {
    @Environment(\.widgetFamily) private var famille
    let entry: NotesEntry

    private var teinte: Color { Matiere.couleur("SC.PHYS.& PHYS.APPLI") }

    var body: some View {
        switch famille {
        case .accessoryInline:
            if let m = entry.moyenneGenerale {
                Label("Moyenne : \(WidgetFormat.moyenne(m))/20", systemImage: "chart.bar.fill")
            } else {
                Label("Scolar · Notes", systemImage: "chart.bar.fill")
            }
        case .accessoryCircular:
            Gauge(value: entry.moyenneGenerale ?? 0, in: 0...20) {
                Image(systemName: "chart.bar.fill")
            } currentValueLabel: {
                Text(entry.moyenneGenerale.map { WidgetFormat.note(($0 * 10).rounded() / 10) } ?? "–")
                    .font(.system(.caption, design: .rounded, weight: .bold))
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Moyenne \(WidgetFormat.moyenne(entry.moyenneGenerale))/20", systemImage: "chart.bar.fill")
                    .font(.headline)
                    .widgetAccentable()
                    .lineLimit(1)
                if let derniere = entry.notes.first {
                    let score = derniere.note.map { "\(WidgetFormat.note($0))/\(WidgetFormat.note(derniere.sur))" } ?? derniere.mention
                    Text("\(derniere.matiere) : \(score)")
                        .font(.caption)
                        .lineLimit(1)
                } else {
                    Text(entry.synchronise ? "Aucune note récente" : "Ouvre Scolar")
                        .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
        case .systemSmall:
            PetitNotesWidget(entry: entry, teinte: teinte)
                
                .containerBackground(for: .widget) {
                    ZStack {
                        Color(.systemBackground)
                        LinearGradient(colors: [teinte.opacity(0.16), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
        default:
            MoyenNotesWidget(entry: entry, teinte: teinte)
                
                .containerBackground(for: .widget) {
                    ZStack {
                        Color(.systemBackground)
                        LinearGradient(colors: [teinte.opacity(0.14), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
        }
    }
}

struct PetitNotesWidget: View {
    let entry: NotesEntry
    let teinte: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Moyenne", systemImage: "chart.bar.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(teinte)
                Spacer()
            }
            if let m = entry.moyenneGenerale {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(WidgetFormat.moyenne(m))
                        .font(.system(size: 32, weight: .black, design: .rounded))
                        .foregroundStyle(teinte)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                    Text("/20")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                if let c = entry.moyenneClasse {
                    let diff = m - c
                    Text("\(WidgetFormat.ecart(diff)) vs classe")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(diff >= 0 ? .green : .orange)
                }
                Spacer(minLength: 0)
                if let n = entry.notes.first {
                    HStack(spacing: 4) {
                        Text(Matiere.emoji(n.code)).font(.caption2)
                        Text(n.matiere).font(.caption2.weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(n.note.map { "\(WidgetFormat.note($0))/\(WidgetFormat.note(n.sur))" } ?? n.mention)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Matiere.couleur(n.code))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.1), in: .rect(cornerRadius: 8, style: .continuous))
                }
            } else {
                Spacer()
                Text("Notes").font(.headline.weight(.bold))
                Text("Ouvre Scolar pour synchroniser").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .widgetURL(URL(string: "devoirs://onglet/notes"))
    }
}

struct MoyenNotesWidget: View {
    let entry: NotesEntry
    let teinte: Color

    var body: some View {
        if entry.moyenneGenerale == nil && entry.notes.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "chart.bar.fill").font(.title).foregroundStyle(teinte)
                Text("Moyenne & Notes").font(.headline.weight(.bold))
                Text("Ouvre Scolar pour synchroniser tes notes").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetURL(URL(string: "devoirs://onglet/notes"))
        } else {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.periode.isEmpty ? "Moyenne" : entry.periode)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(WidgetFormat.moyenne(entry.moyenneGenerale))
                            .font(.system(size: 34, weight: .black, design: .rounded))
                            .foregroundStyle(teinte)
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                        Text("/20").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                    if let m = entry.moyenneGenerale, let c = entry.moyenneClasse {
                        let diff = m - c
                        Text("\(WidgetFormat.ecart(diff)) vs classe (\(WidgetFormat.moyenne(c)))")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(diff >= 0 ? .green : .orange)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    Label("Dernières notes", systemImage: "sparkles")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entry.notes.prefix(3)) { n in
                        HStack(spacing: 6) {
                            Text(Matiere.emoji(n.code)).font(.caption)
                            Text(n.matiere)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(n.note.map { "\(WidgetFormat.note($0))/\(WidgetFormat.note(n.sur))" } ?? n.mention)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Matiere.couleur(n.code))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Matiere.couleur(n.code).opacity(0.11), in: .rect(cornerRadius: 10, style: .continuous))
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
            .widgetURL(URL(string: "devoirs://onglet/notes"))
        }
    }
}

struct NotesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NotesWidget", provider: NotesProvider()) { entry in
            NotesWidgetView(entry: entry)
        }
        .configurationDisplayName("Moyenne & Notes")
        .description("Ta moyenne générale comparée à la classe et tes dernières notes.")
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}
