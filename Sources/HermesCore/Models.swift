import Foundation

public enum TrainingGoal: String, Codable, CaseIterable, Identifiable, Sendable {
    case balanced = "Fitness & strength", muscle = "Build muscle", strength = "Get stronger", fatLoss = "Lose fat, keep strength"
    public var id: String { rawValue }
}
public enum TrainingSplit: String, Codable, CaseIterable, Identifiable, Sendable {
    case recommended = "Recommend for me", fullBody = "Full body", upperLower = "Upper / lower", pushPullLegs = "Push / pull / legs"
    public var id: String { rawValue }
}
public enum TrainingEmphasis: String, Codable, CaseIterable, Identifiable, Sendable {
    case balanced = "Whole-body balance", glutes = "Glute growth", arms = "Stronger arms", glutesAndArms = "Glutes & arms"
    public var id: String { rawValue }
    public var detail: String {
        switch self {
        case .balanced: "Keep a broad mix of movement patterns."
        case .glutes: "Give hip-extension work an accessory slot on suitable days."
        case .arms: "Prioritise direct biceps and triceps work on upper-body days."
        case .glutesAndArms: "Share accessory time between glutes and arms while keeping the main lifts."
        }
    }
    public var sourceIDs: [String] {
        switch self {
        case .balanced: ["acsm", "volume"]
        case .glutes: ["glutes", "volume"]
        case .arms: ["triceps", "volume"]
        case .glutesAndArms: ["glutes", "triceps", "volume"]
        }
    }
}
public enum Experience: String, Codable, CaseIterable, Identifiable, Sendable {
    case new = "Getting started", returning = "Returning to training", regular = "Training regularly"
    public var id: String { rawValue }
}
public enum Equipment: String, Codable, CaseIterable, Identifiable, Sendable {
    case bodyweight = "Bodyweight", dumbbells = "Dumbbells", barbell = "Barbell & rack", machines = "Machines", cable = "Cable station", pullup = "Pull-up bar", bands = "Resistance bands", bench = "Bench"
    public var id: String { rawValue }
}
public enum WeightUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case kg, lb
    public var id: String { rawValue }
    public func display(_ kilograms: Double) -> Double { self == .kg ? kilograms : kilograms * 2.2046226218 }
    public func kilograms(_ value: Double) -> Double { self == .kg ? value : value / 2.2046226218 }
    public func formatted(_ kilograms: Double?) -> String {
        guard let kilograms else { return "—" }
        return display(kilograms).formatted(.number.precision(.fractionLength(0...1)))
    }
}
/// `added` is external load on top of bodyweight (vest, backpack, dip belt); 0 means bodyweight only.
public enum LoadKind: String, Codable, Sendable { case total, perHand, stack, bodyweight, assistance, added }
/// `sport` (basketball, tennis…) is logged like cardio and scheduled as a hard lateral-loading day.
public enum SessionKind: String, Codable, Sendable { case strength, cardio, mobility, sport }
public enum Readiness: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal = "Ready to train", lighter = "Keep it lighter", pain = "Pain with movement", ill = "Feeling ill"
    public var id: String { rawValue }
    public var shouldPause: Bool { self == .pain || self == .ill }
}

