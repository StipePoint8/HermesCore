import Foundation

/// The job of a working set inside an exercise.
public enum SetRole: String, Codable, Sendable {
    case working, top, backoff, drop, myo, amrap
    public var label: String {
        switch self {
        case .working: "Working set"
        case .top: "Top set"
        case .backoff: "Back-off"
        case .drop: "Drop set"
        case .myo: "Myo-rep cluster"
        case .amrap: "Max-reps test"
        }
    }
}

/// How the next target is chosen for one exercise. One picker per exercise, one line each.
public enum ProgressionScheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case double = "Double progression"
    case topSetBackoff = "Top set + back-offs"
    case linear = "Fixed reps, add weight"
    case autoregulated = "Effort-led (RIR)"
    public var id: String { rawValue }
    public var detail: String {
        switch self {
        case .double: "Add reps inside the range; add weight once every set reaches the top."
        case .topSetBackoff: "One heavy top set of 3–5, then lighter back-offs at −10–15 %."
        case .linear: "Same reps every session; add the smallest step until you miss."
        case .autoregulated: "Weight moves so the top set lands on the target reps in reserve."
        }
    }
}

/// One planned warm-up step with its load. Logged ramp sets stay out of working-set volume.
public struct RampSet: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let percent: Double
    public let reps: Int
    public let loadKg: Double?
    public init(index: Int, percent: Double, reps: Int, loadKg: Double?) { self.index = index; self.percent = percent; self.reps = reps; self.loadKg = loadKg }
}

/// Squat University's technique continuum, rated by the lifter after a session or set.
public enum TechniqueRating: String, Codable, CaseIterable, Identifiable, Sendable {
    case optimal = "Optimal", good = "Good", poor = "Poor"
    public var id: String { rawValue }
    public var detail: String {
        switch self {
        case .optimal: "Every rep matched the checklist."
        case .good: "Small faults that cues fixed."
        case .poor: "Faults the cues did not fix, or form broke under the load."
        }
    }
}

public enum ReferenceSex: String, Codable, CaseIterable, Identifiable, Sendable {
    case men = "Men", women = "Women"
    public var id: String { rawValue }
}

/// A saved slot in "My usual programme".
public struct ProgrammeSlot: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var exerciseID: String
    /// Movement role the slot fills when its exercise is unavailable.
    public var role: String?
    public var sets: Int
    public var repLow: Int?
    public var repHigh: Int?
    public var restSeconds: Int?
    public var scheme: ProgressionScheme?
    public init(id: UUID = UUID(), exerciseID: String, role: String?, sets: Int, repLow: Int? = nil, repHigh: Int? = nil, restSeconds: Int? = nil, scheme: ProgressionScheme? = nil) {
        self.id = id; self.exerciseID = exerciseID; self.role = role; self.sets = sets; self.repLow = repLow; self.repHigh = repHigh; self.restSeconds = restSeconds; self.scheme = scheme
    }
    public var repRange: ClosedRange<Int>? {
        guard let repLow, let repHigh, repLow >= 1, repHigh >= repLow else { return nil }
        return repLow...repHigh
    }
}

/// Saved session templates keyed by session title ("Upper body A"). The planner keeps these
/// slots in order and only fills the gaps (an unavailable exercise falls back to its role).
public struct ProgrammeOverrides: Codable, Equatable, Sendable {
    public var sessions: [String: [ProgrammeSlot]]
    public var savedAt: Date?
    public init(sessions: [String: [ProgrammeSlot]] = [:], savedAt: Date? = nil) { self.sessions = sessions; self.savedAt = savedAt }
}

public extension SetResult {
    /// Reps in reserve, rounded in the lifter's favour: a half step counts as the higher whole number.
    var effectiveReserve: Int? { repsInReserve.map { $0 + (halfStep == true ? 1 : 0) } }
}
