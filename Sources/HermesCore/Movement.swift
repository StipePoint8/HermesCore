import Foundation

// MARK: - Catalogues (Resources/movement-screens.json, corrective-drills.json, pain-trees.json)

/// A checklist screen with pass criteria and fail options that map to drills. Never a diagnosis.
public struct MovementScreen: Codable, Identifiable, Hashable, Sendable {
    public struct FailOption: Codable, Identifiable, Hashable, Sendable {
        public let id: String
        public let label: String
        public let implication: String
        public let drillIDs: [String]
        public let nextScreens: [String]?
        public let openPainTree: String?
        public let suggestsClass: String?
        public let refer: Bool?
        public let videoID: String?
    }
    public let id: String
    public let name: String
    public let area: String
    public let bilateral: Bool
    public let device: String?
    public let partnerNeeded: Bool?
    public let steps: [String]
    public let passCriteria: [String]
    public let failOptions: [FailOption]
    public let retestAfterDrills: Bool?
    public let onboarding: Bool?
    public let onboardingOrder: Int?
    public let battery: String?
    public let scale: String?
    public let note: String?
    public let sources: [String]
    public let videoID: String?
    public let videoNote: String?
    enum CodingKeys: String, CodingKey {
        case id, name, area, bilateral, device, partnerNeeded, passCriteria, failOptions, retestAfterDrills, onboarding, onboardingOrder, battery, scale, note, sources, videoID, videoNote
        case steps = "protocol"
    }
}

public struct CorrectiveDrill: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let area: String
    /// mobilise | roll | stretch | activate | stability | isometric | load
    public let category: String
    public let dose: String
    public let sets: Int?
    public let reps: String?
    public let holdSeconds: Int?
    public let minutes: Double?
    public let perSide: Bool?
    public let frequency: String?
    public let steps: [String]
    public let cautions: [String]?
    public let progression: String?
    public let equipment: [String]?
    public let equipmentOptions: [[String]]?
    public let props: [String]?
    public let exerciseID: String?
    /// Position in the warm-up order (1 easy movement … 7 ramp); nil for rehab-only drills.
    public let warmupStep: Int?
    public let sources: [String]
    public let videoID: String?
    public let videoNote: String?
}

public struct PainTree: Codable, Identifiable, Hashable, Sendable {
    public struct Today: Codable, Hashable, Sendable {
        public let avoid: [String]
        public let modify: [String]
        /// Exercise id (or pattern) → safer exercise id.
        public let substitute: [String: String]
        public let addDrills: [String]
        public let loadCapPercent: Int?
        public let loadCapBasis: String?
        public let sportNote: String?
    }
    public struct Stage: Codable, Hashable, Sendable {
        public let stage: Int
        public let name: String
        public let drills: [String]
        public let exercises: [String]
        public let dose: String
        public let frequency: String?
        public let advanceWhen: String?
        public let stepBackWhen: String?
    }
    public struct PainClass: Codable, Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let signs: [String]
        public let screens: [String]
        public let today: Today
        public let rebuild: [Stage]
        public let redFlags: [String]
        public let sources: [String]
        public let videoID: String?
    }
    public let id: String
    public let region: String
    public let intro: String
    public let generalRule: String
    public let generalRuleSources: [String]?
    public let classes: [PainClass]
    public let redFlags: [String]
    public let referral: String?
    public let sources: [String]?
    public let videoIDs: [String]?
}

