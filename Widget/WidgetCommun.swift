import WidgetKit
import SwiftUI

// MARK: - Formatage local au Widget

enum WidgetFormat {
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

@main
struct DevoirsWidgetBundle: WidgetBundle {
    var body: some Widget {
        DevoirsWidget()
        CoursWidget()
        NotesWidget()
        ResumeJourWidget()
        SessionLiveActivity()
        CoursLiveActivity()
    }
}
