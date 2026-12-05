import Foundation

public enum MuscleGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    case chest, frontDelts, sideDelts, rearDelts, upperBack, lats, biceps, triceps, trunk, quads, hamstrings, glutes, calves
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .chest: "Chest"
        case .frontDelts: "Front delts"
        case .sideDelts: "Side delts"
        case .rearDelts: "Rear delts"
        case .upperBack: "Upper back"
        case .lats: "Lats"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .trunk: "Trunk"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .glutes: "Glutes"
        case .calves: "Calves"
        }
    }
    public var sourceIDs: [String] {
        switch self {
        case .chest: ["bench-angle", "chest-growth", "chest-pushup", "volume"]
        case .biceps: ["biceps-position", "volume"]
        case .quads: ["quads", "volume"]
        case .hamstrings: ["hamstrings", "volume"]
        case .sideDelts: ["delts", "volume"]
        case .triceps: ["triceps", "volume"]
        case .calves: ["calves", "volume"]
        case .glutes: ["glutes", "volume"]
        default: ["acsm", "volume"]
        }
    }
    public var isPosterior: Bool { [.rearDelts, .upperBack, .lats, .triceps, .hamstrings, .glutes, .calves].contains(self) }
}

/// A transparent catalogue classification, not an EMG measurement or a growth prediction.
public struct MuscleInvolvement: Sendable {
    public let direct: Set<MuscleGroup>
    public let assisting: Set<MuscleGroup>
    public init(direct: Set<MuscleGroup>, assisting: Set<MuscleGroup> = []) {
        self.direct = direct; self.assisting = assisting.subtracting(direct)
    }
    public func involves(_ group: MuscleGroup) -> Bool { direct.contains(group) || assisting.contains(group) }
}

public extension Exercise {
    var muscleInvolvement: MuscleInvolvement {
        if let directGroups { return .init(direct: directGroups, assisting: assistingGroups ?? []) }
        return switch id {
        case "leg-press", "goblet-squat", "squat", "bodyweight-squat", "split-squat": .init(direct: [.quads, .glutes])
        case "chest-press", "bench-press", "db-bench", "db-floor-press", "push-up", "incline-db": .init(direct: [.chest], assisting: [.triceps, .frontDelts])
        case "machine-row", "cable-row", "db-row", "band-row": .init(direct: [.upperBack, .lats], assisting: [.biceps, .rearDelts])
        case "pulldown", "assisted-pullup", "pull-up": .init(direct: [.lats], assisting: [.biceps, .upperBack])
        case "db-rdl", "barbell-rdl": .init(direct: [.hamstrings, .glutes], assisting: [.trunk])
        case "glute-bridge", "hip-thrust": .init(direct: [.glutes])
        case "leg-curl", "band-curl": .init(direct: [.hamstrings])
        case "leg-extension": .init(direct: [.quads])
        case "lateral-raise", "cable-lateral": .init(direct: [.sideDelts])
        case "face-pull", "rear-fly": .init(direct: [.rearDelts, .upperBack])
        case "db-curl", "cable-curl", "band-biceps": .init(direct: [.biceps])
        case "triceps", "db-triceps": .init(direct: [.triceps])
        case "calf-raise", "standing-calf", "db-calf": .init(direct: [.calves])
        case "dead-bug": .init(direct: [.trunk])
        case "overhead-press": .init(direct: [.frontDelts], assisting: [.triceps, .sideDelts])
        default: .init(direct: [])
        }
    }
}

public enum MuscleFeeling: String, Codable, CaseIterable, Identifiable, Sendable {
    case comfortable = "Comfortable", sore = "Sore", fatigued = "Feels fatigued", painful = "Pain with movement"
    public var id: String { rawValue }
}
public struct MuscleCheckIn: Codable, Equatable, Sendable {
    public let feeling: MuscleFeeling
    public let date: Date
    public init(feeling: MuscleFeeling, date: Date = Date()) { self.feeling = feeling; self.date = date }
    public func isToday(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        date <= now && calendar.isDate(date, inSameDayAs: now)
    }
}
public struct MuscleWeek: Identifiable, Sendable {
    public let start: Date
    public var directSets = 0
    public var assistingSets = 0
    public var id: Date { start }
}
public struct MuscleSummary: Identifiable, Sendable {
    public let muscle: MuscleGroup
    public var directSets = 0
    public var assistingSets = 0
    public var plannedDirectSets = 0
    public var plannedAssistingSets = 0
    public var lastTrained: Date?
    public var weeks: [MuscleWeek] = []
    public var id: MuscleGroup { muscle }
}

public enum MuscleInsights {
    /// Uses logged working sets only. No warm-ups, skipped targets, fractional credits, or invented results.
    /// Windows are calendar days ending now; historical charts use four consecutive seven-day windows.
    public static func summaries(state: AppState, catalog: Catalog, planned: TrainingSession? = nil,
                                 days: Int = 7, now: Date = Date(), calendar: Calendar = .current) -> [MuscleSummary] {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: today)!
        let weekStarts = (0..<4).map { calendar.date(byAdding: .day, value: -27 + $0 * 7, to: today)! }
        var summaries = MuscleGroup.allCases.map { MuscleSummary(muscle: $0, weeks: weekStarts.map { MuscleWeek(start: $0) }) }
        // A resumed record must not be counted twice if it also appears in active state.
        var seenRecordIDs = Set<UUID>()
        var sessions = state.history.filter { seenRecordIDs.insert($0.id).inserted }.map(\.session)
        if let active = state.active, !seenRecordIDs.contains(active.id) { sessions.append(active.session) }
        var seenSetIDs = Set<UUID>()
        for session in sessions where session.kind == .strength {
            for item in session.exercises {
                guard let exercise = catalog.exercise(item.exerciseID) else { continue }
                let involvement = exercise.muscleInvolvement
                for set in item.sets {
                    guard let actual = set.actual, actual.reps > 0, actual.loggedAt <= now,
                          seenSetIDs.insert(set.id).inserted else { continue }
                    for i in summaries.indices where involvement.involves(summaries[i].muscle) {
                        let direct = involvement.direct.contains(summaries[i].muscle)
                        summaries[i].lastTrained = max(summaries[i].lastTrained ?? actual.loggedAt, actual.loggedAt)
                        if actual.loggedAt >= start {
                            if direct { summaries[i].directSets += 1 } else { summaries[i].assistingSets += 1 }
                        }
                        if let w = weekStarts.lastIndex(where: { actual.loggedAt >= $0 }) {
                            if direct { summaries[i].weeks[w].directSets += 1 } else { summaries[i].weeks[w].assistingSets += 1 }
                        }
                    }
                }
            }
        }
        if let planned, planned.kind == .strength {
            for item in planned.exercises where !item.omitted {
                guard let exercise = catalog.exercise(item.exerciseID) else { continue }
                let count = item.sets.filter { $0.actual == nil && !$0.skipped }.count
                for i in summaries.indices {
                    if exercise.muscleInvolvement.direct.contains(summaries[i].muscle) { summaries[i].plannedDirectSets += count }
                    if exercise.muscleInvolvement.assisting.contains(summaries[i].muscle) { summaries[i].plannedAssistingSets += count }
                }
            }
        }
        return summaries
    }
}
