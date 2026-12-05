import Foundation

/// Rest in force by goal, exercise type and set job (research-strength rows 6 and §3.6).
public enum RestPolicy {
    /// Planned rest for an exercise on a goal. Free-weight compounds 180 s (150 s on muscle goals),
    /// machine compounds 120 s, isolation 60–90 s (75 s on muscle goals). Strength top sets get
    /// 240 s and back-offs 150 s at log time.
    public static func planned(for exercise: Exercise, goal: TrainingGoal) -> Int {
        if exercise.isControlPractice { return exercise.restSeconds }
        switch goal {
        case .muscle, .fatLoss:
            if exercise.isFreeWeightCompound { return 150 }
            if exercise.isCompound { return 120 }
            return exercise.loadKind == .bodyweight ? min(exercise.restSeconds, 90) : 75
        case .strength:
            if exercise.isFreeWeightCompound { return 180 }
            if exercise.isCompound { return 120 }
            return 90
        case .balanced:
            return exercise.restSeconds
        }
    }
    public static let topSetSeconds = 240
    public static let backoffSeconds = 150
}

/// Volume accounting and the per-session cap (≈10–12 fractional sets per muscle per session).
public enum SessionVolumeCap {
    public static let perSessionCap = 12.0
    /// Fractional sets one set adds: direct 1, assisting 0.5; drop and myo-rep clusters count about 2.
    public static func credit(_ set: WorkoutSet) -> Double { [.drop, .myo].contains(set.role ?? .working) ? 2 : 1 }
    public static func fractional(_ items: [WorkoutExercise], catalog: Catalog) -> [MuscleGroup: Double] {
        var result: [MuscleGroup: Double] = [:]
        for item in items where !item.omitted {
            guard let exercise = catalog.exercise(item.exerciseID) else { continue }
            let sets = item.sets.filter { $0.actual != nil || !$0.skipped }.reduce(0.0) { $0 + credit($1) }
            for g in exercise.muscleInvolvement.direct { result[g, default: 0] += sets }
            for g in exercise.muscleInvolvement.assisting { result[g, default: 0] += sets / 2 }
        }
        return result
    }
    /// Removes sets from the latest exercises that push a muscle over the cap; a muscle needing more
    /// work gets it on another day.
    public static func apply(_ items: inout [WorkoutExercise], catalog: Catalog, cap: Double = perSessionCap) {
        var guardCount = 0
        while guardCount < 40, let over = fractional(items, catalog: catalog).first(where: { $0.value > cap + 0.001 })?.key {
            guardCount += 1
            guard let index = items.indices.reversed().first(where: { i in
                items[i].sets.count > 1 && (catalog.exercise(items[i].exerciseID)?.muscleInvolvement.direct.contains(over) == true || catalog.exercise(items[i].exerciseID)?.muscleInvolvement.assisting.contains(over) == true)
            }) else { break }
            items[index].sets.removeLast()
            items[index].programmingReason = (items[index].programmingReason ?? "") + " One set moved off today: \(over.name.lowercased()) already has about \(Int(cap)) sets in this session."
        }
    }
}

