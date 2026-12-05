import Foundation

public struct CoachClient: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var goal: String
    public let createdAt: Date
    public var archived = false
    public var notes: [ClientNote] = []
    public init(name: String, goal: String, now: Date = Date()) { id = UUID(); self.name = name; self.goal = goal; createdAt = now }
}
public struct ClientNote: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let text: String
    public init(_ text: String, date: Date = Date()) { id = UUID(); self.text = text; self.date = date }
}
public struct ProfessionalWorkspace: Codable, Equatable, Sendable {
    public var name: String
    public var clients: [CoachClient] = []
    public init(name: String) { self.name = name }
}

public enum ClientJourney {
    public static func read(from url: URL) throws -> AppState {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        // Bound the actual read, including files that change size after selection.
        return try decode(file.read(upToCount: 10_000_001) ?? Data())
    }
    public static func decode(_ data: Data) throws -> AppState {
        guard data.count <= 10_000_000 else { throw CoachError.invalid("Choose a training export smaller than 10 MB.") }
        let state = try JSONDecoder.hermes.decode(AppState.self, from: data)
        guard state.schemaVersion == 1, state.professionalWorkspace == nil else { throw CoachError.invalid("Choose one client's personal training export, not a coaching workspace.") }
        return state
    }
    /// Import outcomes only. Coach plans, active work, private questions and health access remain separate.
    public static func merge(_ source: AppState, into destination: inout AppState) throws {
        guard source.schemaVersion == 1, source.professionalWorkspace == nil else { throw CoachError.invalid("This is not a supported personal training export.") }
        func appendUnique<T: Identifiable & Equatable>(_ incoming: [T], to records: inout [T]) throws {
            for item in incoming {
                if let existing = records.first(where: { $0.id == item.id }) {
                    guard existing == item else { throw CoachError.invalid("An existing record differs from this export. Review the client's corrected record before importing; saved history was not overwritten.") }
                } else { records.append(item) }
            }
        }
        var candidate = destination
        try appendUnique(source.history, to: &candidate.history)
        try appendUnique(source.measurements, to: &candidate.measurements)
        var mobility = candidate.mobilityHistory ?? []
        try appendUnique(source.mobilityHistory ?? [], to: &mobility); candidate.mobilityHistory = mobility
        var reviews = candidate.flexibilityReviews ?? []
        try appendUnique(source.flexibilityReviews ?? [], to: &reviews); candidate.flexibilityReviews = reviews
        destination = candidate
    }
}
