import Foundation

public struct SupportingArea: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let region: String
    public let targetIDs: Set<String>
    public let exerciseIDs: [String]
    public let explanation: String
    public let sourceIDs: [String]
    public static let all: [SupportingArea] = [
        .init(id: "cuff", name: "Shoulder rotators", region: "upper", targetIDs: ["infraspinatus", "teres-minor", "subscapularis"], exerciseIDs: ["cable-external-rotation", "side-lying-external-rotation", "band-external-rotation", "band-internal-rotation"], explanation: "Presses and pulls share shoulder control. Direct rotation is a different task; it is not compulsory for every shoulder or a diagnosis of weakness.", sourceIDs: ["rotator-cuff-guideline"]),
        .init(id: "scapula", name: "Serratus & lower traps", region: "upper", targetIDs: ["serratus-anterior", "lower-trapezius"], exerciseIDs: ["scapular-pushup", "wall-pushup-plus", "cable-y-raise", "prone-y-raise", "wall-slide"], explanation: "Protraction and upward rotation complement pressing and rowing. One movement need not directly train both muscles; inspect the named-muscle rows below.", sourceIDs: ["posture-strength-stretch"]),
        .init(id: "lowerBack", name: "Lower back", region: "lower", targetIDs: ["iliocostalis-lumborum", "longissimus-thoracis", "multifidus-lumborum"], exerciseIDs: ["back-extension-controlled", "prone-trunk-lift", "machine-lumbar-extension"], explanation: "Hinges can load spinal stabilisers. Controlled extension adds another action; direct back work is optional, not an automatic response to pain or sitting posture.", sourceIDs: ["lumbar-strength"]),
        .init(id: "obliques", name: "Obliques & trunk control", region: "either", targetIDs: ["external-abdominal-oblique", "internal-abdominal-oblique", "transversus-abdominis", "quadratus-lumborum"], exerciseIDs: ["pallof-press", "band-pallof-press", "side-plank-hip-lift", "dead-bug", "bird-dog", "machine-torso-rotation"], explanation: "Resisting rotation and controlling the trunk differ from simply adding more crunches. Shared bracing is shown separately from targeted work.", sourceIDs: ["acsm"]),
        .init(id: "shins", name: "Shins & ankle control", region: "lower", targetIDs: ["tibialis-anterior", "tibialis-posterior", "fibularis-longus", "fibularis-brevis"], exerciseIDs: ["wall-tibialis-raise", "band-dorsiflexion", "band-ankle-eversion", "band-ankle-inversion", "machine-tibialis-raise"], explanation: "Calf raises train pushing the foot down. Lifting and controlling the foot in other directions are distinct functions.", sourceIDs: ["foot-ankle-guide"]),
        .init(id: "forearms", name: "Forearms & grip", region: "upper", targetIDs: ["flexor-carpi-radialis", "extensor-carpi-radialis-longus", "brachioradialis", "flexor-digitorum-profundus"], exerciseIDs: ["reverse-wrist-curl", "wrist-curl", "forearm-pronation", "forearm-supination"], explanation: "Rows and carries can challenge grip without directly training every wrist action. Add targeted work when it serves a goal, not simply because isolation sets are zero.", sourceIDs: ["acsm"]),
        .init(id: "hipFlexors", name: "Hip flexors", region: "lower", targetIDs: ["iliacus", "psoas-major"], exerciseIDs: ["standing-band-march", "seated-knee-raise", "supine-march", "multi-hip-flexion", "cable-hip-flexion"], explanation: "Bringing the thigh up is different from hip extension. Start with controlled movement rather than assuming a tight-feeling hip needs aggressive stretching.", sourceIDs: ["acsm"]),
        .init(id: "rearDelts", name: "Rear shoulders", region: "upper", targetIDs: ["posterior-deltoid"], exerciseIDs: ["reverse-pec-deck", "rear-fly", "cable-rear-fly", "band-pull-apart"], explanation: "Rows share posterior-shoulder work; a fly adds a more targeted arm action. Neither counts as proof of posture correction.", sourceIDs: ["posture-strength-stretch"]),
        .init(id: "innerThigh", name: "Inner thighs", region: "lower", targetIDs: ["adductor-longus", "adductor-brevis", "adductor-magnus", "gracilis"], exerciseIDs: ["hip-adduction-machine", "cable-hip-adduction", "side-lying-hip-adduction", "multi-hip-adduction"], explanation: "Some compound leg exercises involve adductors, but bringing the leg inward directly is a separate action.", sourceIDs: ["acsm"]),
        .init(id: "outerHip", name: "Outer hips & hip rotation", region: "lower", targetIDs: ["gluteus-medius", "gluteus-minimus", "piriformis"], exerciseIDs: ["hip-abduction-machine", "cable-hip-abduction", "side-lying-hip-abduction", "band-clamshell", "clamshell", "standing-machine-abduction", "multi-hip-abduction"], explanation: "Abduction and hip rotation complement extension. Strength gains do not guarantee a change in knee alignment.", sourceIDs: ["hip-abductor-strength"]),
        .init(id: "soleus", name: "Calves, including soleus", region: "lower", targetIDs: ["soleus", "gastrocnemius"], exerciseIDs: ["seated-calf-raise", "machine-standing-calf", "standing-calf", "db-calf", "calf-raise", "seated-db-calf-raise", "bent-knee-calf-raise", "single-leg-calf-raise", "donkey-calf-raise", "horizontal-press-calf"], explanation: "Both bent- and straight-knee work involve the soleus. Zero seated-calf sets does not mean the soleus is unused.", sourceIDs: ["calves"]),
        .init(id: "feet", name: "Feet & toe control", region: "lower", targetIDs: ["abductor-hallucis", "flexor-digitorum-brevis", "extensor-digitorum-brevis"], exerciseIDs: ["short-foot", "toe-towel-curl", "toe-lift"], explanation: "Foot control is a distinct practice goal. These easy coordination drills do not use failure-based progression.", sourceIDs: ["foot-intrinsic-training"])
    ]
}

