import Foundation
import XCTest
@testable import HermesCore

/// WP4: technique cards, screens, drills, warm-up builder, pain tables, core, sport days.
final class MovementLayerTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    let library = try! MovementLibrary.bundled()
    var engine: PlanningEngine { PlanningEngine(catalog: catalog) }
    var profile: UserProfile { var p = UserProfile(); p.adultConfirmed = true; p.experience = .regular; return p }

    func testEveryExerciseHasAStructuredTechniqueCard() {
        let sources = Set(catalog.sources.map(\.id))
        let vague = try! NSRegularExpression(pattern: "\\b(comfortabl[ey]|gentl[ey]|smooth(ly)?|stead(y|ily))\\b", options: .caseInsensitive)
        for exercise in catalog.exercises {
            guard let t = exercise.technique else { XCTFail("\(exercise.id) has no technique card"); continue }
            XCTAssertGreaterThanOrEqual(t.setup.count, 3, exercise.id)
            XCTAssertGreaterThanOrEqual(t.cues.count, 3, exercise.id)
            XCTAssertFalse(t.standard.isEmpty, exercise.id)
            XCTAssertGreaterThanOrEqual(t.faults.count, 2, exercise.id)
            XCTAssertFalse(t.breathing.isEmpty, exercise.id)
            XCTAssertFalse(t.sources.isEmpty, exercise.id)
            XCTAssertTrue(t.sources.allSatisfy(sources.contains), exercise.id)
            XCTAssertGreaterThanOrEqual(exercise.cue.count, 80, exercise.id)
            XCTAssertNil(vague.firstMatch(in: exercise.cue, range: NSRange(exercise.cue.startIndex..., in: exercise.cue)), exercise.id + ": " + exercise.cue)
        }
        // Squat University terms where he covers the lift.
        let squat = catalog.exercise("squat")!.technique!
        XCTAssertTrue((squat.setup + squat.cues).joined(separator: " ").localizedCaseInsensitiveContains("mid-foot"))
        XCTAssertTrue(squat.sources.contains { $0.hasPrefix("su-") })
        let dead = catalog.exercise("deadlift")!.technique!
        XCTAssertTrue(dead.cues.joined(separator: " ").localizedCaseInsensitiveContains("squat to the knee"))
        // Bench is written from the other channels, never as a Squat University standard.
        XCTAssertFalse(catalog.exercise("bench-press")!.technique!.sources.contains { $0.hasPrefix("su-") && $0 != "su-video-breathe-brace" && $0 != "su-breathing" })
        XCTAssertTrue(catalog.sources.filter { $0.kind == "practice" }.count >= 60)
    }

    func testScreensEvaluateRetestAndDropDrills() throws {
        XCTAssertEqual(library.onboardingScreens.count, 15)
        XCTAssertTrue(library.screens.allSatisfy { !$0.steps.isEmpty && !$0.passCriteria.isEmpty })
        let ankle = try XCTUnwrap(library.screen("ankle-wall-test"))
        let fail = ScreenResult(screenID: ankle.id, date: Date().addingTimeInterval(-3600), side: .left, passed: false, failOptionID: "joint", pain: 2)
        let pass = ScreenResult(screenID: ankle.id, date: Date().addingTimeInterval(-3600), side: .right, passed: true, pain: 0)
        XCTAssertEqual(ScreenEvaluator.failing([fail, pass], library: library).map(\.side), [.left])
        // A pass with pain is not a pass.
        XCTAssertFalse(ScreenEvaluator.passes(ScreenResult(screenID: ankle.id, side: .right, passed: true, pain: 3)))
        // Drills come from the chosen fail option.
        XCTAssertEqual(ScreenEvaluator.drills(for: [fail], library: library, dropped: []).map(\.id), ["banded-ankle-distraction"])
        let soft = ScreenResult(screenID: ankle.id, side: .left, passed: false, failOptionID: "soft-tissue")
        XCTAssertTrue(ScreenEvaluator.drills(for: [soft], library: library, dropped: []).map(\.id).contains("calf-roll"))
        // Two retests the drill did not change drop it from the warm-up.
        let r1 = ScreenResult(screenID: ankle.id, date: Date().addingTimeInterval(-1800), side: .left, passed: false, failOptionID: "joint", pain: 2, retestOf: fail.id, drillIDs: ["banded-ankle-distraction"])
        XCTAssertTrue(ScreenEvaluator.droppedDrills([fail, r1]).isEmpty)
        let r2 = ScreenResult(screenID: ankle.id, date: Date().addingTimeInterval(-60), side: .left, passed: false, failOptionID: "joint", pain: 2, retestOf: fail.id, drillIDs: ["banded-ankle-distraction"])
        XCTAssertEqual(ScreenEvaluator.droppedDrills([fail, r1, r2]), ["banded-ankle-distraction"])
        // An improving retest resets the count.
        let better = ScreenResult(screenID: ankle.id, side: .left, passed: false, failOptionID: "joint", pain: 0, retestOf: fail.id, drillIDs: ["banded-ankle-distraction"])
        XCTAssertTrue(ScreenEvaluator.droppedDrills([fail, r1, better]).isEmpty)
        // Re-screen every 8 weeks.
        XCTAssertTrue(ScreenEvaluator.rescreenDue([]))
        XCTAssertFalse(ScreenEvaluator.rescreenDue([pass]))
        XCTAssertTrue(ScreenEvaluator.rescreenDue([ScreenResult(screenID: ankle.id, date: Date().addingTimeInterval(-60 * 86400), side: .both, passed: true)]))
        // Once the failed screen passes, stability drills stay as the warm-up.
        let bridge = try XCTUnwrap(library.screen("single-leg-bridge-test"))
        let old = ScreenResult(screenID: bridge.id, date: Date().addingTimeInterval(-86400), side: .left, passed: false, failOptionID: bridge.failOptions[0].id)
        let fixed = ScreenResult(screenID: bridge.id, date: Date(), side: .left, passed: true, pain: 0)
        XCTAssertTrue(ScreenEvaluator.maintenanceDrills([old, fixed], library: library).allSatisfy { ["activate", "stability"].contains($0.category) })
    }

    func testWarmupBuilderFollowsOrderScreensAndTime() throws {
        let lower = engine.session(profile: profile, history: [], split: .upperLower, rotation: 1)
        let plain = WarmupBuilder.build(session: lower, catalog: catalog, library: library)
        XCTAssertTrue(plain.steps.contains { $0.drillID == "lateral-band-walk" || $0.drillID == "glute-bridge-hold" || $0.drillID == "hip-airplane" })
        XCTAssertFalse(plain.steps.contains { $0.kind == .mobilise }, "no mobilisation without a failed screen")
        XCTAssertTrue(plain.steps.contains { $0.kind == .ramp })
        XCTAssertEqual(plain.steps.map(\.order), plain.steps.map(\.order).sorted())
        XCTAssertLessThanOrEqual(plain.minutes, plain.budgetMinutes + 0.01)
        // A failed ankle screen adds the joint mobilisation before activation, then a retest.
        let fail = ScreenResult(screenID: "ankle-wall-test", side: .left, passed: false, failOptionID: "joint", pain: 0)
        let screened = WarmupBuilder.build(session: lower, catalog: catalog, library: library, results: [fail])
        let mobiliseIndex = try XCTUnwrap(screened.steps.firstIndex { $0.drillID == "banded-ankle-distraction" })
        XCTAssertLessThan(mobiliseIndex, try XCTUnwrap(screened.steps.firstIndex { $0.kind == .retest }))
        // Cold or early: easy movement first.
        XCTAssertEqual(WarmupBuilder.build(session: lower, catalog: catalog, library: library, cold: true).steps.first?.drillID, "easy-movement")
        // Under 40 minutes the budget is 5 minutes.
        var thirty = profile; thirty.sessionMinutes = 30
        let short = engine.session(profile: thirty, history: [], split: .upperLower, rotation: 1)
        XCTAssertLessThanOrEqual(short.exercises.compactMap(\.rampSets).first?.count ?? 0, 2)
        let fiveMin = WarmupBuilder.build(session: short, catalog: catalog, library: library, results: [fail], cold: true)
        XCTAssertEqual(fiveMin.budgetMinutes, 5)
        XCTAssertLessThanOrEqual(fiveMin.minutes, 5.01)
        // Pressing days activate the shoulder blades; pinned and removed drills are respected.
        let upper = engine.session(profile: profile, history: [], split: .upperLower, rotation: 0)
        let upperPlan = WarmupBuilder.build(session: upper, catalog: catalog, library: library)
        XCTAssertTrue(upperPlan.steps.contains { $0.drillID == "wall-slide-drill" || $0.drillID == "er-press" })
        let removed = WarmupBuilder.build(session: upper, catalog: catalog, library: library, preferences: WarmupPreferences(pinned: ["mcgill-bird-dog"], removed: ["wall-slide-drill"]))
        XCTAssertFalse(removed.steps.contains { $0.drillID == "wall-slide-drill" })
        XCTAssertTrue(removed.steps.contains { $0.drillID == "mcgill-bird-dog" })
        // The outer-hip pain plan puts its isometrics in the warm-up.
        let hip = WarmupBuilder.build(session: lower, catalog: catalog, library: library, painClasses: ["hip/lateral-hip"])
        XCTAssertTrue(hip.steps.contains { $0.drillID == "lateral-hip-isometrics" && $0.kind == .rehab })
    }

    func testPainRuleVerdictsAndRedFlags() {
        let now = Date()
        func r(_ score: Int, _ timing: PainTiming = .during, daysAgo: Double = 0, sharp: Bool = false, flag: Bool = false) -> PainReport {
            PainReport(date: now.addingTimeInterval(-daysAgo * 86400), region: "knee", score: score, timing: timing, sharp: sharp, redFlag: flag)
        }
        XCTAssertEqual(PainRule.verdict([r(4)], region: "knee", now: now), .continueWithRule)
        XCTAssertEqual(PainRule.verdict([r(6)], region: "knee", now: now), .modify)
        XCTAssertEqual(PainRule.verdict([r(3, sharp: true)], region: "knee", now: now), .modify)
        XCTAssertEqual(PainRule.verdict([r(2, .nextDay)], region: "knee", now: now), .modify, "did not settle by the next morning")
        XCTAssertEqual(PainRule.verdict([r(2, daysAgo: 4), r(3, daysAgo: 2), r(4)], region: "knee", now: now), .modify, "rising across sessions")
        XCTAssertEqual(PainRule.verdict([r(1, flag: true)], region: "knee", now: now), .seeClinician)
        XCTAssertEqual(PainRule.verdict([r(3, daysAgo: 22), r(3, daysAgo: 1)], region: "knee", now: now), .seeClinician, "persisting 3 weeks")
        XCTAssertEqual(PainRule.verdict([r(6)], region: "hip", now: now), .continueWithRule, "regions are separate")
        // Every tree and class keeps red flags, a rebuild ladder and a referral line; no ice, no belt for pain.
        XCTAssertEqual(Set(library.trees.map(\.id)).isSuperset(of: ["knee", "low-back", "shoulder", "hip", "achilles", "elbow", "hamstring"]), true)
        for tree in library.trees {
            XCTAssertFalse(tree.redFlags.isEmpty, tree.id)
            XCTAssertNotNil(tree.referral, tree.id)
            XCTAssertTrue(tree.generalRule.contains("5/10"), tree.id)
            for c in tree.classes {
                XCTAssertFalse(c.redFlags.isEmpty, c.id); XCTAssertFalse(c.rebuild.isEmpty, c.id)
                XCTAssertTrue(c.today.substitute.values.allSatisfy { catalog.exercise($0) != nil }, c.id)
                XCTAssertTrue(c.today.addDrills.allSatisfy { library.drill($0) != nil }, c.id)
            }
        }
        let lateral = library.painClass("hip/lateral-hip")!.1
        XCTAssertTrue(lateral.today.sportNote?.localizedCaseInsensitiveContains("basketball") == true)
        XCTAssertTrue(lateral.today.avoid.joined().localizedCaseInsensitiveContains("midline"))
    }

    func testPainPlanChangesTodaysSession() throws {
        let (tree, lateral) = try XCTUnwrap(library.painClass("hip/lateral-hip"))
        var p = profile; p.split = .upperLower
        let lower = engine.session(profile: p, history: [], split: .upperLower, rotation: 1)
        let changes = PainPlan.changes(for: lateral, region: tree.id, session: lower, catalog: catalog, available: catalog.available(to: p))
        XCTAssertFalse(changes.isEmpty)
        for change in changes {
            if let to = change.to { XCTAssertEqual(lateral.today.substitute[change.from] ?? lateral.today.substitute[catalog.exercise(change.from)!.pattern], to) }
        }
        // Upper-body work is untouched by a hip plan.
        let upper = engine.session(profile: p, history: [], split: .upperLower, rotation: 0)
        XCTAssertTrue(PainPlan.changes(for: lateral, region: tree.id, session: upper, catalog: catalog, available: catalog.available(to: p)).isEmpty)
    }

    func testTechniqueGateHoldsAndOffersRegression() {
        var item = WorkoutExercise(exerciseID: "squat", sets: 3, target: SetTarget(loadKg: 100, reps: 8), reason: "", sourceIDs: [])
        for j in 0..<3 { item.sets[j].actual = SetResult(loadKg: 100, reps: 10, repsInReserve: 2) }
        item.techniqueRating = .poor
        let record = WorkoutRecord(active: ActiveWorkout(scheduled: ScheduledSession(date: Date(), session: TrainingSession(title: "T", exercises: [item], minutes: 60, focus: "")), readiness: .normal))
        let held = engine.progression(for: catalog.exercise("squat")!, setup: "Usual setup", plannedSets: 3, history: [record], knownLoad: nil, readiness: .normal)
        XCTAssertFalse(held.increased); XCTAssertEqual(held.target.loadKg, 100)
        XCTAssertTrue(held.rule.contains("technique"))
        var good = record; good.session.exercises[0].techniqueRating = .good
        XCTAssertTrue(engine.progression(for: catalog.exercise("squat")!, setup: "Usual setup", plannedSets: 3, history: [good], knownLoad: nil, readiness: .normal).increased)
        XCTAssertEqual(TechniqueGate.regression(for: catalog.exercise("squat")!, catalog: catalog).exercise?.id, "goblet-squat")
        XCTAssertEqual(TechniqueGate.regression(for: catalog.exercise("barbell-rdl")!, catalog: catalog).exercise?.id, "db-rdl")
        XCTAssertTrue(TechniqueGate.regression(for: catalog.exercise("bench-press")!, catalog: catalog).note.contains("Empty-bar"))
        // Isolation is not gated.
        var curl = item; curl = WorkoutExercise(exerciseID: "leg-extension", sets: 1, target: SetTarget(loadKg: 50, reps: 12), reason: "", sourceIDs: [])
        curl.sets[0].actual = SetResult(loadKg: 50, reps: 15, repsInReserve: 1); curl.techniqueRating = .poor
        let isoRecord = WorkoutRecord(active: ActiveWorkout(scheduled: ScheduledSession(date: Date(), session: TrainingSession(title: "T", exercises: [curl], minutes: 60, focus: "")), readiness: .normal))
        XCTAssertTrue(engine.progression(for: catalog.exercise("leg-extension")!, setup: "Usual setup", plannedSets: 1, history: [isoRecord], knownLoad: nil, readiness: .normal).increased)
    }

    func testCoreSlotPrefersStiffnessWork() {
        var p = profile; p.split = .upperLower
        let lower = engine.session(profile: p, history: [], split: .upperLower, rotation: 1)
        if let trunk = lower.exercises.first(where: { catalog.exercise($0.exerciseID)?.pattern == "trunk" }) {
            XCTAssertTrue(CoreTraining.preferredTrunk.prefix(4).contains(trunk.exerciseID), trunk.exerciseID)
        }
        XCTAssertEqual(CoreTraining.order([catalog.exercise("cable-woodchop")!, catalog.exercise("pallof-press")!]).first?.id, "pallof-press")
        XCTAssertTrue(CoreTraining.beltRule.contains("Never wear it for pain"))
    }

    func testSportDaysAreHardLateralDays() throws {
        let cal = Calendar(identifier: .iso8601)
        let monday = cal.date(from: DateComponents(year: 2026, month: 10, day: 19))!
        var p = profile; p.split = .upperLower; p.weekdays = [1, 2, 4, 5, 6, 7]; p.strengthDays = 4
        p.sportDays = [SportDay(weekday: 6, sport: .basketball, minutes: 90)]
        let plan = try engine.makePlan(profile: p, history: [], from: monday, calendar: cal)
        let sport = try XCTUnwrap(plan.sessions.first { $0.session.kind == .sport })
        XCTAssertEqual(PlanningEngine.isoWeekday(sport.date, calendar: cal), 6)
        XCTAssertEqual(sport.session.sport, .basketball)
        let dayBefore = plan.sessions.filter { PlanningEngine.isoWeekday($0.date, calendar: cal) == 5 }
        for slot in dayBefore {
            XCTAssertNotEqual(slot.session.cardioFormat, .intervals, "no hard cardio the day before")
            if slot.session.kind == .strength {
                XCTAssertFalse(slot.session.exercises.prefix(2).contains { !catalog.exercise($0.exerciseID)!.muscleInvolvement.direct.isDisjoint(with: [.quads, .hamstrings, .glutes]) }, "no priority leg day the day before")
            }
        }
        XCTAssertTrue(SportScheduling.isDayBeforeSport(cal.date(byAdding: .day, value: 4, to: monday)!, profile: p, calendar: cal))
        var bad = p; bad.sportDays = [SportDay(weekday: 6, sport: .tennis, minutes: 10)]
        XCTAssertThrowsError(try engine.validate(bad))
    }
}
