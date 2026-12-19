import Foundation

package struct TimedWord: Codable, Equatable {
    package let text: String
    package let at: Double
    package var end: Double
}

struct SpeechPiece: Decodable {
    let text: String
    let at, duration: Double
}

enum WordTiming {
    /// Keep the recognizer's text authoritative. A partial alignment is worse
    /// than preserving the original segment without word metadata.
    static func lines(_ pieces: [SpeechPiece], for line: Line) -> [Line] {
        guard let limit = line.end else { return [line] }
        var words = [TimedWord]()
        var previous = line.at
        for piece in pieces {
            let at = line.at + piece.at
            guard at >= previous, at <= limit + 0.15 else { return [line] }
            previous = at
            let text = piece.text.replacingOccurrences(of: "▁", with: " ")
            if text.clean.isEmpty { continue }
            let end = min(limit, at + (piece.duration > 0 ? piece.duration : 0.08))
            if words.isEmpty || text.first?.isWhitespace == true {
                guard end > at else { return [line] }
                words.append(TimedWord(text: text.clean, at: at, end: end))
            } else {
                let last = words.removeLast()
                words.append(TimedWord(text: last.text + text, at: last.at, end: max(last.end, end)))
            }
        }
        guard !words.isEmpty, words.map(\.text).joined(separator: " ") == line.text else { return [line] }
        var groups = [[TimedWord]]()
        for word in words {
            if let last = groups.last?.last, word.at - last.end < 0.8 {
                groups[groups.count - 1].append(word)
            } else { groups.append([word]) }
        }
        return groups.enumerated().map { line.slice($0.element, keepingID: $0.offset == 0) }
    }
}

extension Line {
    func slice(_ group: [TimedWord], keepingID: Bool) -> Line {
        var row = Line(clip: clip, side: side, at: group[0].at,
                       text: group.map(\.text).joined(separator: " "), end: group.last?.end)
        row.words = group
        if keepingID { row.id = id }
        return row
    }
}

package extension Meeting {
    /// Recover old Parakeet timing only for an exact match. The existing row,
    /// its references and its manual attribution survive reprocessing.
    var timingCandidates: [Clip] {
        let groups = Dictionary(grouping: lines, by: \.clip)
        return clips.filter { clip in
            guard clip.side == .system, clip.engine?.contains(SpeechModel.parakeet.title) == true,
                  let rows = groups[clip.id], rows.count == 1, let row = rows.first else { return false }
            return row.words == nil && row.original == nil
        }
    }

    mutating func recoverTiming(_ rows: [Line], for clip: Clip) {
        guard let i = lines.firstIndex(where: { $0.clip == clip.id }),
              rows.allSatisfy({ $0.clip == clip.id && $0.words != nil }),
              let first = rows.first, let last = rows.last,
              rows.map(\.text).joined(separator: " ") == lines[i].text else { return }
        var copy = lines[i]
        copy.at = first.at
        copy.end = last.end
        copy.words = rows.flatMap { $0.words ?? [] }
        lines[i] = copy
    }
}
