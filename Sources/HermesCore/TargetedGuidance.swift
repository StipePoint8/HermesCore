import Foundation

public enum StretchingFocus: String, Codable, CaseIterable, Identifiable, Sendable {
    case onDemand = "Only when I choose"
    case workout = "Match my workout"
    case desk = "More focus · desk stiffness"
    case hamstrings = "More focus · hamstrings"
    case hips = "More focus · inner thighs & hips"
    case shoulders = "More focus · shoulders & chest"
    case calves = "More focus · calves & ankles"
    public var id: String { rawValue }
    public var detail: String {
        switch self {
        case .onDemand: "Keep the movement library available without a daily suggestion."
        case .workout: "Offer one or two relevant stretches after lifting."
        case .desk: "A short routine for the front of the hips, hamstrings and chest; sitting does not diagnose shortened muscles."
        case .hamstrings: "A supported stretch for the back of the thigh, with timed holds."
        case .hips: "Explore inner-thigh and front-of-hip range without pushing the knees down."
        case .shoulders: "Chest opening and comfortable cross-body shoulder range."
        case .calves: "Straight- and bent-knee calf positions."
        }
    }
}

public extension Catalog {
    func suggestedFlexibility(focus: StretchingFocus, session: TrainingSession?) -> FlexibilityRoutine? {
        let id: String
        switch focus {
        case .onDemand: return nil
        case .desk: id = "focus-desk"
        case .hamstrings: id = "focus-hamstrings"
        case .hips: id = "focus-hips"
        case .shoulders: id = "focus-chest"
        case .calves: id = "focus-calves"
        case .workout:
            guard let session, session.kind == .strength else { return nil }
            let groups = Set(session.exercises.filter(SessionReasoning.included).compactMap { exercise($0.exerciseID) }.flatMap { $0.muscleInvolvement.direct })
            if !groups.isDisjoint(with: [.quads, .hamstrings, .glutes]) { id = "focus-legs" }
            else if groups.contains(.chest) { id = "focus-chest" }
            else if !groups.isDisjoint(with: [.lats, .upperBack]) { id = "focus-overhead" }
            else if groups.contains(.calves) { id = "focus-calves" }
            else { return nil }
        }
        return flexibilityRoutine(id)
    }

    /// Relevant outcome studies precede general programming evidence; popularity is not a quality score.
    func exerciseResearch(for source: EvidenceSource) -> [Exercise] {
        (source.exerciseIDs ?? []).compactMap(exercise)
    }

    func stretchResearch(for source: EvidenceSource) -> [StretchOption] {
        stretches.filter { ($0.specificSourceIDs ?? []).contains(source.id) }
    }
}

public enum CardioPriority: String, Codable, CaseIterable, Identifiable, Sendable {
    case strength = "Strength & muscle", power = "Speed & power", endurance = "Endurance"
    public var id: String { rawValue }
}