public struct UserProfile: Codable, Equatable, Sendable {
    public var name = ""
    public var goal: TrainingGoal = .balanced
    public var emphasis: TrainingEmphasis?
    public var stretchingFocus: StretchingFocus?
    public var gymStations: [GymStation]?
    public var gymEquipmentIDs: Set<String>?
    public var exerciseVariety: ExerciseVariety?
    public var exactMachineInventory: Bool?
    public var cardioPreferences: CardioPreferences?
    public var supportingPriorities: [String]?
    public var experience: Experience = .new
    public var split: TrainingSplit = .recommended
    /// ISO weekday: Monday = 1, Sunday = 7. Calendar dates are generated in the local timezone.
    public var weekdays: [Int] = [1, 3, 5, 6]
    public var strengthDays = 3
    /// Optional for compatibility with saved profiles. These are strength days, not extra sessions.
    public var bodyweightWeekdays: Set<Int>?
    public var sessionMinutes = 60
    public var equipment: Set<Equipment> = [.bodyweight, .dumbbells, .barbell, .machines, .cable, .bench]
    public var unit: WeightUnit = .kg
    public var knownLoads: [String: Double] = [:]
    public var restrictions = ""
    public var excludedExerciseIDs: Set<String> = []
    public var adultConfirmed = false
    /// Optional for saved-data compatibility. Nil uses the unit's default bar, plates and steps.
    public var loading: LoadingProfile?
    /// Notes that stay with an exercise across sessions ("seat 4, handles narrow"), keyed by exercise id.
    public var pinnedNotes: [String: String]?
    /// "My usual programme": saved per-session overrides the planner keeps and only fills around.
    public var programme: ProgrammeOverrides?
    /// User-defined exercises merged into the catalogue at load.
    public var customExercises: [Exercise]?
    /// Per-exercise progression scheme; nil uses double progression (top set + back-offs on strength main lifts).
    public var progressionSchemes: [String: ProgressionScheme]?
    /// Reference group for strength-to-bodyweight feedback; nil hides that comparison.
    public var referenceSex: ReferenceSex?
    public var birthYear: Int?
    /// Extra weekly sets per muscle (MuscleGroup raw value) chosen from a plateau option; capped at 20 a week.
    public var volumeAdjustments: [String: Int]?
    /// Isolation exercises in a two-week closer-to-failure block, keyed by exercise id, with the end date.
    public var failureBlocks: [String: Date]?
    /// Latest RIR-calibration offset (positive: logged RIR runs low).
    public var rirOffset: Int?
    /// Weekly sport sessions (basketball, tennis, football), scheduled as hard lateral-loading days.
    public var sportDays: [SportDay]?
    /// Bands, suspension straps or door anchor, doorway bar and sliders for bodyweight and travel days.
    public var travelKit: Bool?
    /// PAR-Q+-style answers (any yes: clinician check before Hard sessions) and the lifter's clearance.
    public var readinessAnswers: [Bool]?
    public var readinessCleared: Bool?
    /// Two short Hard sessions a week while busy, travelling or recovering.
    public var cardioMaintenance: Bool?
    /// Preferred Hard template; nil uses 4 × 4.
    public var hardTemplate: HardTemplate?
    /// Screen areas to do first (for example "hip" after outer-hip pain); nil keeps the usual order.
    public var priorityScreenAreas: [String]?
    public init() {}
}

public struct EvidenceSource: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let citation: String
    public let finding: String
    public let limitation: String
    public let url: String
    public let reviewed: String
    public let kind: String?
    public let topicTitle: String?
    public let applicationNote: String?
    public var exerciseIDs: [String]? = nil
    public var noticeURLs: [String]? = nil
    public var scopeSummary: String? = nil
}
public struct Exercise: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let muscles: [String]
    public let pattern: String
    public let equipment: Set<Equipment>
    public let loadKind: LoadKind
    public let incrementKg: Double
    public let repLow: Int
    public let repHigh: Int
    public let restSeconds: Int
    public let cue: String
    public let videoURL: String?
    public let videoNote: String?
    public let sourceIDs: [String]
    public let directGroups: Set<MuscleGroup>?
    public let assistingGroups: Set<MuscleGroup>?
    public let techniqueURL: String?
    /// Any listed route can supply the exercise; every item inside that route is required.
    public var equipmentOptions: [[String]]? = nil
    public var requiresEquipmentInventory: Bool? = nil
    /// Structured technique card (set-up, cues, standard, faults, breathing, sources).
    public var technique: ExerciseTechnique? = nil
    /// One reviewed demonstration video, opened at its start second.
    public var demonstration: Demonstration? = nil
    /// Bodyweight ladder position and promotion rules.
    public var ladder: LadderInfo? = nil
    /// Own filmed loops (hook only; empty until filmed).
    public var loop: ExerciseLoop? = nil
    public var isCustom: Bool? = nil
    /// Bodyweight ladder rung chosen only by the ladder engine (bodyweight days) or an explicit swap,
    /// never as a default pick in a gym session.
    public var ladderOnly: Bool? = nil
    /// Loaded compound that can take the heavy top-set range (catalogue flag; nil derives it).
    public var heavyStrengthRange: Bool? = nil
    public var isBandResistance: Bool { equipment.contains(.bands) && loadKind == .bodyweight }
    public var unweightedLabel: String { isBandResistance ? "Band" : "Bodyweight" }
    public var unweightedShortLabel: String { isBandResistance ? "Band" : "BW" }
    public var loadLabel: String {
        switch loadKind {
        case .perHand: "Weight per hand"
        case .stack: "Machine weight"
        case .assistance: "Assistance weight"
        case .bodyweight: "Bodyweight"
        case .total: "Total weight"
        case .added: "Added weight"
        }
    }
}

