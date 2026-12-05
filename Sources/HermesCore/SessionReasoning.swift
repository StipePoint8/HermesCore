import Foundation

/// Each claim keeps the actual programming decision beside its evidence and limits.
public struct TrainingReason: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let evidence: String
    public let sourceIDs: [String]
    public var referenceURLs: [String] = []
    public init(id: String, title: String, detail: String, evidence: String, sourceIDs: [String], referenceURLs: [String] = []) {
        self.id = id; self.title = title; self.detail = detail; self.evidence = evidence; self.sourceIDs = sourceIDs; self.referenceURLs = referenceURLs
    }
}

public struct ProgrammeCoverage: Sendable {
    public struct Row: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let direct: Int
        public let assisting: Int
    }
    public let label: String
    public let note: String
    public let rows: [Row]
    public let tricepsReason: TrainingReason

    public static func reviewedSessions(session: TrainingSession, state: AppState, calendar: Calendar = .current) -> [TrainingSession] {
        let plans = [state.travel?.plan, state.plan].compactMap { $0 }
        if let plan = plans.first(where: { $0.sessions.contains { $0.session.id == session.id } }),
           let slot = plan.sessions.first(where: { $0.session.id == session.id }),
           let interval = calendar.dateInterval(of: .weekOfYear, for: slot.date) {
            return plan.sessions.filter { $0.date >= interval.start && $0.date < interval.end && !$0.skipped && $0.pausedReason == nil }.map { SessionReasoning.resolve($0.session, state: state) }
        }
        return [SessionReasoning.resolve(session, state: state)]
    }

    /// Reviews a dated saved week, not a hypothetical ideal week. Saved results replace
    /// planned targets; skips and early-finish omissions never become completed volume.
    public static func review(session: TrainingSession, state: AppState, catalog: Catalog, calendar: Calendar = .current) -> ProgrammeCoverage {
        let plans = [state.travel?.plan, state.plan].compactMap { $0 }
        let plan = plans.first { $0.sessions.contains { $0.session.id == session.id } }
        var sessions = [SessionReasoning.resolve(session, state: state)]
        var label = "This session only"
        var note = "No dated programme week is available here. These counts cannot establish your weekly dose."
        if let plan, let slot = plan.sessions.first(where: { $0.session.id == session.id }),
           let interval = calendar.dateInterval(of: .weekOfYear, for: slot.date),
           let last = calendar.date(byAdding: .day, value: -1, to: interval.end) {
            label = interval.start.formatted(.dateTime.month().day()) + "–" + last.formatted(.dateTime.month().day())
            sessions = plan.sessions.filter { $0.date >= interval.start && $0.date < interval.end && !$0.skipped && $0.pausedReason == nil }
                .map { SessionReasoning.resolve($0.session, state: state) }
            note = "Saved work plus remaining scheduled work in this calendar week, not a completion total. Only dates already in your saved plan are included; a partial week can understate your usual dose. Warm-up sets are excluded."
        }
        let items = sessions.filter { $0.kind == .strength }.flatMap(\.exercises).filter(SessionReasoning.included)
        func count(_ matches: (Exercise) -> Bool) -> Int {
            items.reduce(0) { result, item in
                guard let exercise = catalog.exercise(item.exerciseID), matches(exercise) else { return result }
                return result + item.sets.filter { $0.actual != nil || (!item.omitted && !$0.skipped) }.count
            }
        }
        var rows = MuscleGroup.allCases.map { group in
            Row(id: group.rawValue, name: group.name, direct: count { $0.muscleInvolvement.direct.contains(group) }, assisting: count { $0.muscleInvolvement.assisting.contains(group) })
        }
        // These are movement-specific direct counts, not new anatomical growth scores.
        rows += [Row(id: "hipAbduction", name: "Hip abductors", direct: count { $0.pattern == "hipAbduction" }, assisting: 0),
                 Row(id: "hipAdduction", name: "Hip adductors", direct: count { $0.pattern == "hipAdduction" }, assisting: 0)]
        let triceps = rows.first { $0.id == MuscleGroup.triceps.rawValue }!
        let directExercises = Set(session.exercises.filter(SessionReasoning.included).compactMap { item in
            catalog.exercise(item.exerciseID).flatMap { $0.pattern == "elbowExtension" ? $0.id : nil }
        }).count
        let opening = directExercises == 1 ? "One direct triceps exercise today can be a useful allocation." : directExercises == 0 ? "There is no direct triceps exercise in this session." : "There are \(directExercises) direct triceps exercises in this session."
        let response = triceps.direct == 0
            ? "There are no direct triceps sets in the reviewed window. Pressing contributes, but if arm growth matters, prioritise an extension slot when rebuilding the plan or choose the arms emphasis."
            : "Exercise count alone cannot show whether it is enough. If comparable repetitions or loads are progressing and recovery is manageable, there is no automatic reason to add another exercise. If arm growth is a priority and progress stalls across several comparable exposures despite consistent training, review recovery and add a small amount of direct work within your time budget."
        let modest = triceps.direct > 0 && triceps.direct <= 4 ? " This is a modest direct allocation, not a claim to maximise arm growth. The arms emphasis can prioritise more direct exposures when your schedule allows." : ""
        let reason = TrainingReason(id: "triceps-dose", title: "Is one triceps exercise enough?", detail: opening + " In \(label.lowercased()): \(triceps.direct) direct triceps sets and \(triceps.assisting) assisting sets. " + response + modest + " An overhead extension and an arm-at-side extension offer different positions; you do not have to do both in the same workout.", evidence: "Weekly volume research shows diminishing returns, not one exercise count that suits everyone. Indirect sets matter, but a half-set credit is a research model, not an exact biological conversion. One cable trial favoured overhead extensions; it does not prove this exact programme is best.", sourceIDs: ["volume", "triceps"])
        return ProgrammeCoverage(label: label, note: note, rows: rows, tricepsReason: reason)
    }
}

