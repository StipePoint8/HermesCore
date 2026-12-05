import Foundation

public enum ContentNotices {
    public static var anatomyAttribution: String { text("ANATOMY-LICENSE") }
    public static var anatomyLicense: String { text("CC-BY-4.0") }
    private static func text(_ name: String) -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: "txt"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return "The notice could not be opened. See the linked source and licence."
        }
        return content
    }
}
