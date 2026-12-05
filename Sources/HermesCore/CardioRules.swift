import Foundation

/// Easy / Steady / Hard / Max replaces Light / Moderate / Vigorous in the picker. The talk test decides;
/// the 0–10 effort number is logged beside it; heart rate is a display, never a gate.
public enum CardioZone: String, Codable, CaseIterable, Identifiable, Sendable {
    case easy = "Easy", steady = "Steady", hard = "Hard", max = "Max"
    public var id: String { rawValue }
    public var talk: String {
        switch self {
        case .easy: "Full sentences"
        case .steady: "Short sentences"
        case .hard: "A few words"
        case .max: "No talking (sprints only)"
        }
    }
    public var effort: ClosedRange<Int> {
        switch self { case .easy: 2...3; case .steady: 4...6; case .hard: 7...8; case .max: 9...10 }
    }
    /// Heart-rate-reserve band shown with "±10 bpm"; Max has none.
    public var reserveBand: ClosedRange<Double>? {
        switch self { case .easy: 0.50...0.65; case .steady: 0.65...0.80; case .hard: 0.85...0.95; case .max: nil }
    }
    public var defaultEffort: Int { switch self { case .easy: 3; case .steady: 5; case .hard: 8; case .max: 9 } }
    /// WHO ring: Easy counts as moderate when brisk (effort 3+), Steady is moderate (vigorous from
    /// effort 6), Hard and Max count double.
    public func ringIntensity(effort: Int?) -> AerobicIntensity {
        let e = effort ?? defaultEffort
        switch self {
        case .easy: return e >= 3 ? .moderate : .light
        case .steady: return e >= 6 ? .vigorous : .moderate
        case .hard, .max: return .vigorous
        }
    }
    public var cue: String { "\(talk) · effort \(effort.lowerBound)–\(effort.upperBound) of 10" }
}

public extension CardioEntry {
    /// Logging path for the zone picker: the WHO ring intensity is derived from zone and effort.
    init(id: UUID = UUID(), mode: CardioMode, minutes: Double, zone: CardioZone, effort: Int?, timing: CardioTiming, distanceKm: Double? = nil) {
        self.init(id: id, mode: mode, minutes: minutes, intensity: zone.ringIntensity(effort: effort), timing: timing)
        self.zone = zone; self.effortScore = effort.map { max(0, min(10, $0)) }; self.distanceKm = distanceKm
    }
}

