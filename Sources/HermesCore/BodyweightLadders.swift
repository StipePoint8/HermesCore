import Foundation

/// Fixed-load progression (research-bodyweight §B): reps → harder rung → added load.
/// Start a new rung at 5 or more reps per set (3 for Nordics and one-arm work); add a rep per set while sets end at
/// 2 reps in reserve or fewer; promote when the rung's target is met at ≤2 RIR on two consecutive
/// sessions, or on any set above 30 reps at ≤2 RIR; demote after two sessions below the floor or pain
/// above 3/10. Isometrics promote when the time target is met twice.
public enum LadderEngine {
    public static let travelKit: Set<String> = ["bands", "suspension", "pullup-bar", "sliders"]
    public static let sourceIDs = ["low-load-failure", "low-load-floor", "pushup-progression-strength", "bodyweight-squat-ladder", "inverted-row", "nordic-dose-2025"]

    public struct Decision: Sendable {
        public let exercise: Exercise
        public let reps: Int
        public let reserve: Int
        public let reason: String
        public let rule: String
        public let moved: Int
    }

    /// Rungs on one track the profile can do, easiest first. Power-only rungs (no promotion target) are skipped.
    public static func rungs(_ track: String, available: [Exercise]) -> [Exercise] {
        available.filter { $0.ladder?.trackKey == track && $0.ladder?.promoteAt != nil }.sorted { ($0.ladder!.level, $0.ladderOnly == true ? 1 : 0) < ($1.ladder!.level, $1.ladderOnly == true ? 1 : 0) }
    }
    static func sessions(of exerciseID: String, history: [WorkoutRecord]) -> [[SetResult]] {
        history.sorted { $0.endedAt > $1.endedAt }.compactMap { record in
            record.session.exercises.first { $0.exerciseID == exerciseID && !$0.completedSets.isEmpty }.map { $0.sets.compactMap(\.actual) }
        }
    }
    static func met(_ sets: [SetResult], _ c: LadderInfo.Criterion?, hold: Bool) -> Bool {
        guard let c, sets.count >= c.sets else { return false }
        let needed = hold ? (c.seconds ?? c.reps ?? 0) : (c.reps ?? c.seconds ?? 0)
        return sets.prefix(c.sets).allSatisfy { $0.reps >= needed && ($0.effectiveReserve ?? 0) <= 2 }
    }
    static func below(_ sets: [SetResult], _ c: LadderInfo.Criterion?, hold: Bool) -> Bool {
        guard let c else { return false }
        let needed = hold ? (c.seconds ?? c.reps ?? 0) : (c.reps ?? c.seconds ?? 0)
        return sets.filter { $0.reps >= needed }.count < c.sets
    }
    static func isNordic(_ e: Exercise) -> Bool { e.ladder?.family == "kneeFlexion" && (e.ladder?.level ?? 0) >= 5 }
    static func isOneArm(_ e: Exercise) -> Bool { e.id.hasPrefix("one-arm") || e.id.hasPrefix("archer") || e.id.hasPrefix("typewriter") }
    /// Light rungs (15+ reps) must end at 0–2 reps in reserve (target 1); hard rungs at 1–3 (target 2).
    public static func reserve(for e: Exercise) -> Int { e.repHigh >= 15 ? 1 : 2 }

