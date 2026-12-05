import Foundation

public struct TrainingInsight: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case recovery, availability, plateau, deload, calibration, screen }
    public let id: String
    public let kind: Kind
    public let title: String
    public let detail: String
    public let sourceIDs: [String]
    public let proposedDays: Int?
    /// Plateau insights: the exercise and the one-tap options.
    public var exerciseID: String? = nil
    public var options: [Plateau.Option] = []
}

public extension PlanningEngine {
    /// Conservative review prompts. These do not diagnose fatigue or change a programme silently.
    func insights(for state: AppState, now: Date = Date(), calendar: Calendar = .current) -> [TrainingInsight] {
        var insights: [TrainingInsight] = []
        guard let profile = state.profile else { return insights }
        let recent = state.history.filter { $0.endedAt <= now && now.timeIntervalSince($0.endedAt) <= 42 * 86400 }
        let keys = Set(recent.flatMap { $0.session.exercises.map { $0.exerciseID + "|" + $0.setup } })
        for key in keys.sorted() {
            let pieces = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard pieces.count == 2, let exercise = catalog.exercise(pieces[0]) else { continue }
            let samples = Array(comparableHistory(for: pieces[0], setup: pieces[1], in: recent).prefix(3))
            guard samples.count == 3, samples.allSatisfy({ $0.0.readiness == .normal && !$0.0.finishedEarly && $0.1.sets.allSatisfy { $0.actual != nil && !$0.skipped } }), let reference = samples[2].1.completedSets.first else { continue }
            // Only compare the same external load. A deliberate change of load is not evidence of decline.
            guard samples.flatMap({ $0.1.completedSets }).allSatisfy({ abs($0.loadKg - reference.loadKg) < 0.01 }), exercise.loadKind != .bodyweight, let usual = samples[2].1.completedSets.map(\.reps).min() else { continue }
            let lowerTwice = samples.prefix(2).allSatisfy { sample in
                guard let reps = sample.1.completedSets.map(\.reps).min() else { return false }
                return reps <= usual - 2 && sample.1.completedSets.contains { ($0.repsInReserve ?? 10) <= 1 }
            }
            if lowerTwice {
                insights.append(TrainingInsight(id: "recovery-" + key, kind: .recovery, title: "Check recovery before building up.", detail: "Your last two \(exercise.name.lowercased()) sessions had fewer repetitions at the same weight, with some sets close to your limit. Check sleep, food, stress, rest between sets and comfort. Consider a lighter session if it fits how you feel. This pattern cannot tell us whether you are tired or ill.", sourceIDs: ["deload", "acsm"], proposedDays: nil))
                break
            }
        }
        insights += experiencedInsights(for: state, profile: profile, now: now, calendar: calendar)
        guard state.travel == nil, profile.strengthDays >= 3, let plan = state.plan else { return insights }
        let monday = calendar.date(byAdding: .day, value: -(Self.isoWeekday(now, calendar: calendar) - 1), to: calendar.startOfDay(for: now))!
        var counts: [Int] = []
        for week in 1...3 {
            let start = calendar.date(byAdding: .day, value: -7 * week, to: monday)!
            let end = calendar.date(byAdding: .day, value: 7, to: start)!
            let planned = plan.sessions.filter { $0.date >= start && $0.date < end && $0.session.kind == .strength && $0.pausedReason == nil }
            // Missing logs remain unknown. Ask only after three fully reviewed weeks.
            guard planned.count >= profile.strengthDays, planned.allSatisfy({ $0.completedRecordID != nil || $0.skipped }) else { return insights }
            counts.append(planned.filter { $0.completedRecordID != nil }.count)
        }
        let achievable = Int((Double(counts.reduce(0, +)) / 3).rounded())
        if (1..<profile.strengthDays).contains(achievable), counts.allSatisfy({ $0 < profile.strengthDays }) {
            insights.append(TrainingInsight(id: "availability-review", kind: .availability, title: "Make the plan fit your real week.", detail: "Across three weeks with every session reviewed, you completed about \(achievable) strength days per week against a plan of \(profile.strengthDays). Consider \(achievable) repeatable days and review the split. This is a planning prompt, not a judgement of missing logs. You choose whether to change anything.", sourceIDs: ["splits"], proposedDays: achievable))
        }
        return insights
    }
}

