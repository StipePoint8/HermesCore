import Foundation
import XCTest
@testable import HermesCore

final class MuscleInsightsTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Zagreb")!; return c }
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 10, day: 28, hour: 12))! }
    func date(daysAgo: Int) -> Date { calendar.date(byAdding: .day, value: -daysAgo, to: now)! }
    func item(_ id: String, dates: [Date], remaining: Int = 0) -> WorkoutExercise {
        var item = WorkoutExercise(exerciseID: id, sets: dates.count + remaining, target: SetTarget(loadKg: 20, reps: 10), reason: "Fixture", sourceIDs: [])
        for i in dates.indices { item.sets[i].actual = SetResult(loadKg: 20, reps: 10, repsInReserve: nil, loggedAt: dates[i]) }
        return item
    }
    func active(_ items: [WorkoutExercise], kind: SessionKind = .strength) -> ActiveWorkout {
        ActiveWorkout(scheduled: ScheduledSession(date: now, session: TrainingSession(title: "Fixture", kind: kind, exercises: items, minutes: 45, focus: "")), readiness: .normal, now: now)
    }
    func result(_ muscle: MuscleGroup, state: AppState, planned: TrainingSession? = nil, days: Int = 7) -> MuscleSummary {
        MuscleInsights.summaries(state: state, catalog: catalog, planned: planned, days: days, now: now, calendar: calendar).first { $0.muscle == muscle }!
    }
    func testEveryExerciseHasExplicitDisjointMuscleCoverage() {
        for exercise in catalog.exercises {
            if exercise.muscleInvolvement.direct.isEmpty {
                // Fine-grained anatomy such as wrist flexors does not get credited
                // to one of the legacy 13 groups just to fill a training heatmap.
                XCTAssertNotNil(exercise.directGroups, exercise.id)
                XCTAssertFalse(catalog.targets(for: exercise).isEmpty, exercise.id)
            }
            XCTAssertTrue(exercise.muscleInvolvement.direct.isDisjoint(with: exercise.muscleInvolvement.assisting), exercise.id)
        }
        for muscle in MuscleGroup.allCases { XCTAssertFalse(catalog.sources(muscle.sourceIDs).isEmpty) }
    }
    func testWorkingSetsCountSeparatelyFromAssistanceAndPractice() {
        var press = item("bench-press", dates: [now, now], remaining: 2)
        press.warmup = [SetResult(loadKg: 10, reps: 10, repsInReserve: 5, loggedAt: now)]
        press.sets[2].skipped = true
        var state = AppState(); state.active = active([press])
        XCTAssertEqual(result(.chest, state: state).directSets, 2)
        XCTAssertEqual(result(.triceps, state: state).directSets, 0)
        XCTAssertEqual(result(.triceps, state: state).assistingSets, 2)
        XCTAssertEqual(result(.rearDelts, state: state).directSets, 0)
        XCTAssertEqual(result(.chest, state: state, planned: state.active?.session).plannedDirectSets, 1)
    }
    func testCalendarWindowsAcrossDSTAndFutureRecords() {
        var state = AppState()
        state.active = active([item("rear-fly", dates: [date(daysAgo: 6), date(daysAgo: 7), date(daysAgo: 27), date(daysAgo: 28), date(daysAgo: -1)])])
        let week = result(.rearDelts, state: state)
        XCTAssertEqual(week.directSets, 1)
        XCTAssertEqual(week.lastTrained, date(daysAgo: 6))
        XCTAssertEqual(week.weeks.map(\.directSets), [1, 0, 1, 1])
        XCTAssertEqual(result(.rearDelts, state: state, days: 28).directSets, 3)
    }
    func testActiveSavedAndDuplicateRecordsAreNotCountedTwice() {
        let workout = active([item("db-curl", dates: [now, now])])
        let record = WorkoutRecord(active: workout, endedAt: now)
        var state = AppState(); state.history = [record, record]; state.active = workout
        XCTAssertEqual(result(.biceps, state: state).directSets, 2)
    }
    func testOmittedExercisePreservesWorkAlreadyDoneButAddsNoTargets() {
        var original = item("chest-press", dates: [now], remaining: 2); original.omitted = true
        let replacement = item("push-up", dates: [now], remaining: 1)
        var state = AppState(); state.active = active([original, replacement])
        let summary = result(.chest, state: state, planned: state.active?.session)
        XCTAssertEqual(summary.directSets, 2)
        XCTAssertEqual(summary.plannedDirectSets, 1)
    }
    func testEmptyAndCardioDataDoNotInventTraining() {
        var state = AppState(); state.active = active([item("squat", dates: [now])], kind: .cardio)
        XCTAssertEqual(result(.quads, state: state).directSets, 0)
        XCTAssertNil(result(.quads, state: state).lastTrained)
        XCTAssertEqual(result(.quads, state: AppState()).weeks.count, 4)
    }
    func testCheckInIsNotCarriedForwardAsTodaysAnswer() {
        XCTAssertTrue(MuscleCheckIn(feeling: .fatigued, date: now).isToday(now: now, calendar: calendar))
        XCTAssertFalse(MuscleCheckIn(feeling: .comfortable, date: date(daysAgo: 1)).isToday(now: now, calendar: calendar))
        XCTAssertFalse(MuscleCheckIn(feeling: .comfortable, date: date(daysAgo: -1)).isToday(now: now, calendar: calendar))
    }
    func testOldSavesLoadAndCheckInsRoundTripWithoutChangingHistory() throws {
        var state = AppState(); state.profile = UserProfile(); state.history = [WorkoutRecord(active: active([item("db-curl", dates: [now])]), endedAt: now)]
        let oldData = try JSONEncoder.hermes.encode(state)
        XCTAssertNil(try JSONDecoder.hermes.decode(AppState.self, from: oldData).muscleCheckIns)
        state.muscleCheckIns = [MuscleGroup.rearDelts.rawValue: MuscleCheckIn(feeling: .sore, date: now)]
        let roundTrip = try JSONDecoder.hermes.decode(AppState.self, from: JSONEncoder.hermes.encode(state))
        XCTAssertEqual(roundTrip, state)
        XCTAssertEqual(roundTrip.history.count, 1)
    }
}
