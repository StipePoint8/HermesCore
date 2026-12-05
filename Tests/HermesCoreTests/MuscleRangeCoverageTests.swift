import Foundation
import XCTest
@testable import HermesCore

final class MuscleRangeCoverageTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testEverySelectableMuscleHasExplicitResolvedExerciseAndRangeChoices() throws {
        for target in catalog.trainingMuscleTargets {
            let ids = try XCTUnwrap(target.rangeOptionIDs, target.id)
            XCTAssertFalse(ids.isEmpty, target.id)
            XCTAssertEqual(Set(ids).count, ids.count, target.id)
            XCTAssertEqual(catalog.stretches(for: target).map(\.id), ids, target.id)
            XCTAssertFalse(try XCTUnwrap(target.rangeNote, target.id).isEmpty, target.id)
            XCTAssertFalse(target.exercises.isEmpty, target.id)
            for link in target.exercises { XCTAssertNotNil(catalog.exercise(link.exerciseID), target.id) }
        }
    }

    func testFootFlexorsAndExtensorsGetOppositeToeRangeOptions() throws {
        for id in ["abductor-hallucis", "flexor-digitorum-brevis", "flexor-hallucis-longus", "quadratus-plantae", "plantar-interossei"] {
            let target = try XCTUnwrap(catalog.target(id))
            XCTAssertEqual(catalog.stretches(for: target).map(\.id), ["seated-toe-extension-stretch"], id)
        }
        for id in ["extensor-digitorum-brevis", "extensor-hallucis-brevis", "extensor-digitorum-longus", "extensor-hallucis-longus"] {
            let choices = catalog.stretches(for: try XCTUnwrap(catalog.target(id)))
            XCTAssertTrue(choices.contains { $0.id == "seated-toe-flexion-stretch" }, id)
            XCTAssertFalse(choices.contains { $0.id == "seated-toe-extension-stretch" }, id)
        }
    }

    func testGeneralMobilityCannotReplaceCuratedChoicesOrClaimSpecificity() throws {
        let foot = try XCTUnwrap(catalog.target("abductor-hallucis"))
        let choices = Set(catalog.stretches(for: foot).map(\.id))
        let general = catalog.regionalMobility(for: foot)
        XCTAssertTrue(general.allSatisfy { $0.kind == .mobility && !choices.contains($0.id) })
        var neck = try XCTUnwrap(catalog.target("longus-colli"))
        XCTAssertTrue(catalog.stretches(for: neck).allSatisfy { $0.kind == .mobility && !$0.isSpecific(to: neck) })
        neck.rangeOptionIDs = nil
        XCTAssertTrue(catalog.stretches(for: neck).isEmpty, "No generic region fallback for a named target")
    }

    func testToeExerciseLinksRespectTheActionAndUnmeasuredStructures() throws {
        for id in ["adductor-hallucis", "plantar-interossei"] {
            XCTAssertEqual(catalog.target(id)?.exercises.first { $0.exerciseID == "toe-spread" }?.role, .assisting)
        }
        XCTAssertEqual(catalog.target("flexor-hallucis-longus")?.exercises.first { $0.exerciseID == "short-foot" }?.role, .assisting)
        for id in ["extensor-digitorum-brevis", "extensor-digitorum-longus"] {
            let target = try XCTUnwrap(catalog.target(id))
            XCTAssertEqual(target.exercises.first { $0.exerciseID == "lesser-toe-lift" }?.role, .direct)
            XCTAssertFalse(target.exercises.contains { $0.exerciseID == "great-toe-lift" })
        }
        let variable = try XCTUnwrap(catalog.target("opponens-digiti-minimi-muscle-of-foot"))
        XCTAssertTrue(variable.exercises.allSatisfy { $0.role == .stabilising && $0.explanation.contains("not measured separately") })
    }

    func testFootPracticeExplainsActionAndDoesNotCopyResearchTestingDose() throws {
        for id in ["short-foot", "toe-spread", "great-toe-lift", "lesser-toe-lift", "toe-towel-curl", "toe-lift"] {
            let exercise = try XCTUnwrap(catalog.exercise(id))
            let reason = catalog.rationale(for: exercise)
            XCTAssertTrue(exercise.isControlPractice, id)
            XCTAssertTrue(reason.specificSourceIDs.contains("foot-intrinsic-training"), id)
            XCTAssertEqual(catalog.sources(reason.sourceIDs).count, reason.sourceIDs.count, id)
            XCTAssertTrue(reason.doseReason.contains("not a proven optimum"), id)
            XCTAssertTrue(reason.doseReason.contains("Do not train this drill to failure"), id)
            XCTAssertFalse(reason.doseReason.contains("40 repetitions"), id)
            XCTAssertTrue(reason.loadManagement.contains("pain relief was not superior"), id)
        }
        XCTAssertTrue(catalog.rationale(for: try XCTUnwrap(catalog.exercise("short-foot"))).purpose.contains("keeping the toes long"))
        XCTAssertTrue(catalog.rationale(for: try XCTUnwrap(catalog.exercise("lesser-toe-lift"))).purpose.contains("big toe stays"))
    }

    func testRangeMetadataDecodesOlderCatalogues() throws {
        let target = try XCTUnwrap(catalog.target("gastrocnemius"))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(target)) as? [String: Any])
        object.removeValue(forKey: "rangeOptionIDs"); object.removeValue(forKey: "rangeNote")
        let old = try JSONDecoder().decode(MuscleTarget.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.rangeOptionIDs)
        XCTAssertNil(old.rangeNote)
        XCTAssertTrue(catalog.stretches(for: old).contains { $0.id == "calf-straight-stretch" })
    }
}