public enum WarmupGuidance {
    public static func preparation(session: TrainingSession, catalog: Catalog) -> [TrainingReason] {
        let first = session.exercises.first { !$0.omitted && !$0.isResolved }.flatMap { catalog.exercise($0.exerciseID) }
        let short = session.minutes < 30
        let mode = session.cardioPreferences?.mode ?? .walking
        let preparationMode: CardioMode = mode == .swimming ? .walking : mode
        return [
            .init(id: "raise", title: short ? "2–3 min · ease into movement" : "3–5 min · ease into movement", detail: "Use \(preparationMode.rawValue.lowercased()) at an easy, conversational effort, or another available easy movement. This raises your temperature without becoming the conditioning session. \(preparationMode.fatigueNote)", evidence: "General warm-up evidence supports readiness for rapid force; it does not establish rowing as superior or this duration as best.", sourceIDs: ["warmup"]),
            .init(id: "mobilise", title: "1–2 min · find the range you need", detail: "Try a few comfortable shoulder reaches for upper-body work, or hip hinges and knee bends for lower-body work. Use only the movements that help the coming lift. If a position feels blocked, one brief stretch of 30 seconds or less is fine. Avoid turning the warm-up into a fatiguing hip or shoulder workout.", evidence: "Movement choice is practical coaching. Any active warm-up gave short-term range similar to stretching or foam rolling. Static holds of 60 seconds or less per muscle, within a full warm-up, trivially reduced strength (about 1–2%); longer holds cost about 4–7%.", sourceIDs: ["warmup", "stretch-warmup", "warmup-rom-alternatives", "static-stretch-acute-strength"]),
            .init(id: "ramp", title: "Rehearse, then build the load", detail: first.map { advice(for: $0).detail } ?? "Use easy practice sets of the next lift before starting working sets. Add load gradually and keep several repetitions in reserve.", evidence: "Practice sets prepare the actual task and stay separate from working-set volume. Ramp sets at rising loads of the working weight gave the best bar speed and session reps in trained lifters.", sourceIDs: ["warmup-specific", "warmup-load", "stretch-warmup"])
        ]
    }
    public static func cardioFinish(session: TrainingSession) -> TrainingReason {
        CardioProgramming.advice(preferences: session.cardioPreferences ?? CardioPreferences(), session: session)
    }
    public static func advice(for exercise: Exercise) -> TrainingReason {
        if exercise.isControlPractice {
            return .init(id: "warmup-" + exercise.id, title: "Prepare for " + exercise.name, detail: "Set up comfortably and try a few easy repetitions of this coordination exercise. Keep the movement small and controlled. It does not need progressively heavy warm-up sets.", evidence: "This is a practical rehearsal choice, not a validated treatment or a tested count.", sourceIDs: [])
        }
        let preparation: String
        switch exercise.pattern {
        case "horizontalPress", "inclinePress", "horizontalAdduction": preparation = "Rehearse the press or arm path at an easy load, using a comfortable shoulder range."
        case "squat", "kneeExtension": preparation = "Try a few unloaded squats or easy knee bends, then rehearse this exercise's depth at an easy load."
        case "hinge", "hipExtension", "kneeFlexion": preparation = "Rehearse the hip hinge or knee-bending action without straining for extra hamstring range."
        case "calf": preparation = "Explore comfortable ankle motion and a few easy calf raises before adding load."
        default: preparation = "Rehearse this exercise's own arm or leg path at an easy effort and comfortable range."
        }
        return .init(id: "warmup-" + exercise.id, title: "Prepare for " + exercise.name, detail: preparation + (["horizontalPress", "inclinePress", "verticalPress", "verticalPull", "row", "horizontalPull", "squat", "hinge", "hipExtension"].contains(exercise.pattern) ? " Try 5–8 easy practice reps, then 3–5 at a moderate load. Add 1–3 closer to your working load when the lift is heavy. Stop well short of fatigue." : " Try one easy set of 6–10 controlled reps. Add another gradual step if the working load still feels unfamiliar.") + " These counts are adjustable starting choices, not a protocol measured for this exercise.", evidence: "Warm-up evidence supports preparing for force and speed, but does not validate these exact sets. If a brief comfortable stretch helps you reach the needed position, follow it with active rehearsal. Save longer holds for after lifting or another time: static stretching of more than about 60 seconds per muscle immediately before heavy or explosive work can reduce performance by roughly 4–7%.", sourceIDs: ["warmup", "stretch-warmup", "static-stretch-acute-strength"])
    }
}

public enum CardioGuidance {
    public static func advice(session: TrainingSession?, catalog: Catalog, priority: CardioPriority = .strength, hard: Bool = false) -> TrainingReason {
        let lower = session?.exercises.filter(SessionReasoning.included).compactMap { catalog.exercise($0.exerciseID) }.contains { !$0.muscleInvolvement.direct.isDisjoint(with: [.quads, .hamstrings, .glutes, .calves]) } == true
        let context = session?.kind == .strength ? "For \(session!.title), " : "Alongside your lifting, "
        var detail: String
        if priority == .endurance {
            detail = context + "put your key run, ride or endurance session first when its quality is the priority. Keep demanding leg lifting separate when possible. This is a priority choice; doing everything first is impossible."
        } else if priority == .power {
            detail = context + "do jumps, sprints and power practice while fresh. Separate demanding cardio and lifting by several hours or another day when possible. The 2022 review's subgroup used at least 3 hours; that is not a guaranteed recovery threshold."
        } else if hard {
            detail = context + (lower ? "hard running or intervals share fatigue with your leg work. " : "hard cardio can still add whole-body fatigue. ") + "Lift first when strength is the priority; place hard cardio later or on another day if it reduces your lifting quality."
        } else {
            detail = context + "try about 20 minutes of walking or easy cycling after lifting at a pace where you can still talk in full sentences. " + (lower ? "After this leg session, shorten or move it if your legs feel heavy or your next comparable session suffers." : "After upper-body work, an easy walk or ride is a practical starting option.") + " This duration is a manageable app starting choice, not a proven optimum or a full weekly activity target."
        }
        return .init(id: "cardio-strength", title: "Cardio around your strength work", detail: detail, evidence: "The 43-study 2022 review found no clear pooled penalty for muscle size or maximal strength, but less explosive-strength gain, especially in the same session. A 59-study 2024 review found lower-body strength interference in its male subgroup and insufficient hypertrophy data. Outcomes and study selection differ: compatibility is not a promise of zero fatigue. A sequence review modestly favoured strength first for lower-limb strength.", sourceIDs: ["cardio", "cardio-subgroups", "cardio-order"])
    }
}
