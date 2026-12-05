import Foundation

public struct EquipmentReference: Codable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let url: String
    public let reviewDepth: String
    public let reviewed: String
    public static let all: [Self] = EquipmentResources.load("equipment-references")
}

private enum EquipmentResources {
    static func load<T: Decodable>(_ name: String) -> T {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            preconditionFailure("Missing reviewed equipment resource: \(name)")
        }
        return decoded
    }
}

/// Physical objects have many exercise options. An exercise can require several objects.
public struct GymEquipment: Codable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let group: String
    public let detail: String
    public let exerciseIDs: Set<String>
    public let provides: Set<Equipment>
    public let imageID: String
    public let aliases: String
    public let referenceIDs: [String]
    public let recordsLoadSeparately: Bool
    public let cardioMode: CardioMode?
    public let cardioAreas: [String]
    public var references: [EquipmentReference] { EquipmentReference.all.filter { referenceIDs.contains($0.id) } }
    public var stationID: UUID {
        let hash = id.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return UUID(uuidString: "4845524D-4553-4000-8000-" + String(format: "%012llX", hash & 0xFFFFFFFFFFFF))!
    }
    public static let all: [Self] = EquipmentResources.load("gym-equipment")
    public static let groups = ["All", "Free weights", "Benches & racks", "Cables", "Attachments", "Upper machines", "Lower machines", "Functional", "Cardio"]
    public static func item(_ id: String) -> Self? { all.first { $0.id == id } }
    public static let commonIDs: Set<String> = ["dumbbells", "bench", "barbell", "power-rack", "cable", "cable-rope", "cable-bar", "lat-pulldown", "seated-row", "chest-press", "leg-press", "leg-extension", "leg-curl"]
    public var attachments: [Self] {
        guard group == "Cables" else { return [] }
        return Self.all.filter { $0.group == "Attachments" && !$0.exerciseIDs.isDisjoint(with: exerciseIDs) }
    }
    public static func matching(_ exercise: Exercise) -> [Self] {
        let ids = Set((exercise.equipmentOptions ?? []).flatMap { $0 })
        return all.filter { ids.contains($0.id) }
    }
    public func exercises(in catalog: Catalog) -> [Exercise] { catalog.exercises.filter { exerciseIDs.contains($0.id) } }
    public func matches(_ search: String, catalog: Catalog) -> Bool {
        if search.isEmpty { return true }
        let names = exercises(in: catalog).map { $0.name + " " + $0.muscles.joined(separator: " ") }.joined(separator: " ")
        let text = name + " " + detail + " " + aliases + " " + names + " " + cardioAreas.joined(separator: " ")
        return search.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
    }
}

public enum EquipmentRequirements {
    public static func supports(_ exercise: Exercise, ids: Set<String>, using type: String? = nil) -> Bool {
        let owned = GymInventory.normalized(ids)
        return (exercise.equipmentOptions ?? []).contains { route in
            (type == nil || route.contains(type!)) && Set(route).isSubset(of: owned)
        }
    }
    /// Smallest complete route; this never adds every alternative provider.
    public static func missing(for exercise: Exercise, ids: Set<String>, using type: String? = nil) -> Set<String>? {
        let owned = GymInventory.normalized(ids)
        let routes: [[String]] = (exercise.equipmentOptions ?? []).filter { type == nil || $0.contains(type!) }
        let missing: [Set<String>] = routes.map { Set<String>($0).subtracting(owned) }
        return missing.sorted { a, b in
            if a.count != b.count { return a.count < b.count }
            return a.sorted().joined(separator: ",") < b.sorted().joined(separator: ",")
        }.first
    }
    public static func description(for exercise: Exercise) -> String {
        (exercise.equipmentOptions ?? []).map { route in route.isEmpty ? "Bodyweight / floor space" : route.compactMap { GymEquipment.item($0)?.name }.joined(separator: " + ") }.joined(separator: " or ")
    }
}

