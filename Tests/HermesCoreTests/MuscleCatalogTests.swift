import Foundation
import XCTest
@testable import HermesCore

final class MuscleCatalogTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    func options(_ targetID: String) throws -> Set<String> {
        Set(try XCTUnwrap(catalog.target(targetID)).exercises.map(\.exerciseID))
    }
    func testMappedMuscleSurfacesResolveAndUnmappedSurfacesStayOutOfTraining() throws {
        let parts = try AnatomyAsset.parts()
        XCTAssertGreaterThan(catalog.muscleTargets.count, 200)
        XCTAssertGreaterThan(catalog.exercises.count, 150)
        XCTAssertEqual(Set(catalog.muscleTargets.map(\.id)).count, catalog.muscleTargets.count)
        XCTAssertEqual(Set(catalog.exercises.map(\.id)).count, catalog.exercises.count)
        for part in parts {
            if part.kind == "muscle", part.targetID != nil {
                XCTAssertNotNil(catalog.target(part.targetID), part.name)
                XCTAssertNotNil(part.selectionID, part.name)
            } else {
                XCTAssertNil(part.targetID, part.name)
                XCTAssertNil(part.muscle, part.name)
                XCTAssertNil(part.selectionID, part.name)
                XCTAssertFalse(catalog.trainingAnatomyParts(from: parts).contains { $0.id == part.id })
            }
        }
        XCTAssertTrue(Set(parts.compactMap(\.targetID)).isSubset(of: Set(catalog.muscleTargets.map(\.id))))
    }
    func testSelectingAPectoralPortionHighlightsTheWholeMuscleOnlyOnThatSide() throws {
        let parts = try AnatomyAsset.parts()
        let clavicular = try XCTUnwrap(parts.first { $0.targetID == "pectoralis-major" && $0.name.hasPrefix("Left ") && $0.name.lowercased().contains("clavicular") })
        let selected = parts.filter { $0.belongsToSelection(clavicular) }
        XCTAssertEqual(selected.count, 3)
        XCTAssertTrue(selected.allSatisfy { $0.name.hasPrefix("Left ") && $0.name.lowercased().contains("pectoralis major") })
        XCTAssertTrue(selected.contains { $0.name.lowercased().contains("sternocostal") })
        XCTAssertFalse(parts.filter { $0.name.hasPrefix("Right ") }.contains { $0.belongsToSelection(clavicular) })
    }
    func testTricepsHeadsShareSelectionWhileDeltoidRegionsStayDistinct() throws {
        let parts = try AnatomyAsset.parts()
        let triceps = try XCTUnwrap(parts.first { $0.name == "Left Long head of triceps brachii" })
        XCTAssertEqual(parts.filter { $0.belongsToSelection(triceps) }.count, 3)
        let front = try XCTUnwrap(parts.first { $0.targetID == "anterior-deltoid" })
        XCTAssertTrue(parts.filter { $0.belongsToSelection(front) }.allSatisfy { $0.targetID == "anterior-deltoid" })
    }
    func testRecommendationsResolveAndEveryExerciseHasAnatomicalRelevance() {
        for target in catalog.muscleTargets {
            XCTAssertFalse(target.function.isEmpty, target.id)
            XCTAssertFalse(target.guidance.isEmpty, target.id)
            XCTAssertFalse(target.sourceURLs.isEmpty, target.id)
            XCTAssertEqual(Set(target.exercises.map(\.exerciseID)).count, target.exercises.count, target.id)
            for option in target.exercises { XCTAssertNotNil(catalog.exercise(option.exerciseID), target.id); XCTAssertFalse(option.explanation.isEmpty) }
        }
        for exercise in catalog.exercises {
            XCTAssertFalse(catalog.targets(for: exercise).isEmpty, exercise.id)
            XCTAssertFalse(exercise.cue.isEmpty, exercise.id)
            XCTAssertFalse(exercise.equipment.isEmpty, exercise.id)
            XCTAssertGreaterThan(exercise.repLow, 0, exercise.id)
            XCTAssertGreaterThanOrEqual(exercise.repHigh, exercise.repLow, exercise.id)
            XCTAssertEqual(catalog.sources(exercise.sourceIDs).count, exercise.sourceIDs.count, exercise.id)
        }
    }
    func testGluteMediusAndMaximusDoNotGetTheSameExercisePrescription() throws {
        let medius = try options("gluteus-medius")
        let maximus = try options("gluteus-maximus")
        XCTAssertTrue(medius.contains("side-lying-hip-abduction"))
        XCTAssertFalse(medius.contains("hip-thrust"))
        XCTAssertTrue(maximus.contains("hip-thrust"))
        XCTAssertFalse(maximus.contains("hip-abduction-machine"))
    }
    func testShortHamstringHeadIsNotAssignedHipHinges() throws {
        let short = try options("short-head-of-biceps-femoris")
        XCTAssertTrue(short.contains("leg-curl"))
        XCTAssertFalse(short.contains("barbell-rdl"))
        XCTAssertTrue(try options("long-head-of-biceps-femoris").contains("barbell-rdl"))
    }
    func testSimilarNamesDoNotMixToeHipAndThoracicMuscles() throws {
        let toe = try options("adductor-hallucis")
        XCTAssertTrue(toe.contains("toe-spread"))
        XCTAssertFalse(toe.contains("hip-adduction-machine"))
        XCTAssertTrue(try options("adductor-longus").contains("hip-adduction-machine"))
        XCTAssertEqual(try options("transversus-thoracis"), ["relaxed-diaphragmatic-breathing"])
        XCTAssertFalse(try options("extensor-digitorum-longus").contains("great-toe-lift"))
    }
    func testWristAndRotatorCuffRecommendationsMatchTheirMovement() throws {
        XCTAssertTrue(try options("flexor-carpi-radialis").contains("wrist-curl"))
        XCTAssertFalse(try options("flexor-carpi-radialis").contains("db-curl"))
        XCTAssertTrue(try options("infraspinatus").contains("band-external-rotation"))
        XCTAssertFalse(try options("infraspinatus").contains("band-internal-rotation"))
        XCTAssertTrue(try options("subscapularis").contains("band-internal-rotation"))
    }
    func testSpecialisedMusclesDoNotReceiveInventedGymRoutines() throws {
        for id in ["lateral-rectus", "masseter", "pubococcygeus", "genioglossus"] {
            let target = try XCTUnwrap(catalog.target(id))
            XCTAssertTrue(target.exercises.isEmpty, id)
            XCTAssertFalse(target.guidance.isEmpty, id)
        }
    }
    func testTrainingExplorerHasExercisesForEverySelectableSurface() throws {
        let parts = try AnatomyAsset.parts()
        let visible = catalog.trainingAnatomyParts(from: parts)
        XCTAssertGreaterThan(visible.count, 250)
        XCTAssertLessThan(visible.count, parts.count)
        for part in visible {
            XCTAssertEqual(part.kind, "muscle", part.name)
            let target = try XCTUnwrap(catalog.target(part.targetID))
            XCTAssertTrue(target.exercises.contains { catalog.exercise($0.exerciseID) != nil }, part.name)
            XCTAssertFalse(["Head", "Pelvic floor", "Breathing"].contains(target.region), part.name)
        }
        let visibleIDs = Set(visible.compactMap(\.targetID))
        XCTAssertTrue(visibleIDs.isSubset(of: Set(catalog.trainingMuscleTargets.map(\.id))))
        XCTAssertEqual(visibleIDs, Set(parts.compactMap(\.targetID)))
        // Keep guidance for catalog muscles even when the source has no separate mesh.
        XCTAssertFalse(visibleIDs.contains("latissimus-dorsi"))
        XCTAssertTrue(catalog.trainingMuscleTargets.contains { $0.id == "latissimus-dorsi" })
        XCTAssertFalse(visible.contains { ["masseter", "pubococcygeus", "sternohyoid", "diaphragm", "pyramidalis"].contains($0.targetID ?? "") })
    }
    func testTrainingExplorerRequiresAResolvableExerciseEvenAfterRestoringAllSourceParts() throws {
        let parts = try AnatomyAsset.parts()
        let emptyCatalog = Catalog(exercises: [], sources: catalog.sources, muscleTargets: catalog.muscleTargets)
        XCTAssertTrue(emptyCatalog.trainingAnatomyParts(from: parts).isEmpty)
        let visible = catalog.trainingAnatomyParts(from: parts)
        XCTAssertEqual(catalog.trainingAnatomyParts(from: visible).map(\.id), visible.map(\.id))
    }
    func testFrontNeckKeepsMovementMusclesAndAnInstructionReference() throws {
        let visibleIDs = Set(catalog.trainingAnatomyParts(from: try AnatomyAsset.parts()).compactMap(\.targetID))
        for id in ["sternocleidomastoid", "longus-colli", "longus-capitis", "scalenus-anterior"] {
            XCTAssertTrue(visibleIDs.contains(id), id)
            XCTAssertTrue(try options(id).contains("gentle-neck-flexion-press"), id)
        }
        for id in ["geniohyoid", "mylohyoid", "sternohyoid", "sternothyroid", "omohyoid"] {
            XCTAssertFalse(visibleIDs.contains(id), id)
        }
        let exercise = try XCTUnwrap(catalog.exercise("gentle-neck-flexion-press"))
        XCTAssertNotNil(exercise.techniqueURL.flatMap(URL.init(string:)))
        XCTAssertEqual(exercise.loadKind, .bodyweight)
    }
    func testNewEquipmentChoicesRespectProfileExclusions() throws {
        var profile = UserProfile(); profile.equipment = [.bodyweight, .bands]
        profile.excludedExerciseIDs = ["standing-band-abduction"]
        let available = Set(catalog.available(to: profile).map(\.id))
        XCTAssertTrue(available.contains("side-lying-hip-abduction"))
        XCTAssertTrue(available.contains("band-side-step"))
        XCTAssertFalse(available.contains("standing-band-abduction"))
        XCTAssertFalse(available.contains("hip-abduction-machine"))
    }
}
