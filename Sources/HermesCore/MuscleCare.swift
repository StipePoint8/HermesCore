import Foundation

public struct MuscleCareAdvice: Sendable {
    public let title: String
    public let detail: String
    public let shouldReviewSymptoms: Bool
    public let suggestLessWork: Bool
    public let loggedSets: Int
}

public enum MuscleCare {
    public static func advice(target: MuscleTarget, state: AppState, catalog: Catalog, now: Date = Date()) -> MuscleCareAdvice {
        let check = state.anatomyCheckIns?[target.id]
        let groupCheck = target.group.flatMap { state.muscleCheckIns?[$0.rawValue] }
        let current = [check, groupCheck].compactMap { $0 }.filter { $0.isToday(now: now) }
        let relevantIDs = Set(target.exercises.map(\.exerciseID))
        var seen = Set<UUID>()
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        let sessions = state.history.map(\.session) + (state.active.map { [$0.session] } ?? [])
        let count = sessions.flatMap(\.exercises).filter { relevantIDs.contains($0.exerciseID) }.flatMap(\.sets).filter {
            guard let actual = $0.actual, actual.reps > 0, actual.loggedAt >= start, actual.loggedAt <= now else { return false }
            return seen.insert($0.id).inserted
        }.count
        if current.contains(where: { $0.feeling == .painful }) {
            return .init(title: "Review this discomfort first", detail: "You reported pain in this area today. A selected muscle locates your report; it does not identify the cause. Check symptoms before choosing more loading or a stretch.", shouldReviewSymptoms: true, suggestLessWork: true, loggedSets: count)
        }
        if current.contains(where: { $0.feeling == .sore || $0.feeling == .fatigued }) {
            return .init(title: "Keep today's choice comfortable", detail: "Your check-in reports soreness or fatigue. Consider less work and reassess movement quality. Stretching is optional for a range goal; it does not prove that this area has recovered.", shouldReviewSymptoms: false, suggestLessWork: true, loggedSets: count)
        }
        return .init(title: count == 0 ? "Build a useful baseline" : "Use your records, then check how you feel", detail: count == 0 ? "There are no related working sets logged in the last seven days. Unlogged activity is unknown, so this does not establish an underworked muscle. Choose an option for your goal rather than adding work to fill a score." : "\(count) related working sets are logged in the last seven days. These include shared muscle roles and do not measure isolated workload, muscle growth or recovery.", shouldReviewSymptoms: false, suggestLessWork: false, loggedSets: count)
    }
}

public enum SymptomConcern: String, CaseIterable, Identifiable, Sendable {
    case discomfort = "Pain or discomfort", back = "Back discomfort", posture = "Rounded back or posture"
    public var id: String { rawValue }
}
public struct RecoveryAdvice: Sendable {
    public let title: String
    public let detail: String
    public let suggestsLighterTraining: Bool
    public let needsSymptomReview: Bool
    public let sourceIDs: [String]
}
public enum RecoveryGuide {
    public static func advice(state: AppState, engine: PlanningEngine, now: Date = Date()) -> RecoveryAdvice {
        let checks = Array((state.anatomyCheckIns ?? [:]).values) + Array((state.muscleCheckIns ?? [:]).values)
        let today = checks.filter { $0.isToday(now: now) }
        let feeling = state.dailyCheckIn.flatMap { Calendar.current.isDate($0.date, inSameDayAs: now) && $0.date <= now ? $0.feeling : nil }
        if feeling == .pain || feeling == .unwell || state.active?.readiness.shouldPause == true || today.contains(where: { $0.feeling == .painful }) {
            return .init(title: "Review symptoms before training", detail: "Your current check-in includes pain or illness. Read the safety information and seek individual advice; a lighter week does not establish that loading the area is appropriate.", suggestsLighterTraining: false, needsSymptomReview: true, sourceIDs: ["msk-assessment", "overload-recovery"])
        }
        if let insight = engine.insights(for: state, now: now).first(where: { $0.kind == .recovery }) {
            return .init(title: "Consider a lighter period", detail: insight.detail + " A short reduction is an option to review, not a diagnosis of overtraining.", suggestsLighterTraining: true, needsSymptomReview: false, sourceIDs: ["overload-recovery", "deload"])
        }
        if feeling == .tired || today.contains(where: { $0.feeling == .fatigued || $0.feeling == .sore }) || state.active?.readiness == .lighter {
            return .init(title: "Consider an easier day", detail: "You reported sore, fatigued or tired. Keep the plan with 3 reps in reserve and drop the last set if it drags; one sore day is not a reason for a week off.", suggestsLighterTraining: true, needsSymptomReview: false, sourceIDs: ["overload-recovery", "deload"])
        }
        return .init(title: "Nothing in your log calls for a lighter week.", detail: "Deloads here are triggered by two sessions in a row with reps down at 1 rep or less in reserve, by soreness lasting more than 3 days, or by you. Time alone never triggers one.", suggestsLighterTraining: false, needsSymptomReview: false, sourceIDs: ["deload"])
    }
    public static func powerAdvice(state: AppState, engine: PlanningEngine, now: Date = Date()) -> String {
        let recovery = advice(state: state, engine: engine, now: now)
        if recovery.needsSymptomReview { return "Review the reported pain or illness before choosing explosive work. Box jumps are not a response to a painful muscle." }
        if recovery.suggestsLighterTraining { return "Your current recovery signals favour reviewing the workload, not adding jumps. Plan explosive practice for a day when you can move and land well." }
        if state.active?.loggedSets ?? 0 > 0 { return "You have already logged work in this session. That alone cannot tell us whether you are fatigued or potentiated. Do not add box jumps just because the session has been long; review readiness and plan a small amount of power practice deliberately." }
        if state.profile?.experience != .regular { return "If faster force production is a goal, first learn controlled landings and basic movement with suitable supervision. A beginner should not be given box jumps simply because a muscle is labelled fast-twitch." }
        return "If jumping power is your goal and you are comfortable with landing, countermovement jumps or a suitably low box jump are options to review. Practise a few high-quality efforts early after preparation, with ample recovery, and stop as speed or landing quality falls. This is a coaching approach, not a measured fibre-type prescription or a recommendation triggered by months in the gym."
    }
}
