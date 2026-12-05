import Foundation

public struct ProgressionDecision: Equatable, Sendable {
    public var target: SetTarget
    public let reason: String
    public let sources: [String]
    public let increased: Bool
    /// Back-off target when the scheme is top set + back-offs.
    public var backoff: SetTarget? = nil
    /// One sentence naming the rule, shown under the target on the set card.
    public var rule: String = ""
    public var regressed = false
    public var scheme: ProgressionScheme = .double
}

/// Working sets for one slot and the plain-language reason shown with it.
public struct SetAllocation: Equatable, Sendable {
    public let sets: Int
    public let reason: String
}

/// How much weekly work the planner gives, based on stated experience and logged history.
public enum TrainingDose: String, Sendable {
    /// First two weeks of logged training for someone new: two sets per slot.
    case starting
    /// Returning, or new after two weeks: three sets per slot.
    case building
    /// Regular lifters, or anyone after about six weeks or 12 logged sessions: two four-set main lifts.
    case full
}

public struct PlanningEngine: Sendable {
    public let catalog: Catalog
    public init(catalog: Catalog) { self.catalog = catalog }

    public func validate(_ profile: UserProfile) throws {
        let days = Set(profile.weekdays)
        guard !days.isEmpty, days.allSatisfy({ (1...7).contains($0) }), (1...days.count).contains(profile.strengthDays) else {
            throw CoachError.invalid("Choose your training days and at least one strength day.")
        }
        guard (profile.bodyweightWeekdays ?? []).isSubset(of: MixedTraining.strengthWeekdays(for: profile)) else {
            throw CoachError.invalid("Choose bodyweight sessions from your strength days.")
        }
        if !(profile.bodyweightWeekdays ?? []).isEmpty,
           catalog.available(to: MixedTraining.bodyweightProfile(profile)).isEmpty {
            throw CoachError.invalid("Your exclusions leave no floor exercises for the bodyweight session. Review them before saving.")
        }
        guard (20...120).contains(profile.sessionMinutes) else { throw CoachError.invalid("Choose a session length between 20 and 120 minutes.") }
        guard profile.knownLoads.values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1000 }) else { throw CoachError.invalid("Check your starting weights.") }
        guard !catalog.available(to: profile).isEmpty else { throw CoachError.invalid("Your equipment and exclusions leave no available exercises. Add equipment or review the exclusions before saving a plan.") }
        guard profile.adultConfirmed else { throw CoachError.invalid("This version is designed for adults aged 18 and over.") }
        if let cardio = profile.cardioPreferences {
            guard !cardio.available.isEmpty, cardio.available.contains(cardio.preferred), CardioPreferences.blockRange.contains(cardio.minutes), CardioPreferences.cardioDayRange.contains(cardio.cardioDayMinutes), profile.sessionMinutes - cardio.reservedMinutes >= 20 else {
                throw CoachError.invalid("Choose an available cardio option, 5–60 minutes around lifting and 20–90 minutes for a cardio day. Leave at least 20 minutes for lifting, or put cardio outside the session allowance.")
            }
        }
        let sports = profile.sportDays ?? []
        guard Set(sports.map(\.weekday)).count == sports.count, sports.allSatisfy({ (1...7).contains($0.weekday) && (20...240).contains($0.minutes) }) else {
            throw CoachError.invalid("Choose one sport per weekday and 20–240 minutes.")
        }
        let stations = profile.gymStations ?? []
        guard Set(stations.map(\.id)).count == stations.count, stations.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.exerciseIDs.isEmpty && $0.exerciseIDs.allSatisfy { catalog.exercise($0) != nil } }) else {
            throw CoachError.invalid("Give each gym station a name and at least one matching movement from the library.")
        }
    }

    public func recommendedSplit(for profile: UserProfile) -> TrainingSplit {
        if profile.split != .recommended { return profile.split }
        if profile.strengthDays - (profile.bodyweightWeekdays ?? []).count <= 3 { return .fullBody }
        if profile.strengthDays <= 4 { return .upperLower }
        return profile.experience == .regular ? .pushPullLegs : .upperLower
    }
    public func splitReason(for profile: UserProfile) -> String {
        let chosen = recommendedSplit(for: profile)
        if let home = profile.bodyweightWeekdays, !home.isEmpty {
            return "\(profile.strengthDays - home.count) sessions with your usual equipment and \(home.count) full-body bodyweight sessions. Your \(chosen.rawValue.lowercased()) gym rotation continues independently. Floor work covers legs, pushing and trunk; use gym sessions for loaded pulling. Bodyweight days count within your strength days, not on top."
        }
        if profile.split != .recommended {
            return "Your preferred \(chosen.rawValue.lowercased()) split, spread over \(profile.strengthDays) strength days. The sequence continues across weeks. We can revisit it when your availability or goals change."
        }
        switch chosen {
        case .fullBody: return "Full body gives each major area regular practice across \(profile.strengthDays) strength days. It also leaves room for cardio and ordinary life. You can choose another split."
        case .upperLower: return "Upper / lower distributes your lifting over \(profile.strengthDays) days without fitting every muscle into each session. Volume and consistency matter more than the split's name."
        default: return "Push / pull / legs distributes your lifting across the days you have. We keep the sequence rolling instead of forcing a weekly reset."
        }
    }

    public func makePlan(profile: UserProfile, history: [WorkoutRecord], from date: Date = Date(), calendar: Calendar = .current, rotation: Int = 0, generation: Int = 1, maintenance: Bool = false, setup: String = "Usual setup", exerciseChoices: [String: String] = [:], additionalEquipmentIDs: Set<String> = [], varietyAnchor: Date? = nil, deloadUntil: Date? = nil, pain: [PainReport] = []) throws -> TrainingPlan {
        let profile = GymInventory.adding(additionalEquipmentIDs, to: profile, catalog: catalog)
        try validate(profile)
        let start = calendar.startOfDay(for: date)
        let anchor = varietyAnchor ?? start
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.filter { profile.weekdays.contains(Self.isoWeekday($0, calendar: calendar)) }
        let strengthWeekdays = MixedTraining.strengthWeekdays(for: profile)
        let split = recommendedSplit(for: profile)
        var next = rotation
        var earlier: [TrainingSession] = []
        let scheduled = dates.map { day -> ScheduledSession in
            let weekday = Self.isoWeekday(day, calendar: calendar)
            if strengthWeekdays.contains(weekday) {
                let bodyweight = (profile.bodyweightWeekdays ?? []).contains(weekday)
                let template = session(profile: profile, history: history, split: split, rotation: next, maintenance: maintenance, setup: setup, priorSessions: earlier, exerciseChoices: exerciseChoices, varietyBlock: ExerciseVariation.block(on: day, since: anchor, calendar: calendar), bodyweight: bodyweight, on: day, deload: deloadUntil.map { day < $0 } ?? false, pain: pain)
                earlier.append(template)
                if !bodyweight { next += 1 }
                return ScheduledSession(date: day, session: template)
            }
            let cardio = profile.cardioPreferences ?? CardioPreferences()
            var session = TrainingSession(title: cardio.mode.activity.prefix(1).uppercased() + cardio.mode.activity.dropFirst(), kind: .cardio, minutes: cardio.cardioDayMinutes, focus: "")
            session.cardioPreferences = cardio
            session.focus = CardioProgramming.advice(preferences: cardio, session: session).detail
            return ScheduledSession(date: day, session: session)
        }
        var sessions = scheduled
        SportScheduling.protectLegs(&sessions, profile: profile, catalog: catalog, calendar: calendar)
        spaceBodyweightDays(&sessions, profile: profile, history: history, calendar: calendar)
        planCardioWeek(&sessions, profile: profile, history: history, maintenance: maintenance, calendar: calendar, start: start)
        sessions += SportScheduling.sportSessions(profile: profile, dates: (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }, calendar: calendar)
        sessions.sort { $0.date < $1.date }
        var plan = TrainingPlan(split: split, explanation: splitReason(for: profile), sessions: sessions, generation: generation, nextRotation: next)
        plan.exerciseChoices = exerciseChoices; plan.additionalEquipmentIDs = additionalEquipmentIDs; plan.varietyAnchor = anchor
        plan.generatedThrough = calendar.date(byAdding: .day, value: 7, to: start)
        return plan
    }

    /// 10 min build-up, 4 × (4 min vigorous + 3 min easy) without the last recovery, 5 min cool-down, rounded.
    public static let intervalSessionMinutes = 40

    /// One interval (VO2max) session per planned week for regular lifters with at least two
    /// separate cardio days. It goes on the cardio day furthest from leg-priority lifting,
    /// counting across the week boundary; separate days are always at least 24 hours apart.
    /// Eligibility follows training age (the full dose), not the onboarding label.
    /// A Hard day needs 48 h after priority leg lifting (no leg session that day or the day before) and is
    /// never the day before a sport day; the day before legs is allowed but avoided when possible.
    public func intervalDayIndex(_ sessions: [ScheduledSession], profile: UserProfile, maintenance: Bool, calendar: Calendar = .current, dose: TrainingDose? = nil, excluding: Set<Int> = []) -> Int? {
        let cardio = profile.cardioPreferences ?? CardioPreferences()
        // Never on or the day before a sport day: those days are already hard for the legs and hips.
        let candidates = sessions.indices.filter { sessions[$0].session.kind == .cardio && !excluding.contains($0) && !SportScheduling.isDayBeforeSport(sessions[$0].date, profile: profile, calendar: calendar) && !SportScheduling.isSportDay(sessions[$0].date, profile: profile, calendar: calendar) }
        let full = (dose ?? (profile.experience == .regular ? .full : .starting)) == .full
        guard full, !maintenance, cardio.weeklyIntervals ?? true, sessions.filter({ $0.session.kind == .cardio }).count >= 2 else { return nil }
        let legDays = sessions.filter { slot in
            slot.session.kind == .strength && slot.session.exercises.prefix(2).contains { item in
                catalog.exercise(item.exerciseID).map { !$0.muscleInvolvement.direct.isDisjoint(with: [.quads, .hamstrings, .glutes]) } ?? false
            }
        }.map { Self.isoWeekday($0.date, calendar: calendar) }
        func distance(_ a: Int, _ b: Int) -> Int { let d = abs(a - b) % 7; return min(d, 7 - d) }
        func score(_ index: Int) -> (Int, Int, Int, Int) {
            let day = Self.isoWeekday(sessions[index].date, calendar: calendar)
            let nearest = legDays.map { distance(day, $0) }.min() ?? 7
            // Never the day before a sport day (a hard lateral-loading day), if another day exists.
            let beforeSport = SportScheduling.isDayBeforeSport(sessions[index].date, profile: profile, calendar: calendar) ? 0 : 1
            // Prefer not to sit on the day before leg lifting, so the lift is not done on tired legs.
            let dayBeforeLegs = legDays.contains(day % 7 + 1) ? 0 : 1
            return (beforeSport, nearest, dayBeforeLegs, -index)
        }
        // At least 48 h after leg lifting: no leg-priority session that day or the day before.
        let rested = candidates.filter { index in
            let day = Self.isoWeekday(sessions[index].date, calendar: calendar)
            let dayBefore = (day + 5) % 7 + 1
            return !legDays.contains(day) && !legDays.contains(dayBefore)
        }
        // When no day is 48 h clear (full body on alternate days), use the best-spaced day, as the
        // research's 3-day template does (Hard on the day after a full-body session).
        return (rested.isEmpty ? candidates : rested).max { score($0) < score($1) }
    }

    /// Days since the first logged strength session and the number of logged strength sessions.
    public static func trainingAge(history: [WorkoutRecord], on date: Date) -> (days: Int, sessions: Int) {
        let strength = history.filter { $0.session.kind == .strength && !$0.session.exercises.flatMap(\.completedSets).isEmpty }
        guard let first = strength.map(\.endedAt).min() else { return (0, 0) }
        return (max(0, Int(date.timeIntervalSince(first) / 86400)), strength.count)
    }

    public static func dose(for profile: UserProfile, history: [WorkoutRecord], on date: Date) -> TrainingDose {
        let age = trainingAge(history: history, on: date)
        let established = age.days >= 42 || age.sessions >= 12
        switch profile.experience {
        case .regular: return .full
        case .returning: return established ? .full : .building
        case .new: return established ? .full : age.days >= 14 ? .building : .starting
        }
    }

    /// Working sets for the slot at `slot` (0-based). Four-set main lifts and three-set accessories
    /// give a regular lifter's major muscles about 10–12 direct sets a week on a three-day full-body plan.
    public static func setAllocation(slot: Int, dose: TrainingDose, liftingMinutes: Int, maintenance: Bool) -> SetAllocation {
        if maintenance { return .init(sets: 2, reason: "Two sets: maintenance keeps some hard sets to hold strength and size.") }
        if liftingMinutes < 45 { return .init(sets: 2, reason: "Two sets per exercise to fit a session under 45 minutes.") }
        switch dose {
        case .starting:
            return .init(sets: 2, reason: "Two sets while technique settles in your first two logged weeks; three from week 3, four on the main lifts after about six weeks.")
        case .building where liftingMinutes >= 55:
            return .init(sets: 3, reason: "Three sets per exercise while you build up; the first two lifts move to four after about six weeks or 12 logged sessions.")
        case .full where liftingMinutes >= 60:
            return slot < 2
                ? .init(sets: 4, reason: "Four sets on this main lift. With three on the others, chest, back, quads, hamstrings and glutes get about 10–12 direct sets a week on three full-body days; 10 or more weekly sets give more growth, with diminishing returns.")
                : .init(sets: 3, reason: "Three sets here, so each major muscle reaches about 10 direct sets a week across the plan.")
        case .full where liftingMinutes >= 55:
            return .init(sets: 3, reason: "Three sets per exercise to fit your time; a 60-minute allowance gives the first two lifts a fourth set.")
        default:
            return slot < 3
                ? .init(sets: 3, reason: "Three sets on this early slot; the later slots get two in a 45–54-minute session.")
                : .init(sets: 2, reason: "Two sets here to fit 45–54 minutes after the earlier lifts.")
        }
    }

    public func session(profile: UserProfile, history: [WorkoutRecord], split: TrainingSplit, rotation: Int, maintenance: Bool = false, setup: String = "Usual setup", priorSessions: [TrainingSession] = [], exerciseChoices: [String: String] = [:], varietyBlock: Int = 0, bodyweight: Bool = false, on date: Date = Date(), deload: Bool = false, pain: [PainReport] = []) -> TrainingSession {
        let profile = bodyweight ? MixedTraining.bodyweightProfile(profile) : profile
        if bodyweight && !maintenance { return bodyweightSession(profile: profile, history: history, priorSessions: priorSessions, date: date, deload: deload, pain: pain) }
        let setup = bodyweight ? "Bodyweight session" : setup
        let patterns: [String]
        let name: String
        if bodyweight {
            name = "Full body · bodyweight"
            patterns = ["squat", "horizontalPress", "hipExtension", "row", "trunk", "kneeFlexion", "calf"]
        } else { switch split {
        case .upperLower:
            let alternate = (rotation / 2) % 2 == 1
            if rotation % 2 == 0 {
                name = alternate ? "Upper body B" : "Upper body A"
                patterns = alternate
                    ? ["inclinePress", "row", "verticalPress", "rearDelt", "elbowExtension", "elbowFlexion"]
                    : ["horizontalPress", "verticalPull", "row", "lateralRaise", "elbowFlexion", "elbowExtension"]
            } else {
                name = alternate ? "Lower body B" : "Lower body A"
                patterns = ["squat", "hinge", alternate ? "kneeExtension" : "kneeFlexion", alternate ? "hipAdduction" : "hipAbduction", "calf", "trunk"]
            }
        case .pushPullLegs:
            switch rotation % 3 {
            case 0: name = "Push"; patterns = ["horizontalPress", "verticalPress", "lateralRaise", "elbowExtension", "inclinePress"]
            case 1: name = "Pull"; patterns = ["row", "verticalPull", "rearDelt", "elbowFlexion", "trunk"]
            default: name = "Legs"; patterns = ["squat", "hinge", "kneeFlexion", (rotation / 3) % 2 == 0 ? "hipAbduction" : "hipAdduction", "calf", (rotation / 3) % 2 == 0 ? "kneeExtension" : "trunk"]
            }
        default:
            switch rotation % 3 {
            case 0: name = "Full body A"; patterns = ["squat", "horizontalPress", "row", "elbowExtension", "kneeFlexion", "lateralRaise"]
            // B and C lead with the pull so pressing and pulling share first access to effort
            // across the week. Hamstrings get two curl exposures a week; side delts get two in
            // alternate weeks, sharing that slot with rear-delt work.
            case 1: name = "Full body B"; patterns = ["hinge", "verticalPull", "inclinePress", (rotation / 3) % 2 == 0 ? "hipAbduction" : "hipAdduction", "elbowFlexion", "kneeExtension"]
            default: name = "Full body C"; patterns = ["squat", "row", "horizontalPress", "kneeFlexion", (rotation / 3) % 2 == 0 ? "lateralRaise" : "rearDelt", "calf"]
            }
        }
        }
        // Ladder-only rungs (pistols, archer push-ups, holds…) are chosen by the ladder engine on
        // bodyweight days or by an explicit swap, never as a default pick in a gym slot.
        let available = catalog.available(to: profile).filter { bodyweight || $0.ladderOnly != true }
        let fallback: [String: [String]] = ["inclinePress": ["horizontalPress"], "verticalPull": ["row"], "hinge": ["hipExtension"], "kneeExtension": ["squat"]]
        let liftingMinutes = max(20, profile.sessionMinutes - (profile.cardioPreferences?.reservedMinutes ?? 0))
        let maxExercises = SessionBudget.maximumExercises(minutes: liftingMinutes)
        let dose = Self.dose(for: profile, history: history, on: date)
        var selected: [WorkoutExercise] = []
        var missing: [String] = []
        var variedCount = 0
        let emphasis = profile.emphasis ?? .balanced
        var focusedPatterns = emphasisedPatterns(patterns, emphasis: emphasis, rotation: rotation)
        let plannedExamples = focusedPatterns.compactMap { pattern in available.first { $0.pattern == pattern } }
        let support = SupportingWork.choice(profile: profile, basePatterns: patterns, existing: plannedExamples, priorSessions: priorSessions, rotation: rotation, catalog: catalog)
        if let support, liftingMinutes >= 60 || (liftingMinutes >= 30 && !(profile.supportingPriorities ?? []).isEmpty) {
            focusedPatterns.insert(support.0.pattern, at: min(focusedPatterns.count, (profile.supportingPriorities ?? []).contains(support.1.id) ? 3 : 6))
        }
        let override = bodyweight || maintenance ? nil : profile.programme?.sessions[name]
        if let slots = override, !slots.isEmpty {
            // "My usual programme": keep the saved slots in order; an unavailable exercise falls back to its role.
            for slot in slots {
                let fallbackPool = ([slot.role].compactMap { $0 } + (slot.role.flatMap { fallback[$0] } ?? [])).flatMap { p in available.filter { $0.pattern == p } }
                guard let exercise = available.first(where: { $0.id == slot.exerciseID }) ?? catalog.orderedForGym(fallbackPool, profile: profile).first(where: { c in !selected.contains { $0.exerciseID == c.id } }),
                      !selected.contains(where: { $0.exerciseID == exercise.id }) else { missing.append(slot.role ?? slot.exerciseID); continue }
                let mainLift = profile.goal == .strength && selected.count < 2 && exercise.supportsHeavyStrengthRange
                let station = setup == "Usual setup" ? catalog.station(for: exercise, profile: profile) : nil
                let exerciseSetup = station?.historyKey ?? setup
                let decision = progression(for: exercise, setup: exerciseSetup, plannedSets: slot.sets, history: history, knownLoad: Self.startingLoad(for: exercise, profile: profile), readiness: .normal, goal: profile.goal, mainLift: mainLift, now: date, profile: profile, scheme: slot.scheme, rangeOverride: slot.repRange)
                var planned = WorkoutExercise(exerciseID: exercise.id, targets: Self.targets(for: decision, sets: max(1, slot.sets)), reason: decision.reason, sourceIDs: Array(Set(decision.sources + exercise.sourceIDs)), setup: exerciseSetup)
                planned.stationName = station?.name; planned.stationNotes = station?.notes
                planned.selectionRole = slot.role ?? exercise.pattern
                planned.mainLift = mainLift ? true : nil
                planned.restSeconds = slot.restSeconds
                planned.rule = decision.rule; planned.scheme = slot.scheme ?? (decision.scheme == .double ? nil : decision.scheme)
                planned.programmingReason = exercise.id == slot.exerciseID ? "From My usual programme: \(slot.sets) sets" + (slot.repRange.map { ", \($0.lowerBound)–\($0.upperBound) reps" } ?? "") + (slot.restSeconds.map { ", \(WorkoutRestPolicy.minutes($0)) rest" } ?? "") + "." : "From My usual programme. The saved exercise is not available with today's equipment, so \(exercise.name) fills the slot."
                selected.append(planned)
            }
        } else {
        for pattern in focusedPatterns {
            let choiceKey = MixedTraining.choiceKey(pattern, bodyweight: bodyweight)
            var choices = ([pattern] + (fallback[pattern] ?? [])).flatMap { p in available.filter { $0.pattern == p } }
            // One direct triceps slot can complement pressing. Alternate arm position
            // between exposures without changing the history of either variation.
            let exposure = split == .upperLower ? rotation / 2 : rotation / 3
            if pattern == "elbowExtension", ((profile.exerciseVariety ?? .steady) == .fortnightly || exposure % 2 == 0),
               let overhead = choices.first(where: { $0.id == "overhead-cable-extension" }) {
                choices = [overhead] + choices.filter { $0.id != overhead.id }
            }
            if pattern == "hipExtension", [.glutes, .glutesAndArms].contains(emphasis), profile.experience == .regular,
               let thrust = choices.first(where: { $0.id == "hip-thrust" }) {
                choices = [thrust] + choices.filter { $0.id != thrust.id }
            }
            if let support, support.0.pattern == pattern { choices = [support.0] + choices.filter { $0.id != support.0.id } }
            // Core = stiffness: anti-rotation, anti-extension and lateral holds lead the trunk slot.
            if pattern == "trunk" { choices = CoreTraining.order(choices) }
            choices = catalog.orderedForGym(choices, profile: profile)
            var variationApplied = false
            if let savedID = exerciseChoices[choiceKey], let saved = available.first(where: { $0.id == savedID }),
               let baseline = choices.first, catalog.canSubstitute(saved, for: baseline) {
                choices = [saved] + choices.filter { $0.id != savedID }
            } else if profile.exerciseVariety == .fortnightly, selected.count >= 3, variedCount < 2,
                      !maintenance, !choices.contains(where: { catalog.station(for: $0, profile: profile)?.preferred == true }),
                      let changed = ExerciseVariation.choice(from: choices, pattern: pattern, block: varietyBlock), changed.id != choices.first?.id {
                choices = [changed] + choices.filter { $0.id != changed.id }; variedCount += 1; variationApplied = true
            }
            guard let exercise = choices.first(where: { candidate in !selected.contains { $0.exerciseID == candidate.id } }) else { missing.append(pattern); continue }
            let allocation = Self.setAllocation(slot: selected.count, dose: dose, liftingMinutes: liftingMinutes, maintenance: maintenance)
            let sets = allocation.sets
            // Strength: a lead lift that already had its heavy day this week gets a moderate 6–10 day (undulating).
            let heavyEarlier = priorSessions.contains { $0.exercises.contains { $0.exerciseID == exercise.id && $0.mainLift == true } }
            let mainLift = profile.goal == .strength && !maintenance && selected.count < 2 && exercise.supportsHeavyStrengthRange && !heavyEarlier
            let station = setup == "Usual setup" ? catalog.station(for: exercise, profile: profile) : nil
            let exerciseSetup = station?.historyKey ?? setup
            let decision = progression(for: exercise, setup: exerciseSetup, plannedSets: sets, history: history, knownLoad: Self.startingLoad(for: exercise, profile: profile), readiness: .normal, maintenance: maintenance, goal: profile.goal, mainLift: mainLift, now: date, profile: profile, deload: deload)
            let focusAccessory = (pattern == "hipExtension" && [.glutes, .glutesAndArms].contains(emphasis)) ||
                (["elbowFlexion", "elbowExtension"].contains(pattern) && [.arms, .glutesAndArms].contains(emphasis))
            let reason = decision.reason + (focusAccessory ? " This accessory slot reflects your \(emphasis.rawValue.lowercased()) preference." : "")
            var seenSources = Set<String>()
            let sources = (decision.sources + catalog.rationale(for: exercise, goal: profile.goal, mainLift: mainLift).sourceIDs + ["volume", "exercise-order", "rest", "effort-proximity", "failure-trained-strength"] + (exercise.isFreeWeightCompound ? ["rest-strength-review"] : []) + (focusAccessory ? emphasis.sourceIDs : [])).filter { seenSources.insert($0).inserted }
            var planned = WorkoutExercise(exerciseID: exercise.id, targets: Self.targets(for: decision, sets: sets), reason: reason, sourceIDs: sources, setup: exerciseSetup)
            planned.stationName = station?.name; planned.stationNotes = station?.notes; planned.selectionRole = pattern
            planned.mainLift = mainLift ? true : nil
            planned.rule = decision.rule; planned.scheme = decision.scheme == .double ? nil : decision.scheme
            planned.restSeconds = RestPolicy.planned(for: exercise, goal: profile.goal)
            planned.programmingReason = (deload ? "Deload week: half the sets. " : "") + (heavyEarlier && profile.goal == .strength ? "Moderate day: this lift had its heavy top set earlier this week, so today uses \(exercise.repetitionRange(for: profile.goal).lowerBound)–\(exercise.repetitionRange(for: profile.goal).upperBound) reps. " : "") + allocation.reason + " \(liftingMinutes) minutes fit up to \(maxExercises) exercises."
            if mainLift { planned.programmingReason! += " Strength goal: one top set of 3–5 reps at 1–2 reps in reserve, then back-offs about 12 % lighter for 4–6 reps." }
            if let support, support.0.id == exercise.id { planned.sourceIDs += support.1.sourceIDs.filter { !planned.sourceIDs.contains($0) }; planned.programmingReason! += " This rotating accessory covers \(support.1.name.lowercased()). " + support.1.explanation }
            if let station { planned.programmingReason! += " On your station \(station.name); its loads are tracked separately."; planned.sourceIDs.append("machines-free-weights") }
            if variationApplied {
                planned.sourceIDs += ExerciseVariation.sourceIDs
                planned.programmingReason! += " Variety block \(varietyBlock + 1): one related accessory changes every 4 weeks; the main lifts stay as indicator lifts so progress stays comparable."
            }
            if exerciseChoices[choiceKey] == exercise.id { planned.programmingReason! += " This movement is kept because you saved it for this plan." }
            selected.append(planned)
            if selected.count >= maxExercises { break }
        }
        }
        if selected.isEmpty, let exercise = available.first {
            selected = [WorkoutExercise(exerciseID: exercise.id, sets: 2, target: SetTarget(loadKg: nil, reps: exercise.repLow), reason: "Start with a comfortable practice set and establish your own working target.", sourceIDs: ["acsm"])]
        }
        // Estimate time with recovery, then trim optional work before main practice:
        // first a seventh rotating slot, then fourth sets, then later exercises, then sets.
        // Real rest and equipment waits vary; this is not a stopwatch guarantee.
        while override == nil, SessionBudget.estimatedMinutes(selected, catalog: catalog, short: liftingMinutes < 30) > Double(liftingMinutes) {
            if selected.count > 6 { selected.removeLast() }
            else if let index = selected.indices.reversed().first(where: { selected[$0].sets.count > 3 }) {
                selected[index].sets.removeLast()
                selected[index].programmingReason = "Three sets today: the time budget needs the room for the later lifts."
            }
            else if selected.count > 3 { selected.removeLast() }
            else if let index = selected.indices.reversed().first(where: { selected[$0].sets.count > 1 }) {
                selected[index].sets.removeLast()
                selected[index].programmingReason = "Fewer sets here to fit your time; the earlier lifts keep their full work."
            } else { break }
        }
        var focus = maintenance ? "Familiar movements, fewer sets." : "Built around your equipment and time."
        if !maintenance {
            switch profile.goal {
            case .strength: focus += " Strength: the lead lifts take one 3–5-rep top set, then back-offs about 12 % lighter; the rest keep their ranges."
            case .muscle: focus += " Muscle: compounds 6–10 reps at 1–2 reps in reserve; machines and isolation 8–15 to within a rep of failure."
            case .fatLoss: focus += " Fat loss: lifting holds strength at 10–12 sets a muscle; food and steps drive the change."
            case .balanced: focus += " Strength and fitness, with cardio on its own days."
            }
        }
        if missing.contains("row") || missing.contains("verticalPull") { focus += " Your equipment limits pulling options; a secure band or pull-up setup would expand the plan." }
        focus += " Accessories rotate through the week: shoulders, hips, trunk, lower legs and forearms."
        focus += (profile.cardioPreferences?.reservedMinutes ?? 0) > 0 ? " Cardio time is reserved inside this session." : " The time includes warm-up and lifting; cardio adds its own time."
        if maxExercises < 6 { focus += " A shorter session: some direct muscle work rotates to other days." }
        if emphasis != .balanced {
            focus += " Your \(emphasis.rawValue.lowercased()) preference prioritises accessories on suitable days, within the same session budget."
            if maxExercises == 3 { focus += " With this short session, the main movements take priority; extra isolation work may not fit." }
        }
        if bodyweight {
            focus += " This floor-only session complements your gym work. It has no loaded pull; floor back drills do not replace rows or pull-ups. Choose a comfortable push-up variation, keep a few good repetitions in reserve, and review a harder variation when the current one becomes easy."
        }
        if deload {
            // Same exercises and frequency as a normal week; only the set count halves.
            for i in selected.indices where selected[i].sets.count > DeloadRules.setCount(selected[i].sets.count) {
                selected[i].sets.removeLast(selected[i].sets.count - DeloadRules.setCount(selected[i].sets.count))
            }
        }
        if override == nil && !bodyweight {
            Self.applyVolumeAdjustments(&selected, profile: profile, catalog: catalog, deload: deload || maintenance)
            SessionVolumeCap.apply(&selected, catalog: catalog)
            Intensifier.assign(&selected, catalog: catalog, liftingMinutes: liftingMinutes, maintenance: maintenance || deload)
        }
        Self.assignRamps(&selected, catalog: catalog, goal: profile.goal, profile: profile)
        var result = TrainingSession(title: name, exercises: selected, minutes: profile.sessionMinutes, focus: focus)
        result.bodyweightOnly = bodyweight ? true : nil
        result.cardioPreferences = profile.cardioPreferences ?? CardioPreferences()
        result.varietyBlock = profile.exerciseVariety == .fortnightly ? varietyBlock : nil
        if profile.exerciseVariety == .fortnightly { result.focus += " Variety: up to two accessories change every 4 weeks; main lifts and your saved choices stay." }
        return result
    }

    private func emphasisedPatterns(_ patterns: [String], emphasis: TrainingEmphasis, rotation: Int) -> [String] {
        guard emphasis != .balanced else { return patterns }
        let lower = patterns.contains("squat") || patterns.contains("hinge")
        let hasPress = patterns.contains("horizontalPress") || patterns.contains("inclinePress")
        let upper = hasPress || patterns.contains("row") || patterns.contains("verticalPull")
        let protectedCount = lower || (hasPress && patterns.contains("row")) ? 3 : 2
        var preferred: [String] = []
        if lower && [.glutes, .glutesAndArms].contains(emphasis) { preferred.append("hipExtension") }
        if upper && [.arms, .glutesAndArms].contains(emphasis) {
            let armOrder = rotation % 2 == 0 ? ["elbowFlexion", "elbowExtension"] : ["elbowExtension", "elbowFlexion"]
            preferred += armOrder.filter { pattern in
                (pattern == "elbowFlexion" && (patterns.contains("row") || patterns.contains("verticalPull"))) ||
                (pattern == "elbowExtension" && hasPress)
            }
        }
        var seen = Set<String>()
        let care = Array(patterns.dropFirst(protectedCount).filter { ["rearDelt", "hipAbduction", "hipAdduction"].contains($0) }.prefix(1))
        return (Array(patterns.prefix(protectedCount)) + care + preferred + Array(patterns.dropFirst(protectedCount))).filter { seen.insert($0).inserted }
    }

    /// `mainLift` filters to sessions where the exercise did (true) or did not (false/nil) lead
    /// on the strength goal, so a heavy 3–6 history never sets a lighter-range target.
    public func comparableHistory(for exerciseID: String, setup: String, in history: [WorkoutRecord], mainLift: Bool? = nil) -> [(WorkoutRecord, WorkoutExercise)] {
        history.sorted { $0.endedAt > $1.endedAt }.compactMap { record in
            guard let exercise = record.session.exercises.first(where: { $0.exerciseID == exerciseID && $0.setup == setup && !$0.omitted && !$0.completedSets.isEmpty && (mainLift == nil || ($0.mainLift == true) == mainLift) }) else { return nil }
            return (record, exercise)
        }
    }

    /// Plateau option "+2 sets a week": one extra set on the first exercise that directly trains the
    /// muscle in each session it appears (about two exposures a week). Fat-loss plans hold volume.
    static func applyVolumeAdjustments(_ items: inout [WorkoutExercise], profile: UserProfile, catalog: Catalog, deload: Bool) {
        guard !deload, profile.goal != .fatLoss, let adjustments = profile.volumeAdjustments else { return }
        for (raw, extra) in adjustments where extra > 0 {
            guard let group = MuscleGroup(rawValue: raw), let i = items.firstIndex(where: { catalog.exercise($0.exerciseID)?.muscleInvolvement.direct.contains(group) == true }), let last = items[i].sets.last else { continue }
            for _ in 0..<min(2, Int((Double(extra) / 2).rounded(.up))) where items[i].sets.count < 6 {
                items[i].sets.append(WorkoutSet(target: last.target, role: last.role == .top ? .backoff : last.role))
            }
            items[i].programmingReason = (items[i].programmingReason ?? "") + " Plateau option: +\(extra) weekly sets for \(group.name.lowercased())."
        }
    }

    /// Ramp sets with loads for the first compound and a feeler set for later compounds.
    public static func assignRamps(_ items: inout [WorkoutExercise], catalog: Catalog, goal: TrainingGoal, profile: UserProfile?, sessionMinutes: Int? = nil) {
        let short = (sessionMinutes ?? profile?.sessionMinutes ?? 60) < 40
        var seenCompound = false
        for (position, i) in items.indices.enumerated() {
            guard !items[i].omitted, let exercise = catalog.exercise(items[i].exerciseID) else { continue }
            // Full ramp for the session's first compound; one light set when an isolation exercise leads.
            let first: Bool
            if exercise.isCompound { first = !seenCompound; seenCompound = true } else { first = position == 0 }
            let work = items[i].sets.first(where: { $0.actual == nil })?.target.loadKg ?? items[i].sets.first?.target.loadKg
            let ramp = WarmupRamp.sets(for: exercise, workingLoadKg: work, first: first, strengthDay: goal == .strength && items[i].mainLift == true, profile: profile, setup: items[i].setup, short: short)
            items[i].rampSets = ramp.isEmpty ? nil : ramp
        }
    }

    /// How far past the top of the range reps may build before a coarse (>10%) load jump.
    public static let repExtension = 5

    public func applyReadiness(_ readiness: Readiness, to active: inout ActiveWorkout, history: [WorkoutRecord], profile: UserProfile, maintenance: Bool = false, now: Date = Date(), deload: Bool = false) {
        active.readiness = readiness
        guard !readiness.shouldPause else { active.restUntil = nil; return }
        if deload {
            // Deload week: half the sets of every exercise not yet started.
            for i in active.session.exercises.indices where active.session.exercises[i].completedSets.isEmpty {
                let keep = DeloadRules.setCount(active.session.exercises[i].sets.count)
                if active.session.exercises[i].sets.count > keep { active.session.exercises[i].sets.removeLast(active.session.exercises[i].sets.count - keep) }
            }
        }
        for i in active.session.exercises.indices {
            guard let e = catalog.exercise(active.session.exercises[i].exerciseID) else { continue }
            let item = active.session.exercises[i]
            let decision = progression(for: e, setup: item.setup, plannedSets: item.sets.count, history: history, knownLoad: Self.startingLoad(for: e, profile: profile), readiness: readiness, maintenance: maintenance, goal: profile.goal, mainLift: item.mainLift == true, now: now, profile: profile, scheme: item.scheme, deload: deload)
            let targets = Self.targets(for: decision, sets: item.sets.count)
            active.session.exercises[i].rule = decision.rule
            for j in active.session.exercises[i].sets.indices where active.session.exercises[i].sets[j].actual == nil {
                let planned = targets[min(j, targets.count - 1)]
                let target = active.session.exercises[i].sets[j].role == .backoff ? (decision.backoff ?? planned.0) : active.session.exercises[i].sets[j].role == .top ? decision.target : planned.0
                active.session.exercises[i].sets[j].revisions.append(TargetRevision(target: target, reason: decision.reason, date: now))
                if readiness == .lighter && j >= max(1, item.sets.count - 1) { active.session.exercises[i].sets[j].skipped = true }
            }
            active.session.exercises[i].reason = decision.reason
        }
        Self.assignRamps(&active.session.exercises, catalog: catalog, goal: profile.goal, profile: profile, sessionMinutes: active.session.minutes)
    }

    public func swap(_ originalID: UUID, for replacement: Exercise, active: inout ActiveWorkout, profile: UserProfile, history: [WorkoutRecord], maintenance: Bool = false) throws {
        let profile = MixedTraining.profile(profile, for: active.session)
        guard !active.readiness.shouldPause else { throw CoachError.invalid("Review your symptoms before changing the working plan.") }
        guard let index = active.session.exercises.firstIndex(where: { $0.id == originalID }), let original = catalog.exercise(active.session.exercises[index].exerciseID) else { throw CoachError.invalid("This exercise is no longer in the session.") }
        guard catalog.available(to: profile).contains(replacement), catalog.canSubstitute(replacement, for: original) else { throw CoachError.invalid("Choose an available exercise with the same movement purpose.") }
        let remaining = active.session.exercises[index].sets.filter { $0.actual == nil && !$0.skipped }.count
        guard remaining > 0 else { throw CoachError.invalid("This exercise has no remaining sets.") }
        let oldSetup = active.session.exercises[index].setup
        let station = catalog.station(for: replacement, profile: profile)
        let setup = station?.historyKey ?? (oldSetup.hasPrefix("Gym station · ") ? "Usual setup" : oldSetup)
        let mainLift = active.session.exercises[index].mainLift == true && replacement.supportsHeavyStrengthRange
        let decision = progression(for: replacement, setup: setup, plannedSets: remaining, history: history, knownLoad: Self.startingLoad(for: replacement, profile: profile), readiness: active.readiness, maintenance: maintenance, goal: profile.goal, mainLift: mainLift, profile: profile)
        var item = WorkoutExercise(exerciseID: replacement.id, targets: Self.targets(for: decision, sets: remaining), reason: "Keeps the \(original.pattern) movement purpose. This exercise has its own history and load. " + decision.reason, sourceIDs: replacement.sourceIDs, setup: setup)
        item.rule = decision.rule
        // Notes and the technique rating travel with the movement slot, not the exercise row.
        item.sessionNote = active.session.exercises[index].sessionNote
        item.techniqueRating = active.session.exercises[index].techniqueRating
        item.supersetGroup = nil
        item.mainLift = mainLift ? true : nil
        item.stationName = station?.name; item.stationNotes = station?.notes
        item.selectionRole = active.session.exercises[index].selectionRole ?? original.pattern
        let oldGroup = active.session.exercises[index].supersetGroup
        for i in active.session.exercises.indices where oldGroup != nil && active.session.exercises[i].supersetGroup == oldGroup { active.session.exercises[i].supersetGroup = nil }
        for j in active.session.exercises[index].sets.indices where active.session.exercises[index].sets[j].actual == nil { active.session.exercises[index].sets[j].skipped = true }
        active.session.exercises[index].omitted = active.session.exercises[index].completedSets.isEmpty
        active.session.exercises.insert(item, at: index + 1)
        active.selectedExerciseID = item.id
        // Keep the recovery countdown when changing movements.
    }

    /// Antagonist or non-competing pairs that can alternate without stealing from each other.
    public static let pairs: [Set<String>] = [
        ["horizontalPress", "row"], ["inclinePress", "row"], ["verticalPress", "verticalPull"],
        ["lateralRaise", "rearDelt"], ["elbowFlexion", "elbowExtension"], ["kneeFlexion", "kneeExtension"],
        ["hipAbduction", "calf"], ["hipAdduction", "calf"]
    ]
    public func pairingAllowed(_ first: Exercise, _ second: Exercise) -> Bool {
        Self.pairs.contains(Set([first.pattern, second.pattern]))
    }
    /// Unstarted, unpaired exercises in the session that could form an allowed pair.
    public func availablePairs(in session: TrainingSession) -> [(WorkoutExercise, WorkoutExercise)] {
        let open = session.exercises.filter { !$0.omitted && $0.supersetGroup == nil && $0.completedSets.isEmpty }
        var result: [(WorkoutExercise, WorkoutExercise)] = []
        for (i, a) in open.enumerated() {
            for b in open.dropFirst(i + 1) {
                if let x = catalog.exercise(a.exerciseID), let y = catalog.exercise(b.exerciseID), pairingAllowed(x, y) { result.append((a, b)) }
            }
        }
        return result
    }
    public func moveSession(id: UUID, to date: Date, plan: inout TrainingPlan, calendar: Calendar = .current) throws -> String {
        guard let index = plan.sessions.firstIndex(where: { $0.id == id && $0.completedRecordID == nil && !$0.skipped && $0.pausedReason == nil }) else { throw CoachError.invalid("Only an upcoming, unfinished session can be moved.") }
        let target = calendar.startOfDay(for: date)
        if let other = plan.sessions.firstIndex(where: { $0.id != id && calendar.isDate($0.date, inSameDayAs: target) && $0.completedRecordID == nil && !$0.skipped && $0.pausedReason == nil }) {
            let old = plan.sessions[index].date
            plan.sessions[index].date = target; plan.sessions[other].date = old
        } else { plan.sessions[index].date = target }
        plan.sessions.sort { $0.date < $1.date }
        let adjacent = plan.sessions.filter { $0.id != id && abs($0.date.timeIntervalSince(target)) <= 36 * 3600 && $0.session.kind == .strength && !$0.skipped }
        return adjacent.isEmpty ? "Your day is moved. Your loads stay the same; check readiness on the day." : "Your day is moved. Another strength session is nearby. Review overlapping muscle work and recovery; a calendar change alone does not require lighter weights."
    }
    public func makeTravelPlan(starts: Date, ends: Date, profile: UserProfile, history: [WorkoutRecord], rotation: Int = 0, maintenance: Bool, calendar: Calendar = .current) throws -> TravelPlan {
        let first = calendar.startOfDay(for: starts), last = calendar.startOfDay(for: ends)
        guard let days = calendar.dateComponents([.day], from: first, to: last).day, (0...90).contains(days) else { throw CoachError.invalid("Choose a trip ending within 90 days of its start.") }
        var travelProfile = profile
        travelProfile.bodyweightWeekdays = nil
        travelProfile.knownLoads = [:]
        travelProfile.gymStations = nil; travelProfile.exactMachineInventory = nil; travelProfile.gymEquipmentIDs = nil
        travelProfile.cardioPreferences = CardioPreferences()
        let setup = "Travel · " + String(UUID().uuidString.prefix(8))
        var plan = try makePlan(profile: travelProfile, history: history, from: first, calendar: calendar, rotation: rotation, generation: -1, maintenance: maintenance, setup: setup)
        var cursor = calendar.date(byAdding: .day, value: 7, to: first)!
        while cursor <= last {
            let more = try makePlan(profile: travelProfile, history: history, from: cursor, calendar: calendar, rotation: plan.nextRotation, generation: -1, maintenance: maintenance, setup: setup)
            plan.sessions += more.sessions; plan.nextRotation = more.nextRotation
            cursor = calendar.date(byAdding: .day, value: 7, to: cursor)!
        }
        plan.sessions.removeAll { $0.date > last }
        guard !plan.sessions.isEmpty else { throw CoachError.invalid("Choose at least one training day within your trip.") }
        return TravelPlan(starts: first, ends: last, equipment: travelProfile.equipment, plan: plan, maintenance: maintenance)
    }

    public func pauseUsualPlan(_ plan: inout TrainingPlan, for trip: TravelPlan, calendar: Calendar = .current) {
        for i in plan.sessions.indices where plan.sessions[i].completedRecordID == nil && !plan.sessions[i].skipped {
            let day = calendar.startOfDay(for: plan.sessions[i].date)
            if day >= trip.starts && day <= trip.ends { plan.sessions[i].pausedReason = "Paused for travel · no catch-up work added" }
        }
    }

    public func exchangeSessions(_ first: UUID, _ second: UUID, plan: inout TrainingPlan) throws {
        guard first != second, let a = plan.sessions.firstIndex(where: { $0.id == first }), let b = plan.sessions.firstIndex(where: { $0.id == second }), [a, b].allSatisfy({ plan.sessions[$0].completedRecordID == nil && !plan.sessions[$0].skipped && plan.sessions[$0].pausedReason == nil && plan.sessions[$0].session.kind == .strength }) else { throw CoachError.invalid("Choose two unfinished strength sessions.") }
        let date = plan.sessions[a].date
        plan.sessions[a].date = plan.sessions[b].date
        plan.sessions[b].date = date
        plan.sessions.sort { $0.date < $1.date }
    }

    public static func isoWeekday(_ date: Date, calendar: Calendar = .current) -> Int { (calendar.component(.weekday, from: date) + 5) % 7 + 1 }
}

