import Foundation

package struct OverlayPreferences: Codable {
    package var idle = true
    package var external = false
    package var width = 1.0
    package var height = 1.0
    package var left = false
    package var scale = 1.0
    package var vertical = 0.5
    package var autoHide = false
    package var handle = true
    package var screen = "auto"
    package var foregroundOnly = false
    package var showResult = true
    package var showText = true
    package init() {}
}

package extension Preferences {
    var layout: OverlayPreferences {
        get { overlay ?? OverlayPreferences() }
        set { overlay = newValue }
    }
}

/// A reversible reading filter. Never delete or rewrite the stored source lines.
package enum EchoFilter {
    static func tokens(_ text: String) -> [Substring] {
        text.key.replacingOccurrences(of: "ё", with: "е").split { !$0.isLetter && !$0.isNumber }
    }

    static func similar(_ a: [Substring], _ b: [Substring]) -> Bool {
        guard min(a.count,b.count) >= 5 else { return false }
        if a == b { return true }
        let short = a.count <= b.count ? a : b
        let long = a.count <= b.count ? b : a
        if short.count >= 7, short.count * 2 >= long.count,
           long.indices.contains(where: { long[$0...].starts(with: short) }) { return true }
        guard short.count >= 9, short.count * 10 >= long.count * 8 else { return false }
        let pairs = Set(zip(long, long.dropFirst()).map { String($0) + " " + $1 })
        let hits = zip(short, short.dropFirst()).filter { pairs.contains(String($0) + " " + $1) }
        return hits.count * 10 >= (short.count - 1) * 9
    }

    package static func clean(_ lines: [Line], keeping ids: Set<UUID> = []) -> [Line] {
        let calls = lines.filter { $0.side == .system }
        guard !calls.isEmpty else { return lines }
        var j = 0
        return lines.filter { line in
            guard line.side == .microphone, line.name == nil, line.original == nil, !ids.contains(line.id) else { return true }
            while j < calls.count && calls[j].at < line.at - 5 { j += 1 }
            let mic = tokens(line.text)
            guard mic.count >= 5 else { return true }
            for other in calls[j...].prefix(while: { $0.at <= line.at + 5 }) {
                if let end = other.end, end < line.at - 0.35 { continue }
                if let end = line.end, end < other.at - 0.35 { continue }
                let remote = tokens(other.text)
                // Never suppress a longer microphone statement containing an extra response.
                if mic.count <= remote.count && similar(mic, remote) { return false }
            }
            return true
        }
    }
}

package extension Meeting {
    var readingLines: [Line] {
        EchoFilter.clean(lines, keeping: protectedLines.union((chapters ?? []).map(\.id)).union(flags.compactMap(\.lineID)))
    }
}

package enum ReadingMode: String, CaseIterable {
    case standard = "Фильтр эха"
    case call = "Только звонок"
    case all = "Обе дорожки"
    package func rows(_ page: Meeting) -> [Line] {
        switch self {
        case .standard: return page.readingLines
        case .call: return page.lines.filter { $0.side == .system }
        case .all: return page.lines
        }
    }
}
