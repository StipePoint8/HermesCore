import Foundation

/// User-named apparatus maps to reviewed movements; names never create new research claims.
public struct GymStation: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var equipmentID: String?
    public var historyScope: String?
    public var exerciseIDs: Set<String>
    public var preferred: Bool
    public var available: Bool
    public var notes: String
    public init(id: UUID = UUID(), name: String = "", exerciseIDs: Set<String> = [], preferred: Bool = true, available: Bool = true, notes: String = "") {
        self.id = id; self.name = name; self.exerciseIDs = exerciseIDs; self.preferred = preferred; self.available = available; self.notes = notes
    }
    public var historyKey: String { (historyScope.map { $0 + " · " } ?? "") + "Gym station · " + id.uuidString }
}

public extension Catalog {
    func station(for exercise: Exercise, profile: UserProfile) -> GymStation? {
        (profile.gymStations ?? []).filter { station in
            guard station.available, station.exerciseIDs.contains(exercise.id) else { return false }
            guard let type = station.equipmentID, let ids = profile.gymEquipmentIDs else { return true }
            return EquipmentRequirements.supports(exercise, ids: ids, using: type)
        }
            .sorted { $0.preferred != $1.preferred ? $0.preferred : $0.id.uuidString < $1.id.uuidString }.first
    }
    func orderedForGym(_ choices: [Exercise], profile: UserProfile) -> [Exercise] {
        choices.enumerated().sorted { a, b in
            let ap = station(for: a.element, profile: profile)?.preferred == true
            let bp = station(for: b.element, profile: profile)?.preferred == true
            return ap != bp ? ap : a.offset < b.offset
        }.map(\.element)
    }
}