public struct MovementLibrary: Sendable {
    public let screens: [MovementScreen]
    public let drills: [CorrectiveDrill]
    public let trees: [PainTree]
    public init(screens: [MovementScreen], drills: [CorrectiveDrill], trees: [PainTree]) { self.screens = screens; self.drills = drills; self.trees = trees }
    public static func bundled() throws -> MovementLibrary {
        func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
            guard let url = Bundle.module.url(forResource: name, withExtension: "json") else { throw CoachError.invalid("The movement library could not be opened.") }
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        }
        return try MovementLibrary(screens: decode([MovementScreen].self, "movement-screens"), drills: decode([CorrectiveDrill].self, "corrective-drills"), trees: decode([PainTree].self, "pain-trees"))
    }
    public static let shared: MovementLibrary = (try? bundled()) ?? MovementLibrary(screens: [], drills: [], trees: [])
    public func screen(_ id: String) -> MovementScreen? { screens.first { $0.id == id } }
    public func drill(_ id: String) -> CorrectiveDrill? { drills.first { $0.id == id } }
    public func tree(_ id: String) -> PainTree? { trees.first { $0.id == id } }
    public func painClass(_ key: String) -> (PainTree, PainTree.PainClass)? {
        let parts = key.split(separator: "/").map(String.init)
        guard parts.count == 2, let tree = tree(parts[0]), let c = tree.classes.first(where: { $0.id == parts[1] }) else { return nil }
        return (tree, c)
    }
    public var onboardingScreens: [MovementScreen] { screens.filter { $0.onboarding == true }.sorted { ($0.onboardingOrder ?? 99) < ($1.onboardingOrder ?? 99) } }
}

// MARK: - Screen results, evaluation and retests

public enum ScreenSide: String, Codable, CaseIterable, Sendable { case left, right, both }

/// One screen outcome on one side, with a 0–10 pain note. A retest points at the result it retests.
public struct ScreenResult: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let screenID: String
    public let date: Date
    public let side: ScreenSide
    public let passed: Bool
    public let failOptionID: String?
    public let pain: Int?
    public let retestOf: UUID?
    /// Drills done between the original result and this retest.
    public let drillIDs: [String]?
    public init(id: UUID = UUID(), screenID: String, date: Date = Date(), side: ScreenSide, passed: Bool, failOptionID: String? = nil, pain: Int? = nil, retestOf: UUID? = nil, drillIDs: [String]? = nil) {
        self.id = id; self.screenID = screenID; self.date = date; self.side = side; self.passed = passed; self.failOptionID = passed ? nil : failOptionID; self.pain = pain.map { max(0, min(10, $0)) }; self.retestOf = retestOf; self.drillIDs = drillIDs
    }
}

public enum ScreenEvaluator {
    public static let rescreenDays = 56
    /// The latest result per screen and side.
    public static func latest(_ results: [ScreenResult]) -> [ScreenResult] {
        Dictionary(grouping: results) { $0.screenID + "|" + $0.side.rawValue }.values.compactMap { $0.max { $0.date < $1.date } }
    }
    /// Screens whose latest result failed or hurt ("no pain" is part of every pass), per side.
    public static func failing(_ results: [ScreenResult], library: MovementLibrary) -> [ScreenResult] {
        latest(results).filter { !passes($0) }.sorted { $0.date < $1.date }
    }
    /// Passing needs every criterion, including no pain.
    public static func passes(_ result: ScreenResult) -> Bool { result.passed && (result.pain ?? 0) == 0 }
    /// Drills keyed to the failing screens, minus drills that did not change two retests.
    public static func drills(for failing: [ScreenResult], library: MovementLibrary, dropped: Set<String>) -> [CorrectiveDrill] {
        var seen = Set<String>()
        return failing.flatMap { result -> [String] in
            guard let screen = library.screen(result.screenID) else { return [] }
            let option = screen.failOptions.first { $0.id == result.failOptionID } ?? screen.failOptions.first
            return option?.drillIDs ?? []
        }.filter { !dropped.contains($0) && seen.insert($0).inserted }.compactMap(library.drill)
    }
    /// A drill is dropped from the warm-up after two retests that it did not change.
    public static func droppedDrills(_ results: [ScreenResult]) -> Set<String> {
        let byID = Dictionary(uniqueKeysWithValues: results.map { ($0.id, $0) })
        var unchanged: [String: Int] = [:]
        for retest in results.sorted(by: { $0.date < $1.date }) {
            guard let originalID = retest.retestOf, let original = byID[originalID], let drills = retest.drillIDs else { continue }
            let improved = (retest.passed && !original.passed) || (retest.pain ?? 0) < (original.pain ?? 0)
            for drill in drills { if improved { unchanged[drill] = 0 } else { unchanged[drill, default: 0] += 1 } }
        }
        return Set(unchanged.filter { $0.value >= 2 }.keys)
    }
    /// Once a previously failed screen passes on both sides, the mobility work steps back and its
    /// stability and activation drills stay in the warm-up.
    public static func maintenanceDrills(_ results: [ScreenResult], library: MovementLibrary) -> [CorrectiveDrill] {
        let latest = latest(results)
        let resolved = results.filter { !$0.passed }.filter { old in latest.contains { $0.screenID == old.screenID && $0.side == old.side && passes($0) && $0.date > old.date } }
        var seen = Set<String>()
        return resolved.flatMap { r in library.screen(r.screenID)?.failOptions.first { $0.id == r.failOptionID }?.drillIDs ?? [] }
            .compactMap(library.drill).filter { ["activate", "stability"].contains($0.category) && seen.insert($0.id).inserted }
    }
    /// Re-screen every 8–12 weeks (here: after 56 days), or now if never screened.
    public static func rescreenDue(_ results: [ScreenResult], now: Date = Date()) -> Bool {
        guard let last = results.map(\.date).max() else { return true }
        return now.timeIntervalSince(last) >= Double(rescreenDays) * 86400
    }
}