/// Plateau: three comparable sessions with no rep or load gain at the same effort. Change exactly
/// one variable; a deload only when the deload trigger fires.
public enum Plateau {
    public enum Option: String, CaseIterable, Identifiable, Sendable {
        case moreSets = "Add 2 sets a week for this muscle"
        case lengthened = "Switch to a lengthened-range variation"
        case failureBlock = "Two weeks closer to failure"
        public var id: String { rawValue }
    }
    /// Lengthened-position alternatives (seated leg curl, overhead triceps, incline curl, deep paused
    /// calf raise, leg extension from deep flexion).
    public static let lengthened: [String: String] = [
        "lying-leg-curl": "leg-curl", "standing-leg-curl": "leg-curl", "kneeling-leg-curl": "leg-curl", "band-curl": "leg-curl",
        "triceps": "overhead-cable-extension", "rope-pushdown": "overhead-cable-extension", "machine-triceps-extension": "overhead-cable-extension",
        "db-curl": "incline-db-curl", "barbell-curl": "incline-db-curl", "cable-curl": "incline-db-curl", "ez-curl": "incline-db-curl",
        "seated-calf-raise": "calf-raise", "db-calf": "calf-raise", "machine-standing-calf": "calf-raise"
    ]
    public static func detect(exercise: Exercise, setup: String, history: [WorkoutRecord], engine: PlanningEngine) -> Bool {
        let past = Array(engine.comparableHistory(for: exercise.id, setup: setup, in: history).prefix(3)).map { PlanningEngine.performance($0, exercise: exercise) }
        guard past.count == 3, past.allSatisfy({ !$0.top.isEmpty && $0.record.readiness == .normal && !$0.record.finishedEarly }) else { return false }
        func score(_ p: PastPerformance) -> (Double, Int) {
            let load = p.topLoad ?? 0
            return (exercise.loadKind == .assistance ? -load : load, p.top.map(\.result.reps).reduce(0, +))
        }
        let newest = score(past[0]), middle = score(past[1]), oldest = score(past[2])
        let noGain = newest.0 <= oldest.0 + 0.001 && newest.1 <= oldest.1 && middle.0 <= oldest.0 + 0.001 && middle.1 <= oldest.1
        let rir = past.map { $0.top.compactMap(\.result.effectiveReserve).min() }
        let sameEffort = rir.allSatisfy { $0 == nil } || Set(rir.compactMap { $0 }).count <= 1 || (rir.compactMap { $0 }.max()! - rir.compactMap { $0 }.min()!) <= 1
        return noGain && sameEffort
    }
    public static func options(for exercise: Exercise, available: [Exercise]) -> [Option] {
        var result: [Option] = []
        if !exercise.muscleInvolvement.direct.isEmpty { result.append(.moreSets) }
        if let alt = lengthened[exercise.id], available.contains(where: { $0.id == alt }) { result.append(.lengthened) }
        if !exercise.isCompound { result.append(.failureBlock) }
        return result
    }
}

/// Deload triggers: (a) two sessions in a row with reps down by 2 or more at ≤1 RIR on at least two
/// lifts, (b) joint ache or soreness reported for more than 72 hours, (c) the lifter's own choice.
/// Format: same exercises and frequency, half the sets, about −15 % load and RIR 3, 5–7 days.
public enum DeloadRules {
    public static let days = 7
    public static func setCount(_ planned: Int) -> Int { max(1, Int((Double(planned) / 2).rounded(.up))) }
    public static func triggeredLifts(history: [WorkoutRecord], engine: PlanningEngine, now: Date = Date()) -> [String] {
        let recent = history.filter { now.timeIntervalSince($0.endedAt) <= 28 * 86400 }
        var lifts: [String] = []
        let keys = Set(recent.flatMap { $0.session.exercises.map { $0.exerciseID + "|" + $0.setup } })
        for key in keys.sorted() {
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, let exercise = engine.catalog.exercise(parts[0]), exercise.loadKind != .bodyweight else { continue }
            let past = Array(engine.comparableHistory(for: parts[0], setup: parts[1], in: recent).prefix(2)).map { PlanningEngine.performance($0, exercise: exercise) }
            if past.count == 2, past.allSatisfy(PlanningEngine.isMiss) { lifts.append(exercise.name) }
        }
        return lifts
    }
    public static func soreness72h(state: AppState, now: Date = Date()) -> Bool {
        let reports = (state.muscleCheckIns ?? [:]).values.map { $0 } + (state.anatomyCheckIns ?? [:]).values.map { $0 }
        // A sore or painful report that is still the latest one after 72 hours.
        return reports.contains { ($0.feeling == .sore || $0.feeling == .painful) && now.timeIntervalSince($0.date) > 72 * 3600 && now.timeIntervalSince($0.date) < 7 * 86400 }
    }
    public static func isActive(_ state: AppState, on date: Date = Date()) -> Bool { state.deloadUntil.map { date < $0 } ?? false }
}