    /// The rung for a track today, from history: same rung, one up, one down, or the start rung.
    public static func current(track: String, available: [Exercise], history: [WorkoutRecord], pain: [PainReport] = [], startLevel: Int, maxLevel: Int? = nil, now: Date = Date(), allowMove: Bool = true) -> Decision? {
        let ladder = rungs(track, available: available).filter { maxLevel == nil || $0.ladder!.level <= maxLevel! }
        guard !ladder.isEmpty else { return nil }
        let trackIDs = Set(available.filter { $0.ladder?.trackKey == track }.map(\.id))
        let lastUsed = history.sorted { $0.endedAt > $1.endedAt }.lazy.compactMap { r in r.session.exercises.first { trackIDs.contains($0.exerciseID) && !$0.completedSets.isEmpty }?.exerciseID }.first
        func nearest(_ level: Int) -> Exercise { ladder.last { $0.ladder!.level <= level } ?? ladder.first! }
        guard let lastID = lastUsed, let last = available.first(where: { $0.id == lastID }) else {
            let start = nearest(startLevel)
            return Decision(exercise: start, reps: startReps(start), reserve: reserve(for: start), reason: "Start of this ladder: \(start.name). Add a rep per set while every set ends at 2 reps in reserve or fewer.", rule: "New rung: \(start.name).", moved: 0)
        }
        let rung = ladder.contains { $0.id == last.id } ? last : nearest(last.ladder?.level ?? startLevel)
        let info = rung.ladder!
        let hold = rung.isHold
        let past = sessions(of: rung.id, history: history)
        let painful = pain.contains { $0.exerciseID == rung.id && $0.score > 3 && now.timeIntervalSince($0.date) <= 14 * 86400 }
        let over30 = past.first?.contains { !hold && $0.reps > 30 && ($0.effectiveReserve ?? 0) <= 2 } == true
        let promote = over30 || (past.count >= 2 && met(past[0], info.promoteAt, hold: hold) && met(past[1], info.promoteAt, hold: hold))
        let demote = painful || (past.count >= 2 && below(past[0], info.demoteBelow, hold: hold) && below(past[1], info.demoteBelow, hold: hold))
        if !allowMove && (promote || demote) {
            let reps = min(rung.repHigh, past.first?.map { $0.reps }.min() ?? startReps(rung))
            return Decision(exercise: rung, reps: reps, reserve: reserve(for: rung), reason: promote ? "Target met: the next plan moves you up a rung. Repeat \(rung.name) today." : "Below the floor twice: the next plan steps down a rung.", rule: promote ? "Ready for the next rung." : "Next plan steps down a rung.", moved: 0)
        }
        if demote, let lower = ladder.last(where: { $0.ladder!.level < info.level }) {
            return Decision(exercise: lower, reps: max(startReps(lower), lower.repLow), reserve: reserve(for: lower), reason: painful ? "Pain above 3/10 on \(rung.name): step down to \(lower.name) and build back." : "Two sessions under \(info.demoteBelow?.sets ?? 3) × \(info.demoteBelow?.reps ?? info.demoteBelow?.seconds ?? 5) on \(rung.name): step down to \(lower.name).", rule: "Down a rung: \(lower.name).", moved: -1)
        }
        if promote {
            if let higher = ladder.first(where: { $0.ladder!.level > info.level }) {
                return Decision(exercise: higher, reps: startReps(higher), reserve: reserve(for: higher), reason: over30 ? "A set above 30 reps means the rung is too light. Move to \(higher.name)." : "Target met twice on \(rung.name). Move up to \(higher.name).", rule: "Up a rung: \(higher.name).", moved: 1)
            }
            let reps = min(rung.repHigh, (past.first?.map(\.reps).min() ?? rung.repLow))
            return Decision(exercise: rung, reps: reps, reserve: reserve(for: rung), reason: "Top of this ladder. Keep the reps and add load: a backpack or vest of 2.5–5 kg, or a band.", rule: "Top rung: add 2.5–5 kg or a band.", moved: 0)
        }
        let lastSets = past.first ?? []
        let step = hold ? 5 : (lastSets.allSatisfy { ($0.effectiveReserve ?? 0) <= 2 } ? 1 : 2)
        let base = lastSets.map { $0.reps }.min() ?? startReps(rung)
        let reps = min(hold ? rung.repHigh : max(rung.repHigh, info.promoteAt?.reps ?? rung.repHigh), base + step)
        return Decision(exercise: rung, reps: reps, reserve: reserve(for: rung), reason: "\(rung.name): +\(step)\(hold ? " s" : " rep") per set. Promotion at \(info.promoteAt.map { "\($0.sets) × \($0.reps ?? $0.seconds ?? 0)\(hold ? " s" : "")" } ?? "the top of the range") on two sessions in a row.", rule: "Same rung, +\(step)\(hold ? " s" : "") per set.", moved: 0)
    }
    static func startReps(_ e: Exercise) -> Int {
        if e.isHold { return e.repLow }
        return isNordic(e) || isOneArm(e) ? 3 : max(5, e.repLow)
    }
    /// Nordic introduction: first two exposures 2 × 3–5 assisted, then 2–3 × 4–6 for weeks 3–6.
    public static func nordicExposures(history: [WorkoutRecord], catalog: Catalog) -> Int {
        history.filter { r in r.session.exercises.contains { e in !e.completedSets.isEmpty && catalog.exercise(e.exerciseID).map(isNordic) == true } }.count
    }
}