public struct SessionExerciseExplanation: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let position: Int
    public let prescription: String
    public let reasons: [TrainingReason]
    public var text: String { "\(position). \(name) — \(prescription)\n" + reasons.map { $0.title + ": " + $0.detail }.joined(separator: "\n") }
}

public struct SessionExplanation: Sendable {
    public let title: String
    public let summary: String
    public let overview: [TrainingReason]
    public let steps: [SessionExerciseExplanation]
    public var sourceIDs: [String] {
        let specific = steps.flatMap(\.reasons).filter { $0.id == "choice" }.flatMap(\.sourceIDs)
        var seen = Set<String>()
        return (specific + (overview + steps.flatMap(\.reasons)).flatMap(\.sourceIDs)).filter { seen.insert($0).inserted }
    }
    public var text: String {
        ([title + "\n" + summary] + overview.map { $0.title + ": " + $0.detail + "\n" + $0.evidence } + steps.map(\.text)).joined(separator: "\n\n")
    }
}

public enum WorkoutRestPolicy {
    public static let transitionSeconds = 30
    public static let betweenRoundsSeconds = 120
    /// Rest in force after a set of this exercise, before any pairing adjustment.
    public static func seconds(for item: WorkoutExercise, setRole: SetRole? = nil, exercise: Exercise) -> Int {
        let planned = item.restSeconds ?? exercise.restSeconds
        switch setRole {
        case .top: return max(planned, RestPolicy.topSetSeconds)
        case .backoff: return RestPolicy.backoffSeconds
        default: return planned
        }
    }
    /// The rest label shown on the exercise card: the pair's timings when paired, otherwise the rest in force.
    public static func label(for item: WorkoutExercise, exercise: Exercise, session: TrainingSession) -> String {
        if let group = item.supersetGroup, members(group: group, session: session).count == 2 {
            return "\(transitionSeconds) s / \(minutes(betweenRoundsSeconds)) pair"
        }
        return minutes(seconds(for: item, exercise: exercise)) + " rest"
    }
    public static func minutes(_ seconds: Int) -> String {
        seconds % 60 == 0 ? "\(seconds / 60) min" : seconds < 60 ? "\(seconds) s" : "\(seconds / 60):\(String(format: "%02d", seconds % 60)) min"
    }
    public static func members(group: UUID, session: TrainingSession) -> [WorkoutExercise] {
        session.exercises.filter { $0.supersetGroup == group && !$0.omitted && $0.sets.contains { $0.actual != nil || !$0.skipped } }
    }
}

