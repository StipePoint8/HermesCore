import Foundation

/// What a gym can actually load. Values are stored in kilograms; lb gyms store the exact
/// kilogram equivalent of their pound denominations (45 lb = 20.41 kg).
public struct LoadingProfile: Codable, Equatable, Sendable {
    public var barKg: Double?
    public var ezBarKg: Double?
    public var trapBarKg: Double?
    /// Plate denominations available in pairs (one per side).
    public var platesKg: [Double]?
    public var dumbbellStepKg: Double?
    public var stackStepKg: Double?
    /// Per-station stack step keyed by the station history key (for example micro-plates on one machine).
    public var stationStepsKg: [String: Double]?
    public init() {}

    public static func defaults(for unit: WeightUnit) -> LoadingProfile {
        var p = LoadingProfile()
        switch unit {
        case .kg:
            p.barKg = 20; p.ezBarKg = 10; p.trapBarKg = 25
            p.platesKg = [25, 20, 15, 10, 5, 2.5, 1.25]
            p.dumbbellStepKg = 2; p.stackStepKg = 5
        case .lb:
            p.barKg = WeightUnit.lb.kilograms(45); p.ezBarKg = WeightUnit.lb.kilograms(25); p.trapBarKg = WeightUnit.lb.kilograms(55)
            p.platesKg = [45, 35, 25, 10, 5, 2.5].map { WeightUnit.lb.kilograms($0) }
            p.dumbbellStepKg = WeightUnit.lb.kilograms(5); p.stackStepKg = WeightUnit.lb.kilograms(10)
        }
        return p
    }
    /// Saved values with the unit's defaults filling any gap.
    public func resolved(unit: WeightUnit) -> LoadingProfile {
        let d = Self.defaults(for: unit)
        var p = self
        p.barKg = barKg ?? d.barKg; p.ezBarKg = ezBarKg ?? d.ezBarKg; p.trapBarKg = trapBarKg ?? d.trapBarKg
        p.platesKg = (platesKg?.isEmpty == false ? platesKg : nil) ?? d.platesKg
        p.dumbbellStepKg = dumbbellStepKg ?? d.dumbbellStepKg; p.stackStepKg = stackStepKg ?? d.stackStepKg
        return p
    }
}

/// How an exercise is loaded, which decides its smallest real step.
public enum LoadImplement: String, Sendable {
    case barbell, ezBar, trapBar, dumbbell, kettlebell, stack, assistance, added, bodyweight
}

public enum LoadResolver {
    public static func implement(for exercise: Exercise) -> LoadImplement {
        let routes = Set((exercise.equipmentOptions ?? []).flatMap { $0 })
        switch exercise.loadKind {
        case .bodyweight: return .bodyweight
        case .assistance: return .assistance
        case .added: return .added
        case .stack: return .stack
        case .perHand: return routes.contains("kettlebells") && !routes.contains("dumbbells") ? .kettlebell : .dumbbell
        case .total:
            if routes.contains("trap-bar") { return .trapBar }
            if routes.contains("ez-bar") && !routes.contains("barbell") { return .ezBar }
            if routes.contains("kettlebells") && !routes.contains("barbell") { return .kettlebell }
            if routes.contains("dumbbells") && !routes.contains("barbell") { return .dumbbell }
            return .barbell
        }
    }

    static func unit(_ profile: UserProfile?) -> WeightUnit { profile?.unit ?? .kg }
    static func loading(_ profile: UserProfile?) -> LoadingProfile { (profile?.loading ?? LoadingProfile()).resolved(unit: unit(profile)) }

    /// Empty-bar weight for plate maths and the floor of any barbell target.
    public static func barWeight(for exercise: Exercise, profile: UserProfile?) -> Double? {
        let p = loading(profile)
        switch implement(for: exercise) {
        case .barbell: return p.barKg
        case .ezBar: return p.ezBarKg
        case .trapBar: return p.trapBarKg
        default: return nil
        }
    }

    /// The smallest load change the gym offers for this exercise, in kilograms.
    public static func step(for exercise: Exercise, setup: String, profile: UserProfile?) -> Double {
        let p = loading(profile)
        let u = unit(profile)
        switch implement(for: exercise) {
        case .barbell, .ezBar, .trapBar: return 2 * (p.platesKg?.min() ?? (u == .kg ? 1.25 : WeightUnit.lb.kilograms(2.5)))
        case .dumbbell: return p.dumbbellStepKg ?? 2
        case .kettlebell: return u == .kg ? 4 : WeightUnit.lb.kilograms(5)
        case .stack, .assistance: return p.stationStepsKg?[setup] ?? p.stackStepKg ?? 5
        case .added: return u == .kg ? 2.5 : WeightUnit.lb.kilograms(5)
        case .bodyweight: return 0
        }
    }