public enum GymInventory {
    public static func normalized(_ ids: Set<String>) -> Set<String> {
        var result = ids
        if result.remove("barbell-rack") != nil { result.formUnion(["barbell", "power-rack"]) }
        return result.intersection(Set(GymEquipment.all.map(\.id)))
    }
    public static func starter(for profile: UserProfile) -> Set<String> {
        if let ids = profile.gymEquipmentIDs { return normalized(ids) }
        var ids = Set<String>()
        for (equipment, id) in [(Equipment.dumbbells, "dumbbells"), (.bench, "bench"), (.barbell, "barbell"), (.cable, "cable"), (.pullup, "pullup-bar"), (.bands, "bands")] where profile.equipment.contains(equipment) { ids.insert(id) }
        if profile.equipment.contains(.barbell) { ids.insert("power-rack") }
        if profile.equipment.contains(.machines) { ids.formUnion(commonMachineIDs) }
        if let modes = profile.cardioPreferences?.available { ids.formUnion(GymEquipment.all.filter { $0.cardioMode.map(modes.contains) == true }.map(\.id)) }
        return ids
    }
    private static let commonMachineIDs: Set<String> = ["lat-pulldown", "seated-row", "chest-press", "leg-press", "leg-extension", "leg-curl"]
    public static func configured(_ profile: UserProfile, ids: Set<String>, catalog: Catalog) -> UserProfile {
        var p = profile
        let ids = normalized(ids)
        p.gymEquipmentIDs = ids
        p.equipment = ids.compactMap(GymEquipment.item).reduce(Set([Equipment.bodyweight])) { $0.union($1.provides) }
        var stations = p.gymStations ?? []
        for i in stations.indices {
            if let type = stations[i].equipmentID, let equipment = GymEquipment.item(type) {
                stations[i].available = ids.contains(type)
                // Refresh reviewed capabilities while retaining identity, name and load history.
                stations[i].exerciseIDs = equipment.exerciseIDs
            }
        }
        for type in GymEquipment.all where ids.contains(type.id) && type.recordsLoadSeparately {
            if !stations.contains(where: { $0.equipmentID == type.id }) {
                var station = GymStation(id: type.stationID, name: type.name, exerciseIDs: type.exerciseIDs, preferred: false)
                station.equipmentID = type.id; stations.append(station)
            }
        }
        let physicalModes = Set(GymEquipment.all.compactMap(\.cardioMode))
        let chosenModes = Set(ids.compactMap { GymEquipment.item($0)?.cardioMode })
        if p.cardioPreferences != nil || !chosenModes.isEmpty {
            var cardio = p.cardioPreferences ?? CardioPreferences()
            cardio.available = cardio.available.subtracting(physicalModes).union(chosenModes)
            if cardio.available.isEmpty { cardio.available.insert(.walking) }
            if !cardio.available.contains(cardio.preferred) { cardio.preferred = CardioMode.allCases.first { cardio.available.contains($0) } ?? .walking }
            p.cardioPreferences = cardio
        }
        p.gymStations = stations; p.exactMachineInventory = true
        return p
    }
    public static func adding(_ ids: Set<String>, to profile: UserProfile, catalog: Catalog) -> UserProfile {
        guard !ids.isEmpty else { return profile }
        return configured(profile, ids: starter(for: profile).union(ids), catalog: catalog)
    }
    public static func scoped(_ profile: UserProfile, to scope: String?) -> UserProfile {
        guard let scope else { return profile }
        var profile = profile
        if profile.gymStations != nil { for i in profile.gymStations!.indices { profile.gymStations![i].historyScope = scope } }
        return profile
    }
}

public enum ExerciseVariety: String, Codable, CaseIterable, Identifiable, Sendable {
    case steady = "Keep exercises familiar"
    case fortnightly = "A little variety every 2 weeks"
    public var id: String { rawValue }
}

public enum ExerciseVariation {
    public static let sourceIDs = ["exercise-variation", "variation-motivation"]
    /// Variation rotates every 4 weeks (research-strength row 13: after a stall or every 4–8 weeks, keeping
    /// one stable indicator lift per pattern). The saved case name still reads "fortnightly" for old files.
    public static let blockDays = 28
    public static func block(on day: Date, since anchor: Date, calendar: Calendar = .current) -> Int {
        max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: anchor), to: calendar.startOfDay(for: day)).day ?? 0) / blockDays
    }
    // Match a movement function; not a claim that every variation grows every region equally.
    public static let families: [String: [String]] = [
        "elbowExtension": ["overhead-cable-extension", "triceps", "rope-pushdown", "db-triceps", "lying-db-extension", "machine-triceps-extension", "ez-lying-extension"],
        "elbowFlexion": ["db-curl", "cable-curl", "incline-db-curl", "preacher-curl", "barbell-curl", "ez-curl", "ez-preacher-curl"],
        "lateralRaise": ["lateral-raise", "cable-lateral", "machine-lateral-raise", "band-lateral-raise"],
        "rearDelt": ["rear-fly", "reverse-pec-deck", "cable-rear-fly", "band-pull-apart"],
        "kneeFlexion": ["leg-curl", "lying-leg-curl", "band-curl", "kneeling-leg-curl", "standing-leg-curl", "cable-leg-curl"],
        "kneeExtension": ["leg-extension", "single-leg-extension", "cable-leg-extension"],
        "hipAbduction": ["hip-abduction-machine", "cable-hip-abduction", "side-lying-hip-abduction", "standing-machine-abduction", "multi-hip-abduction"],
        "hipAdduction": ["hip-adduction-machine", "cable-hip-adduction", "side-lying-hip-adduction", "multi-hip-adduction"],
        "calf": ["calf-raise", "machine-standing-calf", "standing-calf", "db-calf", "donkey-calf-raise", "horizontal-press-calf"]
    ]
    public static func choice(from choices: [Exercise], pattern: String, block: Int) -> Exercise? {
        guard block > 0, let family = families[pattern], let first = choices.first else { return nil }
        let variants = [first] + family.compactMap { id in choices.first { $0.id == id && id != first.id } }
        guard variants.count > 1 else { return nil }
        return variants[block % variants.count]
    }
}

public enum ExerciseSwapScope: String, CaseIterable, Identifiable, Sendable {
    case session = "This workout", plan = "This plan"
    public var id: String { rawValue }
}