public struct SetTarget: Codable, Equatable, Sendable {
    public var loadKg: Double?
    public var reps: Int
    public var repsInReserve: Int
    public init(loadKg: Double?, reps: Int, repsInReserve: Int = 2) { self.loadKg = loadKg; self.reps = reps; self.repsInReserve = repsInReserve }
}
public struct SetResult: Codable, Equatable, Sendable {
    public var loadKg: Double
    public var reps: Int
    public var repsInReserve: Int?
    public var loggedAt: Date
    /// Optional for saved-data compatibility. True when the set was taken to momentary failure (RIR 0).
    public var toFailure: Bool?
    /// A half-step effort (for example RIR 1.5 or RPE 8.5): the logged RIR plus 0.5.
    public var halfStep: Bool?
    /// Band colour or level for band-resisted sets, which have no honest kilogram value.
    public var band: String?
    public init(loadKg: Double, reps: Int, repsInReserve: Int?, loggedAt: Date = Date()) {
        self.loadKg = loadKg; self.reps = reps; self.repsInReserve = repsInReserve; self.loggedAt = loggedAt
    }
}
public struct TargetRevision: Codable, Equatable, Sendable {
    public let target: SetTarget
    public let reason: String
    public let date: Date
    public init(target: SetTarget, reason: String, date: Date = Date()) { self.target = target; self.reason = reason; self.date = date }
}
public struct WorkoutSet: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let originalTarget: SetTarget
    public var revisions: [TargetRevision] = []
    public var actual: SetResult?
    public var skipped = false
    /// Optional for saved-data compatibility. Nil is an ordinary working set.
    public var role: SetRole?
    public var target: SetTarget { revisions.last?.target ?? originalTarget }
    public init(target: SetTarget, role: SetRole? = nil) { id = UUID(); originalTarget = target; self.role = role }
}
public struct WorkoutExercise: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let exerciseID: String
    public var setup: String
    public var stationName: String?
    public var stationNotes: String?
    public var selectionRole: String?
    public var sets: [WorkoutSet]
    public var warmup: [SetResult] = []
    public var reason: String
    public var programmingReason: String?
    public var sourceIDs: [String]
    public var supersetGroup: UUID?
    public var omitted = false
    /// Optional for saved-data compatibility. True for the session's first two loaded
    /// compounds on the strength goal, which use a heavier top-set range.
    public var mainLift: Bool?
    /// Session-only note; pinned notes live on the profile.
    public var sessionNote: String?
    /// Planned warm-up ramp with loads (first compound) or a feeler set (later compounds).
    public var rampSets: [RampSet]?
    /// Rest planned for this exercise, in seconds; nil uses the catalogue default.
    public var restSeconds: Int?
    public var scheme: ProgressionScheme?
    /// One sentence naming the rule that produced today's target.
    public var rule: String?
    public var techniqueRating: TechniqueRating?
    public init(exerciseID: String, sets: Int, target: SetTarget, reason: String, sourceIDs: [String], setup: String = "Usual setup") {
        id = UUID(); self.exerciseID = exerciseID; self.setup = setup
        self.sets = (0..<sets).map { _ in WorkoutSet(target: target) }
        self.reason = reason; self.sourceIDs = sourceIDs
    }
    /// Per-set targets, for example a top set followed by back-off sets.
    public init(exerciseID: String, targets: [(SetTarget, SetRole?)], reason: String, sourceIDs: [String], setup: String = "Usual setup") {
        id = UUID(); self.exerciseID = exerciseID; self.setup = setup
        self.sets = targets.map { WorkoutSet(target: $0.0, role: $0.1) }
        self.reason = reason; self.sourceIDs = sourceIDs
    }
    public var completedSets: [SetResult] { sets.compactMap(\.actual) }
    public var isResolved: Bool { omitted || sets.allSatisfy { $0.actual != nil || $0.skipped } }
}
public struct TrainingSession: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public let kind: SessionKind
    public var exercises: [WorkoutExercise]
    public var minutes: Int
    public var focus: String
    public var cardioPreferences: CardioPreferences?
    public var additionalEquipmentIDs: Set<String>?
    public var varietyBlock: Int?
    /// Travels with the session when dates change; never inferred again from its new date.
    public var bodyweightOnly: Bool?
    /// Optional for saved-data compatibility; nil means a steady cardio session.
    public var cardioFormat: CardioSessionFormat?
    /// Set on sport sessions.
    public var sport: SportKind?
    /// Hard-session template and progression level for interval days.
    public var hardTemplate: HardTemplate?
    public var hardLevel: Int?
    /// The weekly long Easy/Steady session.
    public var longEasy: Bool?
    public init(title: String, kind: SessionKind = .strength, exercises: [WorkoutExercise] = [], minutes: Int, focus: String) {
        id = UUID(); self.title = title; self.kind = kind; self.exercises = exercises; self.minutes = minutes; self.focus = focus
    }
}
public struct ScheduledSession: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var date: Date
    public var session: TrainingSession
    public var completedRecordID: UUID?
    public var skipped = false
    public var pausedReason: String?
    public init(date: Date, session: TrainingSession) { id = UUID(); self.date = date; self.session = session }
}
public struct TrainingPlan: Codable, Equatable, Sendable {
    public var split: TrainingSplit
    public var explanation: String
    public var sessions: [ScheduledSession]
    public var generation: Int
    public var nextRotation: Int
    public var exerciseChoices: [String: String]?
    public var additionalEquipmentIDs: Set<String>?
    public var varietyAnchor: Date?
    /// Optional for saved-data compatibility. End (exclusive) of the last generated 7-day window;
    /// a session moved further ahead never stops the next week from being generated.
    public var generatedThrough: Date?
    public init(split: TrainingSplit, explanation: String, sessions: [ScheduledSession], generation: Int = 1, nextRotation: Int = 0) {
        self.split = split; self.explanation = explanation; self.sessions = sessions; self.generation = generation; self.nextRotation = nextRotation
    }
}
public struct ActiveWorkout: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let scheduledID: UUID
    public var session: TrainingSession
    public let startedAt: Date
    public var readiness: Readiness
    public var restUntil: Date?
    public var selectedExerciseID: UUID?
    public var stage: Int?
    public var cardioMinutes: Double?
    public var cardioActivity: String?
    public var cardioEntries: [CardioEntry]?
    public var cardioEffort = "Comfortable"
    public init(scheduled: ScheduledSession, readiness: Readiness, now: Date = Date()) {
        id = UUID(); scheduledID = scheduled.id; session = scheduled.session; startedAt = now; self.readiness = readiness
        selectedExerciseID = session.exercises.first?.id
    }
    public var loggedSets: Int { session.exercises.reduce(0) { $0 + $1.completedSets.count } }
}
public struct WorkoutRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let scheduledID: UUID
    public var session: TrainingSession
    public let startedAt: Date
    public let endedAt: Date
    public let readiness: Readiness
    public let finishedEarly: Bool
    public let cardioMinutes: Double?
    public var cardioActivity: String?
    public var cardioEntries: [CardioEntry]?
    public let cardioEffort: String
    public init(active: ActiveWorkout, endedAt: Date = Date(), finishedEarly: Bool = false) {
        id = active.id; scheduledID = active.scheduledID; session = active.session; startedAt = active.startedAt
        self.endedAt = endedAt; readiness = active.readiness; self.finishedEarly = finishedEarly
        cardioMinutes = active.cardioMinutes; cardioEffort = active.cardioEffort; cardioActivity = active.cardioActivity
        cardioEntries = active.cardioEntries
    }
}
public struct TravelPlan: Codable, Equatable, Sendable {
    public let starts: Date
    public let ends: Date
    public let equipment: Set<Equipment>
    public var plan: TrainingPlan
    public let maintenance: Bool
    public init(starts: Date, ends: Date, equipment: Set<Equipment>, plan: TrainingPlan, maintenance: Bool) {
        self.starts = starts; self.ends = ends; self.equipment = equipment; self.plan = plan; self.maintenance = maintenance
    }
}
public struct BodyMeasurement: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var date: Date
    public var weightKg: Double?
    public var waistCM: Double?
    public init(date: Date = Date(), weightKg: Double?, waistCM: Double?) { id = UUID(); self.date = date; self.weightKg = weightKg; self.waistCM = waistCM }
}
public struct CoachMessage: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let question: String
    public let answer: String
    public let sourceIDs: [String]
    public let date: Date
    public init(question: String, answer: String, sourceIDs: [String] = [], date: Date = Date()) { id = UUID(); self.question = question; self.answer = answer; self.sourceIDs = sourceIDs; self.date = date }
}
public struct AppState: Codable, Equatable, Sendable {
    public var professionalWorkspace: ProfessionalWorkspace?
    public var professionalMode: Bool?
    public var schemaVersion = 1
    public var profile: UserProfile?
    public var plan: TrainingPlan?
    public var active: ActiveWorkout?
    public var history: [WorkoutRecord] = []
    public var measurements: [BodyMeasurement] = []
    public var messages: [CoachMessage] = []
    public var travel: TravelPlan?
    public var appearance = "System"
    public var restAlertsEnabled: Bool?
    public var muscleCheckIns: [String: MuscleCheckIn]?
    public var anatomyCheckIns: [String: MuscleCheckIn]?
    public var recoveryUntil: Date?
    public var mobilityHistory: [MobilityRecord]?
    public var flexibilityPlan: FlexibilityPlan?
    public var activeFlexibility: FlexibilitySession?
    public var flexibilityHistory: [FlexibilitySession]?
    public var flexibilityReviews: [FlexibilityReview]?
    public var healthEnabled: Bool?
    public var dailyCheckIn: DailyCheckIn?
    /// End of a deload week (same exercises, half the sets, ~−15 % load, RIR 3).
    public var deloadUntil: Date?
    public var rirCalibrations: [RIRCalibration]?
    /// Movement-screen results (onboarding, re-screens every 8–12 weeks, retests after drills).
    public var screenResults: [ScreenResult]?
    public var benchmarks: [BenchmarkResult]?
    /// Highest 30-s heart rate from a logged Hard session; replaces the formula.
    public var measuredHeartRateMax: Int?
    public var painReports: [PainReport]?
    /// Pain classes the lifter is working with, as "tree/class" (for example "hip/lateral-hip").
    public var activePainClasses: [String]?
    /// Current rebuild stage per pain class key.
    public var painStages: [String: Int]?
    public var warmupPreferences: WarmupPreferences?
    /// Lock-screen / Dynamic Island rest countdown. Nil means on.
    public var liveActivitiesEnabled: Bool?
    /// Play demonstrations inside Hermes with the official YouTube player. Nil means off (deep link).
    public var inAppVideo: Bool?
    /// Write completed sessions to Apple Health as workouts. Nil means off.
    public var healthWriteEnabled: Bool?
    public init() {}
}
public enum CoachError: LocalizedError, Equatable {
    case invalid(String)
    public var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}