/// HRmax 208 − 0.7·age (211 − 0.64·age from 50), replaced by the highest 30-s heart rate from any
/// logged Hard session; zones as heart-rate-reserve bands, ±10 bpm.
public enum HeartRate {
    public static let sourceIDs = ["hrmax-tanaka", "hrmax-hunt", "hrmax-equations-2025", "watch-accuracy-living"]
    public static func estimatedMax(age: Int) -> Int { Int((age >= 50 ? 211 - 0.64 * Double(age) : 208 - 0.7 * Double(age)).rounded()) }
    public static func max(age: Int?, measured: Int?) -> (bpm: Int, measured: Bool)? {
        if let measured, (120...230).contains(measured) { return (measured, true) }
        return age.map { (estimatedMax(age: $0), false) }
    }
    public static func zones(max: Int, rest: Int) -> [(zone: CardioZone, bpm: ClosedRange<Int>)] {
        let reserve = Double(max - rest)
        return CardioZone.allCases.compactMap { zone in
            zone.reserveBand.map { band in (zone, Int((Double(rest) + band.lowerBound * reserve).rounded())...Int((Double(rest) + band.upperBound * reserve).rounded())) }
        }
    }
    public struct Sample: Equatable, Sendable { public let date: Date; public let bpm: Double; public init(date: Date, bpm: Double) { self.date = date; self.bpm = bpm } }
    /// Highest mean heart rate over any 30-second window.
    public static func highest30s(_ samples: [Sample]) -> Int? {
        let sorted = samples.sorted { $0.date < $1.date }
        var best: Double?
        for (i, s) in sorted.enumerated() {
            let window = sorted[i...].prefix { $0.date.timeIntervalSince(s.date) <= 30 }
            guard let last = window.last, last.date.timeIntervalSince(s.date) >= 20 else { continue }
            let mean = window.map(\.bpm).reduce(0, +) / Double(window.count)
            best = Swift.max(best ?? 0, mean)
        }
        return best.map { Int($0.rounded()) }
    }
    /// Minutes in each zone (time between consecutive samples, capped at 60 s per gap).
    public static func zoneMinutes(_ samples: [Sample], zones: [(zone: CardioZone, bpm: ClosedRange<Int>)]) -> [CardioZone: Double] {
        let sorted = samples.sorted { $0.date < $1.date }
        var result: [CardioZone: Double] = [:]
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            let seconds = Swift.min(60, b.date.timeIntervalSince(a.date))
            let zone = zones.last { Double($0.bpm.lowerBound) <= a.bpm }?.zone ?? .easy
            result[zone, default: 0] += seconds / 60
        }
        return result
    }
    /// Aerobic decoupling on a 40-min Steady session: mean HR of minutes 25–40 ÷ minutes 10–25 − 1.
    public static func drift(_ samples: [Sample], start: Date) -> Double? {
        func mean(_ from: Double, _ to: Double) -> Double? {
            let v = samples.filter { let m = $0.date.timeIntervalSince(start) / 60; return m >= from && m < to }.map(\.bpm)
            return v.count >= 3 ? v.reduce(0, +) / Double(v.count) : nil
        }
        guard let first = mean(10, 25), let second = mean(25, 40), first > 0 else { return nil }
        return second / first - 1
    }
    public static func driftVerdict(_ drift: Double) -> String {
        drift < 0.05 ? "Under 5 %: aerobic base solid." : drift <= 0.10 ? "5–10 %: fine." : "Over 10 %: add Easy volume; check sleep, heat and hydration."
    }
}

/// One phase of an interval timeline.
public struct IntervalPhase: Equatable, Sendable {
    public let name: String
    public let zone: CardioZone
    public let seconds: Int
}

