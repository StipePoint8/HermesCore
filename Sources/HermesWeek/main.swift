import Foundation
import HermesCore

let catalog = try Catalog.bundled()
let engine = PlanningEngine(catalog: catalog)
let equipment = Set(CommandLine.arguments.dropFirst())
let gym: Set<String> = equipment.isEmpty ? ["barbell", "power-rack", "flat-bench", "dumbbells"] : equipment
for id in gym.sorted() where GymEquipment.item(id) == nil {
    throw CoachError.invalid("Unknown equipment ID: " + id + ". Try dumbbells or flat-bench.")
}

var profile = UserProfile()
profile.adultConfirmed = true
profile.weekdays = [1, 3, 5]
profile.strengthDays = 3
profile.bodyweightWeekdays = [5]
profile.experience = .regular
profile.split = .fullBody
profile = GymInventory.configured(profile, ids: gym, catalog: catalog)

var calendar = Calendar(identifier: .iso8601)
calendar.timeZone = TimeZone(secondsFromGMT: 0)!
let monday = calendar.date(from: DateComponents(year: 2026, month: 10, day: 5))!
let plan = try engine.makePlan(profile: profile, history: [], from: monday, calendar: calendar)
let titles = ["Monday", "Wednesday", "Friday"]
print("Gym: " + gym.sorted().joined(separator: ", "))
for (day, slot) in zip(titles, plan.sessions.filter({ $0.session.kind == .strength }).prefix(3)) {
    print("\n" + day + (slot.session.bodyweightOnly == true ? " · home" : " · gym"))
    for item in slot.session.exercises {
        guard let exercise = catalog.exercise(item.exerciseID) else { continue }
        print("  " + exercise.name + " · " + String(item.sets.count) + " sets")
    }
    if let item = slot.session.exercises.first, let source = catalog.sources(item.sourceIDs).first {
        print("  First exercise: " + item.reason)
        print("  Reference: " + source.title + " " + source.url)
        print("  Evidence limit: " + source.limitation)
    }
}
