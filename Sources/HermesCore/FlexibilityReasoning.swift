import Foundation

public struct FlexibilityDoseDraft: Codable, Equatable, Sendable {
    public var seconds: Int
    public var count: Int
    public init(seconds: Int = 30, count: Int) { self.seconds = seconds; self.count = count }
}

public enum FlexibilityReasoning {
    /// Expert consensus range for a single static hold (Warneke 2025: 30–120 s).
    public static let holdRange = 5...120
    public static func sequence(_ routine: FlexibilityRoutine, catalog: Catalog, optionIDs: [String]? = nil) -> [TrainingReason] {
        let options = (optionIDs ?? routine.optionIDs).compactMap { catalog.stretch($0) }
        return options.enumerated().map { index, option in
            let before = index > 0 ? options[index - 1] : nil
            let introduction: String
            if let before {
                introduction = "After \(before.name), " + (before.kind == .mobility && option.kind == .stretch ? "move from active range exploration to a comfortable sustained position. " : "shift to \(option.focus.lowercased()). ")
            } else { introduction = option.kind == .mobility ? "Start by exploring a comfortable active range. " : "Start with a supported, comfortable hold. " }
            let next = index + 1 < options.count ? " Next: \(options[index + 1].name)." : routine.intent == .warmUp ? " Follow with easy practice sets of the lift you will train." : " Finish here; more range is not required to complete the routine."
            return .init(id: option.id, title: "\(index + 1). \(option.name)", detail: introduction + (option.purpose ?? "This movement practises \(option.focus.lowercased()).") + next, evidence: (option.evidenceNote ?? "The position follows an instruction reference; a trial establishing this exact variation as best has not been reviewed.") + " Its place in this sequence is an app programming choice.", sourceIDs: option.specificSourceIDs ?? [])
        }
    }