public struct AnatomicalCoverage: Identifiable, Sendable {
    public let target: MuscleTarget
    public let direct: Int
    public let assisting: Int
    public let stabilising: Int
    public var id: String { target.id }
    public var status: String { direct > 0 ? "Targeted work" : assisting > 0 ? "Shared work only" : stabilising > 0 ? "Stabilising only" : "No mapped work" }
    public static func review(sessions: [TrainingSession], catalog: Catalog) -> [AnatomicalCoverage] {
        let items = sessions.filter { $0.kind == .strength }.flatMap(\.exercises).filter(SessionReasoning.included)
        return catalog.trainingMuscleTargets.map { target in
            var direct = 0, assisting = 0, stabilising = 0
            var seen = Set<UUID>()
            for item in items {
                guard let role = target.exercises.first(where: { $0.exerciseID == item.exerciseID })?.role else { continue }
                let sets = item.sets.filter { ($0.actual != nil || (!item.omitted && !$0.skipped)) && seen.insert($0.id).inserted }.count
                switch role { case .direct: direct += sets; case .assisting: assisting += sets; case .stabilising: stabilising += sets }
            }
            return .init(target: target, direct: direct, assisting: assisting, stabilising: stabilising)
        }
    }
}

public enum SupportingWork {
    /// One additional slot, selected from actual available movements. General coverage
    /// rotates; explicit priorities win. No percentage of recovery or weakness is inferred.
    public static func choice(profile: UserProfile, basePatterns: [String], existing: [Exercise], priorSessions: [TrainingSession], rotation: Int, catalog: Catalog) -> (Exercise, SupportingArea)? {
        let upper = basePatterns.contains { ["horizontalPress", "inclinePress", "row", "verticalPull"].contains($0) }
        let lower = basePatterns.contains { ["squat", "hinge"].contains($0) }
        let priorities = profile.supportingPriorities ?? []
        let areas = SupportingArea.all.filter { ($0.region == "either" || ($0.region == "upper" && upper) || ($0.region == "lower" && lower)) && ($0.id != "feet" || priorities.contains($0.id)) }
        let available = catalog.available(to: profile)
        let priorIDs = priorSessions.flatMap(\.exercises).filter(SessionReasoning.included).map(\.exerciseID)
        let ranked = areas.enumerated().sorted { a, b in
            func score(_ pair: (offset: Int, element: SupportingArea)) -> Int {
                let priority = priorities.firstIndex(of: pair.element.id).map { 1000 - $0 * 20 } ?? 0
                let prior = priorIDs.filter { pair.element.exerciseIDs.contains($0) }.count
                let rotationOrder = (pair.offset - max(0, rotation) + areas.count * (max(0, rotation) + 1)) % max(1, areas.count)
                return priority - prior * 100 - rotationOrder
            }
            return score(a) > score(b)
        }
        for (_, area) in ranked {
            // Do not pile extra back extensions onto hinges unless explicitly prioritised.
            if area.id == "lowerBack" && basePatterns.contains("hinge") && !priorities.contains(area.id) { continue }
            let candidates = catalog.orderedForGym(area.exerciseIDs.compactMap(catalog.exercise), profile: profile)
            if let choice = candidates.first(where: { candidate in available.contains(candidate) && !existing.contains(where: { $0.id == candidate.id || $0.pattern == candidate.pattern }) }) {
                return (choice, area)
            }
        }
        return nil
    }
}

