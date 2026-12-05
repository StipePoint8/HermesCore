import Foundation
import HermesCore

private let usage = "Usage: swift run hermes-next [--weight KG] [--reps REPS[,REPS,REPS]] [--step KG]"

private struct Inputs {
    var weight = 8.0
    var reps: [Int]?
    var steps = [0.5, 2.0]

    init(_ arguments: [String]) throws {
        guard arguments.count.isMultiple(of: 2) else { throw CoachError.invalid(usage) }
        for index in stride(from: 0, to: arguments.count, by: 2) {
            let flag = arguments[index], value = arguments[index + 1]
            switch flag {
            case "--weight", "--step":
                guard let kg = Double(value), kg.isFinite, (0.1...500).contains(kg) else {
                    throw CoachError.invalid("\(flag) needs a weight in kg between 0.1 and 500.")
                }
                if flag == "--weight" { weight = kg } else { steps = [kg] }
            case "--reps":
                let counts = value.split(separator: ",", omittingEmptySubsequences: false).compactMap { Int($0) }
                guard counts.count == value.split(separator: ",", omittingEmptySubsequences: false).count,
                      counts.count == 1 || counts.count == 3, counts.allSatisfy({ (1...100).contains($0) }) else {
                    throw CoachError.invalid("--reps needs one count or three comma-separated counts from 1 to 100.")
                }
                reps = counts.count == 1 ? Array(repeating: counts[0], count: 3) : counts
            default:
                throw CoachError.invalid(usage)
            }
        }
    }
}

private func run(_ input: Inputs) throws {
    let catalog = try Catalog.bundled()
    let engine = PlanningEngine(catalog: catalog)
    guard let exercise = catalog.exercise("goblet-squat") else {
        throw CoachError.invalid("The goblet squat is missing from the exercise catalog.")
    }
    let goal = TrainingGoal.balanced
    let range = exercise.repetitionRange(for: goal)
    let setup = "Demo dumbbell"
    let setCount = 3
    let reserve = 2
    let reps = input.reps ?? Array(repeating: range.upperBound, count: setCount)
    let now = Date()
    let lastDate = now.addingTimeInterval(-3 * 86_400)
    let target = SetTarget(loadKg: input.weight, reps: range.upperBound, repsInReserve: reserve)
    var item = WorkoutExercise(exerciseID: exercise.id, sets: setCount, target: target,
                               reason: "Previous workout", sourceIDs: [], setup: setup)
    for (index, count) in reps.enumerated() {
        item.sets[index].actual = SetResult(loadKg: input.weight, reps: count, repsInReserve: reserve, loggedAt: lastDate)
    }
    let session = TrainingSession(title: "Previous workout", exercises: [item], minutes: 30, focus: "Goblet squat")
    let scheduled = ScheduledSession(date: lastDate, session: session)
    let active = ActiveWorkout(scheduled: scheduled, readiness: .normal, now: lastDate)
    let history = [WorkoutRecord(active: active, endedAt: lastDate)]

    let unit = WeightUnit.kg
    print("\(exercise.name) · range \(range.lowerBound)–\(range.upperBound) reps · one dumbbell")
    print("Last workout: \(unit.formatted(input.weight)) kg × \(reps.map(String.init).joined(separator: "/")) reps · \(reserve) reps in reserve on each set")
    for step in input.steps {
        var profile = UserProfile()
        var loading = LoadingProfile()
        loading.dumbbellStepKg = step
        profile.loading = loading
        let next = LoadResolver.next(after: input.weight, exercise: exercise, setup: setup, profile: profile)
        let result = engine.progression(for: exercise, setup: setup, plannedSets: setCount,
                                        history: history, knownLoad: nil, readiness: .normal, goal: goal,
                                        now: now, profile: profile)
        print("\nStep \(unit.formatted(next.stepKg)) kg · next available \(unit.formatted(next.kilograms)) kg")
        print("  Target: \(setCount) × \(result.target.reps) at \(unit.formatted(result.target.loadKg)) kg · \(result.target.repsInReserve) reps in reserve")
        print("  Rule: \(result.rule)")
        print("  Why: \(result.reason)")
        for source in catalog.sources(result.sources) {
            print("  Source: \(source.title) \(source.url)")
        }
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["--help"] || arguments == ["-h"] {
    print(usage)
} else {
    do {
        try run(Inputs(arguments))
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(2)
    }
}
