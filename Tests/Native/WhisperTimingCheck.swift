import Foundation

@main struct WhisperTimingCheck {
    static func main() throws {
        var page = Meeting(title: "Test", project: "", source: "")
        var clip = Clip(side: .system, start: 5, seconds: 3)
        clip.engine = "На этом Mac · Whisper Large v3 Turbo"
        page.add(clip)
        var row = Line(clip: clip.id, side: .system, at: 5, text: "Два слова.", end: 8)
        row.name = "A"
        page.lines = [row]
        precondition(WhisperTiming.needed(for: page))
        let good = [[0.1, 0.35, 0.9], [0.8, 1.15, 0.8]]
        let words = WhisperTiming.validated(good, row: row)
        precondition(words?.first?.at == 5.1 && words?.last?.end == 6.15)
        precondition(words?.map(\.text).joined(separator: " ") == row.text)
        for bad in [[good[0]], [good[0], [0.2,0.6,1]], [good[0],[1,4,0.7]],
                    [good[0], [1,.nan,1]], [[0,0.1,0.1], [1,2,0.1]]] {
            precondition(WhisperTiming.validated(bad, row: row) == nil)
        }
        page.lines[0].original = "Правка"
        precondition(!WhisperTiming.needed(for: page))
        page.lines[0] = row
        page.lines[0].words = words
        precondition(!WhisperTiming.needed(for: page))
        page.lines[0] = row
        page.lines[0].text = "An English phrase."
        precondition(!WhisperTiming.needed(for: page))
        print("PASS WhisperX eligibility, bounds, ordering, confidence and original text")
    }
}