public enum SessionReasoning {
    /// A date label is part of the answer: a future workout is never called today's workout.
    public static func context(state: AppState, now: Date = Date(), calendar: Calendar = .current) -> (session: TrainingSession, label: String)? {
        if let active = state.active { return (active.session, "Current workout") }
        let start = calendar.startOfDay(for: now)
        let travel = state.travel.flatMap { trip in
            start >= calendar.startOfDay(for: trip.starts) && start <= calendar.startOfDay(for: trip.ends) ? trip.plan : nil
        }
        guard let next = (travel ?? state.plan)?.sessions.filter({ $0.date >= start && !$0.skipped && $0.pausedReason == nil && $0.completedRecordID == nil }).sorted(by: { $0.date < $1.date }).first else { return nil }
        return (next.session, calendar.isDate(next.date, inSameDayAs: now) ? "Today's plan" : "Next planned workout · " + next.date.formatted(.dateTime.weekday().month().day()))
    }

    public static func resolve(_ session: TrainingSession, state: AppState) -> TrainingSession {
        if let active = state.active, active.session.id == session.id { return active.session }
        if let saved = state.history.first(where: { $0.session.id == session.id }) {
            var result = saved.session
            // Finishing early retains original targets, but they were not performed.
            for i in result.exercises.indices {
                for j in result.exercises[i].sets.indices where result.exercises[i].sets[j].actual == nil { result.exercises[i].sets[j].skipped = true }
            }
            return result
        }
        return (state.travel?.plan.sessions ?? []).first { $0.session.id == session.id }?.session
            ?? state.plan?.sessions.first { $0.session.id == session.id }?.session ?? session
    }

    public static func included(_ item: WorkoutExercise) -> Bool {
        !item.completedSets.isEmpty || (!item.omitted && item.sets.contains { !$0.skipped })
    }

