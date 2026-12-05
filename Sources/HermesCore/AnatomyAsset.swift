import Foundation

public struct AnatomyPart: Decodable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let fma: String
    public let kind: String
    public let group: String?
    public let targetID: String?
    public let selectionID: String?
    public let selectionName: String?
    public let vertexOffset: Int
    public let vertexCount: Int
    public let indexOffset: Int
    public let indexCount: Int
    public var muscle: MuscleGroup? { group.flatMap(MuscleGroup.init(rawValue:)) }
    public var displayName: String { selectionName ?? name }
    public func belongsToSelection(_ part: AnatomyPart) -> Bool {
        if let selectionID, let other = part.selectionID { return selectionID == other }
        return id == part.id
    }
}

public enum AnatomyAsset {
    public static func parts() throws -> [AnatomyPart] {
        guard let manifest = Bundle.module.url(forResource: "anatomy", withExtension: "json") else { throw CoachError.invalid("The anatomy names are unavailable.") }
        return try JSONDecoder().decode([AnatomyPart].self, from: Data(contentsOf: manifest))
    }
    public static func load() throws -> (parts: [AnatomyPart], data: Data) {
        guard let mesh = Bundle.module.url(forResource: "anatomy", withExtension: "bin") else { throw CoachError.invalid("The anatomy asset is unavailable.") }
        let parts = try parts()
        let data = try Data(contentsOf: mesh, options: .mappedIfSafe)
        guard parts.allSatisfy({ $0.vertexOffset >= 0 && $0.indexOffset >= 0 && $0.vertexCount > 0 && $0.indexCount > 0 && $0.indexCount % 3 == 0 && $0.vertexOffset + $0.vertexCount * 24 <= data.count && $0.indexOffset + $0.indexCount * 4 <= data.count }) else { throw CoachError.invalid("The anatomy asset could not be read.") }
        return (parts, data)
    }
}