// MARK: - Warm-up builder (research-squat-university §4, research-strength row 14)

public struct WarmupPreferences: Codable, Equatable, Sendable {
    public var pinned: [String]
    public var removed: [String]
    public init(pinned: [String] = [], removed: [String] = []) { self.pinned = pinned; self.removed = removed }
}

public struct WarmupStep: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case general, mobilise, roll, stretch, activate, retest, ramp, rehab }
    public var id: String { kind.rawValue + ":" + (drillID ?? title) }
    public let order: Int
    public let kind: Kind
    public let title: String
    public let detail: String
    public let minutes: Double
    public let drillID: String?
    public let screenID: String?
}

public struct WarmupPlan: Equatable, Sendable {
    public let steps: [WarmupStep]
    public let budgetMinutes: Double
    public var minutes: Double { steps.reduce(0) { $0 + $1.minutes } }
}

public enum WarmupBuilder {
    /// Default 8–12 minutes; 5 minutes when the session is under 40 minutes.
    public static func budget(sessionMinutes: Int) -> Double { sessionMinutes < 40 ? 5 : sessionMinutes >= 75 ? 12 : 10 }
    static let lowerActivation = ["lateral-band-walk", "glute-bridge-hold", "hip-airplane"]
    static let pressActivation = ["wall-slide-drill", "er-press"]
    static func estimate(_ drill: CorrectiveDrill) -> Double { min(4, max(1, drill.minutes ?? 1.5)) }

