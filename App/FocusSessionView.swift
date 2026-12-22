import Foundation
import Observation
import SwiftUI

/// Historique persisté des sessions de concentration (Pomodoro / Focus).
struct SessionFocusLog: Codable, Identifiable, Hashable {
    let id: UUID
    let date: Date
    let minutes: Int
    let matiere: String
    let matiereCode: String
    let devoirKey: String?

    init(id: UUID = UUID(), date: Date = .now, minutes: Int, matiere: String, matiereCode: String, devoirKey: String? = nil) {
        self.id = id
        self.date = date
        self.minutes = minutes
        self.matiere = matiere
        self.matiereCode = matiereCode
        self.devoirKey = devoirKey
    }
}

@MainActor
@Observable
final class FocusStore {
    private static let cleHistorique = "scolarFocusSessions"
    private(set) var sessions: [SessionFocusLog] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.cleHistorique),
           let charge = try? JSONDecoder().decode([SessionFocusLog].self, from: data) {
            sessions = charge
        }
    }

    func enregistrer(minutes: Int, matiere: String, matiereCode: String, devoirKey: String?) {
        guard minutes >= 1 else { return }
        sessions.insert(SessionFocusLog(minutes: minutes, matiere: matiere, matiereCode: matiereCode, devoirKey: devoirKey), at: 0)
        // Garder au maximum les 200 dernières sessions
        if sessions.count > 200 { sessions = Array(sessions.prefix(200)) }
        sauvegarder()
    }

    var sessionsCetteSemaine: [SessionFocusLog] {
        guard let debutSemaine = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start else { return sessions }
        return sessions.filter { $0.date >= debutSemaine }
    }

    var minutesCetteSemaine: Int {
        sessionsCetteSemaine.reduce(0) { $0 + $1.minutes }
    }

    var minutesAujourdhui: Int {
        sessions.filter { Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.minutes }
    }

    var minutesParMatiereSemaine: [(matiere: String, code: String, minutes: Int)] {
        let groupes = Dictionary(grouping: sessionsCetteSemaine, by: \.matiere)
        return groupes.map { mat, liste in
            (matiere: mat, code: liste.first?.matiereCode ?? "", minutes: liste.reduce(0) { $0 + $1.minutes })
        }
        .sorted { $0.minutes > $1.minutes }
    }

    private func sauvegarder() {
        if let data = try? JSONEncoder().encode(sessions) {
            UserDefaults.standard.set(data, forKey: Self.cleHistorique)
        }
    }
}

/// Minuteur Focus / Pomodoro intelligent, relié optionnellement à un devoir.
struct FocusSessionView: View {
    private enum Phase { case reglage, focus, pause, terminee }

    @Environment(DevoirsStore.self) private var store
    @Environment(FocusStore.self) private var focus
    @Environment(\.dismiss) private var dismiss

    let devoir: Devoir?

    @State private var phase: Phase = .reglage
    @State private var dureeChoisie: Int = 25
    @State private var modeLibre = false
    @State private var secondesRestantes: Int = 25 * 60
    @State private var totalSecondes: Int = 25 * 60
    @State private var enPause = false
    @State private var dateFin: Date?
    @State private var devoirMarqueFait = false
    @State private var timerTick = 0

    init(devoir: Devoir? = nil) {
        self.devoir = devoir
        let defaut = devoir.flatMap { d in
            guard let m = d.minutes else { return nil }
            return max(10, min(60, m))
        } ?? 25
        _dureeChoisie = State(initialValue: defaut)
        _secondesRestantes = State(initialValue: defaut * 60)
        _totalSecondes = State(initialValue: defaut * 60)
    }

    private var couleurTheme: Color {
        devoir.map { Matiere.encre($0.matierePronote) } ?? Color.accentColor
    }

    private var devoirActuel: Devoir? {
        guard let devoir else { return nil }
        return store.devoirs.first { $0.key == devoir.key } ?? devoir
    }

