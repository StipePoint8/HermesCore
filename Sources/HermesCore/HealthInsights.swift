import Foundation

public struct HealthReading: Equatable, Sendable {
    public let value: Double
    public let date: Date
    public let sourceID: String
    public let sourceName: String
    public init(value: Double, date: Date, sourceID: String, sourceName: String) {
        self.value = value; self.date = date; self.sourceID = sourceID; self.sourceName = sourceName
    }
}

public struct HealthInterval: Equatable, Sendable {
    public let start: Date
    public let end: Date
    public init(start: Date, end: Date) { self.start = start; self.end = end }
}

public struct HealthTrend: Sendable {
    public let latest: HealthReading
    public let baseline: Double?
    public let baselineDays: Int
}

public enum DailyFeeling: String, Codable, CaseIterable, Sendable {
    case ready = "Ready", tired = "Tired", unwell = "Unwell", pain = "Pain"
}

public struct DailyCheckIn: Codable, Equatable, Sendable {
    public let feeling: DailyFeeling
    public let date: Date
    public init(feeling: DailyFeeling, date: Date = Date()) { self.feeling = feeling; self.date = date }
}

public struct DailyHealthAdvice: Sendable {
    public enum Action: Sendable { case checkIn, usual, lighter, symptoms }
    public let title: String
    public let detail: String
    public let action: Action
}

public enum HealthInsights {
    // A display baseline, not a readiness threshold. Each day has equal weight.
    public static func trend(_ readings: [HealthReading], matchTime: Bool = false, now: Date = Date(), calendar: Calendar = .current) -> HealthTrend? {
        let valid = readings.filter { $0.value.isFinite && $0.value > 0 && $0.date <= now }
        guard let latest = valid.max(by: { $0.date < $1.date }), now.timeIntervalSince(latest.date) <= 36 * 3600 else { return nil }
        let day = calendar.startOfDay(for: latest.date)
        let start = calendar.date(byAdding: .day, value: -28, to: day)!
        let bucket = calendar.component(.hour, from: latest.date) / 4
        let comparable = valid.filter {
            $0.sourceID == latest.sourceID && $0.date >= start && $0.date < day &&
            (!matchTime || calendar.component(.hour, from: $0.date) / 4 == bucket)
        }
        let days = Dictionary(grouping: comparable, by: { calendar.startOfDay(for: $0.date) })
        let daily = days.values.map { median($0.map(\.value)) }
        return HealthTrend(latest: latest, baseline: daily.count >= 14 ? median(daily) : nil, baselineDays: daily.count)
    }

    /// Reference, not a quota: in cohort studies the mortality benefit of daily steps levelled off
    /// around 5,000–7,000 steps (Ding 2025, observational).
    public static let stepsReference = 7000
    public static let stepsSourceIDs = ["daily-steps-2025"]
    /// Mean of complete daily totals (for example the last seven days). Invalid days are ignored.
    public static func averageSteps(dailyTotals: [Double]) -> Double? {
        let valid = dailyTotals.filter { $0.isFinite && $0 >= 0 }
        return valid.isEmpty ? nil : valid.reduce(0, +) / Double(valid.count)
    }
    public static func stepsContext(sevenDayAverage average: Double?) -> String {
        let reference = "In large cohort studies, lower mortality risk levelled off around 5,000–7,000 steps a day. About \(stepsReference.formatted()) is a useful reference, not a target you need to make up on one day; the studies show association, not cause."
        guard let average else { return reference }
        return "7-day average: \(Int(average.rounded()).formatted()) steps a day. " + reference
    }
    /// The steps card: the 7-day average against the reference first, today's partial count second.
    public static func stepsSummary(dailyTotals: [Double], today: Double?) -> (value: String?, detail: String) {
        let average = averageSteps(dailyTotals: dailyTotals)
        let value = average.map { Int($0.rounded()).formatted() + " / " + stepsReference.formatted() }
        let todayText = "Today so far: " + (today.map { Int($0.rounded()).formatted() } ?? "—") + "."
        let rule = average.map { $0 >= Double(stepsReference) ? " Your week is at or above the reference." : " About \(Int((Double(stepsReference) - $0).rounded()).formatted()) a day below the reference." } ?? " Needs a few complete days of step records."
        return (value, todayText + rule)
    }
    /// Apple Watch cardio fitness (VO2max) is shown as a trend only; single estimates vary.
    public static let cardioFitnessNote = "Higher cardiorespiratory fitness is strongly associated with lower mortality. Watch estimates are best read as a trend over weeks, not as a single measurement."