/// RIR calibration: a machine or isolation set taken to failure after noting where you would
/// normally stop. The offset is how many reps you underestimate (positive) or overestimate.
public struct RIRCalibration: Codable, Equatable, Sendable {
    public let date: Date
    public let exerciseID: String
    public let predictedReserve: Int
    public let stopReps: Int
    public let failureReps: Int
    public var offset: Int { (failureReps - stopReps) - predictedReserve }
    public init(date: Date = Date(), exerciseID: String, predictedReserve: Int, stopReps: Int, failureReps: Int) {
        self.date = date; self.exerciseID = exerciseID; self.predictedReserve = predictedReserve; self.stopReps = stopReps; self.failureReps = failureReps
    }
    /// Offered every 4–6 weeks (here: 35 days) when today's session has a machine or isolation exercise.
    public static func isDue(_ state: AppState, now: Date = Date()) -> Bool {
        guard let last = state.rirCalibrations?.map(\.date).max() else { return state.history.count >= 6 }
        return now.timeIntervalSince(last) >= 35 * 86400
    }
    public static func candidate(in session: TrainingSession, catalog: Catalog) -> WorkoutExercise? {
        session.exercises.last { item in catalog.exercise(item.exerciseID).map { !$0.isFreeWeightCompound && !$0.isControlPractice && $0.loadKind != .bodyweight } == true && !item.isResolved }
    }
    public var summary: String {
        offset == 0 ? "Your reps-in-reserve estimate matched failure exactly." : offset > 0 ? "You had \(offset) more \(offset == 1 ? "rep" : "reps") than you predicted: your logged RIR runs low, which is common." : "You had \(-offset) fewer \(offset == -1 ? "rep" : "reps") than you predicted; leave a little more in reserve on compounds."
    }
}

/// Effort rules that warn rather than block.
public enum EffortRules {
    /// Never take squat, bench or deadlift work sets to 0 RIR on a strength goal (every-set failure
    /// gave almost no strength gain in trained men).
    public static func warning(exercise: Exercise, goal: TrainingGoal, reserve: Int?) -> String? {
        guard goal == .strength, reserve == 0, exercise.isFreeWeightCompound, ["squat", "hinge", "horizontalPress"].contains(exercise.pattern) else { return nil }
        return "Strength goal: keep squat, bench and deadlift work sets at 1 rep or more in reserve; failure on every set costs strength gains."
    }
    /// A set above 15 reps, or on a bodyweight rung, only counts as a working set at 0–1 RIR.
    public static func counts(_ result: SetResult, exercise: Exercise) -> Bool {
        guard result.reps > 15 || exercise.loadKind == .bodyweight, !exercise.isControlPractice, let rir = result.effectiveReserve else { return true }
        return rir <= 1 || (exercise.loadKind == .bodyweight && rir <= 2 && result.reps <= 15)
    }
}

/// Time-saving intensifiers for sessions under 45 minutes, on machines and isolation only.
public enum Intensifier: String, Codable, Sendable {
    case dropSet, myoReps, restPause, lengthenedPartials
    public var detail: String {
        switch self {
        case .dropSet: "Last set: reach 0–1 reps in reserve, drop the weight 20–25 %, go again, then once more."
        case .myoReps: "Myo-rep match: one activation set to 0–1 RIR, then 3–5 mini-sets of 3–5 reps with about 15 s rest."
        case .restPause: "Rest-pause: reach 0–1 RIR, rest 15–20 s, continue for a few more reps, twice."
        case .lengthenedPartials: "Optional: after the last full rep, add partial reps in the stretched half until you cannot move it. Small, probably real advantage of the stretched range over the shortened; no proven advantage over full range."
        }
    }
    public static let sourceIDs = ["advanced-methods-nma", "drop-sets-meta", "myo-reps", "past-failure-partials", "partials-length-meta"]
    /// Marks the last set of up to two machine or isolation exercises as a drop set (~2 sets of work).
    public static func assign(_ items: inout [WorkoutExercise], catalog: Catalog, liftingMinutes: Int, maintenance: Bool) {
        guard liftingMinutes < 45, !maintenance else { return }
        var assigned = 0
        for i in items.indices.reversed() where assigned < 2 {
            guard items[i].mainLift != true, !items[i].sets.contains(where: { $0.role == .top }), let exercise = catalog.exercise(items[i].exerciseID), !exercise.isFreeWeightCompound, !exercise.isControlPractice, exercise.loadKind != .bodyweight, let last = items[i].sets.indices.last else { continue }
            items[i].sets[last].role = .drop
            items[i].programmingReason = (items[i].programmingReason ?? "") + " Short session: the last set is a drop set (" + Intensifier.dropSet.detail + ") It counts as about two sets."
            assigned += 1
        }
    }
}

