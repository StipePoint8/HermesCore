import Foundation

/// Estimated one-repetition maximum from a hard, low-rep set. Reps at a given %1RM differ by exercise
/// (Nuzzo 2024: bench ≈ 9 reps at 80 % and ≈ 14 at 70 %; leg press ≈ 13 at 80 % and ≈ 19 at 70 %).
/// Other exercises use the average of those two tables, labelled as a default, not as exercise-specific.
public enum StrengthEstimate {
    public enum Table: String, Sendable { case bench, legPress, generic }
    public static let sourceIDs = ["reps-at-percent"]
    /// (reps to failure, % of 1RM) anchors; linear between anchors.
    static let anchors: [Table: [(Double, Double)]] = [
        .bench: [(1, 100), (9, 80), (14, 70)],
        .legPress: [(1, 100), (13, 80), (19, 70)],
        .generic: [(1, 100), (11, 80), (16.5, 70)]
    ]
    public static func table(for exercise: Exercise) -> Table {
        if ["horizontalPress", "inclinePress"].contains(exercise.pattern) && exercise.id.contains("bench") { return .bench }
        if exercise.id.contains("leg-press") { return .legPress }
        return .generic
    }
    /// Percent of 1RM that the given reps-to-failure represent.
    public static func percent(repsToFailure reps: Double, table: Table) -> Double {
        let points = anchors[table]!
        if reps <= points[0].0 { return points[0].1 }
        for (a, b) in zip(points, points.dropFirst()) where reps <= b.0 {
            return a.1 + (b.1 - a.1) * (reps - a.0) / (b.0 - a.0)
        }
        let (a, b) = (points[points.count - 2], points[points.count - 1])
        return max(40, b.1 + (b.1 - a.1) * (reps - b.0) / (b.0 - a.0))
    }
    public struct Estimate: Equatable, Sendable {
        public let kilograms: Double
        public let low: Double
        public let high: Double
        public let table: Table
        public let date: Date
    }
    /// Only sets of 8 reps or fewer finished at 0–1 reps in reserve qualify; the range is ±5 % for
    /// sets of up to 5 reps to failure and ±10 % above that.
    public static func estimate(_ result: SetResult, exercise: Exercise) -> Estimate? {
        guard [.total, .perHand, .stack].contains(exercise.loadKind), !exercise.isControlPractice, result.loadKg > 0, result.reps <= 8,
              let rir = result.toFailure == true ? 0 : result.repsInReserve, rir <= 1 else { return nil }
        let toFailure = Double(result.reps + rir)
        let table = table(for: exercise)
        let value = result.loadKg / (percent(repsToFailure: toFailure, table: table) / 100)
        let spread = toFailure <= 5 ? 0.05 : 0.10
        return Estimate(kilograms: value, low: value * (1 - spread), high: value * (1 + spread), table: table, date: result.loggedAt)
    }
}

/// A personal record logged in a set. Assistance exercises count less assistance as better.
public struct PersonalRecord: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable { case loadAtReps, estimatedMax, repsAtLoad }
    public var id: String { exerciseID + kind.rawValue + "\(reps)" + "\(loadKg)" + date.description }
    public let exerciseID: String
    public let setup: String
    public let kind: Kind
    public let loadKg: Double
    public let reps: Int
    public let date: Date
    public func label(unit: WeightUnit) -> String {
        switch kind {
        case .loadAtReps: "Best weight for \(reps): \(unit.formatted(loadKg)) \(unit.rawValue)"
        case .estimatedMax: "Best estimated max: \(unit.formatted(loadKg)) \(unit.rawValue)"
        case .repsAtLoad: "Most reps at \(unit.formatted(loadKg)) \(unit.rawValue): \(reps)"
        }
    }
}

public enum PersonalRecords {
    struct Sample { let result: SetResult; let setup: String }
    static func samples(_ exerciseID: String, setup: String?, history: [WorkoutRecord], before date: Date) -> [SetResult] {
        history.flatMap { record in
            record.session.exercises.filter { $0.exerciseID == exerciseID && (setup == nil || $0.setup == setup) }.flatMap(\.completedSets)
        }.filter { $0.loggedAt < date }
    }
    static func better(_ a: Double, than b: Double, assistance: Bool) -> Bool { assistance ? a < b - 0.001 : a > b + 0.001 }

