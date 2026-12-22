import WidgetKit
import SwiftUI
import ActivityKit

// MARK: - Activité en direct : Session de travail (devoir)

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
                        .font(.title3.weight(.semibold).monospacedDigit())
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

// MARK: - Activité en direct : Cours en cours

struct CoursLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CoursEnCoursAttributes.self) { contexte in
            let a = contexte.attributes
            let s = contexte.state
            let periode = s.debut...s.fin
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: a.symbole)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(a.couleur)
                        .frame(width: 34, height: 34)
                        .background(a.couleur.opacity(0.18), in: .rect(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(a.matiere)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            if !a.salle.isEmpty {
                                Text(a.salle)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(a.couleur.opacity(0.14), in: .capsule)
                                    .foregroundStyle(a.couleur)
                            }
                        }
                        if !s.prochainCours.isEmpty {
                            Text("Ensuite : \(s.prochainCours)\(s.prochaineSalle.isEmpty ? "" : " · \(s.prochaineSalle)")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else if !a.prof.isEmpty {
                            Text(a.prof)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(timerInterval: periode, countsDown: true)
                        .font(.title3.weight(.semibold).monospacedDigit())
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
            .widgetURL(URL(string: "devoirs://onglet/cours"))
            .activityBackgroundTint(Color(.systemBackground))
        } dynamicIsland: { contexte in
            let a = contexte.attributes
            let s = contexte.state
            let periode = s.debut...s.fin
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
                        .frame(width: 78, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(a.matiere).font(.headline.weight(.semibold)).lineLimit(1)
                        if !a.salle.isEmpty {
                            Text("Salle \(a.salle)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ProgressView(timerInterval: periode, countsDown: false) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                        .tint(a.couleur)
                        if !s.prochainCours.isEmpty {
                            Text("Ensuite : \(s.prochainCours)\(s.prochaineSalle.isEmpty ? "" : " · Salle \(s.prochaineSalle)")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: a.symbole).foregroundStyle(a.couleur)
            } compactTrailing: {
                Text(timerInterval: periode, countsDown: true)
                    .monospacedDigit()
                    .frame(width: 48)
            } minimal: {
                Image(systemName: a.symbole).foregroundStyle(a.couleur)
            }
            .widgetURL(URL(string: "devoirs://onglet/cours"))
            .keylineTint(a.couleur)
        }
    }
}
