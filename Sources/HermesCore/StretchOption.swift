import Foundation

public struct StretchOption: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case stretch = "Stretch", mobility = "Mobility", contractRelax = "Contract–relax" }
    public let id: String
    public let name: String
    public let kind: Kind
    public let focus: String
    public let targetIDs: [String]
    public let regions: [String]
    public let instructions: String
    public let equipment: String
    public let referenceURL: String
    public let sourceIDs: [String]
    public let sideCount: Int?
    public let purpose: String?
    public let evidenceNote: String?
    public let specificSourceIDs: [String]?
    public var videoURL: String? = nil
    public var videoNote: String? = nil
    public var sides: Int { sideCount == 2 ? 2 : 1 }
    public var startingCount: Int { (kind == .mobility ? 6 : 2) * sides }
    public func isSpecific(to target: MuscleTarget) -> Bool { targetIDs.contains(target.id) }
}

public struct MobilityRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let optionID: String
    public let date: Date
    public let secondsPerHold: Int?
    public let repetitions: Int
    public init(optionID: String, date: Date = Date(), secondsPerHold: Int?, repetitions: Int) {
        id = UUID(); self.optionID = optionID; self.date = date; self.secondsPerHold = secondsPerHold; self.repetitions = repetitions
    }
}

public extension Catalog {
    func stretches(for group: MuscleGroup) -> [StretchOption] {
        let targets = muscleTargets.filter { $0.group == group }
        let ids = Set(targets.map(\.id))
        let regions = Set(targets.map(\.region))
        let specific = stretches.filter { !ids.isDisjoint(with: $0.targetIDs) }
        return specific.isEmpty ? stretches.filter { !regions.isDisjoint(with: $0.regions) } : specific
    }
    func stretches(for target: MuscleTarget) -> [StretchOption] {
        if let ids = target.rangeOptionIDs { return ids.compactMap { id in stretches.first { $0.id == id } } }
        return stretches.filter { $0.targetIDs.contains(target.id) }.sorted { $0.name < $1.name }
    }
    func regionalMobility(for target: MuscleTarget) -> [StretchOption] {
        let selected = Set(stretches(for: target).map(\.id))
        return stretches.filter { $0.kind == .mobility && $0.regions.contains(target.region) && !selected.contains($0.id) }.sorted { $0.name < $1.name }
    }
}