    public static func build(session: TrainingSession, catalog: Catalog, library: MovementLibrary = .shared, results: [ScreenResult] = [], painClasses: [String] = [], preferences: WarmupPreferences? = nil, cold: Bool = false, now: Date = Date()) -> WarmupPlan {
        let budget = budget(sessionMinutes: session.minutes)
        let removed = Set(preferences?.removed ?? [])
        let items = session.exercises.filter { !$0.omitted }.compactMap { item in catalog.exercise(item.exerciseID).map { (item, $0) } }
        let lowerBarbell = items.contains { $0.1.isCompound && ["squat", "hinge"].contains($0.1.pattern) && $0.1.loadKind != .bodyweight }
        let lower = items.contains { !$0.1.muscleInvolvement.direct.isDisjoint(with: [.quads, .hamstrings, .glutes]) }
        let pressing = items.contains { ["horizontalPress", "inclinePress", "verticalPress", "dip"].contains($0.1.pattern) }
        var steps: [WarmupStep] = []
        var used = Set<String>()
        func add(_ drill: CorrectiveDrill, kind: WarmupStep.Kind, order: Int, screen: String? = nil) {
            guard !removed.contains(drill.id), used.insert(drill.id).inserted else { return }
            steps.append(WarmupStep(order: order, kind: kind, title: drill.name, detail: drill.dose, minutes: estimate(drill), drillID: drill.id, screenID: screen))
        }
        // 1. Easy movement only when cold or first thing in the morning.
        if cold, let easy = library.drill("easy-movement") { add(easy, kind: .general, order: 1) }
        // 2–4. Joint mobilisation, rolling and short stretches only for screens that failed.
        let failing = ScreenEvaluator.failing(results, library: library)
        let dropped = ScreenEvaluator.droppedDrills(results)
        let drills = ScreenEvaluator.drills(for: failing, library: library, dropped: dropped)
        let relevantAreas: Set<String> = Set((lower ? ["ankle", "hip", "knee", "foot", "low-back"] : []) + (pressing || items.contains { ["row", "verticalPull"].contains($0.1.pattern) } ? ["shoulder", "thoracic"] : []) + ["trunk", "global"])
        for drill in drills where relevantAreas.contains(drill.area) {
            let screen = failing.first { library.screen($0.screenID)?.failOptions.contains { $0.drillIDs.contains(drill.id) } == true }?.screenID
            switch drill.category {
            case "mobilise": add(drill, kind: .mobilise, order: 2, screen: screen)
            case "roll": add(drill, kind: .roll, order: 3, screen: screen)
            case "stretch": add(drill, kind: .stretch, order: 4, screen: screen)
            default: add(drill, kind: .activate, order: 5, screen: screen)
            }
        }
        // 5. Activation: hips before lower-body barbell work, shoulder blades before pressing.
        for drill in ScreenEvaluator.maintenanceDrills(results, library: library) where relevantAreas.contains(drill.area) { add(drill, kind: .activate, order: 5) }
        if lowerBarbell { for id in lowerActivation { if let d = library.drill(id) { add(d, kind: .activate, order: 5) } } }
        if pressing { for id in pressActivation { if let d = library.drill(id) { add(d, kind: .activate, order: 5) } } }
        // Active pain plans add their today drills (for example the outer-hip isometrics) here.
        for key in painClasses {
            guard let (_, c) = library.painClass(key) else { continue }
            for id in c.today.addDrills { if let d = library.drill(id) { add(d, kind: .rehab, order: 5) } }
        }
        for id in preferences?.pinned ?? [] { if let d = library.drill(id) { add(d, kind: .activate, order: 5) } }
        // 6. Retest each failed screen that asks for it.
        for result in failing { if let screen = library.screen(result.screenID), screen.retestAfterDrills == true, used.insert("retest:" + screen.id).inserted {
            steps.append(WarmupStep(order: 6, kind: .retest, title: "Retest: " + screen.name, detail: "Did the drills change it? Record the retest; drills that change nothing twice leave the warm-up.", minutes: 1, drillID: nil, screenID: screen.id))
        } }
        // 7. Ramp sets with loads for the first compound (banded first rep on lower-body days).
        if lower, let banded = library.drill("banded-squat"), !removed.contains(banded.id) {
            steps.append(WarmupStep(order: 7, kind: .ramp, title: "First squat rep: 5 s down, 5 s pause", detail: "Use it as the first rep of the first ramp set.", minutes: 0.5, drillID: banded.id, screenID: nil))
        }
        if let first = items.first(where: { $0.0.rampSets?.isEmpty == false }) {
            steps.append(WarmupStep(order: 7, kind: .ramp, title: "Ramp: " + first.1.name, detail: "\(first.0.rampSets!.count) sets building to the working weight, 60–90 s apart.", minutes: WarmupRamp.minutes(first.0.rampSets!), drillID: nil, screenID: nil))
        }
        // Fit the budget. Drop in this order: rolling, stretches, activation beyond the first drill, easy
        // movement, the last activation drill, extra mobilisation, then the retest. Pinned and pain-plan
        // drills, one mobilisation that a retest checks, and the ramp always stay.
        let pinned = Set(preferences?.pinned ?? [])
        steps.sort { $0.order < $1.order }
        func trim(_ kind: WarmupStep.Kind, keep: Int) {
            while steps.reduce(0, { $0 + $1.minutes }) > budget + 0.01, steps.filter({ $0.kind == kind && !pinned.contains($0.drillID ?? "") }).count > keep,
                  let index = steps.indices.reversed().first(where: { steps[$0].kind == kind && !pinned.contains(steps[$0].drillID ?? "") }) {
                steps.remove(at: index)
            }
        }
        trim(.roll, keep: 0); trim(.stretch, keep: 0); trim(.activate, keep: 1); trim(.general, keep: 0); trim(.activate, keep: 0)
        trim(.mobilise, keep: steps.contains { $0.kind == .retest } ? 1 : 0); trim(.retest, keep: 0)
        return WarmupPlan(steps: steps, budgetMinutes: budget)
    }
}