/// Hard-session templates (research-cardio §C2). One step of progression per 2–3 weeks, only while leg
/// lifts hold, and never reps and intensity in the same week.
public enum HardTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case fourByFour = "4 × 4", thirtyFifteen = "30/15 blocks", oneMinute = "1-minute repeats", sprint = "Sprint intervals", stairSnacks = "Stair snacks"
    public var id: String { rawValue }
    public var maxLevel: Int { switch self { case .fourByFour: 3; case .thirtyFifteen: 2; case .oneMinute: 2; case .sprint: 1; case .stairSnacks: 0 } }
    public func levelLabel(_ level: Int) -> String {
        let l = Swift.min(level, maxLevel)
        switch self {
        case .fourByFour: return ["4 × 4 min", "5 × 4 min", "5 × 4 min at effort 8.5", "6 × 4 min"][l]
        case .thirtyFifteen: return ["2 blocks of 13 × 30/15 s", "3 blocks", "3 blocks at a higher pace"][l]
        case .oneMinute: return ["6 × 1 min", "8 × 1 min", "10 × 1 min"][l]
        case .sprint: return ["4 × 30 s all-out", "6 × 30 s all-out"][l]
        case .stairSnacks: return "3 × 60 steps a day, 3 days a week"
        }
    }
    static func warmup(_ minutes: Int) -> [IntervalPhase] {
        // Easy → Steady build with 3 × 20-s surges.
        [IntervalPhase(name: "Easy", zone: .easy, seconds: (minutes - 6) * 60 / 2), IntervalPhase(name: "Steady", zone: .steady, seconds: (minutes - 6) * 60 / 2 + 180)]
            + (0..<3).flatMap { _ in [IntervalPhase(name: "Surge", zone: .hard, seconds: 20), IntervalPhase(name: "Easy", zone: .easy, seconds: 40)] }
    }
    public func phases(level: Int) -> [IntervalPhase] {
        let l = Swift.min(Swift.max(0, level), maxLevel)
        func repeats(_ n: Int, work: Int, rest: Int, zone: CardioZone, name: String) -> [IntervalPhase] {
            (0..<n).flatMap { i in [IntervalPhase(name: "\(name) \(i + 1) of \(n)", zone: zone, seconds: work)] + (i < n - 1 ? [IntervalPhase(name: "Easy", zone: .easy, seconds: rest)] : []) }
        }
        switch self {
        case .fourByFour:
            return Self.warmup(10) + repeats([4, 5, 5, 6][l], work: 240, rest: 180, zone: .hard, name: "Hard") + [IntervalPhase(name: "Easy cool-down", zone: .easy, seconds: 300)]
        case .thirtyFifteen:
            let blocks = l == 0 ? 2 : 3
            return Self.warmup(10) + (0..<blocks).flatMap { b in repeats(13, work: 30, rest: 15, zone: .hard, name: "Block \(b + 1) · rep") + (b < blocks - 1 ? [IntervalPhase(name: "Easy between blocks", zone: .easy, seconds: 180)] : []) } + [IntervalPhase(name: "Easy cool-down", zone: .easy, seconds: 300)]
        case .oneMinute:
            return Self.warmup(10) + repeats([6, 8, 10][l], work: 60, rest: 60, zone: .hard, name: "Hard") + [IntervalPhase(name: "Easy cool-down", zone: .easy, seconds: 300)]
        case .sprint:
            return Self.warmup(8) + repeats(l == 0 ? 4 : 6, work: 30, rest: 180, zone: .max, name: "Sprint") + [IntervalPhase(name: "Easy cool-down", zone: .easy, seconds: 240)]
        case .stairSnacks:
            return [IntervalPhase(name: "60 steps, as fast as safe", zone: .hard, seconds: 60)]
        }
    }
    public func totalMinutes(level: Int) -> Int { Int((Double(phases(level: level).reduce(0) { $0 + $1.seconds }) / 60).rounded()) }
    public func hardMinutes(level: Int) -> Double { Double(phases(level: level).filter { $0.zone == .hard || $0.zone == .max }.reduce(0) { $0 + $1.seconds }) / 60 }
    public var sourceIDs: [String] {
        switch self {
        case .fourByFour: ["interval-4x4", "hiit-vo2max", "interval-time-at-vo2max"]
        case .thirtyFifteen: ["interval-30-15", "interval-time-at-vo2max"]
        case .oneMinute: ["interval-frequency-recreational", "hiit-protocols"]
        case .sprint: ["interval-vs-sprint", "sprint-meta", "sprint-count"]
        case .stairSnacks: ["stair-snacks", "maintenance-dose"]
        }
    }
    public static let stopRule = "Stop for chest pain or pressure, unusual breathlessness, dizziness or fainting, or palpitations, and seek care."
    public static let heatNote = "Above 28 °C: shorten, slow down and drink; heat illness can happen even when you feel fine."
}

public enum HardProgression {
    /// Level from the sessions done with this template: one step per two completed sessions, held while
    /// the interference flag is on.
    public static func level(_ template: HardTemplate, history: [WorkoutRecord], hold: Bool, now: Date = Date()) -> Int {
        let done = history.filter { $0.session.hardTemplate == template && now.timeIntervalSince($0.endedAt) <= 84 * 86400 }
        let lastLevel = done.max { $0.endedAt < $1.endedAt }?.session.hardLevel ?? 0
        if hold { return lastLevel }
        let atLevel = done.filter { ($0.session.hardLevel ?? 0) == lastLevel }.count
        return Swift.min(template.maxLevel, atLevel >= 2 ? lastLevel + 1 : lastLevel)
    }
}