public enum SessionBudget {
    public static func maximumExercises(minutes: Int) -> Int { minutes < 30 ? 3 : minutes < 45 ? 4 : minutes < 60 ? 6 : 7 }
    public static func estimatedMinutes(_ exercises: [WorkoutExercise], catalog: Catalog, short: Bool) -> Double {
        Double(short ? 5 : 8) + exercises.reduce(0.0) { result, item in
            let sets = item.sets.count
            let rest = item.restSeconds ?? catalog.exercise(item.exerciseID)?.restSeconds ?? 120
            return result + 0.75 + Double(sets) * 0.75 + Double(max(0, sets - 1) * rest) / 60
        }
    }
}

/// Planned weekly sets per muscle group. Direct sets count fully; the fractional figure adds
/// assisting sets at half weight (the counting method used in the Pelland 2026 volume review).
public enum WeeklyVolume {
    public static let majorGroups: [MuscleGroup] = [.chest, .lats, .quads, .hamstrings, .glutes]
    public static func directSets(_ sessions: [TrainingSession], catalog: Catalog) -> [MuscleGroup: Int] {
        var result: [MuscleGroup: Int] = [:]
        for item in sessions.filter({ $0.kind == .strength }).flatMap(\.exercises) where !item.omitted {
            guard let exercise = catalog.exercise(item.exerciseID) else { continue }
            let sets = item.sets.filter { $0.actual != nil || !$0.skipped }.count
            for group in exercise.muscleInvolvement.direct { result[group, default: 0] += sets }
        }
        return result
    }
    public static func fractionalSets(_ sessions: [TrainingSession], catalog: Catalog) -> [MuscleGroup: Double] {
        var result: [MuscleGroup: Double] = [:]
        for item in sessions.filter({ $0.kind == .strength }).flatMap(\.exercises) where !item.omitted {
            guard let exercise = catalog.exercise(item.exerciseID) else { continue }
            let sets = Double(item.sets.filter { $0.actual != nil || !$0.skipped }.count)
            for group in exercise.muscleInvolvement.direct { result[group, default: 0] += sets }
            for group in exercise.muscleInvolvement.assisting { result[group, default: 0] += sets / 2 }
        }
        return result
    }
    /// Weekly sets per major muscle the planner aims for. A guide for review, not a personal optimum.
    /// Muscle goal 10–20 fractional sets (start 10–12, add 2 to a lagging muscle every 4–6 weeks if
    /// performance holds, cap 20); fat loss holds 10–12; strength and fitness keep at least 10.
    public static func target(goal: TrainingGoal, maintenance: Bool = false) -> ClosedRange<Int> {
        if maintenance { return 4...6 }
        switch goal {
        case .muscle: return 10...20
        case .fatLoss: return 10...12
        case .strength, .balanced: return 10...16
        }
    }
    public static let sourceIDs = ["volume", "acsm"]
}
