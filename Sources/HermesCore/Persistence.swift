import Foundation

public struct StateRepository: Sendable {
    public let directory: URL
    public var stateURL: URL { directory.appendingPathComponent("training.json") }
    public var backupURL: URL { directory.appendingPathComponent("training.previous.json") }
    public var beforeImportURL: URL { directory.appendingPathComponent("training.before-import.json") }
    public init(directory: URL) { self.directory = directory }

    public func load() throws -> AppState {
        let data: Data
        do { data = try Data(contentsOf: stateURL) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return AppState() }
        let state = try JSONDecoder.hermes.decode(AppState.self, from: data)
        try validateSchema(state)
        return state
    }
    public func recoverPrevious() throws -> AppState {
        let state = try JSONDecoder.hermes.decode(AppState.self, from: Data(contentsOf: backupURL))
        try validateSchema(state)
        return state
    }
    public func save(_ state: AppState) throws {
        try validateSchema(state)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var location = directory
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try location.setResourceValues(values)
        let data = try JSONEncoder.hermes.encode(state)
        var options: Data.WritingOptions = .atomic
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        // Only preserve a decodable prior version. Never replace a good recovery file with corrupt data.
        if FileManager.default.fileExists(atPath: stateURL.path), let previous = try? Data(contentsOf: stateURL), (try? JSONDecoder.hermes.decode(AppState.self, from: previous)) != nil {
            try previous.write(to: backupURL, options: options)
        }
        try data.write(to: stateURL, options: options)

    }
    public func export(_ state: AppState) throws -> Data {
        var personal = state; personal.professionalWorkspace = nil; personal.professionalMode = nil
        return try JSONEncoder.hermes.encode(personal)
    }
    /// Preserve an independent undo copy before replacing personal data. Later saves do not overwrite it.
    public func restore(_ imported: AppState, preserving current: AppState, catalog: Catalog) throws -> AppState {
        try PersonalBackup.validate(imported, catalog: catalog)
        var next = imported
        next.professionalWorkspace = current.professionalWorkspace
        next.professionalMode = current.professionalMode
        next.healthEnabled = false
        next.restAlertsEnabled = false
        next.active?.restUntil = nil
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var options: Data.WritingOptions = .atomic
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try JSONEncoder.hermes.encode(current).write(to: beforeImportURL, options: options)
        try save(next)
        return next
    }
    public func loadBeforeImport() throws -> AppState {
        let state = try JSONDecoder.hermes.decode(AppState.self, from: Data(contentsOf: beforeImportURL))
        try validateSchema(state)
        return state
    }
    public func delete() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }
    private func validateSchema(_ state: AppState) throws {
        guard state.schemaVersion == 1 else { throw CoachError.invalid("This training file belongs to a newer app version. Update Hermes before opening it; your data has not been replaced.") }
    }
}
extension JSONEncoder {
    public static var hermes: JSONEncoder { let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; return encoder }
}
extension JSONDecoder {
    public static var hermes: JSONDecoder { let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; return decoder }
}
