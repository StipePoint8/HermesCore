import Foundation

public enum SportKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case basketball = "Basketball", tennis = "Tennis", football = "Football", other = "Other sport"
    public var id: String { rawValue }
    /// Cutting, sprinting and side-to-side work: the reason the day counts as hard for the legs and hips.
    public var lateral: Bool { self != .other }
}

public struct SportDay: Codable, Equatable, Identifiable, Sendable {
    public var id: Int { weekday }
    /// ISO weekday: Monday = 1.
    public var weekday: Int
    public var sport: SportKind
    public var minutes: Int
    public var intensity: AerobicIntensity
    public init(weekday: Int, sport: SportKind, minutes: Int = 90, intensity: AerobicIntensity = .vigorous) {
        self.weekday = weekday; self.sport = sport; self.minutes = minutes; self.intensity = intensity
    }
}

/// Sport days are hard lateral-loading days: no hard cardio and no priority leg session the day before.
public enum SportScheduling {
    public static func sportSessions(profile: UserProfile, dates: [Date], calendar: Calendar) -> [ScheduledSession] {
        let days = profile.sportDays ?? []
        return dates.compactMap { day in
            guard let sport = days.first(where: { $0.weekday == PlanningEngine.isoWeekday(day, calendar: calendar) }) else { return nil }
            var session = TrainingSession(title: sport.sport.rawValue, kind: .sport, minutes: sport.minutes, focus: "A hard \(sport.sport.lateral ? "lateral " : "")day for the legs and hips. Warm up with the hip drills, then play. Log the minutes and how hard it was.")
            session.sport = sport.sport
            return ScheduledSession(date: day, session: session)
        }
    }
    public static func isSportDay(_ date: Date, profile: UserProfile, calendar: Calendar) -> Bool {
        let day = PlanningEngine.isoWeekday(date, calendar: calendar)
        return (profile.sportDays ?? []).contains { $0.weekday == day }
    }
    public static func isDayBeforeSport(_ date: Date, profile: UserProfile, calendar: Calendar) -> Bool {
        let next = PlanningEngine.isoWeekday(date, calendar: calendar) % 7 + 1
        return (profile.sportDays ?? []).contains { $0.weekday == next && $0.sport.lateral }
    }
    /// Swaps a leg-priority strength session that falls the day before a sport day with the nearest
    /// upper or non-leg session of the same week, when one exists, so leg days stay apart.
    public static func protectLegs(_ sessions: inout [ScheduledSession], profile: UserProfile, catalog: Catalog, calendar: Calendar) {
        func legPriority(_ s: TrainingSession) -> Bool {
            s.kind == .strength && s.exercises.prefix(2).contains { catalog.exercise($0.exerciseID).map { !$0.muscleInvolvement.direct.isDisjoint(with: [.quads, .hamstrings, .glutes]) } ?? false }
        }
        for i in sessions.indices where legPriority(sessions[i].session) && isDayBeforeSport(sessions[i].date, profile: profile, calendar: calendar) {
            guard let j = sessions.indices.filter({ $0 != i && sessions[$0].session.kind == .strength && !legPriority(sessions[$0].session) && !isDayBeforeSport(sessions[$0].date, profile: profile, calendar: calendar) })
                    .min(by: { abs(sessions[$0].date.timeIntervalSince(sessions[i].date)) < abs(sessions[$1].date.timeIntervalSince(sessions[i].date)) }) else { continue }
            let date = sessions[i].date
            sessions[i].date = sessions[j].date
            sessions[j].date = date
        }
        sessions.sort { $0.date < $1.date }
    }
}
