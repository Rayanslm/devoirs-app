import WidgetKit
import SwiftUI
import ActivityKit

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
            // recharge dans 45 min, et à minuit pour mettre à jour « demain » / « dans X j »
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

// MARK: - Vues

struct DevoirsWidgetView: View {
    @Environment(\.widgetFamily) private var famille
    let entry: DevoirsEntry

    var body: some View {
        switch famille {
        case .accessoryInline:
            if let d = entry.devoirs.first {
                Label("\(d.matiere) \(d.texteJoursRestants.lowercased()) · \(d.dureeTexte)", systemImage: "book.closed")
            } else {
                Label("Aucun devoir", systemImage: "checkmark.circle")
            }
        case .accessoryCircular:
            Gauge(value: Double(entry.nbPrepares), in: 0...Double(max(entry.devoirs.count, 1))) {
                Image(systemName: "book.closed.fill")
            } currentValueLabel: {
                Text("\(entry.devoirs.count)")
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let d = entry.devoirs.first {
                    Label(d.texteJoursRestants, systemImage: d.statut.symbole)
                        .font(.caption.weight(.semibold))
                        .widgetAccentable()
                    Text(d.titre).font(.headline).lineLimit(1)
                    Text("\(d.matiere) · \(d.dureeTexte) · \(d.statut.texte)").font(.caption2).lineLimit(1)
                } else {
                    Text("Devoirs").font(.headline).widgetAccentable()
                    Text("Rien à faire 🎉").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
        case .systemSmall:
            PetitWidget(entry: entry)
                .containerBackground(for: .widget) { Color(.systemBackground) }
        case .systemLarge:
            ListeWidget(entry: entry, limite: 5, detaille: true)
                .containerBackground(for: .widget) { Color(.systemBackground) }
        default:
            ListeWidget(entry: entry, limite: 3, detaille: false)
                .containerBackground(for: .widget) { Color(.systemBackground) }
        }
    }
}

struct PetitWidget: View {
    let entry: DevoirsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let d = entry.devoirs.first {
                HStack {
                    Image(systemName: d.symbole)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(d.couleur)
                        .frame(width: 26, height: 26)
                        .background(d.couleur.opacity(0.15), in: .rect(cornerRadius: 7, style: .continuous))
                    Spacer()
                    Text(d.texteJoursRestants)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(d.joursRestants <= 1 ? .red : .secondary)
                }
                Text(d.titre).font(.subheadline.weight(.semibold)).lineLimit(3)
                Spacer(minLength: 0)
                Label(d.statut.texte, systemImage: d.statut.symbole)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(d.statut.couleur)
                    .lineLimit(1)
                HStack {
                    Label(d.dureeTexte, systemImage: "clock").font(.caption2.weight(.semibold))
                    Spacer()
                    if entry.devoirs.count > 1 {
                        Text("+\(entry.devoirs.count - 1)").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
            } else {
                Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(.green)
                Spacer()
                Text("Aucun devoir à venir").font(.subheadline.weight(.semibold))
            }
        }
        .widgetURL(entry.devoirs.first.flatMap { URL(string: "devoirs://devoir/\($0.key)") })
    }
}

struct ListeWidget: View {
    let entry: DevoirsEntry
    let limite: Int
    let detaille: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: detaille ? 12 : 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("Devoirs").font(.headline)
                Spacer()
                Text("\(entry.devoirs.count) à faire · \(Format.duree(entry.totalMinutes)) · \(entry.nbPrepares) préparé\(entry.nbPrepares > 1 ? "s" : "")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if entry.devoirs.isEmpty {
                Spacer()
                Label("Aucun devoir à venir", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(entry.devoirs.prefix(limite)) { d in
                    Link(destination: URL(string: "devoirs://devoir/\(d.key)")!) {
                        LigneWidget(devoir: d, detaille: detaille)
                    }
                }
                Spacer(minLength: 0)
                if entry.horsLigne {
                    Label("Dernière version connue", systemImage: "wifi.slash")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct LigneWidget: View {
    let devoir: Devoir
    let detaille: Bool

    var body: some View {
        HStack(alignment: detaille ? .top : .center, spacing: 10) {
            Image(systemName: devoir.symbole)
                .font(.caption.weight(.semibold))
                .foregroundStyle(devoir.couleur)
                .frame(width: 30, height: 30)
                .background(devoir.couleur.opacity(0.15), in: .rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(devoir.titre).font(.footnote.weight(.semibold)).lineLimit(1)
                HStack(spacing: 4) {
                    Text("\(devoir.matiere) · \(devoir.texteJoursRestants)")
                    Image(systemName: devoir.statut.symbole).foregroundStyle(devoir.statut.couleur)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                if detaille, !devoir.resume.isEmpty {
                    Text(devoir.resume).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Text(devoir.dureeTexte)
                .font(.caption.weight(.bold))
                .foregroundStyle(devoir.couleur)
        }
    }
}

// MARK: - Live Activity

struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionTravailAttributes.self) { context in
            let a = context.attributes
            let periode = context.state.debut...context.state.fin
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: a.symbole)
                        .font(.headline)
                        .foregroundStyle(a.couleur)
                        .frame(width: 40, height: 40)
                        .background(a.couleur.opacity(0.2), in: .rect(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.titre).font(.headline).lineLimit(1)
                        Text("\(a.matiere) · \(a.prepare ? "brouillon prêt" : "à faire toi-même")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(timerInterval: periode, countsDown: true)
                            .font(.title2.weight(.bold).monospacedDigit())
                            .multilineTextAlignment(.trailing)
                            .frame(width: 96, alignment: .trailing)
                        Text("sur \(Format.duree(a.minutes))").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                ProgressView(timerInterval: periode, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(a.couleur)
            }
            .padding(16)
            .widgetURL(URL(string: "devoirs://devoir/\(a.devoirKey)"))
        } dynamicIsland: { context in
            let a = context.attributes
            let periode = context.state.debut...context.state.fin
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: a.symbole).font(.title2).foregroundStyle(a.couleur).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: periode, countsDown: true)
                        .font(.title3.weight(.bold).monospacedDigit())
                        .frame(width: 80, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        Text(a.titre).font(.headline).lineLimit(1)
                        Text(a.matiere).font(.caption).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(timerInterval: periode, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .tint(a.couleur)
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: a.symbole).foregroundStyle(a.couleur)
            } compactTrailing: {
                Text(timerInterval: periode, countsDown: true)
                    .monospacedDigit()
                    .frame(width: 48)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(a.couleur)
            }
            .widgetURL(URL(string: "devoirs://devoir/\(a.devoirKey)"))
            .keylineTint(a.couleur)
        }
    }
}

// MARK: - Déclaration

struct DevoirsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DevoirsWidget", provider: DevoirsProvider()) { entry in
            DevoirsWidgetView(entry: entry)
        }
        .configurationDisplayName("Devoirs")
        .description("Tes prochains devoirs : temps estimé, jours restants et brouillon prêt ou non.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct DevoirsWidgetBundle: WidgetBundle {
    var body: some Widget {
        DevoirsWidget()
        SessionLiveActivity()
    }
}
