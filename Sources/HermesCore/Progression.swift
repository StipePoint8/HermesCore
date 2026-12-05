import Foundation

/// What one comparable past session tells the next one. Ramp sets are never included.
public struct PastPerformance: Sendable {
    public let record: WorkoutRecord
    public let item: WorkoutExercise
    /// The hardest-load group (or sets marked as top sets).
    public let top: [(set: WorkoutSet, result: SetResult)]
    public let backoffs: [(set: WorkoutSet, result: SetResult)]
    public var topLoad: Double? { top.first?.result.loadKg }
    public var allWorking: [SetResult] { (top + backoffs).map(\.result) }
}

public extension PlanningEngine {
    /// Splits a saved exercise into its top group and back-offs. Without saved roles, the sets at the
    /// hardest load are the top group; for assistance machines, less assistance is harder.
    static func performance(_ pair: (WorkoutRecord, WorkoutExercise), exercise: Exercise) -> PastPerformance {
        let logged = pair.1.sets.compactMap { set in set.actual.map { (set: set, result: $0) } }.filter { ![.drop, .myo].contains($0.set.role ?? .working) }
        if logged.contains(where: { $0.set.role == .top }) {
            return PastPerformance(record: pair.0, item: pair.1, top: logged.filter { $0.set.role == .top }, backoffs: logged.filter { $0.set.role == .backoff })
        }
        let loads = logged.map(\.result.loadKg)
        guard let hardest = exercise.loadKind == .assistance ? loads.min() : loads.max() else {
            return PastPerformance(record: pair.0, item: pair.1, top: [], backoffs: [])
        }
        return PastPerformance(record: pair.0, item: pair.1, top: logged.filter { abs($0.result.loadKg - hardest) < 0.01 }, backoffs: logged.filter { abs($0.result.loadKg - hardest) >= 0.01 })
    }

    /// A miss: a top-group set ended two or more reps below its target with one rep or less left.
    /// A missing effort rating counts as close to the limit, because the reps already fell short.
    static func isMiss(_ p: PastPerformance) -> Bool {
        p.top.contains { $0.result.reps <= $0.set.target.reps - 2 && ($0.result.effectiveReserve ?? 0) <= 1 }
    }

    /// A saved starting weight applies to the first session on whichever setup the exercise resolves
    /// to (usual setup or a gym station); history on that setup takes over afterwards.
    static func startingLoad(for exercise: Exercise, profile: UserProfile?) -> Double? {
        profile?.knownLoads[exercise.id]
    }

    /// The scheme an exercise uses unless the lifter picked another one.
    static func scheme(for exercise: Exercise, goal: TrainingGoal, mainLift: Bool, profile: UserProfile?, override: ProgressionScheme? = nil) -> ProgressionScheme {
        if let override { return override }
        if let saved = profile?.progressionSchemes?[exercise.id] { return saved }
        return goal == .strength && mainLift && exercise.supportsHeavyStrengthRange ? .topSetBackoff : .double
    }

    /// Back-off sets sit 12.5 % under the top set (the −10–15 % band), 1 rep more, about 3 reps in reserve.
    static let backoffFactor = 0.875

