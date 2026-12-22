import WidgetKit
import SwiftUI

// MARK: - 2. Widget Emploi du temps (Prochain cours)

struct CoursEntry: TimelineEntry {
    let date: Date
    let jour: Date?
    let cours: [WidgetCours]
    let synchronise: Bool

    var enCours: WidgetCours? {
        cours.first { !$0.annule && $0.debut <= date && date < $0.fin }
    }

    var prochain: WidgetCours? {
        enCours ?? cours.first { !$0.annule && $0.debut > date } ?? cours.first { $0.fin > date }
    }

    var restants: [WidgetCours] {
        cours.filter { $0.fin > date }
    }
}

struct CoursProvider: TimelineProvider {
    func placeholder(in context: Context) -> CoursEntry {
        let ex = WidgetSnapshot.exemple
        return CoursEntry(date: .now, jour: Calendar.current.startOfDay(for: .now), cours: ex.cours, synchronise: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (CoursEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            completion(construireEntree(a: .now, depuis: WidgetStore.lire()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CoursEntry>) -> Void) {
        let snap = WidgetStore.lire()
        let maintenant = Date.now
        var dates: Set<Date> = [maintenant]

        if let snap {
            // Crée une entrée à chaque début et fin de cours des prochaines 24h pour un passage automatique
            let horizon = maintenant.addingTimeInterval(24 * 3600)
            for c in snap.cours where c.fin > maintenant && c.debut < horizon {
                if c.debut > maintenant { dates.insert(c.debut) }
                if c.fin > maintenant { dates.insert(c.fin) }
            }
        }

        let entrees = dates.sorted().prefix(16).map { construireEntree(a: $0, depuis: snap) }
        let prochaineMaj = maintenant.addingTimeInterval(60 * 60)
        completion(Timeline(entries: Array(entrees), policy: .after(prochaineMaj)))
    }

    private func construireEntree(a date: Date, depuis snap: WidgetSnapshot?) -> CoursEntry {
        guard let snap, !snap.cours.isEmpty else {
            return CoursEntry(date: date, jour: nil, cours: [], synchronise: !(snap?.periode.isEmpty ?? true))
        }
        if let duJour = snap.coursDuProchainJour(a: date) {
            return CoursEntry(date: date, jour: duJour.jour, cours: duJour.cours, synchronise: true)
        }
        return CoursEntry(date: date, jour: nil, cours: [], synchronise: true)
    }
}

struct CoursWidgetView: View {
    @Environment(\.widgetFamily) private var famille
    let entry: CoursEntry

    var body: some View {
        switch famille {
        case .accessoryInline:
            if let c = entry.prochain {
                Label("\(WidgetFormat.heure(c.debut)) \(c.matiere)\(c.salle.isEmpty ? "" : " · \(c.salle)")", systemImage: "calendar")
            } else {
                Label("Aucun cours prévu", systemImage: "calendar")
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let c = entry.prochain {
                    VStack(spacing: 1) {
                        Image(systemName: Matiere.symbole(c.code)).font(.caption2)
                        Text(WidgetFormat.heure(c.debut))
                            .font(.system(.caption2, design: .rounded, weight: .bold))
                            .monospacedDigit()
                    }
                    .widgetAccentable()
                } else {
                    Image(systemName: "calendar").font(.title3)
                }
            }
            .containerBackground(for: .widget) { Color.clear }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                if let c = entry.prochain {
                    let etiquette = entry.enCours?.id == c.id ? "En cours" : WidgetFormat.heure(c.debut)
                    Label("\(etiquette) – \(WidgetFormat.heure(c.fin))", systemImage: Matiere.symbole(c.code))
                        .font(.caption.weight(.semibold))
                        .widgetAccentable()
                        .lineLimit(1)
                    Text(c.matiere).font(.headline).lineLimit(1)
                    if !c.salle.isEmpty || !c.prof.isEmpty {
                        Text([c.salle, c.prof].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else {
                    Label("Emploi du temps", systemImage: "calendar").font(.headline).widgetAccentable()
                    Text(entry.synchronise ? "Aucun cours à venir" : "Ouvre Scolar").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
        case .systemSmall:
            PetitCoursWidget(entry: entry)
                
                .containerBackground(for: .widget) {
                    fondCours(couleur: entry.prochain.map { Matiere.couleur($0.code) } ?? .indigo)
                }
        case .systemLarge:
            ListeCoursWidget(entry: entry, limite: 5)
                
                .containerBackground(for: .widget) {
                    fondCours(couleur: entry.prochain.map { Matiere.couleur($0.code) } ?? .indigo)
                }
        default:
            ListeCoursWidget(entry: entry, limite: 3)
                
                .containerBackground(for: .widget) {
                    fondCours(couleur: entry.prochain.map { Matiere.couleur($0.code) } ?? .indigo)
                }
        }
    }

    private func fondCours(couleur: Color) -> some View {
        ZStack(alignment: .topLeading) {
            Color(.systemBackground)
            LinearGradient(colors: [couleur.opacity(0.15), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

struct PetitCoursWidget: View {
    let entry: CoursEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let c = entry.prochain {
                let couleur = Matiere.couleur(c.code)
                let estEnCours = entry.enCours?.id == c.id
                HStack {
                    Text(Matiere.emoji(c.code))
                        .font(.callout)
                        .frame(width: 28, height: 28)
                        .background(couleur.opacity(0.18), in: .rect(cornerRadius: 9, style: .continuous))
                    Spacer()
                    Text(estEnCours ? "EN COURS" : (entry.jour.map(Format.jourCourt) ?? ""))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(estEnCours ? .white : couleur)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(estEnCours ? couleur : couleur.opacity(0.15), in: .capsule)
                }
                Text(c.matiere)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .strikethrough(c.annule)
                if c.annule {
                    Text(c.statut.isEmpty ? "Cours annulé" : c.statut)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.red)
                } else if !c.salle.isEmpty {
                    Label(c.salle, systemImage: "mappin.and.ellipse")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(couleur)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if estEnCours {
                    ProgressView(timerInterval: c.debut...c.fin, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .tint(couleur)
                }
                HStack {
                    Text("\(WidgetFormat.heure(c.debut)) – \(WidgetFormat.heure(c.fin))")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer()
                    if entry.restants.count > 1 {
                        Text("+\(entry.restants.count - 1)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Image(systemName: "calendar").font(.title).foregroundStyle(.indigo)
                Spacer()
                Text(entry.synchronise ? "Journée terminée" : "Emploi du temps")
                    .font(.subheadline.weight(.bold))
                Text(entry.synchronise ? "Aucun cours prévu" : "Ouvre Scolar pour synchroniser")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .widgetURL(URL(string: "devoirs://onglet/cours"))
    }
}

struct ListeCoursWidget: View {
    let entry: CoursEntry
    let limite: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(entry.jour.map(Format.jour) ?? "Emploi du temps", systemImage: "calendar")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !entry.restants.isEmpty {
                    Text("\(entry.restants.count) cours")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12), in: .capsule)
                }
            }
            if entry.restants.isEmpty {
                Spacer()
                VStack(spacing: 4) {
                    Image(systemName: entry.synchronise ? "moon.stars.fill" : "arrow.triangle.2.circlepath")
                        .font(.title2).foregroundStyle(.indigo)
                    Text(entry.synchronise ? "Aucun cours à venir" : "Ouvre Scolar pour synchroniser")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(entry.restants.prefix(limite)) { c in
                    let couleur = Matiere.couleur(c.code)
                    let estEnCours = entry.enCours?.id == c.id
                    HStack(spacing: 8) {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(WidgetFormat.heure(c.debut)).font(.caption2.weight(.semibold))
                            Text(WidgetFormat.heure(c.fin)).font(.caption2).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .frame(width: 38, alignment: .trailing)

                        Capsule()
                            .fill(c.annule ? Color.red : couleur)
                            .frame(width: 3.5, height: 28)

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(c.matiere)
                                    .font(.footnote.weight(.bold))
                                    .strikethrough(c.annule)
                                    .foregroundStyle(c.annule ? .secondary : .primary)
                                    .lineLimit(1)
                                if estEnCours {
                                    Text("En cours")
                                        .font(.system(size: 9, weight: .heavy))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(couleur, in: .capsule)
                                }
                            }
                            Text(c.annule ? (c.statut.isEmpty ? "Annulé" : c.statut) : [c.salle, c.prof].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(c.annule ? .red : .secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "devoirs://onglet/cours"))
    }
}

struct CoursWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CoursWidget", provider: CoursProvider()) { entry in
            CoursWidgetView(entry: entry)
        }
        .configurationDisplayName("Emploi du temps")
        .description("Ton cours en cours ou le prochain cours avec salle, horaires et programme du jour.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}