/// Weekly cardio structure and guards.
public enum CardioRules {
    public static let sourceIDs = ["tid-ipd-2025", "tid-polarized-2024", "concurrent-umbrella", "concurrent-sequence"]
    public static let longEasyMinutes = 50
    public static let longWalkMinutes = 75
    /// Hard sessions a week: one by default (T1 with 4 lifting days, T2 with 3); two in the cardio-focus
    /// template T3 (2 lifting days and 3+ cardio days). Interference or maintenance: one.
    public static func hardSessions(strengthDays: Int, cardioDays: Int, interference: Bool, maintenance: Bool) -> Int {
        if interference || maintenance { return 1 }
        return strengthDays <= 2 && cardioDays >= 3 ? 2 : 1
    }
    /// ≥75 % of cardio minutes Easy/Steady; if Hard minutes exceed 25 %, the second Hard session goes Steady.
    public static func hardShareOK(hardMinutes: Double, totalMinutes: Double) -> Bool { totalMinutes <= 0 || hardMinutes / totalMinutes <= 0.25 + 0.0001 }
    /// Interference: a priority leg lift missed two comparable sessions and cardio rose in the prior 2 weeks.
    public static func interference(history: [WorkoutRecord], engine: PlanningEngine, now: Date = Date()) -> Bool {
        let recent = history.filter { now.timeIntervalSince($0.endedAt) <= 28 * 86400 }
        let legMiss = recent.flatMap { r in r.session.exercises.prefix(2).map { ($0.exerciseID, $0.setup) } }.contains { id, setup in
            guard let e = engine.catalog.exercise(id), !e.muscleInvolvement.direct.isDisjoint(with: [.quads, .hamstrings, .glutes]) else { return false }
            let past = Array(engine.comparableHistory(for: id, setup: setup, in: recent).prefix(2)).map { PlanningEngine.performance($0, exercise: e) }
            return past.count == 2 && past.allSatisfy(PlanningEngine.isMiss)
        }
        guard legMiss else { return false }
        func minutes(_ from: Double, _ to: Double) -> Double {
            history.filter { let d = now.timeIntervalSince($0.endedAt) / 86400; return d >= from && d < to }.flatMap { $0.cardioEntries ?? [] }.reduce(0) { $0 + $1.minutes }
        }
        return minutes(0, 14) > minutes(14, 28)
    }
    /// Maintenance mode: chosen by the lifter, or fewer than 2 cardio sessions logged in 14 days once
    /// there is a training history.
    public static func maintenance(history: [WorkoutRecord], flag: Bool, now: Date = Date()) -> Bool {
        if flag { return true }
        guard let first = history.map(\.endedAt).min(), now.timeIntervalSince(first) >= 21 * 86400 else { return false }
        return history.filter { now.timeIntervalSince($0.endedAt) <= 14 * 86400 && ($0.session.kind == .cardio || !($0.cardioEntries ?? []).isEmpty) }.count < 2
    }
    public static let maintenanceCopy = "Two short hard sessions hold fitness for months; zero holds it about 2 weeks, then about 4 % is lost by week 4 and 10 % by week 8."
    public static let fatLossCopy = "Diet first, steps second, cardio third. Intervals save time and trim about 1 % body fat versus steady work over three months. Fasted or fed makes no difference. There is no fat-burning zone worth chasing."
    /// Non-impact duration progression: +10–15 % a week up to the cap.
    public static func nextDuration(last: Double?, base: Int, cap: Int) -> Int {
        guard let last, last >= Double(base) else { return base }
        return Swift.min(cap, Int(((last * 1.12) / 5).rounded()) * 5)
    }
}