public extension PlanningEngine {
    /// Deload, plateau and calibration prompts for trained lifters. Each one names its rule and offers
    /// one-tap actions; nothing changes until the lifter taps.
    func experiencedInsights(for state: AppState, profile: UserProfile, now: Date = Date(), calendar: Calendar = .current) -> [TrainingInsight] {
        var result: [TrainingInsight] = []
        if !DeloadRules.isActive(state, on: now) {
            let lifts = DeloadRules.triggeredLifts(history: state.history, engine: self, now: now)
            if lifts.count >= 2 {
                result.append(TrainingInsight(id: "deload-performance", kind: .deload, title: "Make this week a deload.", detail: "Reps fell 2 or more short at 1 rep or less in reserve, two sessions in a row, on \(lifts.prefix(3).joined(separator: ", ")). Deload: same exercises and days, half the sets, about 15 % less load, 3 reps in reserve, for 7 days. It manages fatigue and joints; it is not a growth tactic.", sourceIDs: ["deload-survey", "deload-consensus", "deload-untrained-2026"], proposedDays: DeloadRules.days))
            } else if DeloadRules.soreness72h(state: state, now: now) {
                result.append(TrainingInsight(id: "deload-soreness", kind: .deload, title: "Soreness or joint ache for more than 3 days.", detail: "A report has stayed sore for more than 72 hours. A deload week (half the sets, about 15 % less load) is one option; if it is pain rather than soreness, use Pain & safety first.", sourceIDs: ["deload-survey", "damage-hypertrophy"], proposedDays: DeloadRules.days))
            } else if let first = state.history.map(\.endedAt).min(), now.timeIntervalSince(max(first, state.deloadUntil ?? first)) > 42 * 86400, state.history.filter({ now.timeIntervalSince($0.endedAt) < 14 * 86400 && $0.session.kind == .strength }).count >= 4 {
                result.append(TrainingInsight(id: "deload-optional", kind: .deload, title: "Six or more hard weeks in a row.", detail: "Nothing in your log calls for a lighter week. If joints or motivation want one, a deload is one tap; it is optional, not scheduled.", sourceIDs: ["deload-survey"], proposedDays: DeloadRules.days))
            }
        }
        let recent = state.history.filter { now.timeIntervalSince($0.endedAt) <= 42 * 86400 }
        let keys = Set(recent.flatMap { $0.session.exercises.filter { !$0.completedSets.isEmpty }.map { $0.exerciseID + "|" + $0.setup } })
        let available = catalog.available(to: profile)
        for key in keys.sorted() {
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, let exercise = catalog.exercise(parts[0]), exercise.loadKind != .bodyweight, !exercise.isControlPractice,
                  Plateau.detect(exercise: exercise, setup: parts[1], history: recent, engine: self) else { continue }
            let options = Plateau.options(for: exercise, available: available)
            guard !options.isEmpty else { continue }
            var insight = TrainingInsight(id: "plateau-" + key, kind: .plateau, title: "\(exercise.name) has stalled.", detail: "Three comparable sessions with no gain in reps or load at the same effort. Change exactly one thing; a deload only if the deload rule fires.", sourceIDs: ["volume-progression-women", "partials-length-meta", "progression"], proposedDays: nil)
            insight.exerciseID = exercise.id; insight.options = options
            result.append(insight)
            break
        }
        if ScreenEvaluator.rescreenDue(state.screenResults ?? [], now: now) {
            let never = (state.screenResults ?? []).isEmpty
            let areas = state.profile?.priorityScreenAreas ?? []
            let flagged = MovementLibrary.shared.onboardingScreens.filter { areas.contains($0.area) }
            if never && !flagged.isEmpty {
                result.append(TrainingInsight(id: "screen", kind: .screen, title: "Screen your \(areas.joined(separator: " and ")) first.", detail: "Flagged for your first session: " + flagged.map(\.name).joined(separator: ", ") + ". About 5 minutes; the warm-up then mobilises only what fails. The other screens can follow one at a time.", sourceIDs: ["su-hip-mobility-1", "su-ankle-1", "su-knee-stability"], proposedDays: nil))
            } else {
                result.append(TrainingInsight(id: "screen", kind: .screen, title: never ? "Screen before you correct." : "Time to re-screen.", detail: never ? "Fifteen short movement checklists show what is restricted, so the warm-up mobilises only that. Optional; about 10–15 minutes, one screen at a time is fine." : "Eight weeks since your last screens. Retest them so the warm-up keeps only what still helps.", sourceIDs: ["su-ankle-1", "su-hip-mobility-1", "su-knee-stability"], proposedDays: nil))
            }
        }
        if RIRCalibration.isDue(state, now: now) && state.history.count >= 6 {
            result.append(TrainingInsight(id: "rir-calibration", kind: .calibration, title: "Calibrate your reps in reserve.", detail: "On one machine or isolation set: note where you would normally stop and how many reps you think are left, then keep going to failure. Hermes stores the difference and corrects your logged effort by it. Every 4–6 weeks.", sourceIDs: ["rir-drift", "rir-underprediction", "rir-trainability"], proposedDays: nil))
        }
        return result
    }
}