/// Recovery and lifestyle rules (research-strength rows 15, 17–19): one sentence with the number,
/// the evidence and limits behind "Why".
public enum RecoveryRules {
    public static let all: [TrainingReason] = [
        .init(id: "sleep", title: "Sleep: 7 hours or more", detail: "After a night under about 6 hours: train, skip PR attempts, keep the usual reps-in-reserve targets.", evidence: "One night without sleep cut muscle protein synthesis by 18 % in a small crossover trial; consecutive short nights reduce multi-joint force more than single-joint force. Habitual 6.3 versus 7.8 hours gave the same training response in one weak trial.", sourceIDs: ["sleep-deprivation-mps", "sleep-strength-review", "sleep-duration"]),
        .init(id: "creatine", title: "Creatine monohydrate: 3–5 g a day", detail: "The one supplement worth a default mention: a small extra gain in lean mass and strength, also in trained lifters.", evidence: "Across 61 trials, creatine with resistance training added about 1.4 kg of fat-free mass; trained and untrained responses did not differ significantly.", sourceIDs: ["creatine-trained"]),
        .init(id: "caffeine", title: "Caffeine: about 3 mg/kg, 45–60 min before", detail: "Only if you want it, and not after early afternoon so sleep is protected.", evidence: "An umbrella review found caffeine ergogenic for strength and muscular endurance with moderate certainty; the ISSN position gives 3–6 mg/kg about 60 minutes before. Side effects on sleep and anxiety vary.", sourceIDs: ["caffeine-umbrella", "caffeine-issn"]),
        .init(id: "alcohol", title: "Alcohol after training blunts recovery", detail: "Heavy drinking after a session cut protein synthesis by a quarter or more; moderate intake has not been studied.", evidence: "About 12 drinks after training reduced muscle protein synthesis by 24 % with protein and 37 % without, in eight men. That is an acute measure, not long-term growth.", sourceIDs: ["alcohol-mps"]),
        .init(id: "soreness", title: "Soreness is not a progress signal", detail: "Train a sore muscle if reps at the same load hold; if they drop by 2 or more, move the session or cut sets. A new exercise is sore for 2–3 exposures; the plan does not react to that.", evidence: "Early muscle damage did not relate to later growth, and non-damaging programmes grow muscle equally. Soreness was similar across effort levels in trained men.", sourceIDs: ["damage-hypertrophy", "damage-review"]),
        .init(id: "women-older", title: "Same programming for women and older lifters", detail: "No cycle-phase planning unless you want it. At 60 and over: the same volume and effort rules, and 1.2–1.6 g of protein per kg a day.", evidence: "An umbrella review found no reliable effect of menstrual-cycle phase on performance or adaptation, and a 2026 within-subject trial found no benefit from phase-based volume. Older adults estimate reps in reserve as accurately as younger adults.", sourceIDs: ["menstrual-umbrella", "menstrual-rct", "older-women-volume", "rir-trainability", "protein-intake"]),
        .init(id: "injury", title: "Lifting injury risk is low", detail: "Lifting carries roughly 1–4 injuries per 1,000 hours, below most team sports; shoulder, low back and knee are the usual sites. Week-to-week volume change is shown as information only.", evidence: "Reviews of weightlifting, powerlifting and bodybuilding report about 0.2–4.4 injuries per 1,000 hours. Strength training cut sports injuries by about two thirds in a meta-analysis of RCTs. Acute:chronic workload ratios have no evidence as a causal injury metric, so Hermes shows no spike alerts.", sourceIDs: ["injury-lifters", "injury-weight-sports", "strength-injury-prevention", "acwr-critique"]),
        .init(id: "field-sport", title: "Nordics and Copenhagen planks for field sports", detail: "If you play basketball, tennis or football: 1–2 sessions a week may reduce hamstring and groin injuries; the evidence is conditional.", evidence: "Nordic programmes roughly halved hamstring injuries in pooled studies, but a reanalysis of randomised trials alone was inconclusive. A cluster-randomised trial of the Copenhagen adduction exercise reduced groin problems in football players.", sourceIDs: ["nordic-meta", "nordic-reappraisal", "copenhagen-rct"])
    ]
}
