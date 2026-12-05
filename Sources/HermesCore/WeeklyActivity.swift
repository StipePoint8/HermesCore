import Foundation

/// Explicit self-report. Old effort labels and activity names cannot establish aerobic intensity.
public enum AerobicIntensity: String, Codable, CaseIterable, Identifiable, Sendable {
    case unspecified = "Not sure", light = "Light", moderate = "Moderate", vigorous = "Vigorous"
    public var id: String { rawValue }
    /// Talk-test cues with the WHO 0–10 effort anchors (moderate 5–6, vigorous 7–8).
    public var cue: String {
        switch self {
        case .unspecified: "Keep the minutes without guessing their intensity. They are saved but not counted toward the weekly aerobic guideline."
        case .light: "Breathing stays easy; talking and even singing feel comfortable. Below about 5 out of 10."
        case .moderate: "You can talk in sentences, but singing would be difficult. About 5–6 out of 10."
        case .vigorous: "You can say only a few words before pausing for breath. About 7–8 out of 10."
        }
    }
    /// Picker order for logging: the three talk-test levels, then "Not sure".
    public static let loggingChoices: [AerobicIntensity] = [.light, .moderate, .vigorous, .unspecified]
}

public extension WorkoutRecord {
    var savedCardioEntries: [CardioEntry] {
        if let cardioEntries { return cardioEntries }
        guard let minutes = cardioMinutes, minutes.isFinite, minutes > 0 else { return [] }
        return [.init(id: id, mode: CardioMode(rawValue: cardioActivity ?? "") ?? .other,
                      minutes: minutes, effort: CardioEffort(rawValue: cardioEffort) ?? .comfortable,
                      timing: session.kind == .strength ? .after : .standalone)]
    }
}

/// Calendar week so far (Monday to now), not a rolling seven days. Text must say "so far".
public struct WeeklyActivity: Sendable {
    public let weekStart: Date
    public let strengthDays: Int
    public let moderateMinutes: Double
    public let vigorousMinutes: Double
    public let lightMinutes: Double
    public let unspecifiedMinutes: Double
    /// Moderate plus twice vigorous. The 2:1 weighting is a convention matching the WHO ranges.
    public var equivalentMinutes: Double { moderateMinutes + 2 * vigorousMinutes }
    public var conditioningMinutes: Double { moderateMinutes + vigorousMinutes + lightMinutes + unspecifiedMinutes }
    public static let sourceIDs = ["activity-who", "activity-intensity", "daily-steps-2025"]
    /// WHO 2020: 150–300 moderate-equivalent minutes a week; muscle strengthening on 2+ days.
    public static let guidelineMinutes = 150...300
    public static let guidelineStrengthDays = 2
    public static let periodLabel = "This week so far"
    public var meetsAerobicGuideline: Bool { equivalentMinutes >= Double(Self.guidelineMinutes.lowerBound) }
    public var meetsStrengthGuideline: Bool { strengthDays >= Self.guidelineStrengthDays }
    /// Plain-language summary of the Monday-to-now week. Light and unrated minutes are shown but not counted.
    public var summary: String {
        func whole(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
        var text = "\(Self.periodLabel) (since Monday): \(whole(equivalentMinutes)) of \(Self.guidelineMinutes.lowerBound) moderate-equivalent minutes (WHO range \(Self.guidelineMinutes.lowerBound)–\(Self.guidelineMinutes.upperBound)); vigorous minutes count double. "
        text += "Strength days so far: \(strengthDays) of \(Self.guidelineStrengthDays)+."
        if lightMinutes > 0 { text += " \(whole(lightMinutes)) light minutes are good movement but are not counted toward the aerobic guideline." }
        if unspecifiedMinutes > 0 { text += " \(whole(unspecifiedMinutes)) minutes have no intensity recorded, so they are not counted." }
        return text
    }

    public init(history: [WorkoutRecord], now: Date = Date(), calendar: Calendar = .current) {
        let start = calendar.date(byAdding: .day, value: -(PlanningEngine.isoWeekday(now, calendar: calendar) - 1), to: calendar.startOfDay(for: now)) ?? now
        weekStart = start
        var recordIDs = Set<UUID>()
        let records = history.filter { $0.endedAt >= start && $0.endedAt <= now && recordIDs.insert($0.id).inserted }
        strengthDays = Set(records.filter { $0.session.kind == .strength && !$0.session.exercises.flatMap(\.completedSets).isEmpty }.map { calendar.startOfDay(for: $0.endedAt) }).count
        var minutes: [AerobicIntensity: Double] = [:]
        var entryIDs = Set<UUID>()
        for entry in records.flatMap(\.savedCardioEntries) where entry.timing != .warmup && entry.minutes.isFinite && entry.minutes > 0 && entry.minutes <= 600 && entryIDs.insert(entry.id).inserted {
            minutes[entry.intensity ?? .unspecified, default: 0] += entry.minutes
        }
        moderateMinutes = minutes[.moderate, default: 0]
        vigorousMinutes = minutes[.vigorous, default: 0]
        lightMinutes = minutes[.light, default: 0]
        unspecifiedMinutes = minutes[.unspecified, default: 0]
    }
}
