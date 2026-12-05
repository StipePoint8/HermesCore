import Foundation
import XCTest
@testable import HermesCore

final class CoachingTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    var engine: PlanningEngine { PlanningEngine(catalog: catalog) }
    var profile: UserProfile { var p = UserProfile(); p.adultConfirmed = true; p.experience = .regular; return p }
    func record(reps: [Int] = [10, 10, 10], reserves: [Int?] = [2, 2, 2], readiness: Readiness = .normal, setup: String = "Usual setup", exerciseID: String = "leg-press", weight: Double = 100) -> WorkoutRecord {
        var item = WorkoutExercise(exerciseID: exerciseID, sets: 3, target: SetTarget(loadKg: weight, reps: 10), reason: "Test", sourceIDs: [], setup: setup)
        for (i, r) in reps.enumerated() { item.sets[i].actual = SetResult(loadKg: weight, reps: r, repsInReserve: reserves[i]) }
        let scheduled = ScheduledSession(date: Date(), session: TrainingSession(title: "Test", exercises: [item], minutes: 60, focus: ""))
        return WorkoutRecord(active: ActiveWorkout(scheduled: scheduled, readiness: readiness))
    }
    func decision(history: [WorkoutRecord], readiness: Readiness = .normal, setup: String = "Usual setup") -> ProgressionDecision {
        engine.progression(for: catalog.exercise("leg-press")!, setup: setup, plannedSets: 3, history: history, knownLoad: nil, readiness: readiness)
    }
    func testTopOfRangeCanIncreaseLoad() {
        let d = decision(history: [record()])
        // Leg press is a machine compound: about 1 good rep left is the new default target.
        XCTAssertTrue(d.target == SetTarget(loadKg: 105, reps: 8, repsInReserve: 1))
        XCTAssertTrue(d.increased)
    }
    func testOneGoodSetDoesNotJustifyIncrease() {
        XCTAssertTrue(!decision(history: [record(reps: [10])]).increased)
        // A missing effort rating no longer blocks double progression on its own.
        XCTAssertTrue(decision(history: [record(reserves: [nil, 2, 2])]).increased)
        XCTAssertTrue(!decision(history: [record(readiness: .lighter)]).increased)
    }
    func testLowerSetsStayInRange() {
        let d = decision(history: [record(reps: [10, 9, 8])])
        XCTAssertTrue(d.target.loadKg == 100)
        XCTAssertTrue(d.target.reps == 9)
    }
    func testNewMachineDoesNotBorrowHistory() {
        XCTAssertTrue(decision(history: [record()], setup: "Hotel machine").target.loadKg == nil)
    }
    func testUnknownLoadStaysUnknown() {
        XCTAssertTrue(decision(history: []).target.loadKg == nil)
    }
    func testLighterAndPainDaysNeverIncrease() {
        XCTAssertTrue(!decision(history: [record()], readiness: .lighter).increased)
        XCTAssertTrue(decision(history: [record()], readiness: .lighter).target.repsInReserve == 3)
        XCTAssertTrue(!decision(history: [record()], readiness: .pain).increased)
    }
    func testEquipmentAndPreferencesAreHonoured() throws {
        var p = profile; p.equipment = [.bodyweight, .dumbbells]; p.excludedExerciseIDs = ["goblet-squat"]
        let plan = try engine.makePlan(profile: p, history: [])
        for session in plan.sessions {
            for item in session.session.exercises {
                let e = catalog.exercise(item.exerciseID)!
                XCTAssertTrue(e.equipment.isSubset(of: p.equipment))
                XCTAssertTrue(e.id != "goblet-squat")
            }
        }
    }
    func testThreeDayPPLIsAllowedAndRotates() throws {
        var p = profile; p.split = .pushPullLegs; p.weekdays = [1, 3, 5]; p.strengthDays = 3
        let plan = try engine.makePlan(profile: p, history: [])
        XCTAssertTrue(plan.split == .pushPullLegs)
        XCTAssertTrue(plan.sessions.map(\.session.title) == ["Push", "Pull", "Legs"])
        XCTAssertTrue(plan.nextRotation == 3)
        p.strengthDays = 2
        let first = try engine.makePlan(profile: p, history: [])
        let second = try engine.makePlan(profile: p, history: [], rotation: first.nextRotation)
        XCTAssertTrue(second.sessions.first?.session.title == "Legs")
    }
    func testIsoCalendarDatesSurviveDST() throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Zagreb")!
        let date = c.date(from: DateComponents(year: 2026, month: 10, day: 23))!
        let plan = try engine.makePlan(profile: profile, history: [], from: date, calendar: c)
        XCTAssertTrue(plan.sessions.count == profile.weekdays.count)
        XCTAssertTrue(Set(plan.sessions.map { PlanningEngine.isoWeekday($0.date, calendar: c) }) == Set(profile.weekdays))
    }
    func testLoadUnitsRoundTrip() {
        XCTAssertTrue(abs(WeightUnit.lb.kilograms(WeightUnit.lb.display(100)) - 100) < 0.00001)
        XCTAssertTrue(WeightUnit.kg.formatted(nil) == "—")
    }
    func testInvalidProfileCannotCreatePlan() {
        var p = profile; p.strengthDays = 7
        XCTAssertThrowsError(try engine.makePlan(profile: p, history: []))
        p = profile; p.adultConfirmed = false
        XCTAssertThrowsError(try engine.makePlan(profile: p, history: []))
    }
    func active() -> ActiveWorkout {
        let item = WorkoutExercise(exerciseID: "leg-press", sets: 3, target: SetTarget(loadKg: 105, reps: 8), reason: "", sourceIDs: [])
        return ActiveWorkout(scheduled: ScheduledSession(date: Date(), session: TrainingSession(title: "Test", exercises: [item], minutes: 60, focus: "")), readiness: .normal)
    }
    func testLoggingIsSeparateAndDuplicateSafe() throws {
        var a = active(); let item = a.session.exercises[0]; let set = item.sets[0]
        let now = Date(timeIntervalSince1970: 1_000_000)
        try WorkoutOperations.log(SetResult(loadKg: 100, reps: 7, repsInReserve: 1), exerciseID: item.id, setID: set.id, active: &a, catalog: catalog, now: now)
        XCTAssertTrue(a.session.exercises[0].sets[0].target.loadKg == 105)
        XCTAssertTrue(a.session.exercises[0].sets[0].actual?.loadKg == 100)
        XCTAssertTrue(a.restUntil == now.addingTimeInterval(120))
        XCTAssertThrowsError(try WorkoutOperations.log(SetResult(loadKg: 100, reps: 7, repsInReserve: 1), exerciseID: item.id, setID: set.id, active: &a, catalog: catalog))
        try WorkoutOperations.correct(SetResult(loadKg: 100, reps: 8, repsInReserve: nil), exerciseID: item.id, setID: set.id, active: &a, catalog: catalog)
        XCTAssertTrue(a.session.exercises[0].sets[0].originalTarget == set.originalTarget)
        XCTAssertTrue(a.session.exercises[0].sets[0].actual?.reps == 8)
    }
    func testPainBlocksLogging() {
        var a = active(); a.readiness = .pain; let item = a.session.exercises[0]
        XCTAssertThrowsError(try WorkoutOperations.log(SetResult(loadKg: 100, reps: 8, repsInReserve: 2), exerciseID: item.id, setID: item.sets[0].id, active: &a, catalog: catalog))
    }
    func testInvalidSetCannotBeSaved() {
        let e = catalog.exercise("leg-press")!
        for r in [SetResult(loadKg: .nan, reps: 8, repsInReserve: 2), SetResult(loadKg: -5, reps: 8, repsInReserve: 2), SetResult(loadKg: 100, reps: 0, repsInReserve: nil)] {
            XCTAssertThrowsError(try WorkoutOperations.validate(r, exercise: e))
        }
    }
    func testEmptySessionCannotBecomeProgress() {
        XCTAssertThrowsError(try WorkoutOperations.finish(active(), allowEarly: true))
    }
    func testIncompleteSessionNeedsExplicitEarlyFinish() throws {
        var a = active(); let item = a.session.exercises[0]
        try WorkoutOperations.log(SetResult(loadKg: 105, reps: 8, repsInReserve: 2), exerciseID: item.id, setID: item.sets[0].id, active: &a, catalog: catalog)
        XCTAssertThrowsError(try WorkoutOperations.finish(a))
        XCTAssertTrue(try WorkoutOperations.finish(a, allowEarly: true).finishedEarly)
    }
    func testSubstitutionsKeepCompletedSetsAndDoNotConvertWeights() throws {
        var a = active(); let item = a.session.exercises[0]
        try WorkoutOperations.log(SetResult(loadKg: 105, reps: 8, repsInReserve: 2), exerciseID: item.id, setID: item.sets[0].id, active: &a, catalog: catalog)
        try engine.swap(item.id, for: catalog.exercise("goblet-squat")!, active: &a, profile: profile, history: [])
        XCTAssertTrue(a.session.exercises[0].completedSets.count == 1)
        XCTAssertTrue(a.session.exercises[1].sets.count == 2)
        XCTAssertTrue(a.session.exercises[1].sets[0].target.loadKg == nil)
        XCTAssertTrue(a.session.exercises[0].sets[0].originalTarget.loadKg == 105)
    }
    func testWrongPurposeSubstitutionIsRejected() {
        var a = active()
        XCTAssertThrowsError(try engine.swap(a.session.exercises[0].id, for: catalog.exercise("leg-curl")!, active: &a, profile: profile, history: []))
    }
    func testMoveSwapsDatesWithoutDroppingSessionsOrWeights() throws {
        var plan = try engine.makePlan(profile: profile, history: [])
        let first = plan.sessions[0], other = plan.sessions[1]
        _ = try engine.moveSession(id: first.id, to: other.date, plan: &plan)
        XCTAssertTrue(plan.sessions.count == profile.weekdays.count)
        XCTAssertTrue(plan.sessions.first(where: { $0.id == first.id })?.date == other.date)
        XCTAssertTrue(plan.sessions.first(where: { $0.id == other.id })?.date == first.date)
        XCTAssertTrue(plan.sessions.first(where: { $0.id == first.id })?.session.exercises == first.session.exercises)
    }
    func testSameMusclePairIsNotAutomaticallySuperset() {
        XCTAssertTrue(!engine.pairingAllowed(catalog.exercise("bench-press")!, catalog.exercise("db-bench")!))
        XCTAssertTrue(engine.pairingAllowed(catalog.exercise("chest-press")!, catalog.exercise("machine-row")!))
    }
    func testPersistenceSurvivesRestartAndCorruptionDoesNotEraseData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = StateRepository(directory: directory)
        var state = AppState(); state.profile = profile; state.active = active()
        try repository.save(state)
        XCTAssertTrue(try repository.load().active?.id == state.active?.id)
        state.messages.append(CoachMessage(question: "Rest?", answer: "Take time."))
        try repository.save(state)
        try Data("broken".utf8).write(to: repository.stateURL)
        XCTAssertThrowsError(try repository.load())
        XCTAssertTrue(try repository.recoverPrevious().profile == profile)
        XCTAssertTrue(try String(contentsOf: repository.stateURL, encoding: .utf8) == "broken")
    }
    func testLibraryHasValidReferencesAndNoRetractedRecommendation() {
        XCTAssertTrue(catalog.exercises.count >= 30)
        for exercise in catalog.exercises {
            XCTAssertTrue(exercise.repHigh >= exercise.repLow)
            XCTAssertTrue(exercise.sourceIDs.allSatisfy { id in catalog.sources.contains { $0.id == id } })
        }
        XCTAssertTrue(!catalog.sources.contains { $0.url.contains("40827942") })
    }
    func testTravelUsesNewSetupAndDoesNotBorrowUsualLoad() throws {
        var p = profile; p.knownLoads["leg-press"] = 100
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 13, to: start)!
        let trip = try engine.makeTravelPlan(starts: start, ends: end, profile: p, history: [record()], maintenance: true)
        let items = trip.plan.sessions.flatMap(\.session.exercises)
        XCTAssertTrue(items.allSatisfy { $0.setup.hasPrefix("Travel · ") })
        XCTAssertTrue(Set(items.map(\.setup)).count == 1)
        XCTAssertTrue(items.filter { catalog.exercise($0.exerciseID)?.loadKind != .bodyweight }.allSatisfy { $0.sets.first?.target.loadKg == nil })
        XCTAssertTrue(items.allSatisfy { $0.sets.count == 2 && $0.sets[0].target.repsInReserve == 3 })
        XCTAssertTrue(trip.plan.sessions.allSatisfy { $0.date >= start && $0.date <= end })
    }
    func testMaintenanceStillHoldsAfterWorkoutStarts() {
        var a = active()
        engine.applyReadiness(.normal, to: &a, history: [record()], profile: profile, maintenance: true)
        XCTAssertTrue(a.session.exercises[0].sets[0].target.loadKg == 100)
        XCTAssertTrue(a.session.exercises[0].sets[0].target.repsInReserve == 3)
        XCTAssertTrue(a.session.exercises[0].sets[0].originalTarget.loadKg == 105)
    }
    func testTravelSwapKeepsTravelHistoryNamespace() throws {
        var a = active(); a.session.exercises[0].setup = "Travel · test"
        try engine.swap(a.session.exercises[0].id, for: catalog.exercise("goblet-squat")!, active: &a, profile: profile, history: [], maintenance: true)
        XCTAssertTrue(a.session.exercises[1].setup == "Travel · test")
        XCTAssertTrue(a.session.exercises[1].sets[0].target.loadKg == nil)
        XCTAssertTrue(a.session.exercises[1].sets[0].target.repsInReserve == 3)
    }
    func testChangeOrderPreservesBothWorkouts() throws {
        var p = profile; p.split = .upperLower
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let saturday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 3)))
        var plan = try engine.makePlan(profile: p, history: [], from: saturday, calendar: calendar)
        let strength = plan.sessions.filter { $0.session.kind == .strength }
        let first = try XCTUnwrap(strength.first)
        let second = try XCTUnwrap(strength.dropFirst().first)
        let otherSessions = plan.sessions.filter { $0.id != first.id && $0.id != second.id }
        try engine.exchangeSessions(first.id, second.id, plan: &plan)
        XCTAssertEqual(plan.sessions.first { $0.id == first.id }?.date, second.date)
        XCTAssertEqual(plan.sessions.first { $0.id == second.id }?.date, first.date)
        XCTAssertEqual(plan.sessions.first { $0.id == first.id }?.session, first.session)
        XCTAssertEqual(plan.sessions.first { $0.id == second.id }?.session, second.session)
        XCTAssertEqual(plan.sessions.filter { $0.id != first.id && $0.id != second.id }, otherSessions)
        XCTAssertThrowsError(try engine.exchangeSessions(first.id, first.id, plan: &plan))
    }
    func testTravelPausesOnlyUnfinishedUsualWorkWithinDates() throws {
        var plan = try engine.makePlan(profile: profile, history: [])
        plan.sessions[0].completedRecordID = UUID()
        let original = plan.sessions
        let trip = try engine.makeTravelPlan(starts: plan.sessions[0].date, ends: plan.sessions.last!.date, profile: profile, history: [], maintenance: true)
        engine.pauseUsualPlan(&plan, for: trip)
        XCTAssertTrue(plan.sessions[0].pausedReason == nil)
        XCTAssertTrue(plan.sessions.dropFirst().allSatisfy { $0.pausedReason != nil })
        XCTAssertTrue(plan.sessions.map(\.session) == original.map(\.session))
        XCTAssertThrowsError(try engine.moveSession(id: plan.sessions[1].id, to: Date(), plan: &plan))
    }
    func testStrengthGoalUsesHeavierPracticeRange() {
        let d = engine.progression(for: catalog.exercise("leg-press")!, setup: "Usual setup", plannedSets: 3, history: [], knownLoad: nil, readiness: .normal, goal: .strength, mainLift: true)
        XCTAssertTrue(d.target.reps == 3)
        XCTAssertTrue(d.target.loadKg == nil)
        let later = engine.progression(for: catalog.exercise("leg-press")!, setup: "Usual setup", plannedSets: 3, history: [], knownLoad: nil, readiness: .normal, goal: .strength)
        XCTAssertEqual(later.target.reps, 6)
    }

    func testEffortExplanationNamesTheMissingInformation() {
        let d = decision(history: [record(reserves: [nil, nil, nil])])
        XCTAssertTrue(d.increased)
        XCTAssertTrue(d.reason.contains("Effort was not recorded"))
        XCTAssertFalse(d.reason.contains("or insufficient"))
    }
    func testLighterSessionReducesUnloggedWorkOnly() throws {
        var a = active(); let item = a.session.exercises[0]
        try WorkoutOperations.log(SetResult(loadKg: 100, reps: 8, repsInReserve: 2), exerciseID: item.id, setID: item.sets[0].id, active: &a, catalog: catalog)
        engine.applyReadiness(.lighter, to: &a, history: [record()], profile: profile)
        XCTAssertTrue(a.session.exercises[0].sets[2].skipped)
        XCTAssertFalse(a.session.exercises[0].sets[0].skipped)
        XCTAssertEqual(a.session.exercises[0].sets[0].actual?.loadKg, 100)
        XCTAssertEqual(a.session.exercises[0].sets[0].originalTarget.loadKg, 105)
    }
    func testRepeatedDeclinesPromptReviewButMissingEffortDoesNotDiagnose() {
        var state = AppState(); state.profile = profile
        state.history = [record(reps: [10,10,10]), record(reps: [8,8,8], reserves: [1,1,1]), record(reps: [7,7,7], reserves: [1,1,1])]
        XCTAssertTrue(engine.insights(for: state).contains { $0.kind == .recovery })
        state.history = [record(reps: [10,10,10]), record(reps: [8,8,8], reserves: [nil,nil,nil]), record(reps: [7,7,7], reserves: [nil,nil,nil])]
        XCTAssertFalse(engine.insights(for: state).contains { $0.kind == .recovery })
    }
    func testAttendanceSuggestionRequiresThreeFullyReviewedWeeks() throws {
        let calendar = Calendar.current, now = Date()
        let monday = calendar.date(byAdding: .day, value: -(PlanningEngine.isoWeekday(now) - 1), to: calendar.startOfDay(for: now))!
        var state = AppState(); state.profile = profile
        var plan = TrainingPlan(split: .fullBody, explanation: "", sessions: [])
        for week in 1...3 {
            let start = calendar.date(byAdding: .day, value: -7 * week, to: monday)!
            var weekPlan = try engine.makePlan(profile: profile, history: [], from: start)
            let strength = weekPlan.sessions.indices.filter { weekPlan.sessions[$0].session.kind == .strength }
            for (index, position) in strength.enumerated() {
                if index < 2 { weekPlan.sessions[position].completedRecordID = UUID() }
                else { weekPlan.sessions[position].skipped = true }
            }
            plan.sessions += weekPlan.sessions
        }
        state.plan = plan
        XCTAssertEqual(engine.insights(for: state).first { $0.kind == .availability }?.proposedDays, 2)
        let unknown = state.plan!.sessions.firstIndex { $0.skipped }!
        state.plan!.sessions[unknown].skipped = false
        XCTAssertFalse(engine.insights(for: state).contains { $0.kind == .availability })
    }
    func testFatigueQuestionDoesNotBecomeNutritionAnswer() {
        let response = CoachEngine(planning: engine).answer("What about fatigue?", state: AppState())
        XCTAssertTrue(response.sourceIDs.contains("deload"))
        XCTAssertFalse(response.sourceIDs.contains("protein"))
    }
    func testCardioRequiresActualDuration() throws {
        var a = ActiveWorkout(scheduled: ScheduledSession(date: Date(), session: TrainingSession(title: "Cardio", kind: .cardio, minutes: 30, focus: "")), readiness: .normal)
        XCTAssertThrowsError(try WorkoutOperations.finish(a))
        a.cardioMinutes = 24
        XCTAssertEqual(try WorkoutOperations.finish(a).cardioMinutes, 24)
    }

}
