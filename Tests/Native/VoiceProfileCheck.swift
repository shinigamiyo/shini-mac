import Foundation

@main struct VoiceProfileCheck {
    static func main() throws {
        let bytes = Data(#"{"id":"D37A0979-9972-4763-B3B0-D8A363C4A5BD","name":"A","vector":[1,0]}"#.utf8)
        var a = try JSONDecoder().decode(VoiceProfile.self, from: bytes)
        precondition(a.count(.speakerKit) == 1 && a.count(.fluid) == 0)
        precondition(VoiceProfile.suggestion(for: [1,0], from: [a], engine: .fluid) == nil)
        try a.add([0.96,0.2], engine: .speakerKit)
        try a.add([0,1], engine: .fluid)
        precondition(VoiceProfile.suggestion(for: [1,0], from: [a]) == "A")
        precondition(VoiceProfile.suggestion(for: [0,1], from: [a], engine: .fluid) == "A")
        let b = VoiceProfile(name: "B", vector: [1,0.1])
        precondition(VoiceProfile.suggestion(for: [1,0], from: [a,b]) == nil)
        precondition(VoiceProfile.suggestions(for: [1:[1,0],2:[1,0.1]], from: [a], engine: .speakerKit).isEmpty)
        for bad: [Float] in [[0,0], [1,0], [1], [1,.nan], [0,.infinity]] {
            do { try a.add(bad, engine: .speakerKit); fatalError("Invalid sample") } catch is Problem {}
        }
        try a.add([0.85,0.32], engine: .speakerKit)
        do { try a.add([0.85,0.51], engine: .speakerKit); fatalError("Limit") } catch is Problem {}
        let stored = try JSONDecoder().decode(VoiceProfile.self, from: JSONEncoder().encode(a))
        precondition(stored.id == a.id && stored.count(.speakerKit) == 3 && stored.count(.fluid) == 1)
        print("PASS legacy decoding, separate encoders, ambiguity, duplicate and limit")
    }
}