/// The experienced bodyweight day (research-bodyweight §C): A squat ↔ push, B row ↔ knee flexion,
/// C hip extension ↔ calf, D trunk, E pull-up ladder when a bar exists. Two bodyweight days a week
/// alternate emphasis. 60–90 s within pairs, 2–3 min between blocks, about 20–24 hard sets.
public enum BodyweightDay {
    public struct Slot: Sendable { public let block: String; public let track: String; public let sets: Int; public let startLevel: Int; public let maxLevel: Int? }
    public static let pairRest = 75
    public static let blockRest = 150
    public static func slots(dayB: Bool, minutes: Int, hasBar: Bool, hasDipBars: Bool, experience: Experience, nordicIntro: Bool) -> [Slot] {
        let long = minutes >= 60, short = minutes < 40
        let a = long ? 4 : 3
        let start: (Int, Int) -> Int = { regular, other in experience == .regular ? regular : other }
        var slots: [Slot] = [
            Slot(block: "A", track: "squat:squat", sets: a, startLevel: dayB ? 6 : start(6, 5), maxLevel: dayB ? 7 : nil),
            Slot(block: "A", track: dayB && hasDipBars ? "dip:dip" : "push:push", sets: a, startLevel: dayB && hasDipBars ? start(5, 3) : start(6, 4), maxLevel: nil),
            Slot(block: "B", track: dayB && hasBar ? "pull:pull" : "row:row", sets: 3, startLevel: dayB && hasBar ? start(6, 4) : start(3, 2), maxLevel: nil),
            Slot(block: "B", track: "kneeFlexion:kneeFlexion", sets: nordicIntro ? 2 : 3, startLevel: dayB ? 4 : (nordicIntro ? 5 : start(5, 3)), maxLevel: dayB ? 4 : (nordicIntro ? 5 : nil)),
            Slot(block: "C", track: "hinge:hinge", sets: short ? 2 : 3, startLevel: dayB ? 5 : start(4, 3), maxLevel: nil),
            Slot(block: "C", track: "calf:calf", sets: short ? 2 : 3, startLevel: start(3, 2), maxLevel: 4),
            Slot(block: "D", track: dayB ? (hasBar ? "trunk:flexion" : "trunk:extension") : "trunk:antiExtension", sets: 2, startLevel: dayB ? (hasBar ? 5 : 2) : 2, maxLevel: nil)
        ]
        if !dayB && !short { slots.append(Slot(block: "D", track: "trunk:lateral", sets: 2, startLevel: start(2, 1), maxLevel: 5)) }
        if hasBar && !dayB && long { slots.append(Slot(block: "E", track: "pull:pull", sets: short ? 2 : 3, startLevel: start(6, 4), maxLevel: nil)) }
        return slots
    }
    /// Every 4–6 weeks the first set of the push and row slots becomes a max-reps test on the anchor rung.
    public static let anchors = ["push:push": "push-up", "row:row": "table-row"]
    public static func amrapDue(history: [WorkoutRecord], anchor: String, now: Date = Date()) -> Bool {
        let tests = history.filter { r in r.session.exercises.contains { $0.exerciseID == anchor && $0.sets.contains { $0.role == .amrap && $0.actual != nil } } }
        guard let last = tests.map(\.endedAt).max() else { return history.filter { $0.session.bodyweightOnly == true }.count >= 4 }
        return now.timeIntervalSince(last) >= 35 * 86400
    }
    public static let finisher = "Optional finisher, 4–8 min, only with no heavy leg session in the next 24 h: 8 × 20 s on / 10 s off of burpees, mountain climbers, squat jumps and jumping jacks."
}

