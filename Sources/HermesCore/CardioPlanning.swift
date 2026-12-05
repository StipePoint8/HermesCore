import Foundation

public extension PlanningEngine {
    /// One week of cardio around the lifting (research-cardio §C2–C4): Hard sessions on the template the
    /// lifter chose, ≥48 h after and never the day before priority leg work or a sport day, ≥48 h apart;
    /// a second Hard session only when lifting ≤3 days and the Hard share stays ≤25 %; one long Easy or
    /// Steady session; Easy days grow +10–15 % a week to their cap; maintenance and interference cut back.
    func planCardioWeek(_ sessions: inout [ScheduledSession], profile: UserProfile, history: [WorkoutRecord], maintenance: Bool, calendar: Calendar, start: Date) {
        let cardioDays = sessions.indices.filter { sessions[$0].session.kind == .cardio }
        guard !cardioDays.isEmpty else { return }
        let preferences = profile.cardioPreferences ?? CardioPreferences()
        let dose = Self.dose(for: profile, history: history, on: start)
        let interference = CardioRules.interference(history: history, engine: self, now: start)
        let cardioMaintenance = CardioRules.maintenance(history: history, flag: profile.cardioMaintenance == true, now: start)
        let hardAllowed = ReadinessScreen.hardAllowed(profile) && !maintenance && (preferences.weeklyIntervals ?? true) && dose == .full
        let strengthDays = sessions.filter { $0.session.kind == .strength }.count
        let wanted = hardAllowed ? CardioRules.hardSessions(strengthDays: strengthDays, cardioDays: cardioDays.count, interference: interference, maintenance: cardioMaintenance) : 0
        var hardIndices: [Int] = []
        if wanted >= 1, let first = intervalDayIndex(sessions, profile: profile, maintenance: maintenance, calendar: calendar, dose: dose) { hardIndices.append(first) }
        if wanted >= 2, let first = hardIndices.first,
           let second = intervalDayIndex(sessions, profile: profile, maintenance: maintenance, calendar: calendar, dose: dose, excluding: [first]),
           abs(sessions[second].date.timeIntervalSince(sessions[first].date)) >= 48 * 3600 {
            hardIndices.append(second)
        }
        // A running Hard session moves to the bike or rower while interference is flagged.
        let nonImpact = preferences.available.first { [.cycling, .rowing, .airBike, .skiErg, .elliptical].contains($0) }
        for (n, index) in hardIndices.enumerated() {
            var cardio = sessions[index].session.cardioPreferences ?? preferences
            if interference, [.running, .treadmill].contains(cardio.mode), let other = nonImpact { cardio.preferred = other }
            let template: HardTemplate = cardioMaintenance ? .oneMinute : n == 0 ? (profile.hardTemplate ?? .fourByFour) : (profile.hardTemplate == .thirtyFifteen ? .fourByFour : .thirtyFifteen)
            let level = cardioMaintenance ? 0 : HardProgression.level(template, history: history, hold: interference, now: start)
            sessions[index].session.cardioPreferences = cardio
            sessions[index].session.cardioFormat = .intervals
            sessions[index].session.hardTemplate = template
            sessions[index].session.hardLevel = level
            sessions[index].session.title = "Interval " + cardio.mode.activity
            sessions[index].session.minutes = template.totalMinutes(level: level)
            sessions[index].session.focus = CardioProgramming.hardAdvice(template: template, level: level, preferences: cardio, interference: interference).detail
        }
        let rest = cardioDays.filter { !hardIndices.contains($0) }
        // Weekly long Easy/Steady session: the remaining cardio day furthest from the Hard days.
        let longIndex = rest.max { a, b in
            let da = hardIndices.map { abs(sessions[a].date.timeIntervalSince(sessions[$0].date)) }.min() ?? 0
            let db = hardIndices.map { abs(sessions[b].date.timeIntervalSince(sessions[$0].date)) }.min() ?? 0
            return da != db ? da < db : sessions[a].date < sessions[b].date
        }
        let lastEasy = history.filter { $0.session.kind == .cardio && $0.session.cardioFormat == nil && $0.session.longEasy != true }.max { $0.endedAt < $1.endedAt }?.cardioMinutes
        let lastLong = history.filter { $0.session.longEasy == true }.max { $0.endedAt < $1.endedAt }?.cardioMinutes
        for index in rest {
            let cardio = sessions[index].session.cardioPreferences ?? preferences
            let walking = [.walking].contains(cardio.mode)
            let strengthCap = cardio.priority == .strength ? 60 : 90
            if index == longIndex && !cardioMaintenance {
                // A cardio-day length the lifter chose wins when it is long enough to be the long session.
                let chosen = cardio.standaloneMinutes.flatMap { $0 >= 45 ? $0 : nil }
                let base = chosen ?? (walking ? CardioRules.longWalkMinutes : CardioRules.longEasyMinutes)
                sessions[index].session.longEasy = true
                sessions[index].session.minutes = CardioRules.nextDuration(last: lastLong, base: base, cap: walking ? 90 : min(strengthCap, 60))
                sessions[index].session.title = "Long easy " + cardio.mode.activity
                sessions[index].session.focus = CardioProgramming.longEasyAdvice(preferences: cardio, minutes: sessions[index].session.minutes).detail
            } else {
                let base = cardioMaintenance ? 20 : cardio.cardioDayMinutes
                sessions[index].session.minutes = cardioMaintenance ? 20 : CardioRules.nextDuration(last: lastEasy, base: base, cap: min(strengthCap, max(base, 60)))
                sessions[index].session.focus = CardioProgramming.advice(preferences: cardio, session: sessions[index].session).detail + (cardioMaintenance ? " " + CardioRules.maintenanceCopy : "")
            }
        }
        // Distribution: at most 25 % of planned cardio minutes Hard; otherwise the second Hard goes Steady.
        if hardIndices.count == 2 {
            let hard = hardIndices.map { sessions[$0].session.hardTemplate!.hardMinutes(level: sessions[$0].session.hardLevel ?? 0) }.reduce(0, +)
            let total = cardioDays.map { Double(sessions[$0].session.minutes) }.reduce(0, +) + Double(sessions.filter { $0.session.kind == .strength }.count * preferences.minutes)
            if !CardioRules.hardShareOK(hardMinutes: hard, totalMinutes: total) {
                let i = hardIndices[1]
                sessions[i].session.cardioFormat = nil; sessions[i].session.hardTemplate = nil; sessions[i].session.hardLevel = nil
                sessions[i].session.minutes = 30
                sessions[i].session.title = "Steady " + (sessions[i].session.cardioPreferences ?? preferences).mode.activity
                sessions[i].session.focus = "Steady 30 min: short sentences, effort 4–6. The second Hard session is Steady this week so Hard minutes stay at a quarter of your cardio or less."
            }
        }
    }
}