/// Plan continuation. Generation works in 7-day windows; `generatedThrough` records the end of the
/// last window so a session moved weeks ahead never stops the next week from being generated.
public enum PlanExtension {
    /// End (exclusive, start of day) of the generated plan. Older plans without the field use the
    /// last session before the first gap of more than 7 days, so one far-moved session is ignored.
    public static func coverageEnd(of plan: TrainingPlan, calendar: Calendar = .current) -> Date {
        if let end = plan.generatedThrough { return calendar.startOfDay(for: end) }
        let days = plan.sessions.map { calendar.startOfDay(for: $0.date) }.sorted()
        guard var last = days.first else { return .distantPast }
        for day in days.dropFirst() {
            if day.timeIntervalSince(last) > 7.5 * 86400 { break }
            last = day
        }
        return calendar.date(byAdding: .day, value: 1, to: last) ?? last
    }
    /// Adds a newly generated window. A day that already holds a moved session keeps it; the new
    /// session for that day is not added on top.
    public static func appending(_ new: TrainingPlan, to plan: TrainingPlan, calendar: Calendar = .current) -> TrainingPlan {
        var result = plan
        let occupied = Set(plan.sessions.map { calendar.startOfDay(for: $0.date) })
        result.sessions += new.sessions.filter { !occupied.contains(calendar.startOfDay(for: $0.date)) }
        result.sessions.sort { $0.date < $1.date }
        result.nextRotation = new.nextRotation
        result.varietyAnchor = new.varietyAnchor ?? plan.varietyAnchor
        result.generatedThrough = new.generatedThrough
        return result
    }
}