    /// The nearest weight the user can actually set up, computed on the user's unit grid.
    public static func round(_ kilograms: Double, exercise: Exercise, setup: String, profile: UserProfile?) -> Double {
        let s = step(for: exercise, setup: setup, profile: profile)
        guard s > 0, kilograms.isFinite else { return max(0, kilograms) }
        let u = unit(profile)
        let value = u.display(kilograms), stepValue = u.display(s)
        let floor = barWeight(for: exercise, profile: profile).map(u.display) ?? 0
        let rounded: Double
        if floor > 0 { rounded = max(floor, floor + ((value - floor) / stepValue).rounded() * stepValue) }
        else if implement(for: exercise) == .added || implement(for: exercise) == .assistance { rounded = max(0, (value / stepValue).rounded() * stepValue) }
        else { rounded = max(stepValue, (value / stepValue).rounded() * stepValue) }
        // Round away floating noise so 140 lb stays exactly 140 when shown again.
        return u.kilograms((rounded * 1000).rounded() / 1000)
    }

    public struct NextLoad: Equatable, Sendable {
        public let kilograms: Double
        public let stepKg: Double
        /// Set when the loadable jump is not the step the rule asked for.
        public let note: String?
    }

    /// The next loadable weight in the direction of progress. Heavy lifts aim for +2.5 % or the
    /// smallest loadable step, whichever is larger; everything else moves one loadable step.
    public static func next(after base: Double, exercise: Exercise, setup: String, profile: UserProfile?, heavy: Bool = false, direction: Double = 1) -> NextLoad {
        let s = step(for: exercise, setup: setup, profile: profile)
        guard s > 0 else { return NextLoad(kilograms: base, stepKg: 0, note: nil) }
        let ideal = heavy ? max(s, base * 0.025) : s
        var candidate = round(base + direction * ideal, exercise: exercise, setup: setup, profile: profile)
        if abs(candidate - base) < 0.001 { candidate = round(base + direction * s, exercise: exercise, setup: setup, profile: profile) }
        if direction > 0 && candidate < base { candidate = round(base + s, exercise: exercise, setup: setup, profile: profile) }
        candidate = max(0, candidate)
        let u = unit(profile)
        let note = heavy && abs(candidate - base) > base * 0.03 + 0.001 ? "The nearest loadable jump is \(u.formatted(candidate - base)) \(u.rawValue)." : nil
        return NextLoad(kilograms: candidate, stepKg: s, note: note)
    }

    /// A percentage change (for example −5 % after repeated misses), snapped to a loadable weight.
    public static func scaled(_ base: Double, by factor: Double, exercise: Exercise, setup: String, profile: UserProfile?) -> Double {
        let target = round(base * factor, exercise: exercise, setup: setup, profile: profile)
        if factor != 1, abs(target - base) < 0.001, base > 0 {
            // The percentage is smaller than one loadable step: move one step in its direction.
            let s = step(for: exercise, setup: setup, profile: profile)
            return max(0, round(base + (factor < 1 ? -s : s), exercise: exercise, setup: setup, profile: profile))
        }
        return target
    }
}

/// Plates per side for a barbell total, using the gym's denominations in the user's unit.
public enum PlateCalculator {
    public struct Breakdown: Equatable, Sendable {
        /// Plate values in the display unit, heaviest first, for one side.
        public let perSide: [Double]
        public let barDisplay: Double
        /// Display-unit total that the plates actually make; equals the target when it is loadable.
        public let loadedDisplay: Double
        public var exact: Bool
    }
    public static func breakdown(totalKg: Double, exercise: Exercise, profile: UserProfile?) -> Breakdown? {
        guard let bar = LoadResolver.barWeight(for: exercise, profile: profile) else { return nil }
        let u = LoadResolver.unit(profile)
        let plates = (LoadResolver.loading(profile).platesKg ?? []).map { ((u.display($0)) * 1000).rounded() / 1000 }.sorted(by: >)
        let barValue = (u.display(bar) * 1000).rounded() / 1000
        let target = (u.display(totalKg) * 1000).rounded() / 1000
        var remaining = max(0, (target - barValue) / 2)
        var side: [Double] = []
        for plate in plates where plate > 0 {
            while remaining + 0.0001 >= plate { side.append(plate); remaining -= plate }
        }
        let loaded = barValue + 2 * side.reduce(0, +)
        return Breakdown(perSide: side, barDisplay: barValue, loadedDisplay: loaded, exact: abs(loaded - target) < 0.01)
    }
    /// "per side: 20 + 10 + 2.5" or "empty bar".
    public static func label(totalKg: Double, exercise: Exercise, profile: UserProfile?) -> String? {
        guard let b = breakdown(totalKg: totalKg, exercise: exercise, profile: profile) else { return nil }
        let fmt: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(0...2))) }
        let unit = LoadResolver.unit(profile).rawValue
        let plates = b.perSide.isEmpty ? "empty \(fmt(b.barDisplay)) \(unit) bar" : "per side: " + b.perSide.map(fmt).joined(separator: " + ")
        return b.exact ? plates : plates + " (nearest loadable: \(fmt(b.loadedDisplay)) \(unit))"
    }
}
