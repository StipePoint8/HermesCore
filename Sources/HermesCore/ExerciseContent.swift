import Foundation

/// Structured technique card: set-up, cues, the standard a rep must meet, faults with cue ladders.
public struct ExerciseTechnique: Codable, Hashable, Sendable {
    public struct Fault: Codable, Hashable, Sendable {
        public let fault: String
        public let fix: String
        public init(fault: String, fix: String) { self.fault = fault; self.fix = fix }
    }
    public let setup: [String]
    public let cues: [String]
    public let standard: String
    public let faults: [Fault]
    public let breathing: String
    public let sources: [String]
    public init(setup: [String], cues: [String], standard: String, faults: [Fault], breathing: String, sources: [String]) {
        self.setup = setup; self.cues = cues; self.standard = standard; self.faults = faults; self.breathing = breathing; self.sources = sources
    }
    /// The first two lines shown at a glance on the Training segment.
    public var glance: [String] { Array((setup.prefix(1) + cues.prefix(1))) }
}

/// One reviewed demonstration video. Only the id is shipped; titles resolve on device via oEmbed.
public struct Demonstration: Codable, Hashable, Sendable {
    public let videoID: String
    public let start: Int?
    public let end: Int?
    public let channel: String
    public let note: String?
    public let reviewed: String
    public let title: String?
    /// exact | variation | family — how closely the video matches this exercise.
    public let match: String?
    public init(videoID: String, start: Int? = nil, end: Int? = nil, channel: String, note: String? = nil, reviewed: String, title: String? = nil, match: String? = nil) {
        self.videoID = videoID; self.start = start; self.end = end; self.channel = channel; self.note = note; self.reviewed = reviewed; self.title = title; self.match = match
    }
    /// Deep link that opens the YouTube app (or web) at the demonstration's start.
    public var url: URL? { DemonstrationLink.watchURL(videoID: videoID, start: start) }
}

/// Bodyweight progression ladder position and promotion criteria.
public struct LadderInfo: Codable, Hashable, Sendable {
    public struct Criterion: Codable, Hashable, Sendable {
        public let sets: Int
        public let reps: Int?
        public let seconds: Int?
        public init(sets: Int, reps: Int? = nil, seconds: Int? = nil) { self.sets = sets; self.reps = reps; self.seconds = seconds }
    }
    public let family: String
    public let track: String?
    public let level: Int
    public let promoteAt: Criterion?
    public let demoteBelow: Criterion?
    public let bodyweightFraction: Double?
    public let isometric: Bool?
    public let perSide: Bool?
    public init(family: String, track: String? = nil, level: Int, promoteAt: Criterion? = nil, demoteBelow: Criterion? = nil, bodyweightFraction: Double? = nil, isometric: Bool? = nil, perSide: Bool? = nil) {
        self.family = family; self.track = track; self.level = level; self.promoteAt = promoteAt; self.demoteBelow = demoteBelow; self.bodyweightFraction = bodyweightFraction; self.isometric = isometric; self.perSide = perSide
    }
    public var trackKey: String { family + ":" + (track ?? family) }
}

/// Hook for the owner's own filmed loops (poster + 4–8 s HEVC, front and side, via On-Demand
/// Resources). Ships empty: no clip is bundled until the owner films them.
public struct ExerciseLoop: Codable, Hashable, Sendable {
    public let poster: String
    public let front: String
    public let side: String?
    public let resourceTag: String?
    public init(poster: String, front: String, side: String? = nil, resourceTag: String? = nil) { self.poster = poster; self.front = front; self.side = side; self.resourceTag = resourceTag }
}

public extension Exercise {
    /// A user-defined exercise (stored in the profile and merged into the catalogue at load).
    init(customID: String, name: String, pattern: String, direct: Set<MuscleGroup>, assisting: Set<MuscleGroup>, equipment: Set<Equipment>, loadKind: LoadKind, repLow: Int, repHigh: Int, restSeconds: Int, cue: String) {
        self.init(id: customID, name: name, muscles: direct.sorted { $0.rawValue < $1.rawValue }.map(\.name), pattern: pattern, equipment: equipment.isEmpty ? [.bodyweight] : equipment, loadKind: loadKind,
                  incrementKg: loadKind == .total ? 2.5 : loadKind == .bodyweight ? 0 : 2, repLow: repLow, repHigh: repHigh, restSeconds: restSeconds, cue: cue, videoURL: nil, videoNote: nil, sourceIDs: ["acsm"],
                  directGroups: direct, assistingGroups: assisting, techniqueURL: nil)
        isCustom = true
        equipmentOptions = nil
    }
    var isLadderRung: Bool { ladder != nil }
    /// Isometric rungs log seconds in the reps field.
    var isHold: Bool { ladder?.isometric == true }
}

public enum CustomExercises {
    public static let patterns = ["squat", "hinge", "hipExtension", "horizontalPress", "inclinePress", "verticalPress", "row", "verticalPull", "dip", "elbowFlexion", "elbowExtension", "lateralRaise", "rearDelt", "horizontalAdduction", "kneeFlexion", "kneeExtension", "calf", "hipAbduction", "hipAdduction", "trunk", "trunkFlexion"]
    public static func makeID(_ name: String) -> String {
        let slug = name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined().split(separator: "-").joined(separator: "-")
        return "custom-" + String(slug.prefix(32)) + "-" + String(UUID().uuidString.prefix(6)).lowercased()
    }
    /// Rejects anything the planner could not use safely.
    public static func validate(_ exercise: Exercise, existing: Catalog) throws {
        guard exercise.id.hasPrefix("custom-"), existing.exercise(exercise.id) == nil || existing.exercise(exercise.id)?.isCustom == true else { throw CoachError.invalid("Custom exercises need their own identifier.") }
        guard !exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, exercise.name.count <= 60 else { throw CoachError.invalid("Give the exercise a name of up to 60 characters.") }
        guard patterns.contains(exercise.pattern) else { throw CoachError.invalid("Choose a movement pattern.") }
        guard !(exercise.directGroups ?? []).isEmpty else { throw CoachError.invalid("Choose at least one directly trained muscle.") }
        guard (1...100).contains(exercise.repLow), exercise.repHigh >= exercise.repLow, exercise.repHigh <= 100 else { throw CoachError.invalid("Choose a rep range between 1 and 100.") }
        guard (30...600).contains(exercise.restSeconds) else { throw CoachError.invalid("Choose a rest between 30 seconds and 10 minutes.") }
        guard (exercise.directGroups ?? []).isDisjoint(with: exercise.assistingGroups ?? []) else { throw CoachError.invalid("A muscle is either direct or assisting, not both.") }
    }
}

public extension Catalog {
    /// The bundled catalogue plus the user's own exercises. Custom ids never replace bundled ones.
    func merging(custom: [Exercise]) -> Catalog {
        let bundled = Set(exercises.map(\.id))
        let extra = custom.filter { !bundled.contains($0.id) }
        guard !extra.isEmpty else { return self }
        return Catalog(exercises: exercises + extra, sources: sources, muscleTargets: muscleTargets, stretches: stretches)
    }
}
