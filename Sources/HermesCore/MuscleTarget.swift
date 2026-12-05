import Foundation

public enum MuscleExerciseRole: String, Codable, Sendable {
    case direct, assisting, stabilising
    public var label: String {
        switch self { case .direct: "Targeted work"; case .assisting: "Works alongside other muscles"; case .stabilising: "Stabilising role" }
    }
}

public struct MuscleExercise: Codable, Identifiable, Hashable, Sendable {
    public let exerciseID: String
    public let role: MuscleExerciseRole
    public let explanation: String
    public var id: String { exerciseID }
}

/// Curated anatomical relevance, not a ranking of individual hypertrophy outcomes.
public struct MuscleTarget: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let region: String
    public let function: String
    public let group: MuscleGroup?
    public let posterior: Bool
    public let exercises: [MuscleExercise]
    public let guidance: String
    public let sourceURLs: [String]
    /// Curated range choices for this named muscle; absence preserves older catalogues.
    public var rangeOptionIDs: [String]? = nil
    public var rangeNote: String? = nil
}
