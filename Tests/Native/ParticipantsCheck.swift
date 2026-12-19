import Foundation

@main struct ParticipantsCheck {
    static func main() throws {
        var m = Meeting(title:"test", project:"", source:"")
        let clip = Clip(side:.system, start:0, seconds:12)
        m.add(clip)
        var a = Line(clip:clip.id, side:.system, at:1, text:"a")
        var b = Line(clip:clip.id, side:.system, at:2, text:"b")
        var c = Line(clip:clip.id, side:.system, at:3, text:"c")
        let d = Line(clip:UUID(), side:.microphone, at:1.5, text:"local")
        a.voice = 1; b.voice = 1; c.voice = 2
        try m.markSpeaker(a, name:"Alex")
        try m.apply([a,b,c], to:clip, engine:"test")
        m.lines.append(d)
        let saved = try JSONEncoder().encode(m)
        m = try JSONDecoder().decode(Meeting.self, from:saved)
        m.nameAnchoredVoices()
        precondition(m.lines.map(\.name) == ["Alex","Alex",nil,nil])
        var conflict = m
        conflict.lines[1].name = "Ben"
        conflict.lines.append(b)
        conflict.nameAnchoredVoices()
        precondition(conflict.lines.last?.name == nil)
        try m.combineParticipant(c.participantKey, into:"Alex")
        precondition(m.lines[2].name == "Alex")
        try m.assignPair(local:"Me",remote:"Someone else")
        precondition(m.lines.map(\.name) == ["Alex","Alex","Alex","Me"])
        do { try m.combineParticipant("unknown", into:"Alex"); preconditionFailure() } catch {}
        print("PASS live marks, restart, conflict, merge, explicit pair, preserved names")
    }
}
