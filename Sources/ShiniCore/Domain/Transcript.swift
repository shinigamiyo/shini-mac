import Foundation

package struct Term: Codable, Identifiable {
    package let id: UUID
    package let heard: String
    package let spelling: String

    package init(_ heard: String, _ spelling: String) {
        id = UUID()
        self.heard = heard.clean
        self.spelling = spelling.clean
    }
}

/// A single literal pass, longest alternative first. Do not feed replacements
/// into other rules or interpret dollar signs as capture references.
package struct Glossary {
    private let pattern: NSRegularExpression?
    private let spellings: [String: String]

    package init(_ terms: [Term]) throws {
        var index = [String: String]()
        for term in terms {
            guard !term.heard.isEmpty, !term.spelling.isEmpty,
                  term.heard.count <= 100, term.spelling.count <= 100,
                  index[term.heard.lowercased()] == nil else {
                throw Problem("Заполните обе колонки без повторов. Максимум 100 символов на поле.")
            }
            index[term.heard.lowercased()] = term.spelling
        }
        spellings = index
        let words = index.keys.sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let edge = #"[\p{L}\p{M}\p{N}_]"#
        pattern = words.isEmpty ? nil : try NSRegularExpression(
            pattern: "(?<!\(edge))(?:\(words))(?!\(edge))", options: .caseInsensitive)
    }

    package func apply(_ value: String) -> String {
        guard let pattern else { return value }
        let input = value as NSString
        let output = NSMutableString(string: value)
        for hit in pattern.matches(in: value, range: NSRange(location: 0, length: input.length)).reversed() {
            if let replacement = spellings[input.substring(with: hit.range).lowercased()] {
                output.replaceCharacters(in: hit.range, with: replacement)
            }
        }
        return output as String
    }
}

package struct Chapter: Codable, Identifiable {
    package let id: UUID
    package let summary: String
}

package extension Meeting {
    var protectedLines: Set<UUID> {
        Set(decisions.filter { $0.review != .declined }.map(\.evidence))
    }

    mutating func correct(_ edits: [UUID: String], names: [UUID: String]) throws {
        let locked = protectedLines
        var changed = false
        for i in lines.indices {
            let id = lines[i].id
            if let text = edits[id]?.clean, text != lines[i].text {
                guard !locked.contains(id), !text.isEmpty else { throw Problem("Цитата защищена или текст пуст.") }
                if lines[i].original == nil { lines[i].original = lines[i].text }
                lines[i].text = text
                changed = true
            }
            if let name = names[id]?.clean, name != lines[i].speaker {
                lines[i].name = name.isEmpty ? nil : name
                changed = true
            }
        }
        if changed { overview = ""; chapters = nil }
    }
}

package extension Line {
    var speaker: String { name ?? voice.map { "Собеседник \($0)" } ?? side.rawValue }

    mutating func normalize(using glossary: Glossary) {
        let revised = glossary.apply(text)
        if revised != text { original = text; text = revised }
    }
}