    /// `count` is total holds/repetitions across sides, matching the logging controls.
    public static func dose(_ option: StretchOption, seconds: Int = 30, count: Int? = nil, daysPerWeek: Int? = nil, routine: FlexibilityRoutine? = nil, tier: FlexibilityTier = .maintain) -> TrainingReason {
        let total = max(1, count ?? option.startingCount)
        if option.kind == .contractRelax {
            return .init(id: "dose-" + option.id, title: "Why these contract–relax cycles", detail: "\(total) cycles in total across both sides. Each cycle: 6 seconds of gentle pressure against your hands or a strap without moving the leg, about 5 seconds to release, then 10 seconds at a comfortable stretch. Start with two cycles per side. Breathe normally; pushing harder is not the goal. The cycle timer is not a static-hold dose and is logged separately.", evidence: "The 2026 hamstring review found a small PNF advantage in one range test in people with confirmed hamstring shortening, with variable certainty. It does not validate this exact contraction intensity, sequence or timer as best. Static stretching remains a reasonable, simpler choice.", sourceIDs: ["hamstring-dose-2026", "stretch-methods"])
        }
        guard option.kind == .stretch else {
            let amount = option.sides == 2 ? "\(total) repetitions in total across both sides" : "\(total) repetitions with both sides moving together"
            let intent = routine?.intent == .warmUp ? "Use these to explore the range needed for the workout, then rehearse the actual lift with easy sets." : routine?.intent == .movementBreak ? "Use them as a short change of position during your day." : "Use them to practise moving through a comfortable range before or alongside the holds."
            return .init(id: "dose-" + option.id, title: "Why these repetitions", detail: "\(option.name): \(amount). \(intent) Six per side is the starting suggestion; fewer are fine when control or comfort changes. There is no timed static hold in this movement.", evidence: "Static-stretch duration studies do not establish a dose for active mobility. This count is an adjustable app choice." + (routine?.intent == .warmUp ? " Warm-up research supports active preparation, not this exact six-repetition sequence." : ""), sourceIDs: routine?.intent == .warmUp ? ["stretch-warmup"] : routine?.intent == .movementBreak ? ["movement-breaks"] : [])
        }
        let hold = max(holdRange.lowerBound, min(holdRange.upperBound, seconds))
        let totalSeconds = hold * total
        var detail = "\(option.name): \(total) holds × \(hold)s = \(totalSeconds)s of total holding time" + (option.sides == 2 ? " across both sides. " : " with both sides together. ")
        if total % option.sides == 0 {
            let perSide = total / option.sides
            detail += option.sides == 2 ? "If shared equally, that is \(perSide) holds and \(perSide * hold)s per side. " : "That gives each side \(totalSeconds)s in this position. "
            if let days = daysPerWeek, (1...7).contains(days) {
                let weekly = perSide * hold * days
                detail += "Repeating this dose on your \(days) selected days would give \(weekly)s per side per week (about \(Int((Double(weekly) / 60).rounded())) min) for this movement. "
                detail += weekly >= 300 ? "That reaches the 5–10 minutes a week linked with clearer range gains. " : "Below about 5 minutes a week this mainly maintains range; the range-priority dose is about 10. "
            }
        } else { detail += "The count does not show how much each side received, so no per-side dose is inferred. " }
        detail += "The sustained position serves a flexibility goal by accumulating comfortable time near your current endpoint. Release between holds; stop earlier if comfort changes. "
        let suggested = tier.holdSeconds
        if hold < 30 { detail += "This is shorter than the 30s minimum in expert recommendations; it can be a more manageable practice dose, but equal long-term gains cannot be assumed." }
        else if hold > suggested { detail += "This is longer than the \(suggested)s starting suggestion and within the 30–120s expert range. It adds holding time, which counts toward your weekly total, but does not guarantee a larger range improvement." + (hold > 60 ? " Keep holds over about 60s away from heavy or explosive lifting." : "") }
        else if hold < suggested { detail += "This is shorter than the \(suggested)s range-priority hold. Four 30s holds per side give the same weekly time as two of 60s." }
        else { detail += tier == .maintain ? "Two 30s holds per side is a manageable maintenance allocation, not a minimum you must force yourself to finish." : "Two 60s holds per side on five days gives about 10 minutes per side a week, the range-priority dose." }
        let hamstring = option.id.contains("hamstring")
        let evidence = hamstring ? "A hamstring trial found 30s and 60s holds more effective than 15s or no stretching, without a clear 30s–60s difference. Its five-day schedule and stretching protocol differ from this routine. Broader evidence supports repeated static stretching for flexibility." : "A 189-study review supports static stretching for flexibility, with diminishing benefit from additional time. It does not establish 30s, two holds or this position as an individual optimum."
        let scope = hamstring ? " A 2026 hamstring-specific review found different dose curves in people with confirmed range restriction, and about 70 minutes of total practice before a change typically exceeded measurement error; a stiff feeling is not the same eligibility criterion. Static stretching and PNF both helped, with a small PNF advantage in one test and variable certainty." : " The broader review's gains kept rising up to about 10 weekly minutes (the abstract reports weekly time; applying it per muscle is an inference). It is not a minimum dose or a limit for every person."
        return .init(id: "dose-" + option.id, title: "Why this hold and amount", detail: detail, evidence: evidence + scope + " Expert consensus recommends 2–3 holds of 30–120 seconds daily for chronic range gains. Weekly figures above are planned practice for this movement, not logged completion or a combined dose for overlapping muscles.", sourceIDs: hamstring ? ["hamstring-dose-2026", "hamstring-hold-duration", "stretch-dose", "stretch-consensus"] : ["stretch-dose", "stretch-consensus", "stretch-weekly-volume"])
    }

    public static func timing(_ routine: FlexibilityRoutine) -> TrainingReason {
        let detail = routine.intent == .warmUp ? "Use \(routine.name) before the relevant lifting session. Finish with gradually heavier practice sets of your first exercise; the mobility sequence alone is not preparation for your working load." : routine.intent == .movementBreak ? "Use \(routine.name) when a change of position would help: 1–5 minutes every 30–60 minutes of sitting. These movements do not need to reach fatigue or a deeper end position." : "Use \(routine.name) when building comfortable range is the goal, for example after training or at another time of day. If heavy or explosive work follows immediately, prioritise an active warm-up and lift-specific practice instead of static holds longer than about 60 seconds per muscle."
        return .init(id: "timing", title: "Why use it at this time", detail: detail, evidence: routine.intent == .movementBreak ? "Prompted breaks, typically 1–10 minutes every 30–60 minutes, cut sitting slightly and short breaks improved energy a little; pain outcomes did not clearly improve. This sequence is not a proven treatment or posture correction." : "Warm-up reviews distinguish immediate performance from long-term flexibility. Static holds of 60 seconds or less per muscle within a full warm-up trivially reduced strength; longer holds cost about 4–7%.", sourceIDs: routine.intent == .movementBreak ? ["movement-breaks", "sitting-break-prompts", "micro-breaks"] : ["stretch-warmup", "static-stretch-acute-strength"])
    }
}
