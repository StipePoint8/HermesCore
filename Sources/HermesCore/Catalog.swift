import Foundation

public struct Catalog: Sendable {
    public let exercises: [Exercise]
    public let sources: [EvidenceSource]
    public let muscleTargets: [MuscleTarget]
    public let stretches: [StretchOption]
    public init(exercises: [Exercise], sources: [EvidenceSource], muscleTargets: [MuscleTarget] = [], stretches: [StretchOption] = []) { self.exercises = exercises; self.sources = sources; self.muscleTargets = muscleTargets; self.stretches = stretches }
    public static func bundled() throws -> Catalog {
        func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
            guard let url = Bundle.module.url(forResource: name, withExtension: "json") else { throw CoachError.invalid("The exercise library could not be opened.") }
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        }
        return try Catalog(exercises: decode([Exercise].self, "exercises"), sources: decode([EvidenceSource].self, "evidence"), muscleTargets: decode([MuscleTarget].self, "muscle-targets"), stretches: decode([StretchOption].self, "stretches"))
    }
    public func exercise(_ id: String) -> Exercise? { exercises.first { $0.id == id } }
    public func target(_ id: String?) -> MuscleTarget? { muscleTargets.first { $0.id == id } }
    public func targets(for exercise: Exercise) -> [MuscleTarget] { muscleTargets.filter { $0.exercises.contains { $0.exerciseID == exercise.id } } }
    /// The training explorer includes only muscles with a resolvable movement option.
    /// Specialised head, pelvic-floor and breathing structures stay in the source atlas.
    public var trainingMuscleTargets: [MuscleTarget] {
        let exerciseIDs = Set(exercises.map(\.id))
        return muscleTargets.filter { target in
            !["Head", "Pelvic floor", "Breathing"].contains(target.region) &&
            target.exercises.contains { exerciseIDs.contains($0.exerciseID) }
        }
    }
    public func trainingAnatomyParts(from parts: [AnatomyPart]) -> [AnatomyPart] {
        let targetIDs = Set(trainingMuscleTargets.map(\.id))
        return parts.filter { $0.kind == "muscle" && $0.targetID.map(targetIDs.contains) == true }
    }
    public func sources(_ ids: [String]) -> [EvidenceSource] { ids.compactMap { id in sources.first { $0.id == id } } }
    public func available(to profile: UserProfile) -> [Exercise] {
        exercises.filter { exercise in
            guard !profile.excludedExerciseIDs.contains(exercise.id) else { return false }
            if station(for: exercise, profile: profile) != nil { return true }
            if let ids = profile.gymEquipmentIDs {
                return EquipmentRequirements.supports(exercise, ids: ids)
            }
            if exercise.requiresEquipmentInventory == true {
                return EquipmentRequirements.supports(exercise, ids: GymInventory.starter(for: profile))
            }
            if ["parallel-bar-dip", "assisted-dip", "seated-machine-dip"].contains(exercise.id) {
                return GymEquipment.matching(exercise).contains { GymInventory.starter(for: profile).contains($0.id) }
            }
            if profile.exactMachineInventory == true && !exercise.equipment.isDisjoint(with: [.machines, .cable]) { return false }
            return exercise.equipment.isSubset(of: profile.equipment.union([.bodyweight]))
        }
    }
    public func canSubstitute(_ candidate: Exercise, for original: Exercise) -> Bool {
        candidate.pattern == original.pattern || Set([candidate.pattern, original.pattern]) == Set(["dip", "horizontalPress"])
    }
    public func alternatives(to original: Exercise, profile: UserProfile, excluding: Set<String> = []) -> [Exercise] {
        available(to: profile).filter { $0.id != original.id && !excluding.contains($0.id) && canSubstitute($0, for: original) }
            .sorted { lhs, rhs in
                let l = Set(lhs.muscles).intersection(original.muscles).count
                let r = Set(rhs.muscles).intersection(original.muscles).count
                return l == r ? lhs.name < rhs.name : l > r
            }
    }
}
