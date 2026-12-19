import Foundation

@main struct WordTimingCheck {
    static func main() throws {
        let row = Line(clip: UUID(), side: .system, at: 12, text: "Да, давайте. Нет", end: 24)
        let pieces = [SpeechPiece(text: " Да", at: 1, duration: 0.1),
                      SpeechPiece(text: ",", at: 1.1, duration: 0.1),
                      SpeechPiece(text: " да", at: 1.3, duration: 0.15),
                      SpeechPiece(text: "вайте.", at: 1.5, duration: 0.2),
                      SpeechPiece(text: " Нет", at: 8, duration: 0.3)]
        let result = WordTiming.lines(pieces, for: row)
        precondition(result.count == 2 && result[0].id == row.id && result[1].at == 20)
        precondition(result[0].text == "Да, давайте." && result[0].words?.count == 2)
        precondition(WordTiming.lines([], for: row)[0].text == row.text)
        precondition(WordTiming.lines(Array(pieces.dropLast()), for: row)[0].words == nil)
        let data = try JSONEncoder().encode(result)
        let saved = try JSONDecoder().decode([Line].self, from: data)
        precondition(saved[1].words == result[1].words)
        print("PASS token timing, punctuation, pauses, fallback, persistence")
    }
}
