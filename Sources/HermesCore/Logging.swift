import Foundation

/// What the set row shows before the lifter touches it.
public struct SetPrefill: Equatable, Sendable {
    public let loadKg: Double?
    public let reps: Int
    /// True when the values come from a set already lifted in this session.
    public let fromLastSet: Bool

    /// The last actual set of the same exercise in this session wins, so a lifter who changed the
    /// weight does not retype it every set. A set with a different job (top set → back-off) uses its
    /// own target instead.
    public static func values(for set: WorkoutSet, in item: WorkoutExercise) -> SetPrefill {
        let index = item.sets.firstIndex { $0.id == set.id } ?? item.sets.count
        let earlier = item.sets.prefix(index).filter { $0.actual != nil }
        if let last = earlier.last, let actual = last.actual, (last.role ?? .working) == (set.role ?? .working) {
            return SetPrefill(loadKg: actual.loadKg, reps: actual.reps, fromLastSet: true)
        }
        return SetPrefill(loadKg: set.target.loadKg, reps: set.target.reps, fromLastSet: false)
    }
}

public extension WorkoutOperations {
    /// "+ Add set": copies the last set's target (and job) to a new set at the end.
    static func addSet(exerciseID: UUID, active: inout ActiveWorkout) throws {
        guard !active.readiness.shouldPause, let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }), let last = active.session.exercises[i].sets.last else { throw CoachError.invalid("This exercise is no longer in the session.") }
        guard active.session.exercises[i].sets.count < 12 else { throw CoachError.invalid("Twelve sets is the limit for one exercise.") }
        var target = last.target
        if let actual = last.actual { target.loadKg = actual.loadKg }
        active.session.exercises[i].sets.append(WorkoutSet(target: target, role: last.role == .top ? .backoff : last.role))
        active.session.exercises[i].omitted = false
    }
    /// Removes an unstarted set. A logged set is corrected, never deleted.
    static func removeSet(exerciseID: UUID, setID: UUID, active: inout ActiveWorkout) throws {
        guard let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }), let j = active.session.exercises[i].sets.firstIndex(where: { $0.id == setID }) else { throw CoachError.invalid("This set is no longer available.") }
        guard active.session.exercises[i].sets[j].actual == nil else { throw CoachError.invalid("A logged set can be corrected but not removed.") }
        guard active.session.exercises[i].sets.count > 1 else { throw CoachError.invalid("Keep at least one set, or skip it.") }
        active.session.exercises[i].sets.remove(at: j)
    }
    /// Moves an unstarted set to another position among the unstarted sets.
    static func moveSet(exerciseID: UUID, from source: Int, to destination: Int, active: inout ActiveWorkout) throws {
        guard let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }) else { throw CoachError.invalid("This exercise is no longer in the session.") }
        var sets = active.session.exercises[i].sets
        guard sets.indices.contains(source), sets.indices.contains(destination), sets[source].actual == nil, sets[destination].actual == nil else { throw CoachError.invalid("Only unstarted sets can be reordered.") }
        let moved = sets.remove(at: source)
        sets.insert(moved, at: destination)
        active.session.exercises[i].sets = sets
    }
    /// "Set all sets": one weight (and optionally reps) for every unstarted set of the exercise.
    static func setAll(exerciseID: UUID, loadKg: Double?, reps: Int?, active: inout ActiveWorkout, catalog: Catalog, now: Date = Date()) throws {
        guard let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }), let exercise = catalog.exercise(active.session.exercises[i].exerciseID) else { throw CoachError.invalid("This exercise is no longer in the session.") }
        if let loadKg { guard loadKg.isFinite, loadKg >= 0, loadKg <= 1000 else { throw CoachError.invalid("Enter a realistic weight.") } }
        if let reps { guard (1...100).contains(reps) else { throw CoachError.invalid("Enter 1–100 repetitions.") } }
        guard exercise.loadKind != .bodyweight || loadKg == nil || loadKg == 0 else { throw CoachError.invalid("Bodyweight variations record zero external weight.") }
        for j in active.session.exercises[i].sets.indices where active.session.exercises[i].sets[j].actual == nil && !active.session.exercises[i].sets[j].skipped {
            var target = active.session.exercises[i].sets[j].target
            if let loadKg { target.loadKg = loadKg }
            if let reps { target.reps = reps }
            active.session.exercises[i].sets[j].revisions.append(TargetRevision(target: target, reason: "You set every remaining set to this target.", date: now))
        }
    }
    /// One-tap "use the lighter weight" after a set missed by 2 or more reps: −5–10 % for the rest.
    static func applyInSessionDrop(exerciseID: UUID, active: inout ActiveWorkout, catalog: Catalog, profile: UserProfile?, now: Date = Date()) throws {
        guard let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }), let exercise = catalog.exercise(active.session.exercises[i].exerciseID), let suggestion = InSessionAutoregulation.suggestion(for: active.session.exercises[i], exercise: exercise, profile: profile) else { throw CoachError.invalid("No lighter weight is suggested for this exercise.") }
        for j in active.session.exercises[i].sets.indices where active.session.exercises[i].sets[j].actual == nil && !active.session.exercises[i].sets[j].skipped {
            var target = active.session.exercises[i].sets[j].target
            target.loadKg = suggestion.loadKg
            active.session.exercises[i].sets[j].revisions.append(TargetRevision(target: target, reason: suggestion.reason, date: now))
        }
    }
    /// Logs the next planned ramp set as a warm-up (kept out of working-set volume).
    static func logRamp(exerciseID: UUID, index: Int, active: inout ActiveWorkout, catalog: Catalog, now: Date = Date()) throws {
        guard !active.readiness.shouldPause, let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }), let exercise = catalog.exercise(active.session.exercises[i].exerciseID), let ramp = active.session.exercises[i].rampSets?.first(where: { $0.index == index }) else { throw CoachError.invalid("This warm-up set is no longer planned.") }
        let result = SetResult(loadKg: exercise.loadKind == .bodyweight ? 0 : (ramp.loadKg ?? 0), reps: ramp.reps, repsInReserve: nil, loggedAt: now)
        if exercise.loadKind != .bodyweight && exercise.loadKind != .added && exercise.loadKind != .assistance && result.loadKg <= 0 { throw CoachError.invalid("Enter the warm-up weight in the set editor; this ramp has no working weight yet.") }
        try validate(result, exercise: exercise)
        active.session.exercises[i].warmup.append(result)
    }
}

