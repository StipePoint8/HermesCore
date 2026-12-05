import Foundation

public enum MovementIntent: String, CaseIterable, Sendable {
    case warmUp = "Warm up", flexibility = "Flexibility", movementBreak = "Take a break"
    public var detail: String {
        switch self {
        case .warmUp: "Active movement, followed by preparation for your planned exercise."
        case .flexibility: "Choose a range goal and repeat a manageable routine."
        case .movementBreak: "A short, comfortable change of position."
        }
    }
}

/// Two static-stretching doses. "Maintain" keeps a light habit; "Range priority" follows the
/// reviews and 2025 expert consensus for 1–3 muscles that limit a movement you care about.
public enum FlexibilityTier: String, Codable, CaseIterable, Identifiable, Sendable {
    case maintain = "Maintain"
    case rangePriority = "Range priority"
    public var id: String { rawValue }
    public var holdSeconds: Int { self == .maintain ? 30 : 60 }
    public var holdsPerSide: Int { 2 }
    /// ISO weekdays: Monday, Wednesday, Friday or Monday to Friday.
    public var defaultWeekdays: Set<Int> { self == .maintain ? [1, 3, 5] : [1, 2, 3, 4, 5] }
    public var secondsPerSidePerSession: Int { holdSeconds * holdsPerSide }
    public var weeklyMinutesPerMuscle: Int { secondsPerSidePerSession * defaultWeekdays.count / 60 }
    /// Range priority is for a short list; a long list dilutes the dose you can sustain.
    public static let maximumPriorityTargets = 3
    public var summary: String {
        switch self {
        case .maintain: "2 × 30 s per side, 3 days a week · about 3 minutes per muscle a week"
        case .rangePriority: "2 × 60 s (or 4 × 30 s) per side, 5 days a week · about 10 minutes per muscle a week"
        }
    }
    public var detail: String {
        switch self {
        case .maintain: "A light habit that keeps your current range. At about 3 minutes per muscle a week, measurable gains are usually small."
        case .rangePriority: "For 1–3 muscles that limit a movement you care about. Range gains in reviews kept rising up to about 10 minutes per muscle a week, and experts recommend 2–3 holds of 30–120 seconds daily. Keep the stretch firm but comfortable; harder is not better."
        }
    }
    public var sourceIDs: [String] { self == .maintain ? ["stretch-dose", "stretch-consensus"] : ["stretch-dose", "stretch-consensus", "stretch-weekly-volume", "hamstring-dose-2026"] }
}

public struct FlexibilityReview: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let routineID: String
    public let date: Date
    public let ease: Int
    public let setup: String
    public init(routineID: String, ease: Int, setup: String, date: Date = Date()) {
        id = UUID(); self.routineID = routineID; self.ease = ease; self.setup = setup; self.date = date
    }
}

public struct FlexibilityRoutine: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let goal: String
    public let regions: Set<String>
    public let optionIDs: [String]
    public let strengthIDs: [String]
    public let sourceIDs: [String]
    public let rationale: String
    public var intent: MovementIntent { id.hasPrefix("warmup-") ? .warmUp : id == "desk-movement" ? .movementBreak : .flexibility }
    public var staticRoutine: Bool { intent == .flexibility }
    public var movementCheck: String {
        switch id {
        case "ankles-calves": "Repeat the same supported knee-to-wall movement, barefoot, with your heel down. Keep the foot position and comfortable range consistent."
        case "hips-legs": "Repeat a slow, supported sit-to-stand from the same chair, using the same foot position and hand support."
        case "shoulders-chest", "lats-overhead": "Repeat a gentle overhead reach with the same stance and no forced back arch. Use the same comfortable endpoint."
        default: "Repeat the same comfortable everyday reach or movement. Record your setup so you can repeat it next time."
        }
    }
    public func estimatedMinutes(catalog: Catalog, tier: FlexibilityTier = .maintain) -> Int {
        let seconds = optionIDs.compactMap { catalog.stretch($0) }.reduce(0) { $0 + ($1.kind == .stretch ? tier.secondsPerSidePerSession : $1.kind == .contractRelax ? 42 : 24) * $1.sides + 20 }
        return Int(ceil(Double(seconds) / 60))
    }
    /// Range priority fits focused static routines that stretch one to three positions.
    public func supportsRangePriority(catalog: Catalog) -> Bool {
        let holds = optionIDs.compactMap { catalog.stretch($0) }.filter { $0.kind == .stretch }.count
        return staticRoutine && (1...FlexibilityTier.maximumPriorityTargets).contains(holds)
    }
}