    public static func explain(_ original: TrainingSession, state: AppState, catalog: Catalog) -> SessionExplanation {
        let session = resolve(original, state: state)
        let items = session.exercises.filter(included)
        let named = items.compactMap { item in catalog.exercise(item.exerciseID).map { (item, $0) } }
        let goal = state.profile?.goal ?? .balanced
        let unit = state.profile?.unit ?? .kg
        guard session.kind == .strength else {
            var overview: [TrainingReason] = [.init(id: "activity", title: "How this fits", detail: "This is a \(session.minutes)-minute planning allowance. Record the minutes and how hard they felt — light, moderate or vigorous — so your weekly activity so far is counted. " + CardioProgramming.weeklyTarget, evidence: "Concurrent training research supports combining aerobic and resistance work; the exact placement depends on what performance you prioritise. The WHO minutes are a population guideline, not an individual prescription.", sourceIDs: ["cardio", "activity-who", "activity-intensity"])]
            if session.cardioFormat == .intervals { overview.append(CardioProgramming.intervalAdvice(preferences: session.cardioPreferences ?? CardioPreferences())) }
            return .init(title: session.title, summary: session.focus, overview: overview, steps: [])
        }
        let saved = named.reduce(0) { $0 + $1.0.completedSets.count }
        let remaining = named.reduce(0) { $0 + remainingSets($1.0).count }
        var summary = "\(named.count) exercises · \(saved) sets saved · \(remaining) sets remaining."
        if let first = named.first {
            summary += " \(first.1.name) leads this session. "
            let finalPatterns = named.dropFirst().map { $0.1.pattern }
            if finalPatterns.contains("elbowExtension") && named.contains(where: { presses.contains($0.1.pattern) }) {
                summary += "Presses share chest, shoulder and triceps work; the direct triceps slot finishes elbow-extension work after pressing."
            } else if finalPatterns.contains("kneeFlexion") && named.contains(where: { ["squat", "hinge"].contains($0.1.pattern) }) {
                summary += "The lower-body lifts cover hip and knee movement; the curl adds direct knee-flexion work for the hamstrings."
            } else { summary += "The sequence below shows what each movement adds and where muscles overlap." }
        } else { summary += "No unskipped work or saved sets remain to explain." }
        var overview: [TrainingReason] = []
        if let first = named.first {
            let earlyNames = named.map { $0.1.name }.joined(separator: " → ")
            overview.append(.init(id: "order", title: "Why this order", detail: "\(earlyNames). This order gives \(first.1.name) first access to your effort. If another lift becomes your strength priority, move that priority earlier when planning the session. Paired exercises alternate as a block instead of finishing one exercise first.", evidence: "In an 11-study review, strength gains favoured exercises trained earlier; there was no clear hypertrophy advantage from either compound-first or isolation-first order. The exact sequence here is a programming choice.", sourceIDs: ["exercise-order"]))
            overview.append(.init(id: "preparation", title: "Prepare for the first lift", detail: "Rehearse \(first.1.name) with easy practice sets, then approach your working load gradually. Prepare again when a later movement needs a different setup. Warm-up sets are separate from the \(saved + remaining) working sets shown here.", evidence: "Ramp sets at rising loads of the working weight improved bar speed and session reps in trained lifters; the exact percentages are a practical default.", sourceIDs: ["warmup-specific", "warmup-load"]))
        }
        let groups = Dictionary(grouping: named.filter { $0.0.supersetGroup != nil && !$0.0.omitted }, by: { $0.0.supersetGroup! })
        var seen: Set<UUID> = []
        for (item, _) in named {
            if let group = item.supersetGroup, seen.insert(group).inserted, let pair = groups[group], pair.count == 2 {
                overview.append(pairing(pair[0].1, pair[1].1, id: group.uuidString))
            }
        }
        if groups.isEmpty && !named.isEmpty {
            overview.append(.init(id: "straight", title: "Why straight sets today", detail: "No exercises are paired. Finish each exercise's working sets with its own recovery interval. This keeps the first lift's performance easier to compare and avoids station changes between sets. Pairing is optional if time is the constraint.", evidence: "Supersets generally save time but feel harder. Long-term comparisons are limited; they do not establish supersets as better for growth.", sourceIDs: ["supersets"]))
        }
        if !named.isEmpty {
            let allocation = named.map { "\($0.1.name): \($0.0.completedSets.count + remainingSets($0.0).count)" }.joined(separator: "; ")
            let coverage = MuscleGroup.allCases.compactMap { group -> String? in
                let direct = named.filter { $0.1.muscleInvolvement.direct.contains(group) }.reduce(0) { $0 + $1.0.completedSets.count + remainingSets($1.0).count }
                let assisting = named.filter { $0.1.muscleInvolvement.assisting.contains(group) }.reduce(0) { $0 + $1.0.completedSets.count + remainingSets($1.0).count }
                return direct + assisting > 0 ? "\(group.name): \(direct) direct, \(assisting) assisting" : nil
            }.joined(separator: "; ")
            overview.append(.init(id: "volume", title: "Where the work goes", detail: "Working sets — \(allocation). Muscle involvement across saved and remaining work — \(coverage). Direct and assisting sets stay separate; overlapping exercise sets are not independent doses for each muscle.", evidence: "Volume research supports a dose response with diminishing returns. One session cannot tell your best set count. These counts reflect the current plan, including reductions and skips. Per session, gains flatten beyond about 11 fractional sets per muscle (preprint), so Hermes caps a session at about 12.", sourceIDs: ["volume", "per-session-volume", "volume-trained-sets", "volume-trained-12-24"]))
            overview.append(ProgrammeCoverage.review(session: session, state: state, catalog: catalog).tricepsReason)
            overview.append(.init(id: "supporting-muscles", title: "Whole-body coverage, beyond the big lifts", detail: "Review the named-muscle coverage for shoulders and scapular control, inner/outer hips, hip flexors, spinal extensors, obliques, calves, shins, feet and forearms. Direct work, assisting work and stabilisation are different roles. An area with no isolation work is not automatically unused or weak. The planner rotates supporting work within time and equipment limits; selected priorities get first access to the accessory slot. It does not try to isolate every muscle in one week.", evidence: "Anatomy describes movement roles. General training evidence supports progressive loading; posture and clinical studies do not prove that every healthy person needs each accessory or that this exact combination fixes posture.", sourceIDs: ["acsm", "volume", "posture-strength-stretch", "lumbar-strength"]))
            overview.append(WarmupGuidance.cardioFinish(session: session))
        }
        if let active = state.active, active.session.id == session.id, active.readiness != .normal {
            overview.insert(.init(id: "readiness", title: active.readiness.shouldPause ? "This workout is paused" : "Your lighter session", detail: active.readiness.shouldPause ? "Do not start the listed working sets while the session is paused. Review the symptom guidance first; the explanation below describes the saved plan." : "Targets below include your lighter-session changes. Completed sets remain saved, and skipped sets are not counted as remaining work.", evidence: "This is your recorded readiness choice, not a diagnosis from watch data.", sourceIDs: []), at: 0)
        }
        if let week = weekReason(session, state: state) { overview.append(week) }
        let steps = named.enumerated().map { offset, pair in
            let (item, exercise) = pair
            let earlier = named.prefix(offset).map { $0.1 }
            let later = named.dropFirst(offset + 1).map { $0.1 }
            var movement = role(exercise, earlier: earlier, later: later, first: offset == 0)
            movement.referenceURLs = Array(Set(catalog.targets(for: exercise).flatMap(\.sourceURLs))).sorted()
            var reasons = [movement]
            let specific = catalog.rationale(for: exercise, goal: goal)
            if !specific.specificSourceIDs.isEmpty {
                reasons.append(.init(id: "choice", title: "Why this variation", detail: specific.comparison, evidence: "These studies inform the variation's role and alternatives. Their findings do not validate the whole session or make this exercise a universal winner.", sourceIDs: specific.specificSourceIDs))
            }
            reasons.append(dose(item, exercise: exercise, goal: goal, unit: unit))
            let partner = item.supersetGroup.flatMap { group -> Exercise? in
                let members = WorkoutRestPolicy.members(group: group, session: session)
                guard members.count == 2 else { return nil }
                return members.first { $0.id != item.id }.flatMap { catalog.exercise($0.exerciseID) }
            }
            reasons.append(.init(id: "rest", title: "Recovery before repeating", detail: partner.map { "Alternate with \($0.name). The timer offers \(WorkoutRestPolicy.transitionSeconds)s when switching to the partner to catch up, then \(WorkoutRestPolicy.betweenRoundsSeconds)s before another round. If only one movement remains, the round recovery still applies; after both finish, the timer returns to \(exercise.restSeconds)s. Extend any interval when needed." } ?? "The timer starts at \(exercise.restSeconds)s after a saved set of \(exercise.name). Recover before repeating so breathing or grip does not end the next set prematurely. Extend it if the next target is not manageable.", evidence: "Rests of 3 minutes or more gave more strength than 1 minute in trained men, and over 2 minutes is needed to maximise strength; for growth, rest length mattered little.", sourceIDs: partner == nil ? ["rest", "rest-strength-review", "rest-trained-trial"] : ["rest", "supersets"]))
            reasons.append(.init(id: "target", title: "Why this load today", detail: "Setup: \(item.stationName ?? item.setup). " + item.reason, evidence: "This is the saved target decision using the app's progression rules. A paper does not prescribe an individual weight; record actual load, repetitions and effort so the next comparison uses the same exercise and setup.", sourceIDs: item.sourceIDs.filter { ["progression", "progression-new", "acsm", "deload", "machines-free-weights"].contains($0) }))
            return SessionExerciseExplanation(id: item.id, name: exercise.name, position: offset + 1, prescription: prescription(item, exercise: exercise, unit: unit), reasons: reasons)
        }
        return .init(title: session.title, summary: summary, overview: overview, steps: steps)
    }

