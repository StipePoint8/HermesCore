import Foundation
import XCTest
@testable import HermesCore

final class ContextualCareTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    var engine: PlanningEngine { PlanningEngine(catalog: catalog) }
    func testEveryExerciseHasAMovementExplanationAndResolvableRelevantSources() {
        for exercise in catalog.exercises {
            let rationale = catalog.rationale(for: exercise)
            XCTAssertFalse(rationale.purpose.hasPrefix("Practise the movement described"), exercise.id)
            XCTAssertFalse(rationale.doseReason.isEmpty, exercise.id)
            XCTAssertFalse(rationale.comparison.isEmpty, exercise.id)
            XCTAssertEqual(catalog.sources(rationale.sourceIDs).count, rationale.sourceIDs.count, exercise.id)
            XCTAssertFalse(rationale.sourceIDs.contains("warmup"), exercise.id)
            XCTAssertFalse(rationale.sourceIDs.contains("stretching"), exercise.id)
        }
    }
    func testChinNodHasDeepNeckEvidenceAndNotSuperficialStrengthTargets() throws {
        let exercise = try XCTUnwrap(catalog.exercise("supine-chin-nod"))
        let rationale = catalog.rationale(for: exercise)
        XCTAssertEqual(Set(rationale.specificSourceIDs), ["neck-control", "neck-recruitment"])
        XCTAssertTrue(rationale.doseSourceIDs.isEmpty)
        XCTAssertEqual(rationale.primaryTargetID, "longus-colli")
        XCTAssertEqual(Set(catalog.targets(for: exercise).map(\.id)), ["longus-colli", "longus-capitis"])
        XCTAssertTrue(catalog.targets(for: exercise).allSatisfy { $0.exercises.first { $0.exerciseID == exercise.id }?.role == .direct })
    }
    func testStrengthGoalRangeMatchesPlannerWhileControlPracticeDoesNotProgress() throws {
        let press = try XCTUnwrap(catalog.exercise("bench-press"))
        XCTAssertEqual(press.repetitionRange(for: .strength, mainLift: true), 3...5); XCTAssertEqual(press.repetitionRange(for: .strength), press.repLow...press.repHigh)
        let decision = engine.progression(for: press, setup: "Usual setup", plannedSets: 3, history: [], knownLoad: 40, readiness: .normal, goal: .strength)
        XCTAssertTrue(press.repetitionRange(for: .strength).contains(decision.target.reps))
        let nod = try XCTUnwrap(catalog.exercise("supine-chin-nod"))
        let control = engine.progression(for: nod, setup: "Usual setup", plannedSets: 3, history: [], knownLoad: 10, readiness: .normal)
        XCTAssertFalse(control.increased)
        XCTAssertEqual(control.target.loadKg, 0)
        XCTAssertGreaterThan(control.target.repsInReserve, 2)
    }
    func testRegionalStudyDoesNotLeakToUnrelatedMovement() throws {
        let curl = catalog.rationale(for: try XCTUnwrap(catalog.exercise("leg-curl")))
        let shoulder = catalog.rationale(for: try XCTUnwrap(catalog.exercise("band-external-rotation")))
        XCTAssertEqual(curl.specificSourceIDs, ["hamstrings"])
        XCTAssertFalse(shoulder.specificSourceIDs.contains("delts"))
        XCTAssertFalse(shoulder.specificSourceIDs.contains("hamstrings"))
    }
    func testStretchReferencesAndMappingsResolveForAllTrainingRegions() throws {
        XCTAssertGreaterThanOrEqual(catalog.stretches.count, 25)
        XCTAssertEqual(Set(catalog.stretches.map(\.id)).count, catalog.stretches.count)
        for option in catalog.stretches {
            XCTAssertFalse(option.instructions.isEmpty)
            XCTAssertEqual(URL(string: option.referenceURL)?.scheme, "https")
            XCTAssertTrue(option.targetIDs.allSatisfy { catalog.target($0) != nil }, option.id)
            XCTAssertEqual(catalog.sources(option.sourceIDs).count, option.sourceIDs.count)
            XCTAssertNil(catalog.exercise(option.id), "Stretch holds must not be strength repetitions")
        }
        for target in catalog.trainingMuscleTargets { XCTAssertFalse(catalog.stretches(for: target).isEmpty, target.id) }
        let neck = try XCTUnwrap(catalog.target("longus-colli"))
        XCTAssertTrue(catalog.stretches(for: neck).allSatisfy { $0.kind == .mobility && !$0.isSpecific(to: neck) })
        let calf = try XCTUnwrap(catalog.target("gastrocnemius"))
        XCTAssertTrue(catalog.stretches(for: calf).first?.isSpecific(to: calf) == true)
        XCTAssertTrue(catalog.stretches(for: calf).contains { $0.id == "calf-straight-stretch" })
    }



    func testExactMusclePainOverridesComfortableGroupAndOldReportsExpire() throws {
        let target = try XCTUnwrap(catalog.target("pectoralis-major"))
        let now = Date()
        var state = AppState()
        state.muscleCheckIns = [MuscleGroup.chest.rawValue: MuscleCheckIn(feeling: .comfortable, date: now)]
        state.anatomyCheckIns = [target.id: MuscleCheckIn(feeling: .painful, date: now)]
        XCTAssertTrue(MuscleCare.advice(target: target, state: state, catalog: catalog, now: now).shouldReviewSymptoms)
        state.anatomyCheckIns?[target.id] = MuscleCheckIn(feeling: .painful, date: now.addingTimeInterval(-3 * 86400))
        XCTAssertFalse(MuscleCare.advice(target: target, state: state, catalog: catalog, now: now).shouldReviewSymptoms)
    }
    func testMobilityDoesNotInflateStrengthWorkAndMissingLogsDoNotProveWeakness() throws {
        let target = try XCTUnwrap(catalog.target("pectoralis-major"))
        var state = AppState()
        state.mobilityHistory = [MobilityRecord(optionID: "chest-opening", secondsPerHold: 30, repetitions: 4)]
        let advice = MuscleCare.advice(target: target, state: state, catalog: catalog)
        XCTAssertEqual(advice.loggedSets, 0)
        XCTAssertFalse(advice.suggestLessWork)
        XCTAssertTrue(advice.detail.contains("does not establish an underworked muscle"))
    }
    func testRecoveryRespondsToSymptomsAndNotElapsedCalendarTimeAlone() {
        var state = AppState(); state.profile = UserProfile()
        XCTAssertFalse(RecoveryGuide.advice(state: state, engine: engine).suggestsLighterTraining)
        state.anatomyCheckIns = ["soleus": MuscleCheckIn(feeling: .fatigued)]
        XCTAssertTrue(RecoveryGuide.advice(state: state, engine: engine).suggestsLighterTraining)
        state.anatomyCheckIns?["soleus"] = MuscleCheckIn(feeling: .painful)
        XCTAssertTrue(RecoveryGuide.advice(state: state, engine: engine).needsSymptomReview)
        XCTAssertFalse(RecoveryGuide.advice(state: state, engine: engine).suggestsLighterTraining)
        XCTAssertTrue(RecoveryGuide.powerAdvice(state: state, engine: engine).contains("reported pain"))
    }
    func testCoachRoutesSpecificQuestionsToSpecificEvidence() {
        let coach = CoachEngine(planning: engine)
        XCTAssertEqual(Set(coach.answer("Why do a chin nod?", state: AppState()).sourceIDs), ["neck-control", "neck-recruitment"])
        XCTAssertTrue(coach.answer("Would power work fit today?", state: AppState()).sourceIDs.contains("power-fatigue"))
        XCTAssertEqual(coach.answer("I have a hunchback", state: AppState()).sourceIDs, ["posture-guidance"])
        XCTAssertTrue(coach.answer("My back hurts", state: AppState()).sourceIDs.contains("back-warning-signs"))
        XCTAssertFalse(coach.answer("Do I need a rest week?", state: AppState()).sourceIDs.contains("rest"))
        XCTAssertFalse(coach.answer("My shoulder hurts", state: AppState()).sourceIDs.contains("back-guidance"))
        XCTAssertTrue(coach.answer("Show a soleus stretch", state: AppState()).answer.contains("Bent-knee calf stretch"))
        var state = AppState(); state.anatomyCheckIns = ["soleus": MuscleCheckIn(feeling: .painful)]
        XCTAssertFalse(coach.answer("Show a soleus stretch", state: state).answer.contains("Bent-knee calf stretch"))
    }

}