// MARK: - Pain-aware training (bounded decision tables, never a diagnosis)

public enum PainTiming: String, Codable, CaseIterable, Identifiable, Sendable {
    case during = "During the lift", after = "After training", nextDay = "Next morning"
    public var id: String { rawValue }
}

public struct PainReport: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let region: String
    public let classID: String?
    public let score: Int
    public let timing: PainTiming
    public let exerciseID: String?
    public let sharp: Bool
    public let redFlag: Bool
    public init(id: UUID = UUID(), date: Date = Date(), region: String, classID: String? = nil, score: Int, timing: PainTiming, exerciseID: String? = nil, sharp: Bool = false, redFlag: Bool = false) {
        self.id = id; self.date = date; self.region = region; self.classID = classID; self.score = max(0, min(10, score)); self.timing = timing; self.exerciseID = exerciseID; self.sharp = sharp; self.redFlag = redFlag
    }
}

/// The pain-monitoring rule: up to 5/10 during a lift is acceptable if it settles by the next morning
/// and is not trending up across sessions. Above 5/10, sharp or worsening: stop that lift, substitute,
/// and get it assessed if it persists 2–3 weeks. A red flag always means "see a clinician".
public enum PainRule {
    public enum Verdict: String, Sendable { case continueWithRule, modify, seeClinician }
    public static func verdict(_ reports: [PainReport], region: String, exerciseID: String? = nil, now: Date = Date()) -> Verdict {
        let relevant = reports.filter { $0.region == region && (exerciseID == nil || $0.exerciseID == exerciseID || $0.exerciseID == nil) && now.timeIntervalSince($0.date) <= 42 * 86400 }.sorted { $0.date < $1.date }
        guard let latest = relevant.last else { return .continueWithRule }
        if relevant.contains(where: \.redFlag) { return .seeClinician }
        if let first = relevant.first, now.timeIntervalSince(first.date) >= 21 * 86400, relevant.filter({ now.timeIntervalSince($0.date) <= 7 * 86400 }).contains(where: { $0.score > 0 }) { return .seeClinician }
        if latest.score > 5 || latest.sharp { return .modify }
        if latest.timing == .nextDay && latest.score > 0 { return .modify }
        let scores = relevant.suffix(3).map(\.score)
        if scores.count == 3, scores[0] < scores[1], scores[1] < scores[2] { return .modify }
        return .continueWithRule
    }
    public static func text(_ verdict: Verdict) -> String {
        switch verdict {
        case .continueWithRule: "Keep training inside the rule: up to 5/10 during the lift, settled by the next morning, not rising session to session."
        case .modify: "Stop that lift today and use the substitute. If it persists 2–3 weeks, get it assessed."
        case .seeClinician: "See a physiotherapist or doctor before loading this area again."
        }
    }
}