/// Running load guards (Frandsen 2025; Nielsen 2014; Damsted 2019). No 10 % rule.
public enum RunningGuard {
    public enum Status: String, Sendable { case ok, warn, block }
    static let runningModes: Set<CardioMode> = [.running, .treadmill]
    static func runs(_ history: [WorkoutRecord]) -> [(Date, Double)] {
        history.flatMap { r in (r.cardioEntries ?? []).filter { runningModes.contains($0.mode) }.compactMap { e in e.distanceKm.map { (r.endedAt, $0) } } }
    }
    /// No single run longer than 110 % of the longest run in the last 30 days: warn to 130 %, block above.
    public static func singleRun(km: Double, history: [WorkoutRecord], now: Date = Date()) -> (Status, String) {
        guard let longest = runs(history).filter({ now.timeIntervalSince($0.0) <= 30 * 86400 }).map(\.1).max(), longest > 0 else { return (.ok, "No recent runs to compare with; build gradually.") }
        let ratio = km / longest
        if ratio <= 1.10 { return (.ok, "Within 110 % of your longest run in 30 days.") }
        if ratio <= 1.30 { return (.warn, "\(Int((ratio * 100).rounded())) % of your longest recent run. Runs more than 10 % longer than anything in the last month raise overuse risk.") }
        return (.block, "\(Int((ratio * 100).rounded())) % of your longest recent run. Shorten it, or confirm the override.")
    }
    /// Weekly distance: up to +20 % is fine, 20–30 % warns, above 30 % blocks; three build weeks then one at −30 %.
    public static func weekly(km thisWeek: Double, history: [WorkoutRecord], now: Date = Date(), calendar: Calendar = .current) -> (Status, String) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return (.ok, "") }
        func total(_ offset: Int) -> Double {
            let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: week.start)!, end = calendar.date(byAdding: .day, value: 7, to: start)!
            return runs(history).filter { $0.0 >= start && $0.0 < end }.map(\.1).reduce(0, +)
        }
        let last = total(1)
        guard last > 0 else { return (.ok, "") }
        let builds = (1...3).allSatisfy { total($0) > total($0 + 1) && total($0 + 1) > 0 }
        if builds && thisWeek > last * 0.7 { return (.warn, "Three build weeks in a row: this week is the easier one, about 30 % less (\(Int((last * 0.7).rounded())) km).") }
        let ratio = thisWeek / last
        if ratio <= 1.20 { return (.ok, "") }
        if ratio <= 1.30 { return (.warn, "Weekly distance up \(Int(((ratio - 1) * 100).rounded())) %: above 20 % raises injury risk.") }
        return (.block, "Weekly distance up \(Int(((ratio - 1) * 100).rounded())) %: above 30 % is too steep. Shorten the run or confirm the override.")
    }
    public static let cadenceTip = "If knees hurt or you overstride: try +5–10 % steps per minute from your own cadence. Never a fixed 180, and no footstrike change."
    public static let treadmillTip = "Treadmill: 1 % incline at running pace; 0 % for walking and slow jogging."
}

/// Field tests every 6–8 weeks, done fresh and at least 48 h from a Hard session. Compare with
/// yourself first; norm bands second.
public enum BenchmarkKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case fiveK = "5 km run", cooper = "Cooper 12-minute run", row2k = "2,000 m row", bike20 = "20-minute bike power", aerobicCheck = "Aerobic check (40 min Steady)"
    public var id: String { rawValue }
    /// Unit of the logged value: seconds for timed tests, metres for Cooper, watts for the bike, percent for drift.
    public var unit: String { switch self { case .fiveK, .row2k: "s"; case .cooper: "m"; case .bike20: "W"; case .aerobicCheck: "%" } }
    public var higherIsBetter: Bool { self == .cooper || self == .bike20 }
}

public struct BenchmarkResult: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: BenchmarkKind
    public let date: Date
    public let value: Double
    public init(id: UUID = UUID(), kind: BenchmarkKind, date: Date = Date(), value: Double) { self.id = id; self.kind = kind; self.date = date; self.value = value }
}

