import Foundation

public enum WorkoutOperations {
    public static func log(_ result: SetResult, exerciseID: UUID, setID: UUID, active: inout ActiveWorkout, catalog: Catalog, now: Date = Date()) throws {
        guard !active.readiness.shouldPause else { throw CoachError.invalid("This session is paused. Review how you feel before continuing.") }
        guard let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }), let j = active.session.exercises[i].sets.firstIndex(where: { $0.id == setID }), let exercise = catalog.exercise(active.session.exercises[i].exerciseID) else { throw CoachError.invalid("This set is no longer available.") }
        try validate(result, exercise: exercise)
        guard !active.session.exercises[i].omitted, active.session.exercises[i].sets[j].actual == nil, !active.session.exercises[i].sets[j].skipped else { throw CoachError.invalid("This set is already saved or skipped. Use Edit to correct a result.") }
        active.session.exercises[i].sets[j].actual = result
        // A first real working set can calibrate future sets. The original unknown targets stay intact.
        for n in active.session.exercises[i].sets.indices where active.session.exercises[i].sets[n].actual == nil && active.session.exercises[i].sets[n].target.loadKg == nil {
            var target = active.session.exercises[i].sets[n].target
            target.loadKg = result.loadKg
            active.session.exercises[i].sets[n].revisions.append(TargetRevision(target: target, reason: "Starting load established by your first working set. Adjust if the effort is too high.", date: now))
        }
        var seconds = WorkoutRestPolicy.seconds(for: active.session.exercises[i], setRole: active.session.exercises[i].sets[j].role, exercise: exercise)
        // Bodyweight blocks: 60–90 s within the pair, 2–3 min after the block.
        let bodyweightDay = active.session.bodyweightOnly == true
        if let group = active.session.exercises[i].supersetGroup, WorkoutRestPolicy.members(group: group, session: active.session).count == 2 {
            let members = WorkoutRestPolicy.members(group: group, session: active.session)
            let lowest = members.filter { !$0.isResolved }.min { $0.completedSets.count < $1.completedSets.count }
            if let next = lowest, next.id != exerciseID, next.completedSets.count < active.session.exercises[i].completedSets.count {
                active.selectedExerciseID = next.id
                seconds = bodyweightDay ? BodyweightDay.pairRest : WorkoutRestPolicy.transitionSeconds
            } else if let first = members.first(where: { !$0.isResolved }) {
                active.selectedExerciseID = first.id
                seconds = bodyweightDay ? BodyweightDay.pairRest : WorkoutRestPolicy.betweenRoundsSeconds
            } else if bodyweightDay {
                seconds = BodyweightDay.blockRest
            }
        }
        // No countdown after the final set of the session: there is nothing left to rest for.
        let finished = active.session.exercises.allSatisfy { $0.isResolved }
        active.restUntil = finished ? nil : now.addingTimeInterval(TimeInterval(seconds))
    }
    /// Restores a skipped, unlogged set so it can be done after all.
    public static func unskip(exerciseID: UUID, setID: UUID, active: inout ActiveWorkout) throws {
        guard let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }), let j = active.session.exercises[i].sets.firstIndex(where: { $0.id == setID }), active.session.exercises[i].sets[j].skipped, active.session.exercises[i].sets[j].actual == nil else { throw CoachError.invalid("Only a skipped set can be restored.") }
        active.session.exercises[i].sets[j].skipped = false
        active.session.exercises[i].omitted = false
    }
    public static func validate(_ result: SetResult, exercise: Exercise) throws {
        guard result.loadKg.isFinite, result.loadKg >= 0, result.loadKg <= 1000, (1...100).contains(result.reps), result.repsInReserve == nil || (0...10).contains(result.repsInReserve!) else { throw CoachError.invalid("Enter a valid weight, 1–100 repetitions and a realistic effort estimate.") }
        if ![.bodyweight, .assistance, .added].contains(exercise.loadKind) && result.loadKg <= 0 { throw CoachError.invalid("Enter the actual working weight.") }
        if exercise.loadKind == .bodyweight && result.loadKg != 0 { throw CoachError.invalid("For this bodyweight variation, record zero external weight. Choose a loaded variation to track added weight.") }
    }
    public static func correct(_ result: SetResult, exerciseID: UUID, setID: UUID, active: inout ActiveWorkout, catalog: Catalog) throws {
        guard let i = active.session.exercises.firstIndex(where: { $0.id == exerciseID }), let j = active.session.exercises[i].sets.firstIndex(where: { $0.id == setID }), let exercise = catalog.exercise(active.session.exercises[i].exerciseID), active.session.exercises[i].sets[j].actual != nil else { throw CoachError.invalid("Only a saved result can be corrected.") }
        try validate(result, exercise: exercise)
        active.session.exercises[i].sets[j].actual = result
    }
    public static func shorten(_ active: inout ActiveWorkout, to minutes: Int) throws {
        guard (20...120).contains(minutes) else { throw CoachError.invalid("Choose at least 20 minutes for this strength session.") }
        let liftingMinutes = minutes - (active.session.cardioPreferences?.reservedMinutes ?? 0)
        guard liftingMinutes >= 20 else { throw CoachError.invalid("Leave at least 20 minutes for lifting after the cardio time reserved in this session.") }
        active.session.minutes = minutes
        let maximum = SessionBudget.maximumExercises(minutes: liftingMinutes)
        var retained = 0
        for i in active.session.exercises.indices where !active.session.exercises[i].omitted {
            retained += 1
            for j in active.session.exercises[i].sets.indices where active.session.exercises[i].sets[j].actual == nil {
                if retained > maximum || (liftingMinutes < 45 && j >= 2) { active.session.exercises[i].sets[j].skipped = true }
            }
            if active.session.exercises[i].completedSets.isEmpty && active.session.exercises[i].sets.allSatisfy(\.skipped) { active.session.exercises[i].omitted = true }
            active.session.exercises[i].supersetGroup = nil
        }
        if let selected = active.selectedExerciseID, active.session.exercises.first(where: { $0.id == selected })?.omitted == true {
            active.selectedExerciseID = active.session.exercises.first(where: { !$0.isResolved })?.id
        }
    }
    public static func finish(_ active: ActiveWorkout, now: Date = Date(), allowEarly: Bool = false) throws -> WorkoutRecord {
        if let entries = active.cardioEntries {
            guard Set(entries.map(\.id)).count == entries.count, entries.allSatisfy({ $0.minutes.isFinite && $0.minutes > 0 && $0.minutes <= 600 }), entries.reduce(0, { $0 + $1.minutes }) <= 600 else { throw CoachError.invalid("Check the recorded cardio entries and their total time.") }
        }
        if let minutes = active.cardioMinutes {
            guard minutes.isFinite, minutes > 0, minutes <= 600 else { throw CoachError.invalid("Enter the actual cardio minutes you completed.") }
        }
        if active.session.kind == .strength {
            guard active.loggedSets > 0 else { throw CoachError.invalid("Save at least one working set, or discard this session. Starting a workout does not count as completing it.") }
            let unresolved = active.session.exercises.contains { !$0.isResolved }
            guard !unresolved || allowEarly else { throw CoachError.invalid("You have unfinished sets. Continue training or choose Finish early.") }
            // A deliberately skipped set is a choice, not an early finish; only unresolved work counts.
            return WorkoutRecord(active: active, endedAt: now, finishedEarly: unresolved)
        }
        guard let minutes = active.cardioMinutes, minutes.isFinite, minutes > 0, minutes <= 600 else { throw CoachError.invalid("Enter the actual minutes you completed.") }
        return WorkoutRecord(active: active, endedAt: now)
    }
}
