import Foundation

@main struct VoiceAlignmentCheck {
    static func main() throws {
        var page = Meeting(title: "Test", project: "", source: "")
        var clip = Clip(side: .system, start: 0, seconds: 12)
        clip.engine = SpeechModel.parakeet.title
        page.add(clip)
        let old = Line(clip: clip.id, side: .system, at: 0, text: "Да Нет Может", end: 12)
        page.lines = [old]
        precondition(page.timingCandidates.count == 1)
        let fresh = WordTiming.lines(["Да"," Нет"," Может"].enumerated().map {
            SpeechPiece(text: $0.element, at: 8 + Double($0.offset), duration: 0.6)
        }, for: old)
        page.recoverTiming([], for: clip)
        precondition(page.lines[0].words == nil)
        page.recoverTiming(fresh, for: clip)
        let turns = [SpeechTurn(start: 8, end: 9, voice: 10), SpeechTurn(start: 9, end: 11, voice: 20),
                     SpeechTurn(start: 10, end: 11, voice: 10)]
        let result = VoiceLabels.aligned(page, turns: turns)
        precondition(result.lines.map(\.voice) == [1,2,nil])
        precondition(result.lines[0].id == old.id && result.lines[0].at == 8)
        precondition(result.lines.map(\.text).joined(separator: " ") == old.text)
        page.lines[0].name = "A"
        let named = VoiceLabels.aligned(page, turns: turns).lines
        precondition(named.count == 1 && named[0].name == "A" && named[0].mixedVoices == true)
        page.lines[0].name = nil
        try page.correct([old.id: "Исправлено"], names: [:])
        precondition(VoiceLabels.aligned(page, turns: turns).lines.first?.text == "Исправлено")
        // A 40% simultaneous interruption must not go to the loud/long speaker.
        let overlap = [SpeechTurn(start: 8, end: 12, voice: 1), SpeechTurn(start: 9.1, end: 9.35, voice: 2)]
        var remote = old
        remote.at = 8
        remote.words = fresh.flatMap { $0.words ?? [] }
        page.lines = [remote]
        let split = VoiceLabels.aligned(page, turns: overlap).lines
        precondition(split.map(\.voice) == [1, nil, 1] && split[1].mixedVoices == true)
        precondition(split.compactMap(\.words).flatMap { $0 } == remote.words)
        remote.name = "Manual"
        page.lines = [remote]
        let locked = VoiceLabels.aligned(page, turns: overlap).lines
        precondition(locked.count == 1 && locked.first?.voice == nil && locked.first?.name == "Manual")
        precondition(locked.first?.mixedVoices == true && locked.first?.id == remote.id)
        let clean = VoiceLabels.isolatedSeconds(overlap)
        precondition(clean[1] == 3.75 && clean[2] == nil)
        print("PASS short answer, speaker change, overlap, legacy, names, edits")
    }
}