public enum Benchmarks {
    public static let retestDays = 42
    public static func change(_ results: [BenchmarkResult], kind: BenchmarkKind) -> (latest: BenchmarkResult, percent: Double)? {
        let sorted = results.filter { $0.kind == kind }.sorted { $0.date < $1.date }
        guard sorted.count >= 2, let last = sorted.last, sorted[sorted.count - 2].value > 0 else { return nil }
        let previous = sorted[sorted.count - 2].value
        let raw = (last.value - previous) / previous * 100
        return (last, kind.higherIsBetter ? raw : -raw)
    }
    /// FTP from a 20-minute test, only with a power meter.
    public static func ftp(mean20Watts: Double) -> Double { 0.95 * mean20Watts }
    /// 2,000 m row bands vs the Concept2 ranking population (fit, self-selected).
    public static func rowBand(seconds: Double, sex: ReferenceSex) -> String {
        let cut: [Double] = sex == .men ? [420, 480, 540] : [465, 525, 585]
        let labels = sex == .men ? ["below 7:00", "7:00–8:00", "8:00–9:00", "over 9:00"] : ["below 7:45", "7:45–8:45", "8:45–9:45", "over 9:45"]
        let index = cut.firstIndex { seconds < $0 } ?? 3
        return labels[index] + " (vs the Concept2 ranking population, fit and self-selected)"
    }
    /// Approximate VO2max decade medians (mL/kg/min) derived from FRIEND 2015 minus about 3; labelled approximate.
    public static func vo2Median(age: Int, sex: ReferenceSex) -> Double? {
        let men: [Double] = [45, 41, 37, 33, 29], women: [Double] = [35, 32, 29, 26, 23]
        let decade = (age - 20) / 10
        guard (0..<5).contains(decade) else { return nil }
        return (sex == .men ? men : women)[decade]
    }
    public static func due(_ results: [BenchmarkResult], now: Date = Date()) -> Bool {
        guard let last = results.filter({ $0.kind != .aerobicCheck }).map(\.date).max() else { return true }
        return now.timeIntervalSince(last) >= Double(retestDays) * 86400
    }
    public static let watchVO2Note = "Read the watch's VO2max as a 12-week trend with about ±6 mL/kg/min of error; it typically reads about 6 points low and is never a percentile."
}

/// PAR-Q+-style pre-participation questions (paraphrased). Any "yes" means: check with a clinician
/// before adding Hard sessions.
public enum ReadinessScreen {
    public static let questions = [
        "Has a doctor ever said you have a heart condition or high blood pressure?",
        "Do you get chest pain at rest, in daily life or when you are active?",
        "In the past year, have you lost balance from dizziness or lost consciousness?",
        "Have you been diagnosed with another chronic medical condition?",
        "Do you take prescribed medication for a chronic condition?",
        "Do you have a bone, joint or soft-tissue problem that more activity could make worse?",
        "Has a doctor said you should only exercise under medical supervision?"
    ]
    public static let referral = "Check with a clinician before adding Hard sessions. Easy and Steady cardio and your lifting plan stay available."
    public static func hardAllowed(_ profile: UserProfile) -> Bool {
        guard let answers = profile.readinessAnswers, answers.contains(true) else { return true }
        return profile.readinessCleared == true
    }
}

/// What a finished session is called when written to Apple Health as a workout.
public enum WorkoutExport {
    public enum Activity: String, Sendable { case strength, running, walking, cycling, rowing, elliptical, stairs, skiing, swimming, basketball, tennis, soccer, mixedCardio }
    public static func activity(for record: WorkoutRecord) -> Activity {
        switch record.session.kind {
        case .strength, .mobility: return .strength
        case .sport:
            switch record.session.sport { case .basketball: return .basketball; case .tennis: return .tennis; case .football: return .soccer; default: return .mixedCardio }
        case .cardio:
            let modes = Set((record.cardioEntries ?? []).map(\.mode))
            guard modes.count == 1, let mode = modes.first else { return .mixedCardio }
            switch mode {
            case .running, .treadmill: return .running
            case .walking: return .walking
            case .cycling, .airBike: return .cycling
            case .rowing: return .rowing
            case .elliptical: return .elliptical
            case .stairs: return .stairs
            case .skiErg: return .skiing
            case .swimming: return .swimming
            case .other: return .mixedCardio
            }
        }
    }
}