public extension WorkoutExercise {
    /// Ramp sets already done: logged warm-ups fill the plan in order.
    var rampDone: Int { min(warmup.count, rampSets?.count ?? 0) }
}

/// Inside a session: when a set misses its target by 2 or more reps, suggest −5–10 % for the remaining
/// sets so they land on the reps-in-reserve target. One tap applies it.
public enum InSessionAutoregulation {
    public struct Suggestion: Equatable, Sendable {
        public let loadKg: Double
        public let reason: String
        public let label: String
    }
    public static func suggestion(for item: WorkoutExercise, exercise: Exercise, profile: UserProfile?) -> Suggestion? {
        guard exercise.loadKind != .bodyweight, let lastSet = item.sets.last(where: { $0.actual != nil }), let actual = lastSet.actual,
              item.sets.contains(where: { $0.actual == nil && !$0.skipped }), actual.reps <= lastSet.target.reps - 2 else { return nil }
        let shortfall = lastSet.target.reps - actual.reps
        let factor = shortfall >= 4 ? 0.90 : 0.95
        let lowered = LoadResolver.scaled(actual.loadKg, by: exercise.loadKind == .assistance ? 1 / factor : factor, exercise: exercise, setup: item.setup, profile: profile)
        guard abs(lowered - actual.loadKg) > 0.001 else { return nil }
        let unit = profile?.unit ?? .kg
        let percent = shortfall >= 4 ? 10 : 5
        return Suggestion(loadKg: lowered, reason: "The last set fell \(shortfall) reps short. About \(percent) % less keeps the remaining sets on target; if form broke from fatigue, drop the weight and finish the sets clean.", label: "Use \(unit.formatted(lowered))")
    }
}

/// Warm-up ramp with loads, from the working load (research-strength row 14). First compound: 8 at
/// ~50 %, 4 at ~70 %, 2 at ~87.5 % (plus 1 at ~95 % on strength days), 60–90 s between, ≤5 min.
/// Later compounds: one feeler set of 4 at ~75 %. Isolation: none (or one light set when it leads).
public enum WarmupRamp {
    public static func sets(for exercise: Exercise, workingLoadKg: Double?, first: Bool, strengthDay: Bool, profile: UserProfile?, setup: String, short: Bool = false) -> [RampSet] {
        guard !exercise.isControlPractice, exercise.loadKind != .bodyweight else { return [] }
        let steps: [(Double, Int)]
        // Sessions under 40 minutes get a 5-minute warm-up, so the ramp shortens to two sets.
        if exercise.isCompound && first && short { steps = [(0.6, 5), (0.85, 2)] }
        else if exercise.isCompound && first { steps = [(0.5, 8), (0.7, 4), (0.875, 2)] + (strengthDay ? [(0.95, 1)] : []) }
        else if exercise.isCompound { steps = [(0.75, 4)] }
        else if first { steps = [(0.5, 10)] }
        else { steps = [] }
        return steps.enumerated().map { index, step in
            let load = workingLoadKg.map { work -> Double in
                let raw = exercise.loadKind == .assistance ? work + (work * (1 - step.0)) : work * step.0
                return LoadResolver.round(raw, exercise: exercise, setup: setup, profile: profile)
            }
            return RampSet(index: index, percent: step.0, reps: step.1, loadKg: load)
        }
    }
    /// Seconds between ramp sets (the low end of 60–90 s) and the planning estimate: about 25 s per
    /// set plus the rests between sets; the rest into the first working set belongs to that set.
    public static let restSeconds = 60
    public static func minutes(_ ramp: [RampSet]) -> Double { Double(ramp.count) * 0.4 + Double(max(0, ramp.count - 1) * restSeconds) / 60 }
}
