import Foundation

public struct CoachEngine: Sendable {
    public let planning: PlanningEngine
    public init(planning: PlanningEngine) { self.planning = planning }
    public func answer(_ question: String, state: AppState, now: Date = Date()) -> CoachMessage {
        let q = question.lowercased()
        let namedExercise = planning.catalog.exercises.sorted { $0.name.count > $1.name.count }.first { q.contains($0.name.lowercased()) || ( $0.id == "supine-chin-nod" && ["chin nod", "chain nod"].contains(where: q.contains)) }
        let namedMuscle = planning.catalog.trainingMuscleTargets.sorted { $0.name.count > $1.name.count }.first { q.contains($0.name.lowercased()) }
        let text: String
        let sources: [String]
        if RecoveryGuide.advice(state: state, engine: planning, now: now).needsSymptomReview || ["pain", "hurt", "sick", "illness", "injur", "numb", "tingl", "dizz", "faint", "breathless"].contains(where: q.contains) {
            text = "Pause the movement that hurts or hard training while ill. Read Pain & safety for general information and seek individual medical advice; the app cannot assess your symptoms. New bladder/bowel changes, groin numbness, both-leg neurological symptoms, chest pain or a serious accident need emergency medical help. Persistent or worsening symptoms need individual assessment; a muscle tap does not identify the cause."
            sources = q.contains("back") ? ["back-warning-signs", "back-guidance"] : ["injury-warning-signs", "msk-assessment"]
        } else if ["hunchback", "kyphosis", "rounded back", "posture"].contains(where: q.contains) {
            text = "A rounded back can have different causes, including a structural spinal curve. Read Pain & safety for general information. The app cannot assess the curve or prescribe a corrective exercise programme. An individual assessment should guide a condition-specific programme."
            sources = ["posture-guidance"]
        } else if ["foam roll", "foam-roll", "roller", "rolling"].contains(where: q.contains) {
            text = FlexibilityGuidance.foamRolling + " For a range goal, rolling and static stretching gave similar long-term gains, although in programmes of four weeks or less only stretching clearly improved range. Any active warm-up, such as easy cycling, loosens you up about as much in the short term."
            sources = ["foam-rolling-performance", "foam-rolling-vs-stretching", "warmup-rom-alternatives"]
        } else if ["stretch", "flexib"].contains(where: q.contains), ["grow", "muscle size", "build muscle", "hypertroph", "make me stronger", "get stronger", "increase strength"].contains(where: q.contains) {
            text = "Stretching does not replace lifting for muscle or strength. Across 25 studies, static stretching had a trivial, uncertain effect on muscle size while range clearly improved. Very long, frequent stretching produced small strength and size gains in some trials, far beyond routine practice. Use stretching for range, and resistance training through a full range for muscle and strength."
            sources = ["stretch-hypertrophy", "stretch-strength-chronic", "flexibility"]
        } else if ["cardio", "running", "cycling", "zone 2", "zone2", "interval", "hiit", "vo2"].contains(where: q.contains) {
            let context = SessionReasoning.context(state: state, now: now)
            let priority: CardioPriority = ["power", "sprint", "explosive"].contains(where: q.contains) ? .power : q.contains("endurance first") ? .endurance : .strength
            let intervals = ["interval", "hiit", "vo2"].contains(where: q.contains)
            let fat = ["fat", "weight loss", "lose weight", "calori"].contains(where: q.contains)
            let advice = CardioGuidance.advice(session: context?.session, catalog: planning.catalog, priority: priority, hard: ["hard", "interval", "hiit"].contains(where: q.contains))
            var parts = [(context.map { $0.label + "\n\n" } ?? "") + advice.detail, CardioProgramming.weeklyTarget + " " + CardioProgramming.zoneTwoNote]
            if intervals { parts.append(CardioProgramming.intervalAdvice(preferences: state.profile?.cardioPreferences ?? CardioPreferences()).detail) }
            if fat { parts.append(CardioProgramming.fatLossNote + " In reviews, exercise alone gave about 1.5–3.5 kg of weight loss on average, with steady and interval cardio similar when energy use matched; lifting helps keep lean mass while dieting.") }
            parts.append(advice.evidence)
            text = parts.joined(separator: "\n\n")
            sources = advice.sourceIDs + ["activity-who", "zone-2-limits"] + (intervals ? CardioProgramming.intervalSourceIDs : []) + (fat ? ["exercise-weight-loss"] : [])
        } else if ["pnf", "contract relax", "contract-relax", "push against"].contains(where: q.contains) {
            text = "Contract–relax (PNF) means a gentle resisted contraction followed by relaxing into a comfortable stretch. It is an optional flexibility method, not a requirement. A 2026 hamstring review found a small range advantage over static stretching in some tests, with variable certainty; it does not establish one best contraction or hold time.\n\nIf you mean opening the knees outward in a butterfly position, that targets the inner thighs rather than the hamstrings. Do not force the knees down. Open the hamstring or inner-thigh movement guide for the matching technique."
            sources = ["hamstring-dose-2026", "stretch-methods"]
        } else if ["stretch", "stiff", "sitting", "sit all day"].contains(where: q.contains), !["why", "hold", "reps", "routine"].contains(where: q.contains), namedExercise == nil, namedMuscle == nil {
            let focus: StretchingFocus = q.contains("hamstring") ? .hamstrings : ["inner thigh", "groin", "outward", "butterfly"].contains(where: q.contains) ? .hips : ["chest", "shoulder"].contains(where: q.contains) ? .shoulders : state.profile?.stretchingFocus ?? .desk
            let routine = planning.catalog.suggestedFlexibility(focus: focus == .onDemand ? .desk : focus, session: SessionReasoning.context(state: state, now: now)?.session)
            text = (routine.map { "Try \($0.name): " + $0.optionIDs.compactMap(planning.catalog.stretch).map(\.name).joined(separator: ", ") + ". About \($0.estimatedMinutes(catalog: planning.catalog)) minutes, including changes of position.\n\n" } ?? "Choose a range goal in Stretch & move.\n\n")
                + FlexibilityGuidance.dose + "\n\n" + FlexibilityGuidance.weeklyDose + " Review the same movement after four weeks, and continue to eight if it is helping."
                + (["sitting", "sit all day", "desk"].contains(where: q.contains) ? "\n\n" + FlexibilityGuidance.deskBreaks : "")
            sources = (routine?.sourceIDs ?? ["stretch-dose"]) + ["stretch-weekly-volume"] + (["sitting", "sit all day", "desk"].contains(where: q.contains) ? ["sitting-break-prompts", "micro-breaks"] : [])
        } else if let contextual = contextualAnswer(q, state: state, now: now) {
            text = contextual.text; sources = contextual.sources
        } else if let exercise = namedExercise {
            let rationale = planning.catalog.rationale(for: exercise, goal: state.profile?.goal ?? .balanced)
            text = exercise.name + ": " + rationale.purpose + "\n\n" + rationale.doseReason + "\n\n" + rationale.comparison + "\n\n" + rationale.loadManagement
            sources = rationale.sourceIDs
        } else if let group = MuscleGroup.allCases.first(where: { q.contains($0.name.lowercased()) || ($0 == .chest && q.contains("pecs")) }), !["stretch", "mobil", "tight"].contains(where: q.contains) {
            let available = state.profile.map { planning.catalog.available(to: $0) } ?? planning.catalog.exercises
            let preferred = planning.catalog.sources(group.sourceIDs).flatMap { $0.exerciseIDs ?? [] }
            let choices = available.filter { $0.muscleInvolvement.direct.contains(group) }.sorted {
                (preferred.firstIndex(of: $0.id) ?? Int.max) < (preferred.firstIndex(of: $1.id) ?? Int.max)
            }
            text = group.name + ": " + choices.prefix(2).map { exercise in exercise.name + " — " + planning.catalog.rationale(for: exercise).comparison }.joined(separator: "\n\n") + "\n\nChoose within your equipment and comfortable range. The papers below distinguish the studied movement from related variations."
            sources = group.sourceIDs
        } else if ["power", "jump", "explosive", "fast twitch", "fast-twitch", "fiber", "fibre"].contains(where: q.contains) {
            text = RecoveryGuide.powerAdvice(state: state, engine: planning) + "\n\nYour fibre composition is not measured here. Research does not support assigning an exact repetition range from a muscle's name. Goal, exercise, controllable load and actual performance are more useful inputs."
            sources = ["power-fatigue", "fiber-load"]
        } else if let target = namedMuscle {
            let advice = MuscleCare.advice(target: target, state: state, catalog: planning.catalog)
            let availableIDs = Set((state.profile.map { planning.catalog.available(to: $0) } ?? planning.catalog.exercises).map(\.id))
            let options = target.exercises.compactMap { planning.catalog.exercise($0.exerciseID) }.filter { availableIDs.contains($0.id) }
            let mobility = Array(planning.catalog.stretches(for: target).prefix(3))
            let asksForStretch = ["stretch", "mobil", "tight"].contains(where: q.contains)
            let nextStep: String
            if advice.shouldReviewSymptoms { nextStep = "Read Pain & safety and seek individual advice before choosing movement options." }
            else if asksForStretch { nextStep = "Open this muscle's care page to review: " + mobility.map(\.name).joined(separator: ", ") + ". Regional mobility is labelled separately from a muscle-focused stretch." }
            else { nextStep = options.isEmpty ? "No exercise option matches your current equipment and exclusions. Review this muscle's page and setup." : "Available movement options include: " + options.prefix(3).map(\.name).joined(separator: ", ") + ". Open an exercise to review its role, dose reasoning and evidence limits." }
            text = target.name + ": " + target.function + "\n\n" + advice.title + ". " + advice.detail + "\n\n" + nextStep
            sources = advice.shouldReviewSymptoms ? ["msk-assessment"] : asksForStretch ? Array(Set(mobility.flatMap(\.sourceIDs))).sorted() : Array(Set(options.flatMap { planning.catalog.rationale(for: $0).specificSourceIDs })).sorted()
        } else if ["rest day", "rest week", "time off", "tired", "fatigue", "sore", "deload", "overwork", "underwork", "overtrain"].contains(where: q.contains) {
            let advice = RecoveryGuide.advice(state: state, engine: planning)
            text = advice.title + ". " + advice.detail + " Open Recovery & rest to review a lighter period or move a planned session."
            sources = advice.sourceIDs
        } else if ["routine", "program", "programme", "best"].contains(where: q.contains) && ["stretch", "flexib", "mobil"].contains(where: q.contains) {
            text = "Open Choose a flexibility programme above. Choose shoulders/chest, lats/overhead reach, hips/thighs, ankles/calves, a desk movement break or whole-body flexibility. The routines include instructions, adjustable doses, planned days and actual practice records.\n\n" + FlexibilityGuidance.dose + "\n\n" + FlexibilityGuidance.schedule + " No single routine has been shown best for everyone."
            sources = ["stretch-dose", "stretch-consensus"]
        } else if ["superset", "pair"].contains(where: q.contains) {
            text = "Suitable alternating pairs can save time. Try a supported press with a row, a curl with a triceps extension, or a leg extension with a curl. Keep demanding lifts as straight sets when quality matters most. In the workout, choose Pair exercises to review an available pair. The timer includes transition time and recovery before the next round."
            sources = ["supersets", "rest"]
        } else if ["rest", "pause between", "timer"].contains(where: q.contains) {
            text = "Start around three minutes for heavy barbell and dumbbell lifts, about two minutes for machine and cable compounds, and ninety seconds for smaller exercises. Resting longer than a minute showed a small growth benefit, with little extra beyond about 90 seconds. Take longer when breathing, grip or control is not ready. These are adjustable defaults, not exact optima proven for each exercise. Preserving the next good set matters more than beating the timer."
            sources = ["rest"]
        } else if ["stretch", "mobil", "tight", "posture"].contains(where: q.contains) {
            text = "Use mobility for a comfortable range you want to improve. A tight feeling does not identify a weak muscle. Full-range resistance training with external load can also improve range of motion. Short comfortable stretches are optional; post-workout stretching does not reliably remove soreness. Strength and balance training, not stretching, lowered injury risk in trials. Stop a drill that causes pain."
            sources = ["flexibility", "stretching", "stretch-injury-prevention"]
        } else if ["warm", "prepare"].contains(where: q.contains) {
            text = "Begin with a few minutes of comfortable activity, then easy practice of the movements you will train. Build toward the working weight in gradual steps without accumulating fatigue. Repeat lift-specific preparation later when needed. Log practice sets under Warm-up; they stay separate from your working sets."
            sources = ["warmup"]
        } else if ["cardio", "running", "cycling", "zone 2"].contains(where: q.contains) {
            text = "Easy conversational cardio can fit after lifting, including a leg session if you tolerate it. Put demanding intervals, hard running or sport where you can recover and perform well. When strength leads in the same session, lift first. Gradually build aerobic activity across the week; there is no universal ban on cardio after legs. " + CardioProgramming.zoneTwoNote
            sources = ["cardio", "zone-2-limits"]
        } else if ["fat loss", "lose fat", "body fat", "protein", "calori", "nutrition", "diet"].contains(where: q.contains) {
            text = "Keep strength training while pursuing a manageable nutrition change. Review several weeks of body-weight trend, energy and training rather than one weigh-in. For many healthy lifting adults under 65, roughly 1.6 g of protein per kg per day is a useful starting point; for adults 65 and over, 1.2 g/kg/day or more was effective. Adjust to context. " + CardioProgramming.fatLossNote + " More aggressive weight loss can make muscle gain harder. This app does not calculate a personal calorie prescription from limited information."
            sources = ["fat-loss", "protein", "protein-intake", "exercise-weight-loss"]
        } else if ["split", "days", "week", "vacation", "travel"].contains(where: q.contains) {
            text = (state.profile.map(planning.splitReason) ?? "Start by choosing the days and time you have.") + " Use Change week to move a session, edit your usual availability or create a temporary travel plan. Missing logs do not automatically count as missed workouts, and a trip does not erase your usual programme."
            sources = ["splits", "cardio"]
        } else if ["tired", "fatigue", "deload", "weaker", "dropped"].contains(where: q.contains) {
            text = "One harder session is a reason to check context, not a diagnosis. Compare the same equipment, setup, rest, repetitions and effort. Use a lighter session when appropriate; review repeated declines with sleep, stress, food and total workload before changing the whole programme. A deload does not need a fixed calendar week."
            sources = ["deload", "acsm"]
        } else if ["weight", "progress", "target", "strong", "rep", "why"].contains(where: q.contains) {
            if let active = state.active, let item = active.session.exercises.first(where: { $0.id == active.selectedExerciseID }) ?? active.session.exercises.first {
                if let exercise = planning.catalog.exercise(item.exerciseID) {
                    let rationale = planning.catalog.rationale(for: exercise, goal: state.profile?.goal ?? .balanced, mainLift: item.mainLift == true)
                    text = exercise.name + ": " + item.reason + "\n\n" + rationale.doseReason
                    sources = Array(Set(item.sourceIDs + rationale.sourceIDs)).sorted()
                } else { text = item.reason; sources = item.sourceIDs }
            } else if let record = state.history.sorted(by: { $0.endedAt > $1.endedAt }).first, let item = record.session.exercises.first(where: { !$0.completedSets.isEmpty }), let exercise = planning.catalog.exercise(item.exerciseID) {
                let result = planning.progression(for: exercise, setup: item.setup, plannedSets: item.sets.count, history: state.history, knownLoad: nil, readiness: .normal, goal: state.profile?.goal ?? .balanced, mainLift: item.mainLift == true, now: now, profile: state.profile)
                text = exercise.name + ": " + result.reason; sources = result.sources
            } else {
                text = "Your first sessions establish comparable history. Record actual repetitions, weight and how many good reps were left. We can then suggest a small step in repetitions or load when the full prescribed work supports it. A starting weight you enter is not treated as a completed workout."
                sources = ["progression", "progression-new"]
            }
        } else {
            text = "I can explain training targets, rest, supersets, warm-ups, mobility, cardio, nutrition principles and changes to your week using the saved coaching guide. Try a specific question in one of those areas. Open-ended AI conversation is not connected in this build."
            sources = []
        }
        return CoachMessage(question: question, answer: text, sourceIDs: sources)
    }
}