    public static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    // Union intervals before summing: overlapping stages or duplicate workouts cannot add time twice.
    public static func duration(_ intervals: [HealthInterval], from start: Date, to end: Date) -> TimeInterval? {
        guard start < end else { return nil }
        let clipped = intervals.compactMap { interval -> HealthInterval? in
            let a = max(start, interval.start), b = min(end, interval.end)
            return a < b ? HealthInterval(start: a, end: b) : nil
        }.sorted { $0.start < $1.start }
        guard var current = clipped.first else { return nil }
        var seconds: TimeInterval = 0
        for interval in clipped.dropFirst() {
            if interval.start <= current.end { current = HealthInterval(start: current.start, end: max(current.end, interval.end)) }
            else { seconds += current.end.timeIntervalSince(current.start); current = interval }
        }
        return seconds + current.end.timeIntervalSince(current.start)
    }

    // A noon-to-noon window accommodates overnight sleep. In-bed and awake samples are excluded by the reader.
    public static func sleepHours(_ intervals: [HealthInterval], daysAgo: Int = 0, now: Date = Date(), calendar: Calendar = .current) -> Double? {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
        let start = calendar.date(byAdding: .day, value: -1, to: noon)!
        return duration(intervals, from: start, to: min(noon, now)).map { $0 / 3600 }
    }

    public static func advice(checkIn: DailyCheckIn?, sleep: [HealthInterval], needsSymptomReview: Bool, recentDecline: Bool, now: Date = Date(), calendar: Calendar = .current) -> DailyHealthAdvice {
        let feeling = checkIn.flatMap { calendar.isDate($0.date, inSameDayAs: now) && $0.date <= now ? $0.feeling : nil }
        if needsSymptomReview || feeling == .pain || feeling == .unwell {
            return .init(title: "Review how you feel first", detail: "You reported pain or feeling unwell. Review your symptoms before training; watch readings cannot clear you to exercise.", action: .symptoms)
        }
        let shortNights = (0...1).allSatisfy { sleepHours(sleep, daysAgo: $0, now: now, calendar: calendar).map { $0 < 7 } ?? false }
        if feeling == .tired {
            return .init(title: "Consider an easier session", detail: shortNights ? "You feel tired, and the last two sleep windows each contain less than seven hours of recorded sleep. If those records are complete, an easier session may fit today." : "You reported feeling tired. Keep familiar targets, leave more repetitions in reserve and reassess during your warm-up.", action: .lighter)
        }
        if recentDecline {
            return .init(title: "Check recovery before building up", detail: "Your comparable workout records show a repeated performance decline. Review sleep, stress and effort before increasing the work.", action: .lighter)
        }
        if feeling == nil {
            return .init(title: "How are you feeling?", detail: shortNights ? "Two recent sleep windows each contain less than seven recorded hours. Confirm whether these are complete nights, then check how you feel." : "A quick check-in helps put your recent training and optional Apple Health readings in context.", action: .checkIn)
        }
        if let lastNight = sleepHours(sleep, daysAgo: 0, now: now, calendar: calendar), lastNight < 6 {
            return .init(title: "Start with your planned warm-up", detail: "Recorded sleep last night was under 6 hours. Train, skip PR attempts and keep your usual reps-in-reserve targets; check the record is a complete night.", action: .usual)
        }
        return .init(title: "Start with your planned warm-up", detail: shortNights ? "You feel ready, although recorded sleep was short. Check whether sleep tracking is complete and reassess effort as you warm up." : "You reported feeling ready. Follow your plan and adjust to your actual effort and comfort today.", action: .usual)
    }
}
