import Foundation
import XCTest
@testable import HermesCore

final class AnatomyAssetTests: XCTestCase {
    func testOriginalBodyPartsAnatomyCoversBothSidesOfAvailableGroups() throws {
        let asset = try AnatomyAsset.load()
        XCTAssertGreaterThan(asset.parts.filter { $0.kind == "muscle" }.count, 400)
        XCTAssertEqual(Set(asset.parts.map(\.id)).count, asset.parts.count)
        XCTAssertTrue(asset.parts.allSatisfy { $0.id.hasPrefix("bp3d-") && $0.fma.hasPrefix("FMA") })
        XCTAssertFalse(asset.parts.contains { $0.muscle == .lats })
        for muscle in MuscleGroup.allCases where muscle != .lats {
            let parts = asset.parts.filter { $0.muscle == muscle }
            XCTAssertTrue(parts.contains { $0.name.hasPrefix("Left ") }, muscle.name)
            XCTAssertTrue(parts.contains { $0.name.hasPrefix("Right ") }, muscle.name)
        }
        XCTAssertTrue(asset.parts.filter { $0.name.lowercased().contains("coracobrachialis") }.allSatisfy { $0.muscle == nil })
        XCTAssertTrue(asset.parts.filter { $0.muscle == .rearDelts }.allSatisfy { $0.name.lowercased().contains("spinal") })
    }
    func testUnmodeledMusclesKeepTrainingGuidanceWithoutSubstituteGeometry() throws {
        let catalog = try Catalog.bundled()
        let parts = try AnatomyAsset.parts()
        for id in ["latissimus-dorsi", "rectus-abdominis", "internal-abdominal-oblique", "transversus-abdominis"] {
            let target = try XCTUnwrap(catalog.target(id))
            XCTAssertFalse(target.exercises.isEmpty, id)
            XCTAssertFalse(parts.contains { $0.targetID == id }, id)
            XCTAssertTrue(catalog.trainingMuscleTargets.contains { $0.id == id }, id)
        }
        for part in catalog.trainingAnatomyParts(from: parts) {
            XCTAssertNotNil(catalog.target(part.targetID))
        }
        XCTAssertTrue(ContentNotices.anatomyLicense.contains("Attribution 4.0 International"))
        XCTAssertFalse(ContentNotices.anatomyLicense.contains("Attribution-ShareAlike 4.0 International Public License"))
        XCTAssertTrue(ContentNotices.anatomyAttribution.contains("BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International"))
    }
    func testMeshBuffersContainFiniteCoordinatesAndValidIndices() throws {
        let asset = try AnatomyAsset.load()
        let valid = asset.data.withUnsafeBytes { bytes -> Bool in
            for part in asset.parts {
                for i in 0..<part.vertexCount {
                    for axis in 0..<6 {
                        let value = bytes.loadUnaligned(fromByteOffset: part.vertexOffset + i * 24 + axis * 4, as: Float.self)
                        if !value.isFinite || abs(value) > 2.01 { return false }
                    }
                }
                for i in 0..<part.indexCount {
                    let index = bytes.loadUnaligned(fromByteOffset: part.indexOffset + i * 4, as: UInt32.self)
                    if index >= UInt32(part.vertexCount) { return false }
                }
            }
            return true
        }
        XCTAssertTrue(valid)
    }
}
