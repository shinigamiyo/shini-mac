import SwiftUI

/// Pure display projection. Copy, export and chat context keep the original reply.
struct AnswerBody: View {
    let source: String
    struct Block {
        var text: String
        var marker = ""
        var heading = false
        var code = false
        var indent = false
    }

    static func parse(_ source: String) -> [Block] {
        var blocks = [Block]()
        var fenced = false
        for line in source.components(separatedBy: "\n") {
            var value = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("```") { fenced.toggle(); continue }
            if fenced { blocks.append(Block(text: line, code: true)); continue }
            if value.isEmpty { continue }
            if let range = value.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                blocks.append(Block(text: String(value[range.upperBound...]), heading: true))
            } else if value.hasPrefix("**"), value.hasSuffix("**"), value.count > 4,
                      !value.dropFirst(2).dropLast(2).contains("**") {
                blocks.append(Block(text: String(value.dropFirst(2).dropLast(2)), heading: true))
            } else if let range = value.range(of: #"^(?:[-*+•]|\d{1,4}[.)])\s+"#, options: .regularExpression) {
                let prefix = value[range].trimmingCharacters(in: .whitespaces)
                value.removeSubrange(range)
                blocks.append(Block(text: value, marker: prefix.count == 1 ? "•" : String(prefix.dropLast()),
                                    indent: line.hasPrefix("  ")))
            } else {
                blocks.append(Block(text: value))
            }
        }
        return blocks
    }

    var citations: Set<Int> = []

    var document: NSAttributedString {
        let result = ReadingDocument()
        for block in Self.parse(source) {
            var value = block.text
            if !block.code && !citations.isEmpty {
                // Remove only verified citation tags, never arbitrary bracketed text.
                for match in block.text.matches(of: #/[ \t]*\[([0-9]+)(?:\s*[-–—]\s*[0-9]+)?\](?!\()/#).reversed() {
                    if let id = Int(match.1), citations.contains(id) {
                        value.removeSubrange(match.range)
                    }
                }
                if value.isEmpty { continue }
            }
            result.paragraph(value, heading: block.heading, code: block.code,
                             marker: block.marker, indent: block.indent, markdown: true)
        }
        return result.text
    }

    var body: some View {
        ReadingText(content: document).frame(maxWidth: .infinity, alignment: .leading)
    }
}