    public static func pairing(_ a: Exercise, _ b: Exercise, id: String = "pair") -> TrainingReason {
        let patterns = Set([a.pattern, b.pattern])
        let relationship: String
        if patterns == Set(["horizontalPress", "row"]) { relationship = "The press trains pushing and the row trains pulling. Their main actions differ, although shoulder control and general fatigue still overlap." }
        else if patterns == Set(["elbowFlexion", "elbowExtension"]) { relationship = "One bends the elbow for biceps work; the other straightens it for triceps work. They alternate opposing actions at the same joint." }
        else if patterns == Set(["kneeFlexion", "kneeExtension"]) { relationship = "The curl trains hamstrings bending the knee; the extension trains quads straightening it. They alternate opposing knee actions." }
        else if patterns.contains("calf") && !patterns.isDisjoint(with: ["hipAbduction", "hipAdduction"]) { relationship = "One movement trains the hip and the other trains ankle plantar flexion. Their main actions differ; standing balance and general fatigue can still overlap. This particular pairing is an application of the time-saving principle, not a directly tested combination." }
        else { relationship = "Review their shared muscles and setup before alternating; this combination is not one of the app's suggested pairs." }
        return .init(id: id, title: "\(a.name) + \(b.name)", detail: relationship + " Pair them to reduce idle time, with \(WorkoutRestPolicy.transitionSeconds)s to change exercises and \(WorkoutRestPolicy.betweenRoundsSeconds)s between rounds. Extend recovery or unpair if repetitions or control deteriorate.", evidence: "The superset review found shorter sessions and greater perceived effort. Only a few studies measured long-term strength or growth; same-muscle pairings can reduce completed work.", sourceIDs: ["supersets", "rest"])
    }