    /// PRs this set sets against every earlier set of the same exercise and setup (history plus `earlier`).
    public static func detect(_ result: SetResult, exercise: Exercise, setup: String, history: [WorkoutRecord], earlier: [SetResult] = []) -> [PersonalRecord] {
        guard !exercise.isControlPractice else { return [] }
        let prior = samples(exercise.id, setup: setup, history: history, before: result.loggedAt) + earlier.filter { $0.loggedAt <= result.loggedAt && $0 != result }
        guard !prior.isEmpty else { return [] }
        let assistance = exercise.loadKind == .assistance
        var found: [PersonalRecord] = []
        let weighted = exercise.loadKind != .bodyweight
        if weighted {
            let sameReps = prior.filter { $0.reps >= result.reps }.map(\.loadKg)
            if sameReps.allSatisfy({ better(result.loadKg, than: $0, assistance: assistance) }) && prior.contains(where: { $0.reps >= result.reps }) {
                found.append(.init(exerciseID: exercise.id, setup: setup, kind: .loadAtReps, loadKg: result.loadKg, reps: result.reps, date: result.loggedAt))
            }
            if let estimate = StrengthEstimate.estimate(result, exercise: exercise) {
                let best = prior.compactMap { StrengthEstimate.estimate($0, exercise: exercise)?.kilograms }.max()
                if let best, estimate.kilograms > best + 0.01 {
                    found.append(.init(exerciseID: exercise.id, setup: setup, kind: .estimatedMax, loadKg: estimate.kilograms, reps: result.reps, date: result.loggedAt))
                }
            }
        }
        let atLoad = prior.filter { abs($0.loadKg - result.loadKg) < 0.01 }
        if !atLoad.isEmpty, atLoad.allSatisfy({ result.reps > $0.reps }) {
            found.append(.init(exerciseID: exercise.id, setup: setup, kind: .repsAtLoad, loadKg: result.loadKg, reps: result.reps, date: result.loggedAt))
        }
        return found
    }
    /// Every PR across history, newest first.
    public static func all(history: [WorkoutRecord], catalog: Catalog) -> [PersonalRecord] {
        let sorted = history.sorted { $0.endedAt < $1.endedAt }
        var result: [PersonalRecord] = []
        var seen: [WorkoutRecord] = []
        for record in sorted {
            for item in record.session.exercises {
                guard let exercise = catalog.exercise(item.exerciseID) else { continue }
                var earlier: [SetResult] = []
                for set in item.completedSets {
                    result += detect(set, exercise: exercise, setup: item.setup, history: seen, earlier: earlier)
                    earlier.append(set)
                }
            }
            seen.append(record)
        }
        return result.sorted { $0.date > $1.date }
    }
}

/// Every logged set of one exercise, newest session first, with effort and dates.
public struct ExerciseHistoryRow: Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let setup: String
    public let setupKey: String
    public let sets: [SetResult]
    public let warmups: [SetResult]
    public let best: StrengthEstimate.Estimate?
}
public enum ExerciseHistory {
    public static func rows(for exerciseID: String, history: [WorkoutRecord], catalog: Catalog) -> [ExerciseHistoryRow] {
        guard let exercise = catalog.exercise(exerciseID) else { return [] }
        return history.sorted { $0.endedAt > $1.endedAt }.flatMap { record in
            record.session.exercises.filter { $0.exerciseID == exerciseID && !$0.completedSets.isEmpty }.map { item in
                ExerciseHistoryRow(id: item.id, date: record.endedAt, setup: item.stationName ?? item.setup, setupKey: item.setup, sets: item.completedSets, warmups: item.warmup, best: item.completedSets.compactMap { StrengthEstimate.estimate($0, exercise: exercise) }.max { $0.kilograms < $1.kilograms })
            }
        }
    }
    /// "Last time: 80 × 10, 10, 9 (RIR 2)" for the set card.
    public static func lastTimeLine(_ item: WorkoutExercise?, exercise: Exercise, unit: WeightUnit) -> String? {
        guard let item, !item.completedSets.isEmpty else { return nil }
        let sets = item.completedSets
        let reps = sets.map { String($0.reps) }.joined(separator: ", ")
        let loads = Set(sets.map { ($0.loadKg * 100).rounded() })
        let load: String
        if exercise.loadKind == .bodyweight { load = exercise.unweightedLabel }
        else if loads.count == 1 { load = unit.formatted(sets[0].loadKg) }
        else { load = sets.map { unit.formatted($0.loadKg) + "×" + String($0.reps) }.joined(separator: ", ") }
        let rirs = sets.compactMap(\.repsInReserve)
        let effort = rirs.isEmpty ? "" : " (RIR \(rirs.min()!)\(rirs.min() == rirs.max() ? "" : "–\(rirs.max()!)"))"
        return loads.count == 1 || exercise.loadKind == .bodyweight ? "Last time: \(load) × \(reps)\(effort)" : "Last time: \(load)\(effort)"
    }
}

