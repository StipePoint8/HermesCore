import Foundation

extension CoachEngine {
    func contextualAnswer(_ q: String, state: AppState, now: Date) -> (text: String, sources: [String])? {
        let catalog = planning.catalog
        let namedStretch = catalog.stretches.sorted { $0.name.count > $1.name.count }.first { q.contains($0.name.lowercased()) }
        if namedStretch != nil || ["stretch", "flexibil", "mobility", "hold", "routine"].contains(where: q.contains) {
            let routine = catalog.flexibilityRoutines.first { q.contains($0.name.lowercased()) }
                ?? state.activeFlexibility.flatMap { catalog.flexibilityRoutine($0.routineID) }
                ?? state.flexibilityPlan.flatMap { catalog.flexibilityRoutine($0.routineID) }
            let active = state.activeFlexibility.flatMap { $0.routineID == routine?.id ? $0 : nil }
            let ids = active.map { practice in practice.optionIDs.filter { !practice.skipped.contains($0) } } ?? routine?.optionIDs
            let option = namedStretch ?? active?.nextOptionID.flatMap { catalog.stretch($0) } ?? routine?.optionIDs.first.flatMap { catalog.stretch($0) }
            guard let option else { return nil }
            let draft = active?.drafts?[option.id]
            let days = state.flexibilityPlan.flatMap { $0.routineID == routine?.id && $0.isActive(now: now) ? $0.weekdays.count : nil }
            let tier = state.flexibilityPlan.flatMap { $0.routineID == routine?.id ? $0.resolvedTier : nil } ?? .maintain
            let dose = FlexibilityReasoning.dose(option, seconds: draft?.seconds ?? tier.holdSeconds, count: draft?.count, daysPerWeek: days, routine: routine, tier: tier)
            var reasons: [TrainingReason] = []
            let whole = namedStretch == nil && ["routine", "program", "sequence", "order", "each"].contains(where: q.contains)
            if let routine {
                reasons.append(FlexibilityReasoning.timing(routine))
                let sequence = FlexibilityReasoning.sequence(routine, catalog: catalog, optionIDs: ids)
                reasons += whole ? sequence : sequence.filter { $0.id == option.id }
                if whole {
                    reasons += (ids ?? []).compactMap { id in catalog.stretch(id).map { movement in
                        let choice = active?.drafts?[id]
                        return FlexibilityReasoning.dose(movement, seconds: choice?.seconds ?? tier.holdSeconds, count: choice?.count, daysPerWeek: days, routine: routine, tier: tier)
                    } }
                } else { reasons.append(dose) }
            } else { reasons.append(dose) }
            let label = draft == nil ? "Starting practice; adjust it in the movement guide." : "Your current practice settings; these are not a completion record."
            return (([routine?.name ?? option.name, label] + reasons.map { $0.title + ": " + $0.detail + "\nEvidence: " + $0.evidence }).joined(separator: "\n\n"), Array(Set(reasons.flatMap(\.sourceIDs))).sorted())
        }
        guard ["why", "order", "first", "superset", "pair", "rest", "target", "sets", "reps", "repetitions"].contains(where: q.contains) else { return nil }
        guard let context = SessionReasoning.context(state: state, now: now) else {
            if ["today", "this workout", "this session", "this target", "this exercise"].contains(where: q.contains) { return ("There is no active workout or upcoming unfinished session to explain. Choose or schedule a workout first; then I can explain its actual order, pairings and targets.", []) }
            return nil
        }
        let session = context.session
        let items = session.exercises.filter(SessionReasoning.included)
        let candidates = items.compactMap { item in catalog.exercise(item.exerciseID).map { (item, $0) } }
        let exact = candidates.filter { q.contains($0.1.name.lowercased()) }
        let scored = candidates.map { pair in (pair, aliases(for: pair.1).filter { containsPhrase($0, in: q) }.map(\.count).max() ?? 0) }
        let bestScore = scored.map { $0.1 }.max() ?? 0
        let named = exact.isEmpty ? scored.filter { bestScore > 0 && $0.1 == bestScore }.map { $0.0 } : exact
        // A muscle-specific question should not fall through to an unrelated whole-session answer.
        if named.isEmpty, !["this workout", "this session", "today", "whole"].contains(where: q.contains),
           MuscleGroup.allCases.contains(where: { containsPhrase($0.name.lowercased(), in: q) || ($0 == .chest && containsPhrase("pecs", in: q)) }) { return nil }
        if named.count > 1 && !q.contains("each") && !q.contains("whole") {
            return ("This session contains " + named.map { $0.1.name }.joined(separator: " and ") + ". Use the full exercise name to explain one of them, or ask ‘Why this workout?’ for the complete sequence.", [])
        }
        // A named library exercise outside this session should use the library explanation.
        if named.isEmpty, catalog.exercises.contains(where: { q.contains($0.name.lowercased()) || aliases(for: $0).contains(where: { containsPhrase($0, in: q) }) }) { return nil }
        let full = SessionReasoning.explain(session, state: state, catalog: catalog)
        let asksSelected = ["this exercise", "this target", "this weight"].contains(where: q.contains)
        let selected = named.first?.0.id ?? (asksSelected ? state.active?.selectedExerciseID : nil)
        if let id = selected, let step = full.steps.first(where: { $0.id == id }) {
            var seen = Set<String>()
            let sources = (step.reasons.filter { $0.id == "choice" }.flatMap(\.sourceIDs) + step.reasons.flatMap(\.sourceIDs) + ["exercise-order"]).filter { seen.insert($0).inserted }
            return (context.label + " · " + full.title + "\n" + full.summary + "\n\n" + step.text + "\n\n" + step.reasons.map { $0.title + " — evidence: " + $0.evidence }.joined(separator: "\n") + "\n\nOpen ‘Why this workout?’ to see how every exercise fits together.", sources)
        }
        if asksSelected && state.active?.selectedExerciseID == nil {
            return (context.label + " · " + full.title + ". No individual exercise is selected. Use an exercise name, or open ‘Why this workout?’ for the session explanation.", [])
        }
        if ["superset", "pair"].contains(where: q.contains) {
            var paired = full.overview.filter { $0.sourceIDs.contains("supersets") }
            if !items.contains(where: { $0.supersetGroup != nil }) {
                for i in candidates.indices {
                    for j in candidates.indices where j > i && candidates[i].0.completedSets.isEmpty && candidates[j].0.completedSets.isEmpty {
                        if planning.pairingAllowed(candidates[i].1, candidates[j].1) { paired.append(SessionReasoning.pairing(candidates[i].1, candidates[j].1)) }
                    }
                }
            }
            let suggestion = paired.count > 1 && !items.contains(where: { $0.supersetGroup != nil }) ? "\n\nThe pairs below are available options; none has been applied. Open Pair exercises to choose one." : ""
            return (context.label + " · " + full.title + suggestion + "\n\n" + paired.map { $0.title + ": " + $0.detail + "\n" + $0.evidence }.joined(separator: "\n\n"), ["supersets", "rest"])
        }
        if ["rest", "timer"].contains(where: q.contains) {
            return (context.label + " · " + full.title + "\n\n" + full.steps.map { $0.name + ": " + ($0.reasons.first { $0.id == "rest" }?.detail ?? "") }.joined(separator: "\n\n") + "\n\nThese are adjustable timers; research does not identify one exact best interval for you.", ["rest", "supersets"])
        }
        let overview = full.overview.filter { !["preparation", "week"].contains($0.id) }
        let body = full.steps.map { step in step.text }
        return (([context.label + " · " + full.title, full.summary] + overview.map { $0.title + ": " + $0.detail + "\nEvidence: " + $0.evidence } + body).joined(separator: "\n\n"), full.sourceIDs)
    }

    private func aliases(for exercise: Exercise) -> [String] {
        var values: [String] = []
        if exercise.pattern == "horizontalPress", exercise.name.lowercased().contains("bench") { values.append("bench press") }
        if exercise.pattern == "inclinePress" { values += ["incline press", "incline bench"] }
        if exercise.pattern == "squat", exercise.name.lowercased().contains("squat") { values += ["squat", "squats"] }
        if exercise.pattern == "hinge", exercise.name.lowercased().contains("romanian") { values += ["rdl", "romanian deadlift"] }
        if exercise.pattern == "kneeFlexion" { values += ["leg curl", "hamstring curl"] }
        if exercise.pattern == "kneeExtension" { values += ["leg extension", "knee extension"] }
        if exercise.pattern == "lateralRaise" { values += ["lateral raise", "lateral raises"] }
        return values
    }
    private func containsPhrase(_ phrase: String, in question: String) -> Bool {
        let normalized = question.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
        return (" " + normalized + " ").contains(" " + phrase + " ")
    }
}
