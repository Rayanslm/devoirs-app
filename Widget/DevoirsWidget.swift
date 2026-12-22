import WidgetKit
import SwiftUI
import ActivityKit

// MARK: - Formatage local au Widget

private enum WidgetFormat {
    private static let fr = Locale(identifier: "fr_FR")

    static func heure(_ d: Date) -> String {
        d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(fr))
    }

    static func moyenne(_ v: Double?) -> String {
        v.map { $0.formatted(.number.precision(.fractionLength(2)).locale(fr)) } ?? "–"
    }

    static func note(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...2)).locale(fr))
    }

    static func jourComplet(_ d: Date) -> String {
        let t = d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(fr))
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    static func ecart(_ v: Double) -> String {
        let signe = v >= 0 ? "+" : ""
        return "\(signe)\(v.formatted(.number.precision(.fractionLength(1)).locale(fr)))"
    }
}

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
                .fontDesign(.rounded)
                .containerBackground(for: .widget) {
                    fondDevoirs(couleur: entry.devoirs.first?.couleurMatiere ?? .indigo)
                }
        case .systemLarge:
            ListeDevoirsWidget(entry: entry, limite: 5, detaille: true)
                .fontDesign(.rounded)
                .containerBackground(for: .widget) {
                    fondDevoirs(couleur: entry.devoirs.first?.couleurMatiere ?? .indigo)
                }
        default:
            ListeDevoirsWidget(entry: entry, limite: 3, detaille: false)
                .fontDesign(.rounded)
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
                        .font(.caption2.weight(.heavy))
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
                            .font(.caption2.weight(.heavy))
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
                    .font(.subheadline.weight(.heavy))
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
            return CoursEntry(date: date, jour: nil, cours: [], synchronise: snap != nil && !snap.periode.isEmpty)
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
                    Text(entry.synchronise ? "Aucun cours à venir" : "Ouvre Mon Pronote").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
        case .systemSmall:
            PetitCoursWidget(entry: entry)
                .fontDesign(.rounded)
                .containerBackground(for: .widget) {
                    fondCours(couleur: entry.prochain.map { Matiere.couleur($0.code) } ?? .indigo)
                }
        case .systemLarge:
            ListeCoursWidget(entry: entry, limite: 5)
                .fontDesign(.rounded)
                .containerBackground(for: .widget) {
                    fondCours(couleur: entry.prochain.map { Matiere.couleur($0.code) } ?? .indigo)
                }
        default:
            ListeCoursWidget(entry: entry, limite: 3)
                .fontDesign(.rounded)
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
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(estEnCours ? .white : couleur)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(estEnCours ? couleur : couleur.opacity(0.15), in: .capsule)
                }
                Text(c.matiere)
                    .font(.subheadline.weight(.heavy))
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
                Text(entry.synchronise ? "Aucun cours prévu" : "Ouvre Mon Pronote pour synchroniser")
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
                    .font(.subheadline.weight(.heavy))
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
                    Text(entry.synchronise ? "Aucun cours à venir" : "Ouvre Mon Pronote pour synchroniser")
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
                            Text(WidgetFormat.heure(c.debut)).font(.caption2.weight(.heavy))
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
                Label("Mon Pronote · Notes", systemImage: "chart.bar.fill")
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
                    Text(entry.synchronise ? "Aucune note récente" : "Ouvre Mon Pronote")
                        .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
        case .systemSmall:
            PetitNotesWidget(entry: entry, teinte: teinte)
                .fontDesign(.rounded)
                .containerBackground(for: .widget) {
                    ZStack {
                        Color(.systemBackground)
                        LinearGradient(colors: [teinte.opacity(0.16), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
        default:
            MoyenNotesWidget(entry: entry, teinte: teinte)
                .fontDesign(.rounded)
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
                    .font(.caption.weight(.heavy))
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
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(Matiere.couleur(n.code))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.1), in: .rect(cornerRadius: 8, style: .continuous))
                }
            } else {
                Spacer()
                Text("Notes").font(.headline.weight(.bold))
                Text("Ouvre Mon Pronote pour synchroniser").font(.caption2).foregroundStyle(.secondary)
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
                Text("Ouvre Mon Pronote pour synchroniser tes notes").font(.caption).foregroundStyle(.secondary)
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
                                .font(.caption.weight(.heavy))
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
            // En-tête Mon Pronote
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(WidgetFormat.jourComplet(entry.date))
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Mon Pronote")
                        .font(.subheadline.weight(.black))
                        .foregroundStyle(.white)
                }
                Spacer()
                if let m = entry.snapshot.moyenneGenerale {
                    Link(destination: URL(string: "devoirs://onglet/notes")!) {
                        Text("\(WidgetFormat.moyenne(m))/20")
                            .font(.caption.weight(.black))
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
                            .font(.caption2.weight(.heavy))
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
                            .font(.caption2.weight(.heavy))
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
                        Text("Dernières notes").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach(entry.snapshot.notes.prefix(3)) { n in
                                Link(destination: URL(string: "devoirs://onglet/notes")!) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(Matiere.emoji(n.code)) \(n.matiere)")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(n.note.map { "\(WidgetFormat.note($0))/\(WidgetFormat.note(n.sur))" } ?? n.mention)
                                            .font(.subheadline.weight(.black))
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
        .fontDesign(.rounded)
        .containerBackground(for: .widget) { Color(.systemBackground) }
        .widgetURL(URL(string: "devoirs://onglet/accueil"))
    }
}

// MARK: - Activité en direct (Dynamic Island et écran verrouillé)

struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionTravailAttributes.self) { contexte in
            let a = contexte.attributes
            let periode = contexte.state.debut...contexte.state.fin
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: a.symbole)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(a.couleur)
                        .frame(width: 34, height: 34)
                        .background(a.couleur.opacity(0.18), in: .rect(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.matiere).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(a.titre).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    Spacer()
                    Text(timerInterval: periode, countsDown: true)
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(a.couleur)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 78, alignment: .trailing)
                }
                ProgressView(timerInterval: periode, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(a.couleur)
            }
            .padding()
            .widgetURL(URL(string: "devoirs://devoir/\(a.devoirKey)"))
            .activityBackgroundTint(Color(.systemBackground))
        } dynamicIsland: { contexte in
            let a = contexte.attributes
            let periode = contexte.state.debut...contexte.state.fin
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: a.symbole)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(a.couleur)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: periode, countsDown: true)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(a.couleur)
                        .multilineTextAlignment(.trailing)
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

// MARK: - Déclarations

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

@main
struct DevoirsWidgetBundle: WidgetBundle {
    var body: some Widget {
        DevoirsWidget()
        CoursWidget()
        NotesWidget()
        ResumeJourWidget()
        SessionLiveActivity()
    }
}