/// "What to change today": one pain class applied to one session.
public enum PainPlan {
    static let regionPatterns: [String: Set<String>] = [
        "knee": ["squat", "kneeExtension"], "low-back": ["hinge", "squat", "spinalExtension"], "shoulder": ["horizontalPress", "inclinePress", "verticalPress", "dip", "lateralRaise"],
        "hip": ["squat", "hinge", "hipAbduction", "hipAdduction"], "achilles": ["calf"], "elbow": ["horizontalPress", "elbowExtension", "elbowFlexion", "row", "verticalPull"],
        "hamstring": ["hinge", "kneeFlexion"], "foot": ["calf"]
    ]
    public struct Change: Equatable, Sendable { public let from: String; public let to: String? ; public let loadFactor: Double? }
    /// Substitutes by exercise id first, then by pattern; caps the load of other exercises that load the region.
    public static func changes(for painClass: PainTree.PainClass, region: String, session: TrainingSession, catalog: Catalog, available: [Exercise]) -> [Change] {
        let patterns = regionPatterns[region] ?? []
        var result: [Change] = []
        for item in session.exercises where !item.omitted && item.completedSets.isEmpty {
            guard let exercise = catalog.exercise(item.exerciseID) else { continue }
            if let target = painClass.today.substitute[exercise.id] ?? painClass.today.substitute[exercise.pattern], target != exercise.id, available.contains(where: { $0.id == target }), !session.exercises.contains(where: { $0.exerciseID == target }) {
                result.append(Change(from: exercise.id, to: target, loadFactor: nil))
            } else if patterns.contains(exercise.pattern), let cap = painClass.today.loadCapPercent, cap < 100 {
                result.append(Change(from: exercise.id, to: nil, loadFactor: cap == 0 ? nil : Double(cap) / 100))
            }
        }
        return result
    }
}

// MARK: - Technique gating

public enum TechniqueGate {
    public static let gatedPatterns: Set<String> = ["squat", "hinge", "horizontalPress", "inclinePress", "verticalPress"]
    /// The last comparable session's rating for a loaded squat, hinge or press.
    public static func lastRating(exercise: Exercise, setup: String, history: [WorkoutRecord], engine: PlanningEngine) -> TechniqueRating? {
        engine.comparableHistory(for: exercise.id, setup: setup, in: history).first?.1.techniqueRating
    }
    /// The regression offered while a lift rates poor: goblet squat, a dumbbell hinge, or empty-bar practice.
    public static func regression(for exercise: Exercise, catalog: Catalog) -> (exercise: Exercise?, note: String) {
        switch exercise.pattern {
        case "squat" where exercise.id != "goblet-squat": return (catalog.exercise("goblet-squat"), "Goblet squat practice until the squat rates good: same depth standard, load held in front.")
        case "hinge" where !exercise.id.hasPrefix("db-"): return (catalog.exercise("db-rdl"), "Dumbbell RDL practice until the hinge rates good: hips back, bar path close, spine still.")
        default: return (nil, LoadResolver.implement(for: exercise) == .barbell ? "Empty-bar practice: 2 × 5 at the bar before the working sets, with the card's cue ladder." : "Lighter practice sets with the card's cue ladder before the working sets.")
        }
    }
}

/// Core = stiffness: anti-extension, anti-rotation and lateral holds lead the trunk slot.
public enum CoreTraining {
    public static let preferredTrunk = ["pallof-press", "band-pallof-press", "dead-bug", "side-plank-hip-lift", "bird-dog", "dead-bug-heel-tap", "kneeling-ab-rollout", "quadruped-leg-extension"]
    public static let beltRule = "Learn to brace without a belt. Use a belt for the heaviest sets only: breathe into the belt, then brace. Never wear it for pain."
    public static let ladder = ["McGill Big 3 daily (curl-up, side bridge, bird dog; 10-s holds in a 5-3-1 pyramid)", "Goblet squat with 15–20 kg (30–40 lb)", "Front squat", "Back squat", "Elevated deadlift, then from the floor", "Pallof press 2–3 × 10 with 5-s holds", "Suitcase carry", "Paused deadlift, 2–5-s pause, 3 reps or fewer", "Zombie front squat, 1–3 reps"]
    public static func order(_ choices: [Exercise]) -> [Exercise] {
        choices.enumerated().sorted { a, b in
            let ia = preferredTrunk.firstIndex(of: a.element.id) ?? Int.max, ib = preferredTrunk.firstIndex(of: b.element.id) ?? Int.max
            return ia != ib ? ia < ib : a.offset < b.offset
        }.map(\.element)
    }
}