/// Weekly fractional sets per muscle (direct 1, assisting 0.5) against the planner's band.
public struct WeeklyVolumeRow: Identifiable, Sendable {
    public var id: String { group.rawValue }
    public let group: MuscleGroup
    public let completed: Double
    public let planned: Double
    public let band: ClosedRange<Int>
    public var status: String {
        let total = completed + planned
        return total < Double(band.lowerBound) ? "below" : total > Double(band.upperBound) ? "above" : "in band"
    }
}
public enum WeeklyVolumeTable {
    public static func rows(state: AppState, catalog: Catalog, now: Date = Date(), calendar: Calendar = .current) -> [WeeklyVolumeRow] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return [] }
        let done = state.history.filter { $0.endedAt >= week.start && $0.endedAt < week.end }.map(\.session)
        let remaining = (state.plan?.sessions ?? []).filter { $0.date >= calendar.startOfDay(for: now) && $0.date < week.end && $0.completedRecordID == nil && !$0.skipped && $0.pausedReason == nil }.map(\.session)
        let completed = WeeklyVolume.fractionalSets(done.map(onlyCompleted), catalog: catalog)
        let planned = WeeklyVolume.fractionalSets(remaining, catalog: catalog)
        let band = WeeklyVolume.target(goal: state.profile?.goal ?? .balanced)
        return MuscleGroup.allCases.map { WeeklyVolumeRow(group: $0, completed: completed[$0, default: 0], planned: planned[$0, default: 0], band: band) }
    }
    static func onlyCompleted(_ session: TrainingSession) -> TrainingSession {
        var s = session
        for i in s.exercises.indices { s.exercises[i].sets = s.exercises[i].sets.filter { $0.actual != nil } }
        return s
    }
}

/// Strength versus bodyweight against competitive drug-tested powerlifters (van den Hoek 2024).
/// Only the 90th-percentile ratios for 18–35-year-olds are in the reviewed abstract, so that is the
/// only band shown; it is a reference, never a pass/fail standard.
public enum StrengthNorms {
    public static let sourceIDs = ["strength-norms"]
    public static let lifts: [(id: String, name: String)] = [("squat", "Squat"), ("bench-press", "Bench press"), ("deadlift", "Deadlift")]
    public static func ninetieth(_ lift: String, sex: ReferenceSex) -> Double? {
        switch (lift, sex) {
        case ("squat", .men): 2.83
        case ("bench-press", .men): 1.95
        case ("deadlift", .men): 3.25
        case ("squat", .women): 2.26
        case ("bench-press", .women): 1.35
        case ("deadlift", .women): 2.66
        default: nil
        }
    }
    public struct Row: Identifiable, Sendable {
        public var id: String { liftID }
        public let liftID: String
        public let name: String
        public let ratio: Double
        public let reference: Double
        public var text: String {
            "\(name): \(ratio.formatted(.number.precision(.fractionLength(2))))× bodyweight · 90th percentile of competitive drug-tested lifters aged 18–35: \(reference.formatted(.number.precision(.fractionLength(2))))×"
        }
    }
    public static func rows(state: AppState, catalog: Catalog) -> [Row] {
        guard let sex = state.profile?.referenceSex, let bodyweight = state.measurements.sorted(by: { $0.date < $1.date }).last(where: { $0.weightKg != nil })?.weightKg, bodyweight > 0 else { return [] }
        return lifts.compactMap { lift in
            guard let exercise = catalog.exercise(lift.id), let reference = ninetieth(lift.id, sex: sex) else { return nil }
            let best = state.history.flatMap { $0.session.exercises.filter { $0.exerciseID == lift.id }.flatMap(\.completedSets) }.compactMap { StrengthEstimate.estimate($0, exercise: exercise)?.kilograms }.max()
            return best.map { Row(liftID: lift.id, name: lift.name, ratio: $0 / bodyweight, reference: reference) }
        }
    }
}

/// Sets as CSV for spreadsheets: date, exercise, setup, set index, load kg, reps, RIR, warm-up flag.
public enum TrainingCSV {
    public static let header = "date,exercise,exercise_id,setup,set_index,load_kg,reps,rir,warmup"
    static func field(_ text: String) -> String {
        text.contains(where: { [",", "\"", "\n"].contains($0) }) ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
    }
    public static func export(history: [WorkoutRecord], catalog: Catalog) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = [header]
        for record in history.sorted(by: { $0.endedAt < $1.endedAt }) {
            for item in record.session.exercises {
                let name = catalog.exercise(item.exerciseID)?.name ?? item.exerciseID
                let setup = item.stationName ?? item.setup
                func line(_ result: SetResult, index: Int, warmup: Bool) -> String {
                    [formatter.string(from: result.loggedAt), field(name), item.exerciseID, field(setup), String(index), String(format: "%.3f", result.loadKg), String(result.reps), result.repsInReserve.map(String.init) ?? "", warmup ? "1" : "0"].joined(separator: ",")
                }
                for (index, result) in item.warmup.enumerated() { lines.append(line(result, index: index + 1, warmup: true)) }
                for (index, result) in item.completedSets.enumerated() { lines.append(line(result, index: index + 1, warmup: false)) }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
    /// Parses an exported file back into rows (used to verify the export; import is not offered).
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        for line in text.split(separator: "\n").dropFirst() {
            var fields: [String] = [], current = "", quoted = false
            var chars = Array(line)[...]
            while let c = chars.popFirst() {
                if c == "\"" { if quoted, chars.first == "\"" { current.append("\""); chars = chars.dropFirst() } else { quoted.toggle() } }
                else if c == "," && !quoted { fields.append(current); current = "" }
                else { current.append(c) }
            }
            fields.append(current)
            rows.append(fields)
        }
        return rows
    }
}