    private var progression: Double {
        guard totalSecondes > 0 else { return 0 }
        return min(1, max(0, 1 - Double(secondesRestantes) / Double(totalSecondes)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    switch phase {
                    case .reglage:
                        vueReglage
                    case .focus, .pause:
                        vueMinuteur
                    case .terminee:
                        vueTerminee
                    }

                    if phase == .reglage || phase == .terminee {
                        resumeHebdo
                    }
                }
                .padding(20)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(phase == .pause ? "Pause" : "Mode Focus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                }
            }
            .task(id: timerTick) {
                guard phase == .focus || phase == .pause else { return }
                while !Task.isCancelled && (phase == .focus || phase == .pause) {
                    if !enPause, let fin = dateFin {
                        let restant = max(0, Int(ceil(fin.timeIntervalSinceNow)))
                        secondesRestantes = restant
                        if restant == 0 {
                            terminerPhaseActuelle()
                            return
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
        }
    }

    private var vueReglage: some View {
        VStack(spacing: 20) {
            if let d = devoirActuel {
                HStack(spacing: 12) {
                    TuileEmoji(code: d.matierePronote)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.matiere)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(couleurTheme)
                        Text(d.titre)
                            .font(Typo.titreCarte)
                            .lineLimit(2)
                    }
                    Spacer()
                }
                .padding(14)
                .carte()
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "timer")
                        .font(.system(size: 42, weight: .regular))
                        .foregroundStyle(couleurTheme)
                    Text("Session de travail")
                        .font(Typo.titreSection)
                    Text("Travaille sans distraction et cumule ton temps de révision chaque semaine.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 8)
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("Durée")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    boutonPreset(titre: "25 min", detail: "Pomodoro", minutes: 25)
                    boutonPreset(titre: "45 min", detail: "Approfondi", minutes: 45)
                    Button {
                        withAnimation(.snappy) { modeLibre = true }
                    } label: {
                        VStack(spacing: 2) {
                            Text("Libre")
                                .font(.headline.weight(.semibold))
                            Text("\(dureeChoisie) min")
                                .font(.caption.monospacedDigit())
                                .opacity(0.8)
                        }
                        .foregroundStyle(modeLibre ? .white : .primary)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(modeLibre ? couleurTheme : Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if modeLibre {
                    VStack(spacing: 6) {
                        Stepper(value: $dureeChoisie, in: 5...120, step: 5) {
                            HStack {
                                Text("Durée personnalisée")
                                    .font(.subheadline)
                                Spacer()
                                Text("\(dureeChoisie) min")
                                    .font(.headline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(couleurTheme)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(16)
            .carte()

            Button {
                demarrerFocus()
            } label: {
                Label("Démarrer \(dureeChoisie) min", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(couleurTheme)
        }
    }

    private func boutonPreset(titre: String, detail: String, minutes: Int) -> some View {
        let actif = !modeLibre && dureeChoisie == minutes
        return Button {
            withAnimation(.snappy) {
                modeLibre = false
                dureeChoisie = minutes
            }
        } label: {
            VStack(spacing: 2) {
                Text(titre)
                    .font(.headline.weight(.semibold).monospacedDigit())
                Text(detail)
                    .font(.caption)
                    .opacity(0.8)
            }
            .foregroundStyle(actif ? .white : .primary)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(actif ? couleurTheme : Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var vueMinuteur: some View {
        let couleurActuelle: Color = phase == .pause ? Palette.succes : couleurTheme
        return VStack(spacing: 28) {
            if let d = devoirActuel, phase == .focus {
                Text("\(d.matiere) · \(d.titre)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            } else if phase == .pause {
                Text("Respire, hydrate-toi, éloigne l'écran quelques minutes.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            ZStack {
                Circle()
                    .stroke(Color(.tertiarySystemFill), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: progression)
                    .stroke(couleurActuelle, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.35), value: progression)

                VStack(spacing: 6) {
                    Text(phase == .pause ? "PAUSE" : (enPause ? "EN PAUSE" : "FOCUS"))
                        .font(.caption.weight(.semibold))
                        .tracking(1.2)
                        .foregroundStyle(couleurActuelle)
                    Text(formaterTemps(secondesRestantes))
                        .font(.system(size: 54, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                    if let d = devoirActuel, phase == .focus {
                        Text("\(dureeChoisie) min prévues")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(width: 260, height: 260)
            .padding(.top, 8)

            HStack(spacing: 14) {
                Button {
                    basculerPause()
                } label: {
                    Label(enPause ? "Reprendre" : "Pause", systemImage: enPause ? "play.fill" : "pause.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(couleurActuelle)

                Button(role: .destructive) {
                    terminerManuellement()
                } label: {
                    Label("Arrêter", systemImage: "stop.fill")
                        .font(.headline)
                        .frame(minWidth: 110, minHeight: 46)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var vueTerminee: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(Palette.succes)

            VStack(spacing: 4) {
                Text("Session terminée")
                    .font(Typo.titreEcran)
                Text("\(dureeChoisie) minutes ajoutées à ton suivi de la semaine.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let d = devoirActuel, !d.fait, !devoirMarqueFait {
                Button {
                    devoirMarqueFait = true
                    Task { await store.marquer(d, fait: true) }
                } label: {
                    Label("Marquer « \(d.titre) » comme fait", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.succes)
            } else if devoirMarqueFait {
                Label("Devoir coché comme terminé", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.succes)
            }

            HStack(spacing: 12) {
                Button {
                    demarrerPause()
                } label: {
                    Label("Pause 5 min", systemImage: "cup.and.saucer.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.succes)

                Button {
                    phase = .reglage
                } label: {
                    Text("Nouvelle session")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 12)
    }

    private var resumeHebdo: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Cette semaine", systemImage: "clock.fill")
                    .font(Typo.titreCarte)
                Spacer()
                Text(Format.duree(focus.minutesCetteSemaine))
                    .font(.headline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(couleurTheme)
            }
            if focus.sessionsCetteSemaine.isEmpty {
                Text("Lance ta première session pour suivre ton temps de travail par matière.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let top = Array(focus.minutesParMatiereSemaine.prefix(4))
                let maxMin = max(1, top.first?.minutes ?? 1)
                VStack(spacing: 8) {
                    ForEach(top, id: \.matiere) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.matiere)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Spacer()
                                Text(Format.duree(item.minutes))
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: Double(item.minutes), total: Double(maxMin))
                                .tint(item.code.isEmpty ? couleurTheme : Matiere.encre(item.code))
                        }
                    }
                }
            }
        }
        .padding(16)
        .carte()
    }

    // MARK: - Logique du minuteur

    private func demarrerFocus() {
        totalSecondes = dureeChoisie * 60
        secondesRestantes = totalSecondes
        dateFin = Date.now.addingTimeInterval(Double(totalSecondes))
        enPause = false
        phase = .focus
        timerTick += 1
        if let d = devoirActuel, !d.fait {
            Task { await store.commencer(d, minutes: dureeChoisie) }
        }
    }

    private func demarrerPause() {
        totalSecondes = 5 * 60
        secondesRestantes = totalSecondes
        dateFin = Date.now.addingTimeInterval(Double(totalSecondes))
        enPause = false
        phase = .pause
        timerTick += 1
    }

    private func basculerPause() {
        if enPause {
            dateFin = Date.now.addingTimeInterval(Double(secondesRestantes))
            enPause = false
            timerTick += 1
        } else {
            if let fin = dateFin {
                secondesRestantes = max(0, Int(ceil(fin.timeIntervalSinceNow)))
            }
            dateFin = nil
            enPause = true
        }
    }

    private func terminerManuellement() {
        let ecoules = max(0, totalSecondes - secondesRestantes)
        if phase == .focus && ecoules >= 60 {
            let mins = max(1, Int((Double(ecoules) / 60).rounded()))
            enregistrerSession(minutes: mins)
        }
        Task { await store.terminerSession() }
        dateFin = nil
        enPause = false
        phase = ecoules >= 60 && phase == .focus ? .terminee : .reglage
    }

    private func terminerPhaseActuelle() {
        if phase == .focus {
            enregistrerSession(minutes: dureeChoisie)
            Task { await store.terminerSession() }
            dateFin = nil
            enPause = false
            phase = .terminee
        } else {
            dateFin = nil
            enPause = false
            phase = .reglage
        }
    }

    private func enregistrerSession(minutes: Int) {
        let mat = devoirActuel?.matiere ?? "Travail libre"
        let code = devoirActuel?.matierePronote ?? ""
        focus.enregistrer(minutes: minutes, matiere: mat, matiereCode: code, devoirKey: devoirActuel?.key)
    }

    private func formaterTemps(_ s: Int) -> String {
        let m = s / 60
        let sec = s % 60
        return String(format: "%02d:%02d", m, sec)
    }
}
