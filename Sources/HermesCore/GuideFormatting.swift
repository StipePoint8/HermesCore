import Foundation

/// Presentation only: preserves the saved answer instead of regenerating advice from today's state.
public struct GuideDocument: Sendable {
    public struct Block: Identifiable, Sendable {
        public let id: Int
        public let label: String?
        public let text: String
        public var isEvidence: Bool { label?.localizedCaseInsensitiveContains("evidence") == true }
    }
    public struct Section: Identifiable, Sendable {
        public let id: Int
        public let number: String?
        public let title: String?
        public let subtitle: String?
        public let blocks: [Block]
    }
    public let sections: [Section]
    public init(_ text: String) {
        let paragraphs = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        sections = paragraphs.enumerated().map { index, paragraph in
            var lines = paragraph.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            var number: String?, title: String?, subtitle: String?
            if let first = lines.first, let range = first.range(of: #"^\d+\. "#, options: .regularExpression) {
                number = String(first[range]).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                let heading = String(first[range.upperBound...]).components(separatedBy: " — ")
                title = heading[0]; subtitle = heading.count > 1 ? heading.dropFirst().joined(separator: " — ") : nil
                lines.removeFirst()
            }
            let blocks = lines.enumerated().map { offset, line -> Block in
                if let colon = line.range(of: ": "), !line[..<colon.lowerBound].contains("://"), line.distance(from: line.startIndex, to: colon.lowerBound) < 90 {
                    let label = String(line[..<colon.lowerBound])
                    return Block(id: offset, label: label, text: String(line[colon.upperBound...]))
                }
                return Block(id: offset, label: nil, text: line)
            }
            return Section(id: index, number: number, title: title, subtitle: subtitle, blocks: blocks)
        }
    }
}

public enum GuideTypography {
    public struct Sequence: Sendable {
        public let movements: [String]
        public let explanation: String
    }
    /// Separate the generated exercise order without changing its order or subsequent reasoning.
    public static func sequence(_ text: String) -> Sequence? {
        guard let end = text.range(of: ". ") else { return nil }
        let heading = String(text[..<end.lowerBound])
        guard heading.contains(" → ") else { return nil }
        let movements = heading.components(separatedBy: " → ")
        guard movements.count > 1, movements.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        return .init(movements: movements, explanation: String(text[end.upperBound...]))
    }
    public static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n\n").filter { !$0.isEmpty }.flatMap { paragraph -> [String] in
            guard paragraph.count > 240 else { return [paragraph] }
            var boundaries: [String.Index] = []
            paragraph.enumerateSubstrings(in: paragraph.startIndex..<paragraph.endIndex, options: [.bySentences, .substringNotRequired]) { _, range, _, _ in
                boundaries.append(range.upperBound)
            }
            guard boundaries.count > 2 else { return [paragraph] }
            // Slice the original text so punctuation, symbols and unrecognised fragments survive.
            var start = paragraph.startIndex
            var result: [String] = []
            for index in stride(from: 1, to: boundaries.count - 1, by: 2) {
                let end = boundaries[index]
                result.append(String(paragraph[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines))
                start = end
            }
            result.append(String(paragraph[start...]).trimmingCharacters(in: .whitespacesAndNewlines))
            return result.filter { !$0.isEmpty }
        }
    }
    public static func facts(_ text: String) -> [String] {
        text.components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    public struct Table: Sendable {
        public struct Row: Sendable {
            public let label: String
            public let value: String
        }
        public let title: String
        public let rows: [Row]
    }
    public struct WorkSummary: Sendable {
        public let tables: [Table]
        public let note: String
    }
    /// Accept only the complete known format. Older or edited prose falls back to ordinary text.
    public static func workSummary(_ text: String) -> WorkSummary? {
        let first = "Working sets — "
        let second = ". Muscle involvement across saved and remaining work — "
        let last = ". Direct and assisting sets stay separate"
        guard text.hasPrefix(first), let middle = text.range(of: second), let end = text.range(of: last), middle.upperBound < end.lowerBound else { return nil }
        func rows(_ text: String) -> [Table.Row]? {
            let parts = text.components(separatedBy: "; ")
            let result = parts.compactMap { row -> Table.Row? in
                guard let colon = row.range(of: ": "), colon.lowerBound > row.startIndex, colon.upperBound < row.endIndex else { return nil }
                return .init(label: String(row[..<colon.lowerBound]), value: String(row[colon.upperBound...]))
            }
            return result.count == parts.count ? result : nil
        }
        guard let allocation = rows(String(text[text.index(text.startIndex, offsetBy: first.count)..<middle.lowerBound])), let coverage = rows(String(text[middle.upperBound..<end.lowerBound])) else { return nil }
        return .init(tables: [.init(title: "Working sets", rows: allocation), .init(title: "Muscle involvement across saved and remaining work", rows: coverage)], note: String(text[text.index(end.lowerBound, offsetBy: 2)...]))
    }
}