    private static let presses: Set<String> = ["horizontalPress", "inclinePress", "verticalPress"]
    private static func remainingSets(_ item: WorkoutExercise) -> [WorkoutSet] { item.omitted ? [] : item.sets.filter { $0.actual == nil && !$0.skipped } }
    private static func role(_ exercise: Exercise, earlier: [Exercise], later: [Exercise], first: Bool) -> TrainingReason {
        let pattern = ["incline-barbell", "incline-machine"].contains(exercise.id) ? "inclinePress" : exercise.pattern
        let priorPress = earlier.last { presses.contains($0.pattern) }
        let priorPull = earlier.last { ["row", "verticalPull"].contains($0.pattern) }
        var detail: String
        switch pattern {
        case "horizontalPress": detail = "Trains horizontal pushing: chest produces the pressing action with triceps and front delts contributing."
        case "inclinePress": detail = "Adds an inclined pressing angle with an upper-chest emphasis; chest, triceps and front delts still share the work."
        case "verticalPress": detail = "Adds overhead pressing for the shoulders and triceps, a different direction from chest-level pressing."
        case "row": detail = "Pulls the upper arm back and moves the shoulder blades, training back musculature with elbow-flexor assistance."
        case "verticalPull": detail = "Adds pulling from overhead, training the lats with elbow-flexor assistance."
        case "lateralRaise": detail = "Adds direct side-delt work by lifting the arm out to the side, a movement that pressing does not duplicate."
        case "rearDelt": detail = "Adds direct rear-shoulder work through moving the upper arm back or out, rather than another press."
        case "elbowFlexion": detail = "Adds direct elbow-flexion work for the biceps and other elbow flexors."
        case "elbowExtension": detail = "Adds direct elbow-extension work for the triceps without making the chest perform another press."
        case "squat": detail = "Trains knee and hip extension together, allocating work to the quads and glutes."
        case "hinge": detail = "Trains hip extension with a hinge, involving the glutes and hamstrings rather than repeating a knee-dominant squat."
        case "hipExtension": detail = "Adds hip-extension work for the glutes; this slot changes the movement demand compared with knee-extension work."
        case "hipAbduction": detail = "Adds direct outer-hip work by moving the leg away from the midline, including gluteus medius/minimus involvement. This differs from the hip-extension emphasis of squats and hinges."
        case "hipAdduction": detail = "Adds inner-thigh work by bringing the leg toward the midline. Adductors can assist compound lifts, but this adds their direct adduction action."
        case "kneeFlexion": detail = "Trains the hamstrings through bending the knee. A hinge trains their hip-extension role; it does not duplicate the curl's action."
        case "kneeExtension": detail = "Adds direct quad work by straightening the knee, with less demand for hip extension than a squat."
        case "dip": detail = "Adds compound pressing and elbow-extension work for chest and triceps. The apparatus changes stability and load meaning; use this variation’s own history and a comfortable shoulder range."
        case "calf": detail = "Adds ankle plantar-flexion work for the calves, which the larger hip and knee lifts do not train through the same action."
        case "trunk": detail = "Adds controlled trunk work; the goal is to maintain the prescribed position or movement rather than accumulate uncontrolled repetitions."
        default: detail = "\(exercise.name) adds \(exercise.muscles.joined(separator: ", ").lowercased()) work through its own movement. Follow this exercise's technique and comfortable range."
        }
        if exercise.id.contains("close-grip") { detail += " The close-grip choice places particular emphasis on elbow extension while retaining chest work." }
        if first { detail += " It is first in this session, so its performance has priority over the later movements." }
        else if let priorPress, presses.contains(pattern) || ["elbowExtension", "lateralRaise"].contains(pattern) {
            detail += pattern == "lateralRaise" ? " After \(priorPress.name), this changes the emphasis to shoulder abduction." : " \(priorPress.name) comes earlier and already involves the triceps/front shoulders; choose today's load for the effort left after that work."
        } else if let priorPull, pattern == "elbowFlexion" || ["row", "verticalPull"].contains(pattern) {
            detail += " \(priorPull.name) comes earlier and already involves the elbow flexors. " + (pattern == "elbowFlexion" ? "The curl gives them direct work after the back-focused work." : "This changes the pulling direction while some of the same muscles work again.")
        } else if let previous = earlier.last { detail += " It follows \(previous.name), adding this movement's action to the work already done." }
        if let later = later.first { detail += " Next: \(later.name)." }
        let incline = pattern == "inclinePress"
        return .init(id: "role", title: first ? "Why it leads" : "What it adds to this session", detail: detail, evidence: incline ? "A small eight-week trial found a regional chest-thickness difference with incline training. It does not prove that combining angles is always superior or that every variation behaves identically. Movement roles here also use anatomy, not measured muscle activation." : "The movement role is an anatomical interpretation. Order research informs priority, not a guaranteed growth advantage for this sequence.", sourceIDs: incline ? ["bench-angle", "exercise-order"] : ["exercise-order"])
    }