    /// Picks today's target from the last comparable session. Rules, in order: pause and practice
    /// drills never progress; easier days hold; holds for an early finish, an easier last session, a
    /// gap of more than 14 days or more planned sets; poor technique on a loaded squat, hinge or press
    /// holds the load; two consecutive misses regress the load (−5 % compound, −10 % isolation) and
    /// restart the range, one miss holds; otherwise the scheme decides reps or load.
    func progression(for exercise: Exercise, setup: String, plannedSets: Int, history: [WorkoutRecord], knownLoad: Double?, readiness: Readiness, maintenance: Bool = false, goal: TrainingGoal = .balanced, mainLift: Bool = false, now: Date = Date(), profile: UserProfile? = nil, scheme requested: ProgressionScheme? = nil, rangeOverride: ClosedRange<Int>? = nil, deload: Bool = false) -> ProgressionDecision {
        let heavy = goal == .strength && mainLift && exercise.supportsHeavyStrengthRange
        let scheme = Self.scheme(for: exercise, goal: goal, mainLift: heavy, profile: profile, override: requested)
        let range = rangeOverride ?? exercise.repetitionRange(for: goal, mainLift: heavy)
        let repLow = range.lowerBound, repHigh = range.upperBound
        let unit = profile?.unit ?? .kg
        let threaded = goal == .strength && exercise.supportsHeavyStrengthRange
        var past = comparableHistory(for: exercise.id, setup: setup, in: history, mainLift: threaded ? heavy : nil)
        var fromLighterRange = false
        if heavy && past.isEmpty {
            // Moving into the heavy range is the safe direction: the old load is lighter than needed.
            past = comparableHistory(for: exercise.id, setup: setup, in: history, mainLift: false)
            fromLighterRange = !past.isEmpty
        }
        let performances = past.prefix(2).map { Self.performance($0, exercise: exercise) }
        let last = performances.first
        let top = last?.top ?? []
        let base = last?.topLoad ?? knownLoad ?? (exercise.loadKind == .bodyweight ? 0 : nil)
        let lastReps = top.map(\.result.reps).min()
        let familiarReps = min(repHigh, max(repLow, lastReps ?? repLow))
        let failureBlock = !exercise.isCompound && (profile?.failureBlocks?[exercise.id].map { now < $0 } ?? false)
        // Sets above 15 reps only count close to failure; a failure block takes isolation to 0.
        let baseReserve = failureBlock ? 0 : repHigh > 15 && !exercise.isControlPractice ? min(1, exercise.targetRepsInReserve) : exercise.targetRepsInReserve
        let reserve = readiness == .lighter || maintenance || deload ? 3 : baseReserve
        // A calibration offset corrects logged effort: positive means logged RIR runs low.
        let offset = max(-2, min(2, profile?.rirOffset ?? 0))
        let fmt: (Double) -> String = { unit.formatted($0) + " " + unit.rawValue }

        func decision(load: Double?, reps: Int, reason: String, rule: String, sources: [String], increased: Bool, regressed: Bool = false) -> ProgressionDecision {
            var d = ProgressionDecision(target: SetTarget(loadKg: load, reps: reps, repsInReserve: reserve), reason: reason, sources: sources, increased: increased)
            d.rule = rule; d.regressed = regressed; d.scheme = scheme
            if scheme == .topSetBackoff, exercise.loadKind != .bodyweight {
                let backoffLoad = load.map { LoadResolver.scaled($0, by: Self.backoffFactor, exercise: exercise, setup: setup, profile: profile) }
                d.backoff = SetTarget(loadKg: backoffLoad, reps: min(repHigh + 1, reps + 1), repsInReserve: max(reserve, 3))
            }
            return d
        }
        let hold = { (reason: String, rule: String, sources: [String]) in decision(load: base, reps: familiarReps, reason: reason, rule: rule, sources: sources, increased: false) }

        if readiness.shouldPause { return hold("Pause training and review your symptoms. A load change cannot tell what is causing pain or illness.", "Paused: review how you feel first.", []) }
        if setup == "Bodyweight session", let ladder = exercise.ladder, !(readiness == .lighter || maintenance || deload),
           let d = LadderEngine.current(track: ladder.trackKey, available: [exercise], history: history, startLevel: ladder.level, now: now, allowMove: false) {
            // Ladder rungs: the rung is chosen when the plan is made; at the start the reps follow the ladder.
            var reps = d.reps
            if LadderEngine.isNordic(exercise) { let n = LadderEngine.nordicExposures(history: history, catalog: catalog); if n < 4 { reps = n < 2 ? 3 : 5 } }
            let added = exercise.loadKind == .added ? (top.first?.result.loadKg ?? knownLoad ?? 0) : 0
            var result = ProgressionDecision(target: SetTarget(loadKg: exercise.loadKind == .bodyweight ? 0 : added, reps: reps, repsInReserve: d.reserve), reason: d.reason, sources: LadderEngine.sourceIDs.filter { catalog.sources([$0]).count == 1 }, increased: reps > (top.map(\.result.reps).min() ?? reps))
            result.rule = d.rule
            return result
        }
        if exercise.isControlPractice {
            var d = decision(load: 0, reps: repLow, reason: "Easy, precise repetitions. Control drills never add load automatically and never go to failure.", rule: "Practice drill: \(repLow) easy reps.", sources: catalog.rationale(for: exercise, goal: goal).specificSourceIDs, increased: false)
            d.target.repsInReserve = 4
            return d
        }
        if deload {
            let load = base.map { LoadResolver.scaled($0, by: 0.85, exercise: exercise, setup: setup, profile: profile) }
            return decision(load: load, reps: familiarReps, reason: "Deload week: same exercises and frequency, half the sets, about 15 % less load and 3 reps in reserve. It manages fatigue and joints; it is not a growth tactic.", rule: "Deload: −15 % load, RIR 3.", sources: ["deload", "deload-consensus", "deload-survey", "deload-untrained-2026"], increased: false)
        }
        if readiness == .lighter || maintenance { return hold("Familiar load with 3 good reps left. Adjust after the warm-up; no increase today.", "Easier day: same weight, RIR 3.", ["deload", "deload-survey", "fatigue-accumulation"]) }
        guard let last, !top.isEmpty else {
            if knownLoad != nil {
                return hold("This is the starting weight you saved, not a logged workout. Check it with your ramp sets and a first working set at \(reserve) reps in reserve.", "Starting weight you saved: \(knownLoad.map(fmt) ?? "").", ["acsm"])
            }
            return hold("First session on this setup. Use the ramp sets to find a weight that leaves about \(reserve) good reps at \(familiarReps). The next target builds from what you log.", "First session here: find a weight that leaves \(reserve) reps.", ["acsm"])
        }
        if fromLighterRange {
            return hold("On your strength goal this lift now leads the session with \(repLow)–\(repHigh) reps. Start from your last load and build across the ramp until \(repLow)–\(repHigh) reps leave about \(reserve) good reps. The next target builds from what you log.", "New heavy range: build from your last \(fmt(base ?? 0)).", ["prescription-network", "progression"])
        }
        let unrecorded = last.item.sets.contains { $0.actual == nil && !$0.skipped }
        let holdReason: (String, String)?
        if last.record.finishedEarly { holdReason = ("You finished the last session early. Repeat a familiar target; the completed part alone does not support an increase.", "Same target: last session ended early.") }
        else if last.record.readiness != .normal { holdReason = ("Your last session was an easier or paused day. Repeat a familiar target before building up.", "Same target: last time was an easier day.") }
        else if unrecorded { holdReason = ("Not all prescribed sets were recorded last time. Repeat the target and log the full work.", "Same target: some sets were not logged.") }
        else if now.timeIntervalSince(last.record.endedAt) > 14 * 86400 { holdReason = ("More than two weeks since this session. Check a familiar weight with your ramp before progressing.", "Same target: more than 14 days since last time.") }
        else if last.item.sets.count < plannedSets { holdReason = ("More sets are planned today than last time. Keep the load while you check this amount of work.", "Same weight: more sets than last time.") }
        else if last.item.techniqueRating == .poor && exercise.loadKind != .bodyweight && ["squat", "hinge", "horizontalPress", "inclinePress", "verticalPress"].contains(exercise.pattern) {
            holdReason = ("You rated last session's technique as poor. Technique gates load: repeat this weight, use the cue ladder on the technique card, and rate it again. If it stays poor, use the regression (goblet or empty-bar practice) until it rates good.", "Same weight: technique rated poor last time.")
        } else { holdReason = nil }
        if let holdReason { return hold(holdReason.0, holdReason.1, ["progression"]) }

        // Misses: two in a row regress the load; one holds it.
        if Self.isMiss(last), let base {
            if performances.count == 2, Self.isMiss(performances[1]) {
                let factor = exercise.isCompound ? 0.95 : 0.90
                let lowered = LoadResolver.scaled(base, by: exercise.loadKind == .assistance ? 1 / factor : factor, exercise: exercise, setup: setup, profile: profile)
                let percent = exercise.isCompound ? "5" : "10"
                return decision(load: lowered, reps: repLow, reason: "Two comparable sessions in a row fell 2 or more reps short of the target with 1 rep or less left. Lower the load by about \(percent) % (\(fmt(lowered))) and restart at \(repLow) reps; the range builds back from there.", rule: "−\(percent) % after two sessions 2+ reps short; restart at \(repLow).", sources: ["progression", "rir-accuracy"], increased: false, regressed: true)
            }
            let targetReps = min(repHigh, max(repLow, last.top.map(\.set.target.reps).max() ?? familiarReps))
            return decision(load: base, reps: targetReps, reason: "Last session fell 2 or more reps short of the target. Repeat the same weight and target once; a second miss in a row lowers the load.", rule: "Same weight: last time fell 2+ reps short.", sources: ["progression"], increased: false)
        }

        let limit = exercise.progressionReserve
        // Reported reserve is only trusted to gate sets of 12 reps or fewer; above that, reps at the load decide.
        let effortBlocked = top.contains { $0.result.reps <= 12 && ($0.result.effectiveReserve.map { $0 + offset } ?? limit) < limit }
        let allEffortLogged = top.allSatisfy { $0.result.repsInReserve != nil }
        let topHit = top.allSatisfy { $0.result.reps >= repHigh }

        switch scheme {
        case .linear:
            guard let base, exercise.loadKind != .bodyweight else { break }
            let fixed = repLow
            if top.allSatisfy({ $0.result.reps >= fixed }) && !effortBlocked {
                let next = LoadResolver.next(after: base, exercise: exercise, setup: setup, profile: profile, heavy: heavy, direction: exercise.loadKind == .assistance ? -1 : 1)
                return decision(load: next.kilograms, reps: fixed, reason: "Fixed reps: every set reached \(fixed). Add the smallest loadable step each session until a miss." + (next.note.map { " " + $0 } ?? ""), rule: "\(signed(next.kilograms - base, unit)) because every set hit \(fixed).", sources: ["progression", "progression-new"], increased: true)
            }
            return decision(load: base, reps: fixed, reason: "Fixed reps: repeat this weight until every set reaches \(fixed).", rule: "Same weight until every set hits \(fixed).", sources: ["progression"], increased: false)
        case .autoregulated:
            guard let base, exercise.loadKind != .bodyweight, let rir = top.compactMap(\.result.effectiveReserve).min() else { break }
            let target = exercise.targetRepsInReserve
            if rir >= target + 2 {
                let next = LoadResolver.next(after: base, exercise: exercise, setup: setup, profile: profile, heavy: heavy, direction: exercise.loadKind == .assistance ? -1 : 1)
                return decision(load: next.kilograms, reps: familiarReps, reason: "Your top set ended with \(rir) reps in reserve against a target of \(target). Add a step so effort lands on the target.", rule: "\(signed(next.kilograms - base, unit)) because the top set had \(rir) reps left.", sources: ["rpe-vs-percentage", "rir-accuracy"].filter { catalog.sources([$0]).count == 1 } + ["progression"], increased: true)
            }
            if rir + 2 <= target {
                let lower = LoadResolver.next(after: base, exercise: exercise, setup: setup, profile: profile, direction: exercise.loadKind == .assistance ? 1 : -1)
                return decision(load: lower.kilograms, reps: familiarReps, reason: "Your top set ended with \(rir) reps in reserve against a target of \(target). Take a step off so effort lands on the target.", rule: "\(signed(lower.kilograms - base, unit)) because the top set had only \(rir) left.", sources: ["rir-accuracy", "progression"], increased: false)
            }
        case .double, .topSetBackoff:
            break
        }

        if topHit, let base {
            if effortBlocked {
                return decision(load: base, reps: repHigh, reason: "Every set reached \(repHigh) reps, but at least one ended with no good reps left. On a free-weight compound, add weight once the top of the range comes with about one rep to spare. Repeat this load and aim for the same reps with cleaner technique.", rule: "Same weight: the top of the range came with no rep to spare.", sources: ["progression", "failure-trained", "failure-trained-strength", "rir-accuracy", "rir-drift"], increased: false)
            }
            if exercise.loadKind == .bodyweight {
                return hold("You reached the top of this range. Move to the next rung of the ladder rather than adding endless reps.", "Top of the range: move to the harder rung.", ["progression"])
            }
            let next = LoadResolver.next(after: base, exercise: exercise, setup: setup, profile: profile, heavy: heavy, direction: exercise.loadKind == .assistance ? -1 : 1)
            guard abs(next.kilograms - base) > 0.001 else { return hold("You reached the limit of the available assistance. Move to the next variation.", "No less assistance available: next variation.", ["progression"]) }
            let jump = abs(next.kilograms - base)
            if base > 0 && jump / base > 0.10 && exercise.loadKind != .assistance {
                // A coarse step (for example 2 kg on an 8 kg dumbbell) builds reps first, then jumps.
                let ceiling = repHigh + (heavy ? 2 : Self.repExtension)
                let best = lastReps ?? repHigh
                if best < ceiling {
                    let reps = min(ceiling, best + 1)
                    return decision(load: base, reps: reps, reason: "Every set reached the top of the range, but the next loadable step (\(fmt(next.kilograms))) is more than 10 % of this load. Build reps first: aim for \(reps), up to \(ceiling), then move to \(fmt(next.kilograms)) and restart at \(repLow). Short trials found gains from increasing reps or load. The 10 % cutoff is a Hermes rule.", rule: "Build to \(ceiling) reps before the \(signed(jump, unit)) jump.", sources: ["progression", "progression-new"], increased: true)
                }
                return decision(load: next.kilograms, reps: repLow, reason: "You reached \(ceiling) reps, the extended ceiling for this weight. Move to \(fmt(next.kilograms)) and restart at \(repLow) reps; expect the first set to feel harder.", rule: "\(signed(jump, unit)) after building to \(ceiling) reps.", sources: ["progression", "progression-new"], increased: true)
            }
            let effort: String
            if allEffortLogged { effort = exercise.isFreeWeightCompound ? " with at least one good rep left" : "; finishing close to your limit is fine on this machine or isolation movement" }
            else { effort = ". Effort was not recorded on every set, so reaching the top of the range decides this step" }
            let reps = scheme == .topSetBackoff ? repLow : min(repHigh, repLow + 2)
            let what = scheme == .topSetBackoff ? "The top set reached \(repHigh) reps" : "All prescribed sets reached \(repHigh) reps"
            let ruleEffort = allEffortLogged ? " at RIR ≥ \(limit)" : ""
            return decision(load: next.kilograms, reps: reps, reason: "\(what)\(effort). Next: \(fmt(next.kilograms))\(exercise.loadKind == .assistance ? " of assistance" : "") for \(reps) reps; the first working set checks whether it fits today." + (next.note.map { " " + $0 } ?? ""), rule: "\(signed(next.kilograms - base, unit)) because \(scheme == .topSetBackoff ? "the top set" : "every set") hit \(repHigh)\(ruleEffort).", sources: ["progression", "progression-new", "progressive-overload-2026", "failure-trained", "failure-meta"], increased: true)
        }
        let nextReps = min(repHigh, familiarReps + 1)
        return decision(load: base, reps: nextReps, reason: "Keep the load and aim for one more rep within the range, leaving about \(reserve) good \(reserve == 1 ? "rep" : "reps"). The load goes up when every prescribed set reaches \(repHigh).", rule: nextReps > familiarReps ? "Same weight, +1 rep: aim for \(nextReps)." : "Same weight: aim for \(nextReps) on every set.", sources: ["progression", "progression-new"], increased: nextReps > familiarReps)
    }

    /// Per-set targets for a decision: top set plus back-offs, or one target for every set.
    static func targets(for decision: ProgressionDecision, sets: Int) -> [(SetTarget, SetRole?)] {
        guard sets > 0 else { return [] }
        if let backoff = decision.backoff, decision.scheme == .topSetBackoff {
            return [(decision.target, .top)] + Array(repeating: (backoff, .backoff), count: max(0, sets - 1))
        }
        return Array(repeating: (decision.target, nil), count: sets)
    }
}

func signed(_ deltaKg: Double, _ unit: WeightUnit) -> String {
    (deltaKg >= 0 ? "+" : "−") + unit.formatted(abs(deltaKg)) + " " + unit.rawValue
}