public extension Catalog {
    func stretch(_ id: String) -> StretchOption? { stretches.first { $0.id == id } }
    func flexibilityRoutine(_ id: String) -> FlexibilityRoutine? { flexibilityRoutines.first { $0.id == id } }
    var flexibilityRoutines: [FlexibilityRoutine] {
        [
            .init(id: "hamstring-contract-relax", name: "Hamstring contract–relax · optional", goal: "Try gentle contraction followed by a comfortable stretch", regions: ["Thighs"], optionIDs: ["hamstring-contract-relax"], strengthIDs: [], sourceIDs: ["hamstring-dose-2026", "stretch-methods"], rationale: "Use the demonstrated self-assisted position. Gently press for 6 seconds, release for about 5 seconds, then hold comfortably for 10 seconds. Try two cycles per side. These phase lengths are a technique starting choice, not a protocol the meta-analysis established. Do not force more range. Use separately from heavy or explosive work; static holds remain the simpler option."),
            .init(id: "focus-hamstrings", name: "Hamstrings · a few focused minutes", goal: "A comfortable reach through the back of the thigh", regions: ["Thighs"], optionIDs: ["hamstring-supine-stretch"], strengthIDs: [], sourceIDs: ["hamstring-dose-2026", "hamstring-hold-duration", "stretch-dose", "stretch-weekly-volume"], rationale: "Aim for about 5–10 minutes per muscle per week if range is a priority; 3 minutes maintains. Range priority is two 60-second holds (or four of 30 seconds) per side on five days. Keep the setup repeatable, check at four weeks and continue to eight: a hamstring review found about 70 minutes of total practice was typically needed before a change beat measurement error. No single dose suits everyone who feels stiff."),
            .init(id: "focus-desk", name: "After sitting · hips, hamstrings & chest", goal: "A short flexibility habit for areas you want to move more easily", regions: ["Hips", "Thighs", "Chest"], optionIDs: ["hip-flexor-stretch", "hamstring-supine-stretch", "doorway-pec-stretch"], strengthIDs: [], sourceIDs: ["hamstring-dose-2026", "stretch-dose", "stretch-weekly-volume", "movement-breaks", "sitting-break-prompts"], rationale: "Aim for about 5–10 minutes per muscle per week if range is a priority; 3 minutes maintains. These positions cover three chosen range goals; sitting alone does not prove that these muscles are shortened. Break up sitting with ordinary movement too: get up or move for 1–5 minutes every 30–60 minutes. The sequence is a practical app choice."),
            .init(id: "focus-hips", name: "Inner thighs & front of hips", goal: "Comfortable hip opening and extension", regions: ["Hips", "Thighs"], optionIDs: ["butterfly-adductor-stretch", "hip-flexor-stretch"], strengthIDs: [], sourceIDs: ["stretch-dose", "stretch-methods"], rationale: "In a butterfly position, the opening knees mainly change the inner-thigh/adductor range, not hamstring range. Support yourself and let the knees settle without pushing them down. Two 30-second holds is a practical start; the exact adductor position has no reviewed trial showing it is best."),
            .init(id: "focus-chest", name: "After pressing · chest & shoulders", goal: "Comfortable chest opening and cross-body reach", regions: ["Chest", "Shoulders"], optionIDs: ["doorway-pec-stretch", "shoulder-crossover"], strengthIDs: [], sourceIDs: ["posterior-shoulder-stretch", "stretch-dose", "stretch-recovery-2025"], rationale: "Try two 30-second holds per side. The cross-body trial concerns shoulder rotation, not chest growth. Doorway technique is instruction-based. Use this after pressing for a range goal, not to undo soreness or guarantee recovery."),
            .init(id: "focus-legs", name: "After legs · hips & hamstrings", goal: "A brief front- and back-of-thigh range practice", regions: ["Hips", "Thighs"], optionIDs: ["hip-flexor-stretch", "hamstring-supine-stretch"], strengthIDs: [], sourceIDs: ["hamstring-dose-2026", "stretch-dose", "stretch-recovery-2025"], rationale: "Two 30-second holds per side cover these two positions in four minutes of holding, plus setup. Choose your own comfortable endpoint after lifting. This is optional flexibility practice, not a treatment for soreness."),
            .init(id: "focus-overhead", name: "After pulling · overhead reach", goal: "A supported overhead range", regions: ["Back", "Shoulders"], optionIDs: ["lat-table-stretch"], strengthIDs: [], sourceIDs: ["stretch-dose", "stretch-recovery-2025"], rationale: "Use two comfortable 30-second holds with both arms together. The supported position is an accessible technique choice; it has not been shown best in a lat-specific trial. Keep the ribs comfortable instead of forcing a back arch."),
            .init(id: "focus-calves", name: "Calves · two knee positions", goal: "A comfortable ankle range", regions: ["Lower legs"], optionIDs: ["calf-straight-stretch", "calf-bent-stretch"], strengthIDs: [], sourceIDs: ["stretch-dose", "stretch-consensus"], rationale: "Use two 30-second holds per side in each position. Both positions involve overlapping tissues; their minutes must not be counted as independent doses to entirely different muscles. This starting routine is not an experimentally established optimum."),
            .init(id: "warmup-upper", name: "Upper-body warm-up", goal: "Prepare for comfortable pushing and pulling", regions: ["Shoulders", "Chest", "Back", "Arms"], optionIDs: ["shoulder-flexion-range", "quadruped-thoracic-turn", "wrist-range"], strengthIDs: [], sourceIDs: ["stretch-warmup"], rationale: "Start with gentle active movement, then gradually heavier practice sets, starting light of the lifts you plan to do. These six-repetition choices are a practical starting sequence, not a trial-validated warm-up. Do not treat this mobility routine as the complete preparation for heavy lifting."),
            .init(id: "warmup-lower", name: "Lower-body warm-up", goal: "Prepare for comfortable squatting and hinging", regions: ["Hips", "Thighs", "Lower legs", "Feet"], optionIDs: ["hip-knee-range", "knee-wall-range", "ankle-alphabet"], strengthIDs: [], sourceIDs: ["stretch-warmup"], rationale: "Explore comfortable hip and ankle movement, then rehearse your planned squat or hinge with gradually heavier practice sets, starting light. Adjust the range to the exercise. The sequence is a Hermes programming choice informed by general warm-up evidence."),
            .init(id: "shoulders-chest", name: "Shoulders & chest", goal: "Comfortable chest opening and shoulder movement", regions: ["Shoulders", "Chest", "Back"], optionIDs: ["thoracic-chair-extension", "shoulder-flexion-range", "doorway-pec-stretch", "shoulder-crossover"], strengthIDs: ["band-external-rotation", "band-row", "wall-pushup-plus"], sourceIDs: ["posture-strength-stretch", "posterior-shoulder-stretch", "rotator-cuff-guideline"], rationale: "For rounded-shoulder concerns, explore comfortable movement and shoulder capacity separately. Stretching alone has not reliably changed posture in pooled studies. Appearance does not identify a tight pec or a weak cuff. The strength companions train different actions; a diagnosed condition needs individual advice."),
            .init(id: "lats-overhead", name: "Lats & overhead reach", goal: "Explore a comfortable overhead range", regions: ["Back", "Shoulders", "Arms"], optionIDs: ["shoulder-flexion-range", "lat-table-stretch", "triceps-overhead-stretch", "quadruped-thoracic-turn"], strengthIDs: ["wall-slide", "band-external-rotation"], sourceIDs: ["stretch-dose", "flexibility"], rationale: "Overhead movement involves the shoulder, shoulder blade and trunk. The supported lat stretch is an accessible position, not a proven winner over the bench or floor options. Keep the ribs comfortable and avoid borrowing range from a large lower-back arch."),
            .init(id: "hips-legs", name: "Hips & thighs", goal: "Hip extension, inner-thigh and hamstring flexibility", regions: ["Hips", "Thighs"], optionIDs: ["hip-knee-range", "hip-flexor-stretch", "hamstring-supine-stretch", "butterfly-adductor-stretch", "hip-rotation-stretch"], strengthIDs: [], sourceIDs: ["stretch-dose", "hamstring-hold-duration"], rationale: "Different positions explore the front, back and inside of the hip and thigh. Choose a range that serves your activity; deeper is not always better. A hamstring trial supports 30-second holds as one reasonable starting option, without establishing a dose for every hip muscle."),
            .init(id: "ankles-calves", name: "Ankles & calves", goal: "Comfortable ankle movement with both knee positions", regions: ["Lower legs", "Feet"], optionIDs: ["ankle-alphabet", "knee-wall-range", "calf-straight-stretch", "calf-bent-stretch"], strengthIDs: ["standing-calf"], sourceIDs: ["stretch-dose", "stretch-consensus"], rationale: "Straight- and bent-knee positions change the calf stretch. The ankle drill practises moving the knee forward with the heel supported. Joint structure can limit range; stop at a comfortable limit rather than forcing through an ankle pinch."),
            .init(id: "desk-movement", name: "Desk movement break", goal: "A short change of position during the day", regions: ["Neck", "Back", "Trunk", "Shoulders", "Forearms", "Hands"], optionIDs: ["neck-turn-range", "thoracic-rounding", "thoracic-chair-extension", "shoulder-flexion-range", "wrist-range"], strengthIDs: [], sourceIDs: ["movement-breaks", "sitting-break-prompts", "micro-breaks"], rationale: "Get up or move for 1–5 minutes every 30–60 minutes of sitting. Prompted breaks of that kind cut sitting a little and short breaks improved energy and fatigue slightly; they did not reliably change pain. These gentle movement options come from instruction references. This sequence has not been tested as a posture correction or pain treatment. Use it for a comfortable change of position, without treating one sitting posture as damage."),
            .init(id: "whole-body", name: "Whole-body flexibility", goal: "A repeatable general flexibility habit", regions: ["Chest", "Back", "Shoulders", "Hips", "Thighs", "Lower legs"], optionIDs: ["cat-cow-range", "chest-opening", "lat-table-stretch", "hip-flexor-stretch", "hamstring-supine-stretch", "calf-straight-stretch"], strengthIDs: [], sourceIDs: ["stretch-dose", "stretch-consensus", "flexibility"], rationale: "A small set of repeatable positions is easier to compare over time than a constantly changing list. Full-range resistance training with external load can also improve flexibility; this optional routine complements your strength plan without replacing it.")
        ]
    }
}

