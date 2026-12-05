import Foundation
import XCTest
@testable import HermesCore

/// WP6: bodyweight days that progress.
final class BodyweightLadderTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    var engine: PlanningEngine { PlanningEngine(catalog: catalog) }
    var profile: UserProfile { var p = UserProfile(); p.adultConfirmed = true; p.experience = .regular; return p }
    func record(_ id: String, _ reps: [Int], rir: Int? = 1, daysAgo: Double) -> WorkoutRecord {
        var item = WorkoutExercise(exerciseID: id, sets: reps.count, target: SetTarget(loadKg: 0, reps: reps[0]), reason: "", sourceIDs: [], setup: "Bodyweight session")
        for (i, r) in reps.enumerated() { item.sets[i].actual = SetResult(loadKg: 0, reps: r, repsInReserve: rir, loggedAt: Date().addingTimeInterval(-daysAgo * 86400)) }
        var session = TrainingSession(title: "Bodyweight A", exercises: [item], minutes: 60, focus: ""); session.bodyweightOnly = true
        let end = Date().addingTimeInterval(-daysAgo * 86400)
        return WorkoutRecord(active: ActiveWorkout(scheduled: ScheduledSession(date: end, session: session), readiness: .normal, now: end.addingTimeInterval(-3600)), endedAt: end)
    }

    func testEveryFamilyPromotesAndDemotes() throws {
        let all = catalog.exercises
        let tracks = Set(all.compactMap { $0.ladder?.trackKey })
        XCTAssertTrue(tracks.isSuperset(of: ["push:push", "pull:pull", "row:row", "dip:dip", "squat:squat", "hinge:hinge", "kneeFlexion:kneeFlexion", "calf:calf", "trunk:antiExtension", "trunk:lateral", "trunk:flexion"]))
        for track in tracks.sorted() {
            let rungs = LadderEngine.rungs(track, available: all)
            guard rungs.count >= 2 else { continue }
            let low = rungs[0], info = low.ladder!
            let criterion = try XCTUnwrap(info.promoteAt, track)
            let value = (low.isHold ? criterion.seconds : criterion.reps) ?? criterion.reps ?? criterion.seconds ?? 10
            let met = Array(repeating: value, count: criterion.sets)
            let history = [record(low.id, met, daysAgo: 2), record(low.id, met, daysAgo: 5)]
            let up = try XCTUnwrap(LadderEngine.current(track: track, available: all, history: history, startLevel: info.level))
            XCTAssertEqual(up.moved, 1, "\(track) promotes from \(low.id)")
            XCTAssertGreaterThan(up.exercise.ladder!.level, info.level, track)
            // Once is not enough.
            XCTAssertEqual(LadderEngine.current(track: track, available: all, history: [history[0]], startLevel: info.level)?.moved, 0, track)
            // Two sessions below the floor step down a rung.
            let high = rungs.last!
            if let floor = high.ladder?.demoteBelow {
                let weak = Array(repeating: max(1, ((high.isHold ? floor.seconds : floor.reps) ?? 3) - 1), count: floor.sets)
                let down = try XCTUnwrap(LadderEngine.current(track: track, available: all, history: [record(high.id, weak, daysAgo: 2), record(high.id, weak, daysAgo: 6)], startLevel: high.ladder!.level))
                XCTAssertEqual(down.moved, -1, "\(track) demotes from \(high.id)")
            }
        }
        // Pain above 3/10 on a rung steps it down.
        let pain = [PainReport(region: "knee", score: 5, timing: .during, exerciseID: "pistol-squat")]
        XCTAssertEqual(LadderEngine.current(track: "squat:squat", available: all, history: [record("pistol-squat", [5, 5, 5], daysAgo: 2)], pain: pain, startLevel: 10)?.moved, -1)
        // Below the target, reps build by one per set.
        let build = try XCTUnwrap(LadderEngine.current(track: "push:push", available: all, history: [record("decline-pushup", [8, 8, 7], rir: 2, daysAgo: 2)], startLevel: 6))
        XCTAssertEqual(build.exercise.id, "decline-pushup"); XCTAssertEqual(build.reps, 8)
    }

    func testThirtyRepsForcePromotion() throws {
        let all = catalog.exercises
        let d = try XCTUnwrap(LadderEngine.current(track: "squat:squat", available: all, history: [record("bodyweight-squat", [31, 20, 20], rir: 2, daysAgo: 2)], startLevel: 2))
        XCTAssertEqual(d.moved, 1)
        XCTAssertTrue(d.reason.contains("30"))
        // Rep targets are per set. The session template assigns the number of sets.
        XCTAssertEqual(LadderEngine.startReps(catalog.exercise("pistol-squat")!), 5)
        XCTAssertEqual(LadderEngine.startReps(catalog.exercise("full-nordic")!), 3)
        XCTAssertEqual(LadderEngine.startReps(catalog.exercise("one-arm-pushup")!), 3)
    }

    func testTemplateAtSixtyAndThirtyMinutes() throws {
        var p = profile; p.weekdays = [1, 3, 5, 6]; p.strengthDays = 4; p.bodyweightWeekdays = [6]
        let hour = engine.session(profile: p, history: [], split: .fullBody, rotation: 0, bodyweight: true)
        XCTAssertEqual(hour.bodyweightOnly, true)
        XCTAssertTrue(hour.title.hasPrefix("Bodyweight"))
        XCTAssertTrue(hour.exercises.allSatisfy { catalog.exercise($0.exerciseID)?.ladder != nil }, "\(hour.exercises.map(\.exerciseID))")
        let blocks = Dictionary(grouping: hour.exercises.filter { $0.supersetGroup != nil }, by: { $0.supersetGroup! })
        XCTAssertEqual(blocks.count, 3, "A, B and C are pairs")
        XCTAssertTrue(blocks.values.allSatisfy { $0.count == 2 })
        let first = try XCTUnwrap(hour.exercises.first)
        XCTAssertEqual(first.sets.count, 4)
        XCTAssertFalse(first.reason.contains("3 ×"))
        XCTAssertFalse(first.rule?.contains("3 ×") ?? false)
        let hard = hour.exercises.reduce(0) { $0 + $1.sets.count }
        XCTAssertTrue((18...27).contains(hard), "\(hard) hard sets")
        XCTAssertFalse(hour.focus.contains("no loaded pull"))
        var short = p; short.sessionMinutes = 30
        let half = engine.session(profile: short, history: [], split: .fullBody, rotation: 0, bodyweight: true)
        let trunk = half.exercises.filter { $0.selectionRole?.hasPrefix("trunk") == true }
        XCTAssertEqual(trunk.count, 1, "D shrinks to one exercise")
        XCTAssertTrue(half.exercises.filter { $0.selectionRole?.hasPrefix("hinge") == true || $0.selectionRole?.hasPrefix("calf") == true }.allSatisfy { $0.sets.count == 2 })
        XCTAssertFalse(half.exercises.contains { $0.selectionRole == "pull:pull" })
        // Two bodyweight days in a week alternate emphasis.
        let dayB = engine.session(profile: p, history: [], split: .fullBody, rotation: 0, priorSessions: [hour], bodyweight: true)
        XCTAssertEqual(dayB.title, "Bodyweight B")
        XCTAssertNotEqual(dayB.exercises.map(\.exerciseID), hour.exercises.map(\.exerciseID))
        // Pair rest 60–90 s, block rest 2–3 min.
        var active = ActiveWorkout(scheduled: ScheduledSession(date: Date(), session: hour), readiness: .normal)
        let a1 = active.session.exercises[0]
        try WorkoutOperations.log(SetResult(loadKg: 0, reps: 5, repsInReserve: 2), exerciseID: a1.id, setID: a1.sets[0].id, active: &active, catalog: catalog)
        XCTAssertEqual(active.restUntil.map { Int(($0.timeIntervalSinceNow).rounded()) }, BodyweightDay.pairRest)
    }

    func testTravelKitUnlocksRowsPullUpsAndAssistedNordics() {
        let floor = catalog.available(to: MixedTraining.bodyweightProfile(profile))
        XCTAssertFalse(floor.contains { $0.id == "suspension-row" })
        XCTAssertTrue(floor.contains { $0.id == "towel-door-row" || $0.id == "table-row" }, "rows use a door or a table without the kit")
        XCTAssertFalse(floor.contains { $0.id == "pull-up" })
        var kit = profile; kit.travelKit = true
        let unlocked = catalog.available(to: MixedTraining.bodyweightProfile(kit))
        XCTAssertTrue(unlocked.contains { $0.id == "suspension-row" })
        XCTAssertTrue(unlocked.contains { $0.id == "pull-up" })
        XCTAssertTrue(unlocked.contains { $0.id == "band-resisted-pushup" })
        XCTAssertTrue(unlocked.contains { $0.id == "band-assisted-nordic" })
        var p = kit; p.weekdays = [1, 3, 5, 6]; p.strengthDays = 4; p.bodyweightWeekdays = [6]
        let s = engine.session(profile: p, history: [], split: .fullBody, rotation: 0, bodyweight: true)
        XCTAssertTrue(s.exercises.contains { $0.selectionRole == "pull:pull" }, "a bar adds the pull-up ladder")
        XCTAssertTrue(s.exercises.contains { $0.selectionRole == "row:row" })
    }

    func testFirstNordicIsSpacedFromHeavyLegDays() throws {
        let cal = Calendar(identifier: .iso8601)
        let monday = cal.date(from: DateComponents(year: 2026, month: 10, day: 19))!
        var p = profile; p.split = .fullBody; p.weekdays = [1, 2, 4, 6]; p.strengthDays = 4; p.bodyweightWeekdays = [2]
        let plan = try engine.makePlan(profile: p, history: [], from: monday, calendar: cal)
        let bw = try XCTUnwrap(plan.sessions.first { $0.session.bodyweightOnly == true })
        let legSoon = plan.sessions.contains { $0.session.kind == .strength && $0.session.bodyweightOnly != true && $0.date > bw.date && $0.date.timeIntervalSince(bw.date) <= 72 * 3600 }
        let hasNordic = bw.session.exercises.contains { catalog.exercise($0.exerciseID).map(LadderEngine.isNordic) == true }
        if legSoon { XCTAssertFalse(hasNordic, "first-ever Nordic at least 72 h before a heavy leg day") }
        // The Nordic introduction dose: 2 × 3 for the first exposures.
        let later = [record("hamstring-walkout", [12, 12, 12], daysAgo: 30)]
        let d = engine.progression(for: catalog.exercise("full-nordic")!, setup: "Bodyweight session", plannedSets: 2, history: later, knownLoad: nil, readiness: .normal)
        XCTAssertEqual(d.target.reps, 3)
    }

    func testWeeklyVolumeCountsBodyweightDaysAndGymSlotsSkipLadderRungs() throws {
        var p = profile; p.weekdays = [1, 3, 5, 6]; p.strengthDays = 4; p.bodyweightWeekdays = [6]
        let plan = try engine.makePlan(profile: p, history: [], from: Calendar(identifier: .iso8601).date(from: DateComponents(year: 2026, month: 10, day: 19))!, calendar: Calendar(identifier: .iso8601))
        let bw = plan.sessions.filter { $0.session.bodyweightOnly == true }.map(\.session)
        XCTAssertEqual(bw.count, 1)
        let withBW = WeeklyVolume.fractionalSets(plan.sessions.map(\.session), catalog: catalog)
        let without = WeeklyVolume.fractionalSets(plan.sessions.filter { $0.session.bodyweightOnly != true }.map(\.session), catalog: catalog)
        XCTAssertGreaterThan(withBW[.quads, default: 0], without[.quads, default: 0])
        XCTAssertGreaterThan(withBW[.chest, default: 0], without[.chest, default: 0])
        for slot in plan.sessions where slot.session.kind == .strength && slot.session.bodyweightOnly != true {
            XCTAssertFalse(slot.session.exercises.contains { catalog.exercise($0.exerciseID)?.ladderOnly == true }, slot.session.title)
        }
    }

    func testOldProfilesAndExercisesWithoutLadderFieldsDecode() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder.hermes.encode(profile)) as? [String: Any])
        for key in ["travelKit", "sportDays", "loading", "programme", "customExercises", "volumeAdjustments", "rirOffset"] { json.removeValue(forKey: key) }
        let decoded = try JSONDecoder.hermes.decode(UserProfile.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.travelKit); XCTAssertNil(decoded.sportDays)
        var exercise = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(catalog.exercise("push-up")!)) as? [String: Any])
        for key in ["ladder", "technique", "demonstration", "ladderOnly", "loop", "heavyStrengthRange"] { exercise.removeValue(forKey: key) }
        let old = try JSONDecoder().decode(Exercise.self, from: JSONSerialization.data(withJSONObject: exercise))
        XCTAssertNil(old.ladder); XCTAssertEqual(old.id, "push-up")
    }
}
