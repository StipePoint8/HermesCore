import Foundation

public struct StrengthPoint: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let value: Double
    public let reps: Int
}

/// Actual performance only: one exercise, one setup, and (for loaded work) one rep count.
public struct StrengthTrend: Sendable {
    public let points: [StrengthPoint]
    public let repetitions: Int?
    public let usesRepetitions: Bool
    public let lessIsMore: Bool

    public init(exercise: Exercise, setup: String, history: [WorkoutRecord]) {
        let sessions = history.sorted { $0.endedAt < $1.endedAt }.compactMap { record -> (WorkoutRecord, [SetResult])? in
            let sets = record.session.exercises.filter { $0.exerciseID == exercise.id && $0.setup == setup }.flatMap(\.completedSets)
            return sets.isEmpty ? nil : (record, sets)
        }
        usesRepetitions = exercise.loadKind == .bodyweight
        lessIsMore = exercise.loadKind == .assistance
        let latestBest = sessions.last?.1.sorted { a, b in
            if a.loadKg == b.loadKg { return a.reps > b.reps }
            return exercise.loadKind == .assistance ? a.loadKg < b.loadKg : a.loadKg > b.loadKg
        }.first
        repetitions = usesRepetitions ? nil : latestBest?.reps
        let repCount = repetitions
        points = sessions.compactMap { record, sets in
            if exercise.loadKind == .bodyweight, let best = sets.map(\.reps).max() {
                return StrengthPoint(id: record.id, date: record.endedAt, value: Double(best), reps: best)
            }
            let matching = sets.filter { $0.reps == repCount }
            let best = exercise.loadKind == .assistance ? matching.map(\.loadKg).min() : matching.map(\.loadKg).max()
            return best.map { StrengthPoint(id: record.id, date: record.endedAt, value: $0, reps: repCount ?? 0) }
        }
    }
}

public struct TrainingWeekSummary: Sendable {
    public let start: Date
    public let end: Date
    public let sessions: Int
    public let workingSets: Int
    public let trainingDays: Int
    public let cardioMinutes: Double
    public init(history: [WorkoutRecord], now: Date = Date(), calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: now)
        start = calendar.date(byAdding: .day, value: -(PlanningEngine.isoWeekday(now, calendar: calendar) - 1), to: day) ?? day
        end = calendar.date(byAdding: .day, value: 7, to: start) ?? now
        let periodStart = start, periodEnd = end
        let records = history.filter { $0.endedAt >= periodStart && $0.endedAt < periodEnd && $0.endedAt <= now && (!$0.session.exercises.flatMap(\.completedSets).isEmpty || ($0.cardioMinutes ?? 0) > 0) }
        sessions = records.count
        workingSets = records.reduce(0) { $0 + $1.session.exercises.flatMap(\.completedSets).count }
        trainingDays = Set(records.map { calendar.startOfDay(for: $0.endedAt) }).count
        cardioMinutes = records.reduce(0) { $0 + ($1.cardioMinutes ?? 0) }
    }
}

/// A deliberately narrow, user-reviewed report. No profile, symptoms, body measurements or Health data.
public enum CoachTrainingReport {
    public static func make(state: AppState, catalog: Catalog, days: Int, now: Date = Date(), calendar: Calendar = .current) -> String {
        let start = calendar.date(byAdding: .day, value: -(max(1, min(days, 90)) - 1), to: calendar.startOfDay(for: now)) ?? now
        let records = state.history.filter { $0.endedAt >= start && $0.endedAt <= now }.sorted { $0.endedAt < $1.endedAt }
        let unit = state.profile?.unit ?? .kg
        var lines = ["HERMES · TRAINING REVIEW", "\(start.formatted(date: .abbreviated, time: .omitted)) – \(now.formatted(date: .abbreviated, time: .omitted))", "\(records.count) saved \(records.count == 1 ? "session" : "sessions") · loads in \(unit.rawValue)", "Shared manually by the athlete. Missing logs do not mean missed training.", ""]
        for record in records {
            lines += ["\(record.endedAt.formatted(date: .abbreviated, time: .omitted)) · \(record.session.title)" + (record.finishedEarly ? " · finished early" : "")]
            for item in record.session.exercises where !item.completedSets.isEmpty {
                let exercise = catalog.exercise(item.exerciseID)
                // Share a readable setup name, never a private station note.
                let setupName = item.stationName ?? state.profile?.gymStations?.first(where: { $0.historyKey == item.setup })?.name ?? item.setup
                lines += ["  \(exercise?.name ?? item.exerciseID) · \(setupName)"]
                for (index, set) in item.sets.enumerated() where set.actual != nil {
                    guard let actual = set.actual else { continue }
                    let weight = exercise?.loadKind == .bodyweight ? (exercise?.unweightedShortLabel ?? "BW") : unit.formatted(actual.loadKg) + " " + unit.rawValue
                    lines += ["    Set \(index + 1): \(weight) × \(actual.reps) · reps left: \(actual.repsInReserve.map(String.init) ?? "not recorded")"]
                }
            }
            if let minutes = record.cardioMinutes { lines += ["  Cardio: \(minutes.formatted()) min · \(record.cardioEffort)"] }
            lines += [""]
        }
        if records.isEmpty { lines += ["No saved sessions in this period."] }
        lines += ["Review together: What felt repeatable? What needs adjusting next week?", "This report contains training records, not a medical assessment. It excludes Health readings, body measurements, symptom check-ins and private profile notes."]
        return lines.joined(separator: "\n")
    }
}
