import Foundation

/// Reads a bounded personal export. Import never accepts a professional roster.
public enum PersonalBackup {
    public static let maximumBytes = 50_000_000

    public static func read(from url: URL, catalog: Catalog) throws -> AppState {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try decode(file.read(upToCount: maximumBytes + 1) ?? Data(), catalog: catalog)
    }

    public static func decode(_ data: Data, catalog: Catalog) throws -> AppState {
        guard data.count <= maximumBytes else { throw CoachError.invalid("Choose a Hermes backup smaller than 50 MB.") }
        let state = try JSONDecoder.hermes.decode(AppState.self, from: data)
        try validate(state, catalog: catalog)
        return state
    }

    public static func validate(_ state: AppState, catalog bundled: Catalog) throws {
        for custom in state.profile?.customExercises ?? [] { try CustomExercises.validate(custom, existing: bundled) }
        let catalog = bundled.merging(custom: state.profile?.customExercises ?? [])
        guard state.schemaVersion == 1 else { throw CoachError.invalid("Update Hermes to open this backup. Your current data has not changed.") }
        guard state.professionalWorkspace == nil, state.professionalMode != true else { throw CoachError.invalid("Choose a personal Hermes export. Client workspaces cannot replace your personal training.") }
        guard let profile = state.profile, profile.adultConfirmed,
              !profile.weekdays.isEmpty, Set(profile.weekdays).count == profile.weekdays.count,
              profile.weekdays.allSatisfy({ (1...7).contains($0) }),
              (1...profile.weekdays.count).contains(profile.strengthDays),
              (20...120).contains(profile.sessionMinutes),
              profile.knownLoads.values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1000 })
        else { throw CoachError.invalid("This backup has an incomplete or invalid training profile.") }
        try PlanningEngine(catalog: catalog).validate(profile)
        func unique<T: Hashable>(_ ids: [T]) throws {
            guard Set(ids).count == ids.count else { throw CoachError.invalid("This backup contains duplicate records. Your current data has not changed.") }
        }
        func target(_ value: SetTarget) throws {
            guard (1...100).contains(value.reps), (0...10).contains(value.repsInReserve),
                  value.loadKg.map({ $0.isFinite && $0 >= 0 && $0 <= 1000 }) ?? true
            else { throw CoachError.invalid("This backup contains an invalid set target.") }
        }
        func session(_ value: TrainingSession) throws {
            guard (1...600).contains(value.minutes), value.exercises.count <= 100 else { throw CoachError.invalid("This backup contains an invalid session.") }
            try unique(value.exercises.map(\.id))
            for item in value.exercises {
                guard let exercise = catalog.exercise(item.exerciseID), !item.setup.isEmpty, item.sets.count <= 100 else { throw CoachError.invalid("An exercise or equipment setup in this backup is not supported by this version.") }
                try unique(item.sets.map(\.id))
                for set in item.sets {
                    try target(set.originalTarget)
                    for revision in set.revisions { try target(revision.target) }
                    if let actual = set.actual { try WorkoutOperations.validate(actual, exercise: exercise) }
                    guard !(set.skipped && set.actual != nil) else { throw CoachError.invalid("A set in this backup is both skipped and completed.") }
                }
                for result in item.warmup { try WorkoutOperations.validate(result, exercise: exercise) }
            }
        }
        try unique(state.history.map(\.id))
        try unique(state.measurements.map(\.id))
        for record in state.history {
            try session(record.session)
            guard record.endedAt >= record.startedAt,
                  record.cardioMinutes.map({ $0.isFinite && $0 > 0 && $0 <= 600 }) ?? true
            else { throw CoachError.invalid("This backup contains an invalid workout record.") }
        }
        for plan in [state.plan, state.travel?.plan].compactMap({ $0 }) {
            try unique(plan.sessions.map(\.id))
            for scheduled in plan.sessions { try session(scheduled.session) }
        }
        if let active = state.active {
            try session(active.session)
            guard (0...2).contains(active.stage ?? 0) else { throw CoachError.invalid("This backup has an invalid active workout.") }
        }
        for item in state.measurements {
            guard item.weightKg.map({ $0.isFinite && $0 > 0 && $0 <= 500 }) ?? true,
                  item.waistCM.map({ $0.isFinite && $0 > 0 && $0 <= 400 }) ?? true
            else { throw CoachError.invalid("This backup contains an invalid measurement.") }
        }
    }
}