public extension PlanningEngine {
    /// The experienced bodyweight day built from ladder rungs (see `BodyweightDay`).
    func bodyweightSession(profile: UserProfile, history: [WorkoutRecord], priorSessions: [TrainingSession], date: Date, deload: Bool, pain: [PainReport]) -> TrainingSession {
        let available = catalog.available(to: profile)
        let dayB = priorSessions.filter { $0.bodyweightOnly == true }.count % 2 == 1
        let hasBar = available.contains { $0.id == "pull-up" || $0.id == "chin-up" }
        let hasDip = available.contains { ["parallel-bar-dip", "ring-dip"].contains($0.id) }
        let exposures = LadderEngine.nordicExposures(history: history, catalog: catalog)
        let slots = BodyweightDay.slots(dayB: dayB, minutes: profile.sessionMinutes, hasBar: hasBar, hasDipBars: hasDip, experience: profile.experience, nordicIntro: exposures < 4)
        var items: [WorkoutExercise] = []
        var groups: [String: UUID] = [:]
        for slot in slots {
            let pool = available.filter { e in !items.contains { $0.exerciseID == e.id } }
            guard let d = LadderEngine.current(track: slot.track, available: pool, history: history, pain: pain, startLevel: slot.startLevel, maxLevel: slot.maxLevel, now: date) else { continue }
            var sets = deload ? DeloadRules.setCount(slot.sets) : slot.sets
            var reps = d.reps
            var reason = d.reason
            if LadderEngine.isNordic(d.exercise) && exposures < 4 {
                // Nordic introduction: 2 × 3–5 for the first two exposures, then 2–3 × 4–6; never to collapse.
                sets = 2; reps = exposures < 2 ? 3 : 5
                reason = "Nordic introduction (exposure \(exposures + 1) of 4): 2 × \(reps) with a 3–5-s lowering, stopping before you collapse. " + reason
            }
            let lastAdded = d.exercise.loadKind == .added ? history.sorted { $0.endedAt > $1.endedAt }.lazy.compactMap { $0.session.exercises.first { $0.exerciseID == d.exercise.id }?.completedSets.first?.loadKg }.first : nil
            let sources = (d.exercise.sourceIDs + LadderEngine.sourceIDs).filter { catalog.sources([$0]).count == 1 }
            var item = WorkoutExercise(exerciseID: d.exercise.id, sets: sets, target: SetTarget(loadKg: d.exercise.loadKind == .added ? (lastAdded ?? 0) : 0, reps: reps, repsInReserve: d.reserve), reason: reason, sourceIDs: Array(NSOrderedSet(array: sources)).compactMap { $0 as? String }, setup: "Bodyweight session")
            item.rule = d.rule; item.selectionRole = slot.track; item.restSeconds = BodyweightDay.pairRest
            if ["A", "B", "C"].contains(slot.block) {
                let group = groups[slot.block] ?? UUID(); groups[slot.block] = group; item.supersetGroup = group
            }
            // The last set of the A block goes to 0–1 reps in reserve.
            if slot.block == "A", let last = item.sets.indices.last { item.sets[last].revisions.append(TargetRevision(target: SetTarget(loadKg: item.sets[last].target.loadKg, reps: reps, repsInReserve: min(1, d.reserve)), reason: "Last set of the block: 0–1 reps in reserve.", date: date)) }
            item.programmingReason = "Bodyweight day \(dayB ? "B" : "A"), block \(slot.block)" + (["A", "B", "C"].contains(slot.block) ? ": paired, 60–90 s between the two, 2–3 min after the block." : ".")
            items.append(item)
        }
        // Max-reps check every 4–6 weeks on the anchor rungs (push-up, table row).
        for (track, anchorID) in BodyweightDay.anchors where BodyweightDay.amrapDue(history: history, anchor: anchorID, now: date) {
            guard let index = items.firstIndex(where: { $0.selectionRole == track }), let anchor = available.first(where: { $0.id == anchorID }) else { continue }
            if items[index].exerciseID == anchorID { items[index].sets[0].role = .amrap; continue }
            var test = WorkoutExercise(exerciseID: anchor.id, sets: 1, target: SetTarget(loadKg: 0, reps: anchor.repHigh, repsInReserve: 0), reason: "Max-reps test on \(anchor.name): one set to a clean failure, logged as your benchmark for this ladder.", sourceIDs: ["pushup-progression-strength"].filter { catalog.sources([$0]).count == 1 }, setup: "Bodyweight session")
            test.sets[0].role = .amrap; test.selectionRole = track + ":test"; test.rule = "Max-reps test: every 4–6 weeks."; test.restSeconds = BodyweightDay.blockRest
            if items[index].sets.count > 1 { items[index].sets.removeFirst() }
            items.insert(test, at: index)
        }
        Self.assignRamps(&items, catalog: catalog, goal: profile.goal, profile: profile)
        var focus = "Bodyweight day \(dayB ? "B: dip or pull-up, split squat or step-up, single-leg RDL and hip thrust" : "A: pistol or shrimp, push ladder, Nordic, hip thrust"). Each slot is a rung on a ladder: add a rep per set while sets end at 2 reps in reserve or fewer; move up a rung after hitting the target twice; move down after two sessions under the floor or pain above 3/10. Light rungs only count near failure (0–2 reps left)."
        if profile.travelKit != true { focus += " Rows use a towel over a door or a sturdy table; add the travel kit (bands, straps, doorway bar, sliders) in Preferences for suspension rows, pull-ups and assisted Nordics." }
        var result = TrainingSession(title: "Bodyweight " + (dayB ? "B" : "A"), exercises: items, minutes: profile.sessionMinutes, focus: focus)
        result.bodyweightOnly = true
        result.cardioPreferences = profile.cardioPreferences ?? CardioPreferences()
        return result
    }