public struct FlexibilityPlan: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let routineID: String
    public let startedAt: Date
    public var weekdays: Set<Int>
    /// Optional for saved-data compatibility; nil is the maintain dose.
    public var tier: FlexibilityTier?
    /// Optional for saved-data compatibility; nil is four weeks. The week-4 check-in can extend to eight.
    public var lengthWeeks: Int?
    public static let extendedWeeks = 8
    public init(routineID: String, weekdays: Set<Int>, startedAt: Date = Date(), tier: FlexibilityTier? = nil) {
        id = UUID(); self.routineID = routineID; self.weekdays = weekdays; self.startedAt = startedAt; self.tier = tier
    }
    public var resolvedTier: FlexibilityTier { tier ?? .maintain }
    public var weeks: Int { lengthWeeks ?? 4 }
    public func dates(calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: startedAt)
        return (0..<(weeks * 7)).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.filter {
            weekdays.contains((calendar.component(.weekday, from: $0) + 5) % 7 + 1)
        }
    }
    /// 1-based programme week; `weeks + 1` means the programme has ended and its review is due.
    public func week(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: startedAt), to: calendar.startOfDay(for: now)).day ?? 0
        return min(weeks + 1, max(1, days / 7 + 1))
    }
    public func isActive(now: Date = Date(), calendar: Calendar = .current) -> Bool { week(now: now, calendar: calendar) <= weeks }
    /// Offered from the week-4 check-in: four weeks is a check-in, not the end of the adaptation.
    public func canExtend(now: Date = Date(), calendar: Calendar = .current) -> Bool { weeks < Self.extendedWeeks && week(now: now, calendar: calendar) >= 4 }
    /// Planned seconds per side per week for each stretch position.
    public var plannedSecondsPerSidePerWeek: Int { resolvedTier.secondsPerSidePerSession * weekdays.count }
    public func nextDate(history: [FlexibilitySession], now: Date = Date(), calendar: Calendar = .current) -> Date? {
        dates(calendar: calendar).first { date in
            date >= calendar.startOfDay(for: now) && !history.contains { $0.planID == id && $0.isComplete && $0.endedAt.map { calendar.isDate($0, inSameDayAs: date) } == true }
        }
    }
}

