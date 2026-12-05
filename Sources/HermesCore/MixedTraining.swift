import Foundation

public enum MixedTraining {
    /// Assign weekdays from a fixed Monday–Sunday week, independent of the day a plan is opened.
    public static func strengthWeekdays(for profile: UserProfile) -> Set<Int> {
        let days = Set(profile.weekdays).sorted()
        let count = min(max(0, profile.strengthDays), days.count)
        guard count > 0 else { return [] }
        return Set((0..<count).map { days[$0 * days.count / count] })
    }

    public static func bodyweightProfile(_ profile: UserProfile) -> UserProfile {
        var result = profile
        result.equipment = [.bodyweight]
        // An empty exact inventory allows floor movements (a towel over a door, a sturdy table); the
        // travel kit adds bands, suspension straps, a doorway bar and sliders.
        result.gymEquipmentIDs = profile.travelKit == true ? LadderEngine.travelKit : []
        result.gymStations = nil
        result.exactMachineInventory = true
        result.knownLoads = [:]
        result.emphasis = .balanced
        result.supportingPriorities = []
        result.exerciseVariety = .steady
        if var cardio = result.cardioPreferences {
            cardio.available = cardio.available.intersection([.walking, .running])
            if cardio.available.isEmpty { cardio.available = [.walking] }
            if !cardio.available.contains(cardio.preferred) { cardio.preferred = cardio.mode }
            result.cardioPreferences = cardio
        }
        return result
    }

    public static func profile(_ profile: UserProfile, for session: TrainingSession) -> UserProfile {
        session.bodyweightOnly == true ? bodyweightProfile(profile) : profile
    }

    public static func choiceKey(_ pattern: String, bodyweight: Bool) -> String {
        bodyweight ? "bodyweight:" + pattern : pattern
    }
}