public enum CardioMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case walking = "Walking", running = "Running", treadmill = "Treadmill", cycling = "Cycling"
    case rowing = "Rowing", airBike = "Assault / air bike", elliptical = "Elliptical", stairs = "Stair climber", skiErg = "SkiErg", swimming = "Swimming", other = "Other cardio"
    public var id: String { rawValue }
    /// The session noun for titles: "Long easy row", "Interval ride".
    public var activity: String {
        switch self {
        case .walking: "walk"
        case .running: "run"
        case .treadmill: "treadmill run"
        case .cycling: "ride"
        case .rowing: "row"
        case .airBike: "air bike"
        case .elliptical: "elliptical"
        case .stairs: "stair climb"
        case .skiErg: "SkiErg"
        case .swimming: "swim"
        case .other: "cardio"
        }
    }
    /// "on the rower", "running": where a session happens, for sentences.
    public var place: String {
        switch self {
        case .walking: "walking"
        case .running: "running"
        case .treadmill: "on the treadmill"
        case .cycling: "on the bike"
        case .rowing: "on the rower"
        case .airBike: "on the air bike"
        case .elliptical: "on the elliptical"
        case .stairs: "on the stair climber"
        case .skiErg: "on the SkiErg"
        case .swimming: "swimming"
        case .other: "on your chosen cardio"
        }
    }
    public var fatigueNote: String {
        switch self {
        case .rowing: "Rowing shares leg, back and grip effort with lifting. Keep the stroke smooth; reduce duration after demanding hinges or rows. A cardio rower does not replace a strength row machine."
        case .airBike: "An air bike uses arms and legs. Light spinning can be easy, but an all-out sprint is a hard whole-body session; the machine name does not determine intensity."
        case .running: "Running adds impact and leg fatigue. Introduce it gradually and move demanding runs away from priority leg sessions when performance suffers."
        case .treadmill: "Speed and incline change the demand. Easy walking and hard uphill running are different sessions."
        case .cycling: "Cycling adds repeated leg work with little impact. Hard intervals can still affect leg lifting."
        case .elliptical: "Resistance and pace determine effort; arm-driven handles can add upper-body work."
        case .stairs: "Climbing adds considerable quad, glute and calf work. Keep it easy around demanding leg sessions."
        case .skiErg: "SkiErg work shares shoulder, lat and trunk effort with pulling. Keep hard efforts away from priority upper-body work if performance falls."
        case .swimming: "Swimming adds shoulder and whole-body demand. Use a familiar stroke and a setting suited to your swimming ability."
        case .other: "Use the actual effort and the muscles involved to judge fatigue; an activity label alone cannot set the right dose."
        case .walking: "Walking is a simple low-fatigue choice. Hills and speed can make it more demanding."
        }
    }
}
public enum CardioPlacement: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic = "Fit my priority", before = "Before lifting", after = "After lifting", separate = "Separate cardio days"
    public var id: String { rawValue }
}
/// Saved raw values stay "Easy", "Comfortable" and "Hard" so older files decode.
/// The scale is the same talk-test scale as `AerobicIntensity`: light, moderate, vigorous.
public enum CardioEffort: String, Codable, CaseIterable, Identifiable, Sendable {
    case easy = "Easy", comfortable = "Comfortable", hard = "Hard"
    public var id: String { rawValue }
    /// The shared, WHO-aligned label shown in pickers.
    public var title: String { intensity.rawValue }
    public var intensity: AerobicIntensity { switch self { case .easy: .light; case .comfortable: .moderate; case .hard: .vigorous } }
    /// "Not sure" keeps the entry's intensity unspecified; the legacy effort label falls back to comfortable.
    public init(_ intensity: AerobicIntensity) {
        switch intensity { case .light: self = .easy; case .vigorous: self = .hard; case .moderate, .unspecified: self = .comfortable }
    }
    public var cue: String { intensity.cue + (self == .hard ? " This is conditioning, not a warm-up." : self == .easy ? " Finish feeling ready to lift." : "") }
}
public enum CardioSessionFormat: String, Codable, Sendable { case steady, intervals }
public struct CardioPreferences: Codable, Equatable, Sendable {
    public var available: Set<CardioMode> = [.walking]
    public var preferred: CardioMode = .walking
    public var priority: CardioPriority = .strength
    public var placement: CardioPlacement = .automatic
    public var effort: CardioEffort = .comfortable
    /// Minutes for a block before or after lifting. 20 minutes after three or four lifting
    /// days reaches about 60–80 of the WHO's 150 weekly minutes; cardio days add the rest.
    public var minutes = 20
    public var includeInSessionTime = false
    /// Optional for saved-data compatibility. Nil uses `defaultCardioDayMinutes`.
    public var standaloneMinutes: Int?
    /// Optional for saved-data compatibility. Nil offers one weekly interval session when eligible.
    public var weeklyIntervals: Bool?
    public static let blockRange = 5...60
    public static let cardioDayRange = 20...90
    public static let defaultCardioDayMinutes = 40
    public init() {}
    /// A separate cardio day uses its own, longer allowance.
    public var cardioDayMinutes: Int { standaloneMinutes ?? Self.defaultCardioDayMinutes }
    public var mode: CardioMode { available.contains(preferred) ? preferred : CardioMode.allCases.first { available.contains($0) } ?? .walking }
    public var resolvedPlacement: CardioPlacement {
        if placement != .automatic { return placement }
        if priority == .power || (effort == .hard && priority != .endurance) { return .separate }
        return priority == .endurance ? .before : .after
    }
    public var reservedMinutes: Int { includeInSessionTime && resolvedPlacement != .separate ? minutes : 0 }
}
public enum CardioTiming: String, Codable, CaseIterable, Identifiable, Sendable {
    case warmup = "General warm-up", before = "Before lifting", after = "After lifting", standalone = "Cardio session"
    public var id: String { rawValue }
}
public struct CardioEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var mode: CardioMode
    public var minutes: Double
    public var effort: CardioEffort
    public var timing: CardioTiming
    public var intensity: AerobicIntensity?
    /// Easy / Steady / Hard / Max with the 0–10 effort number (optional for older entries).
    public var zone: CardioZone? = nil
    public var effortScore: Int? = nil
    public var distanceKm: Double? = nil
    public var averageHeartRate: Int? = nil
    public init(id: UUID = UUID(), mode: CardioMode, minutes: Double, effort: CardioEffort, timing: CardioTiming, intensity: AerobicIntensity? = nil) {
        self.id = id; self.mode = mode; self.minutes = minutes; self.effort = effort; self.timing = timing
        self.intensity = intensity
    }
    /// Logging path for the unified picker: the self-reported intensity is saved and the
    /// legacy effort label is derived from it, never the other way round.
    public init(id: UUID = UUID(), mode: CardioMode, minutes: Double, intensity: AerobicIntensity, timing: CardioTiming) {
        self.init(id: id, mode: mode, minutes: minutes, effort: CardioEffort(intensity), timing: timing, intensity: intensity)
    }
    /// The label to show: the logged intensity when present, otherwise the older effort label.
    public var intensityLabel: String { intensity.map(\.rawValue) ?? effort.rawValue }
}

public enum CardioProgramming {
    public static let weeklyTarget = "WHO target: 150–300 moderate or 75–150 vigorous minutes a week; a vigorous minute counts as two moderate."
    public static let zoneTwoNote = "Easy (zone-2) cardio is useful volume, not uniquely superior; with few minutes a week, add some harder work."
    public static let fatLossNote = "Cardio adds modest fat loss; diet drives most of the change."
    public static let intervalSourceIDs = ["hiit-vo2max", "hiit-protocols", "cardio-trained-lifters", "talk-test", "fitness-mortality"]

