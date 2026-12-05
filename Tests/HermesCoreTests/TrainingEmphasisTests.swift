import Foundation
import XCTest
@testable import HermesCore

final class TrainingEmphasisTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    var engine: PlanningEngine { PlanningEngine(catalog: catalog) }
    func profile(_ emphasis: TrainingEmphasis? = nil, minutes: Int = 60) -> UserProfile {
        var p = UserProfile(); p.adultConfirmed = true; p.experience = .regular
        p.emphasis = emphasis; p.sessionMinutes = minutes; return p
    }
    func patterns(_ session: TrainingSession) -> [String] { session.exercises.compactMap { catalog.exercise($0.exerciseID)?.pattern } }
    func session(_ p: UserProfile, split: TrainingSplit = .fullBody, rotation: Int = 0) -> TrainingSession { engine.session(profile: p, history: [], split: split, rotation: rotation) }
    func testDefaultPreservesExistingProgramme() throws {
        for split in [TrainingSplit.fullBody, .upperLower, .pushPullLegs] {
            for rotation in 0..<3 {
                XCTAssertEqual(patterns(session(profile(), split: split, rotation: rotation)), patterns(session(profile(.balanced), split: split, rotation: rotation)))
            }
        }
        let old = try JSONEncoder.hermes.encode(profile())
        XCTAssertNil(try JSONDecoder.hermes.decode(UserProfile.self, from: old).emphasis)
    }
    func testGlutesAndArmsAreRealExerciseChoicesWithinSameBudget() {
        let focused = session(profile(.glutesAndArms))
        XCTAssertEqual(Array(patterns(focused).prefix(6)), ["squat", "horizontalPress", "row", "hipExtension", "elbowFlexion", "elbowExtension"])
        let baseline = session(profile())
        XCTAssertEqual(focused.minutes, baseline.minutes)
        // Same per-slot set allocation. A longer-rest accessory (barbell hip thrust) can crowd out
        // the optional seventh rotating slot, but never the six template slots or the time budget.
        XCTAssertEqual(focused.exercises.prefix(6).map { $0.sets.count }, baseline.exercises.prefix(6).map { $0.sets.count })
        XCTAssertGreaterThanOrEqual(focused.exercises.count, 6)
        XCTAssertLessThanOrEqual(SessionBudget.estimatedMinutes(focused.exercises, catalog: catalog, short: false), 60)
    }
    func testSplitRolesAreRespected() {
        let p = profile(.glutesAndArms)
        let push = patterns(session(p, split: .pushPullLegs, rotation: 0))
        let pull = patterns(session(p, split: .pushPullLegs, rotation: 1))
        let legs = patterns(session(p, split: .pushPullLegs, rotation: 2))
        XCTAssertTrue(push.contains("elbowExtension")); XCTAssertFalse(push.contains("elbowFlexion")); XCTAssertFalse(push.contains("hipExtension"))
        XCTAssertTrue(pull.contains("elbowFlexion")); XCTAssertFalse(pull.contains("elbowExtension")); XCTAssertFalse(pull.contains("hipExtension"))
        XCTAssertTrue(legs.contains("hipExtension")); XCTAssertFalse(legs.contains("elbowFlexion"))
    }
    func testShortSessionsKeepTheMainMovementsWithoutExtraSets() {
        for emphasis in TrainingEmphasis.allCases {
            let s = session(profile(emphasis, minutes: 20))
            XCTAssertEqual(patterns(s), ["squat", "horizontalPress", "row"])
            XCTAssertEqual(s.exercises.count, 3)
        }
    }
    func testGlutePreferenceDoesNotClaimToExplainAnArmExercise() throws {
        let push = session(profile(.glutes), split: .pushPullLegs, rotation: 0)
        let triceps = try XCTUnwrap(push.exercises.first { catalog.exercise($0.exerciseID)?.pattern == "elbowExtension" })
        XCTAssertFalse(triceps.reason.contains("reflects your glute"))
        XCTAssertFalse(triceps.sourceIDs.contains("glutes"))
    }
    func testFocusHonoursEquipmentExclusionsAndMaintenance() {
        var p = profile(.glutesAndArms); p.equipment = [.dumbbells]; p.excludedExerciseIDs = ["hip-thrust", "db-triceps"]
        let s = engine.session(profile: p, history: [], split: .fullBody, rotation: 0, maintenance: true)
        for item in s.exercises {
            let exercise = catalog.exercise(item.exerciseID)!
            XCTAssertTrue(exercise.equipment.isSubset(of: p.equipment.union([.bodyweight])))
            XCTAssertFalse(p.excludedExerciseIDs.contains(exercise.id))
            XCTAssertEqual(item.sets.count, 2)
        }
        XCTAssertEqual(Set(s.exercises.map(\.exerciseID)).count, s.exercises.count)
    }
    func testAllFocusSourcesExistAndPreferencePersists() throws {
        for emphasis in TrainingEmphasis.allCases {
            XCTAssertEqual(catalog.sources(emphasis.sourceIDs).count, emphasis.sourceIDs.count)
            let p = profile(emphasis)
            XCTAssertEqual(try JSONDecoder.hermes.decode(UserProfile.self, from: JSONEncoder.hermes.encode(p)).emphasis, emphasis)
        }
    }
}