    private static func prescription(_ item: WorkoutExercise, exercise: Exercise, unit: WeightUnit) -> String {
        let remaining = remainingSets(item)
        guard !remaining.isEmpty else { return "\(item.completedSets.count) working sets saved · no work remaining" }
        let targets = remaining.map { targetDescription($0.target, exercise: exercise, unit: unit) }
        if Set(targets).count == 1 { return "\(remaining.count) sets remaining × " + targets[0] }
        return remaining.enumerated().map { "Remaining set \($0.offset + 1): " + targets[$0.offset] }.joined(separator: "; ")
    }

    private static func targetDescription(_ target: SetTarget, exercise: Exercise, unit: WeightUnit) -> String {
        let load: String
        if exercise.loadKind == .bodyweight { load = exercise.unweightedLabel.lowercased() }
        else if let kg = target.loadKg {
            let suffix = switch exercise.loadKind { case .perHand: " per hand"; case .assistance: " assistance"; case .stack: " on this stack"; default: " total" }
            load = unit.formatted(kg) + " " + unit.rawValue + suffix
        } else { load = "load to establish" }
        return "\(target.reps) reps · \(load)" + (exercise.isControlPractice ? " · easy control practice" : " · \(target.repsInReserve) good reps left")
    }

    private static func dose(_ item: WorkoutExercise, exercise: Exercise, goal: TrainingGoal, unit: WeightUnit) -> TrainingReason {
        let remaining = remainingSets(item)
        let skips = item.sets.filter { $0.skipped && $0.actual == nil }.count
        var detail = prescription(item, exercise: exercise, unit: unit) + ". \(item.completedSets.count) sets already saved; \(skips) skipped. "
        if let allocation = item.programmingReason { detail += allocation + " " }
        if exercise.isControlPractice { return .init(id: "dose", title: "Why this practice amount", detail: detail + "Keep these repetitions easy and precise. Stop when control changes; a failure-based effort target does not apply to this practice.", evidence: "The count is an adjustable practice default, not a validated treatment dose.", sourceIDs: []) }
        if remaining.isEmpty { detail += "There is no additional set prescribed here. Saved performance is not a reason to repeat completed work." }
        else {
            let reps = remaining.map { $0.target.reps }
            let minRep = reps.min() ?? 0, maxRep = reps.max() ?? 0
            detail += goal == .strength && maxRep <= 6 ? "These lower-repetition targets prioritise practising relatively heavy work for strength in this lift. " : minRep >= 10 ? "These higher-repetition targets accumulate work with a manageable load for this movement. They are not a special fibre-type prescription. " : "These moderate-repetition targets balance repeated practice with a manageable working load. "
            detail += "The remaining set count is today's allocation within the full session. Leaving the listed good reps in reserve sets an effort limit; adjust the weight to achieve it with controlled technique."
        }
        return .init(id: "dose", title: "Why these sets and reps", detail: detail, evidence: "Research supports heavier practice for maximal strength and muscle growth across a range of loads. Estimated proximity-to-failure research suggests effort matters for growth, but cannot single out this exact rep count or reserve as best.", sourceIDs: ["acsm", "load-range", "effort-proximity", "failure-trained-strength", "volume"])
    }

    private static func weekReason(_ session: TrainingSession, state: AppState) -> TrainingReason? {
        let plans = [state.travel?.plan, state.plan].compactMap { $0 }
        guard let plan = plans.first(where: { $0.sessions.contains { $0.session.id == session.id } }), let slot = plan.sessions.first(where: { $0.session.id == session.id }) else { return nil }
        let next = plan.sessions.filter { $0.date > slot.date && !$0.skipped && $0.pausedReason == nil && $0.completedRecordID == nil }.min { $0.date < $1.date }
        let following = next.map { " Next on this plan: \($0.session.title) on \($0.date.formatted(.dateTime.weekday().month().day()))." } ?? " There is no later unfinished session in this saved plan."
        return .init(id: "week", title: "Its place in your programme", detail: "Scheduled for \(slot.date.formatted(.dateTime.weekday().month().day())). " + plan.explanation + following, evidence: "Split research supports choosing a schedule that fits the work you can repeat. A scheduled day is not evidence that you completed it or recovered from it.", sourceIDs: ["splits"])
    }
}