public struct FlexibilitySession: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let routineID: String
    public let planID: UUID?
    public let startedAt: Date
    public let optionIDs: [String]
    public var completed: [String: UUID] = [:]
    public var skipped: Set<String> = []
    public var endedAt: Date?
    public var timerUntil: Date?
    public var timerOptionID: String?
    public var drafts: [String: FlexibilityDoseDraft]?
    public init(routine: FlexibilityRoutine, planID: UUID? = nil, now: Date = Date()) {
        id = UUID(); routineID = routine.id; self.planID = planID; startedAt = now; optionIDs = routine.optionIDs
    }
    public var isComplete: Bool { endedAt != nil && !optionIDs.isEmpty && optionIDs.allSatisfy { completed[$0] != nil } }
    public var isResolved: Bool { optionIDs.allSatisfy { completed[$0] != nil || skipped.contains($0) } }
    public var nextOptionID: String? { optionIDs.first { completed[$0] == nil && !skipped.contains($0) } }
}

public enum FlexibilityGuidance {
    public static let dose = "Maintain: two comfortable 30-second holds per side on three days. Range priority, for 1–3 muscles that limit a movement: two 60-second holds (or four of 30 seconds) per side on five days. Mobility uses six slow repetitions per side. Bilateral positions count both sides together. Holds up to 120 seconds are within expert recommendations. These are adjustable starting choices, not a proven best dose for each muscle."
    public static let weeklyDose = "Aim for about 5–10 minutes per muscle per week if range is a priority; 3 minutes maintains. Weekly time matters more than one long session."
    public static let schedule = "Maintain: three days a week. Range priority: five days a week, about 10 minutes per muscle a week. Reviews found weekly stretching time mattered more than any single session; some expert recommendations use daily practice. Choose days you can sustain and review your response."
    public static let timing = "Use the longer flexibility routine separately from maximal lifting, sprinting or jumping: static holds of more than about 60 seconds per muscle right before heavy or explosive work can reduce performance. If you need range before performance, use brief comfortable movement followed by task-specific preparation. Stretching after training is optional, does not erase soreness and can count toward your weekly range practice."
    public static let deskBreaks = "At a desk, get up or move for 1–5 minutes every 30–60 minutes. That is for energy and comfort; it has not been shown to fix posture or prevent pain."
    public static let foamRolling = "Foam rolling is optional. If you like it, 30–60 seconds per area before training can give a brief feeling of looseness; effects on performance and soreness are small and short-lived, and it is not needed for results."
    public static let foamRollingSourceIDs = ["foam-rolling-performance", "foam-rolling-vs-stretching"]
    public static let fullRangeTraining = "Full-range resistance training with external load can also improve range and may be enough for some joints."
    public static func review(week: Int, lengthWeeks: Int = 4) -> String {
        switch week {
        case 1: return "Learn the positions and start gently. Shorten a hold or skip an awkward option. Aim for comfortable, repeatable practice."
        case 2: return "Repeat the same positions. Check whether your chosen everyday movement feels easier without forcing a bigger range. There is no automatic increase in duration."
        case 3: return "If your range goal has not changed, review consistency, setup and what your strength training already covers. You can change the practice days; more stretching is not automatically the answer."
        case 4 where lengthWeeks <= 4: return "Compare the same comfortable task with your starting point. Less than about 40 minutes of total practice rarely shows a measurable change, so four weeks is a check-in rather than a verdict. Continue to eight weeks if the practice is sustainable, reduce what you do not need, and seek individual advice for persistent restrictions or symptoms."
        case let current where current <= lengthWeeks: return "Keep the same positions and dose, and repeat the same movement check every couple of weeks. Around 70 minutes of total practice is typically needed before a hamstring change beats measurement error."
        default: return "Your \(lengthWeeks)-week review is due. Choose whether to keep this routine, change the focus or finish the plan. A completed schedule is not a measured improvement in flexibility."
        }
    }
}