public extension CardioProgramming {
    static func hardAdvice(template: HardTemplate, level: Int, preferences p: CardioPreferences, interference: Bool) -> TrainingReason {
        let structure: String
        switch template {
        case .fourByFour: structure = "Warm up for 10 minutes, building to steady, with three 20-second surges. Then \(template.levelLabel(level)) hard (a few words at a time, effort 7–8 of 10) with 3 minutes easy between. Cool down for 5 minutes. It progresses from 4 × 4 minutes to 5 × 4, then 5 × 4 at effort 8.5, then 6 × 4."
        case .thirtyFifteen: structure = "Warm up 10 min with 3 surges. Then \(template.levelLabel(level)): 30 s Hard, 15 s Easy, 3 min Easy between blocks. Cool down 5 min."
        case .oneMinute: structure = "Warm up 10 min with 3 surges. Then \(template.levelLabel(level)), 1 min Hard and 1 min Easy. Cool down 5 min."
        case .sprint: structure = "Warm up 8 min with 3 surges. Then \(template.levelLabel(level)), 3 min Easy between. Cool down 4 min. All-out means all-out; keep it on a bike or rower."
        case .stairSnacks: structure = "60 steps as fast as you safely can, three times a day, 1–4 h apart. Maintenance only."
        }
        let detail = "\(template.rawValue) \(p.mode.place). " + structure + " One hard session a week (two only if you lift 3 days or fewer), at least 48 hours after heavy legs and never the day before. If a leg lift stalls twice, this is the first thing cut." + (interference ? " Your leg lifts stalled while cardio rose, so this week stays at one hard session on a non-impact machine, at the same level for two weeks." : "") + " " + zoneTwoNote + " " + HardTemplate.stopRule
        return .init(id: "cardio-intervals", title: "Why this Hard session", detail: detail, evidence: "4 × 4 at 90–95 % HRmax raised VO2max more than steady work in 8 weeks; 30/15 blocks matched or beat 4 × 5 at the same effort; long work intervals accumulate the most time near VO2max. Trials mostly used untrained or endurance-trained people; in trained lifters, endurance work in the same session cut leg-strength gains, which is why this sits on its own day.", sourceIDs: template.sourceIDs + intervalSourceIDs.filter { !template.sourceIDs.contains($0) })
    }
    static func longEasyAdvice(preferences p: CardioPreferences, minutes: Int) -> TrainingReason {
        .init(id: "cardio-long", title: "Your long easy session", detail: "\(minutes) minutes easy \(p.mode.place). Keep it conversational: you can talk in full sentences, effort 3–5 out of 10. The first few minutes are your warm-up. At least three quarters of your cardio should be Easy or Steady, and this session carries most of it. A cool-down is optional.", evidence: "In recreational athletes, pyramidal and polarized distributions gave similar fitness gains; most minutes are easy in both. Cool-downs did not reduce soreness or injury.", sourceIDs: ["tid-ipd-2025", "tid-recreational-runners", "cool-down"])
    }
}