    public static func advice(preferences p: CardioPreferences, session: TrainingSession?) -> TrainingReason {
        if session?.cardioFormat == .intervals { return intervalAdvice(preferences: p) }
        let placement = p.resolvedPlacement
        let minutes = session?.kind == .cardio ? session!.minutes : p.minutes
        var detail = "\(minutes) minutes \(p.mode.place), \(p.effort.title.lowercased()) effort. "
        if session?.kind == .cardio {
            detail += "This is a separate cardio session: start easy, build to the effort, ease off at the end. " + zoneTwoNote
        } else { switch placement {
        case .before: detail += "Do this conditioning before lifting. This gives endurance priority, but fatigue can reduce subsequent strength performance. Keep the general warm-up brief and easy; it is a separate purpose."
        case .after: detail += "Lift first, then do this cardio. This protects the quality of the strength work you prioritise. Shorten or separate it if recovery or the next comparable workout suffers."
        case .separate: detail += "Use a separate cardio day for this work. If all selected days are strength days, add a cardio day in your availability or do it separately; it is not silently inserted after lifting."
        case .automatic: break
        }
        }
        if session?.kind != .cardio && p.effort == .hard && placement != .separate { detail += " This is demanding work, not a casual finisher. Separate it when both sessions need high quality, especially for power or leg-strength goals." }
        detail += " " + p.effort.cue + " " + p.mode.fatigueNote
        if session?.kind == .strength {
            detail += p.reservedMinutes > 0 ? " The plan reserves \(p.minutes) minutes inside your session allowance; lifting volume is fitted to the remaining time." : " This conditioning is outside the lifting time allowance. General preparation is already included."
        }
        return .init(id: "cardio-programming", title: "Your cardio, placed with purpose", detail: detail, evidence: "Concurrent-training evidence and exercise-order reviews inform priority and fatigue management. The weekly minutes come from the WHO guideline, a population target rather than an individual prescription. Applying the evidence to an air bike, SkiErg or a particular duration is a coaching judgement; the studies do not rank every machine or establish one universal dose.", sourceIDs: ["cardio", "cardio-order", "cardio-subgroups", "activity-who", "zone-2-limits"])
    }

    /// One weekly VO2max session. Work bouts of at least 2 minutes and at least 15 minutes of
    /// total hard work are the protocol features that outperformed steady cardio (Wen 2019).
    public static func intervalAdvice(preferences p: CardioPreferences) -> TrainingReason {
        let detail = "Intervals · about 40 minutes \(p.mode.place) or another activity you can push hard safely, such as a bike, rower or uphill walk. Warm up for 10 minutes, building from easy to moderate. Then do 4 × 4 minutes vigorous — only a few words at a time, about 7–8 out of 10 — with 3 minutes easy between. Cool down for 5 minutes. This is your one hard cardio session of the week; the other cardio stays easy to moderate. It is placed away from your priority leg lifting where the week allows. Log the 16 work minutes as vigorous and the rest as light or moderate. Start with four rounds; move to five only if your lifting numbers hold. If a leg lift stalls for two comparable sessions, cut interval volume first. " + zoneTwoNote + " Stop for chest pain, unusual breathlessness, dizziness or palpitations."
        return .init(id: "cardio-intervals", title: "Why one interval session a week", detail: detail, evidence: "In a 2026 Cochrane review of sedentary adults, interval training raised VO2max slightly more than steady moderate cardio (about 1.4 mL/kg/min, low certainty) with no clear difference in waist size. Intervals of at least 2 minutes with at least 15 minutes of total work, over 4–12 weeks or more, outperformed steady cardio in a 53-trial meta-analysis. Trained lifters were excluded from those reviews; in trained lifters, endurance work in the same session reduced leg-strength gains, which is why this sits on a separate day. Higher cardiorespiratory fitness is strongly associated with lower mortality, but that association does not show how much one person's risk changes.", sourceIDs: intervalSourceIDs)
    }
}

public extension ActiveWorkout {
    var savedCardioEntries: [CardioEntry] {
        if let cardioEntries { return cardioEntries }
        guard let minutes = cardioMinutes, minutes > 0 else { return [] }
        // Stable ID for a migrated single entry so it can be edited or removed.
        return [.init(id: id, mode: CardioMode(rawValue: cardioActivity ?? "") ?? .other, minutes: minutes, effort: CardioEffort(rawValue: cardioEffort) ?? .comfortable, timing: session.kind == .strength ? .after : .standalone)]
    }
    mutating func updateCardioTotals() {
        let work = (cardioEntries ?? []).filter { $0.timing != .warmup }
        cardioMinutes = work.isEmpty ? nil : work.reduce(0) { $0 + $1.minutes }
        let modes = Set(work.map(\.mode))
        cardioActivity = modes.count == 1 ? work.first?.mode.rawValue : work.isEmpty ? nil : "Mixed cardio"
        let levels = Set(work.map(\.effort))
        cardioEffort = levels.count == 1 ? work[0].effort.rawValue : work.isEmpty ? "Comfortable" : "Mixed"
    }
}