    /// First-ever Nordic at least 72 h before a heavy lower-body day; a finisher only with no heavy
    /// leg session in the next 24 h.
    func spaceBodyweightDays(_ sessions: inout [ScheduledSession], profile: UserProfile, history: [WorkoutRecord], calendar: Calendar) {
        func legPriority(_ s: TrainingSession) -> Bool {
            s.kind == .strength && s.bodyweightOnly != true && s.exercises.prefix(2).contains { catalog.exercise($0.exerciseID).map { !$0.muscleInvolvement.direct.isDisjoint(with: [.quads, .hamstrings, .glutes]) } ?? false }
        }
        let firstNordic = LadderEngine.nordicExposures(history: history, catalog: catalog) == 0
        for i in sessions.indices where sessions[i].session.bodyweightOnly == true {
            let day = sessions[i].date
            let snapshot = sessions
            func heavyWithin(_ hours: Double) -> Bool { snapshot.contains { $0.date > day && $0.date.timeIntervalSince(day) <= hours * 3600 && legPriority($0.session) } }
            if firstNordic, heavyWithin(72), let n = sessions[i].session.exercises.firstIndex(where: { catalog.exercise($0.exerciseID).map(LadderEngine.isNordic) == true }) {
                let available = catalog.available(to: MixedTraining.bodyweightProfile(profile))
                if let d = LadderEngine.current(track: "kneeFlexion:kneeFlexion", available: available.filter { e in !sessions[i].session.exercises.contains { $0.exerciseID == e.id } }, history: history, startLevel: 4, maxLevel: 4) {
                    var item = sessions[i].session.exercises[n]
                    item = WorkoutExercise(exerciseID: d.exercise.id, sets: 3, target: SetTarget(loadKg: 0, reps: d.reps, repsInReserve: d.reserve), reason: "Your first Nordic belongs at least 72 h before a heavy leg day; this week uses \(d.exercise.name). " + d.reason, sourceIDs: item.sourceIDs, setup: "Bodyweight session")
                    item.supersetGroup = sessions[i].session.exercises[n].supersetGroup; item.selectionRole = "kneeFlexion:kneeFlexion"; item.restSeconds = BodyweightDay.pairRest; item.rule = d.rule
                    sessions[i].session.exercises[n] = item
                }
            }
            if sessions[i].session.minutes >= 45 && !heavyWithin(24) && !sessions[i].session.focus.contains("finisher") {
                sessions[i].session.focus += " " + BodyweightDay.finisher
            }
        }
    }
}
