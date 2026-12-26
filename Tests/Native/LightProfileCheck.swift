import Foundation

/// This executable runs only under make check-profile, inside a fresh fake home.
@main struct LightProfileCheck {
    static func main() throws {
        let env = ProcessInfo.processInfo.environment
        let fake = URL(fileURLWithPath: env["CFFIXED_USER_HOME"] ?? "/").resolvingSymlinksInPath()
        let support = URL.applicationSupportDirectory.resolvingSymlinksInPath()
        precondition(fake.lastPathComponent.hasPrefix("check-home.") && support.path.hasPrefix(fake.path + "/"))
        precondition(AppProfile.isLight && AppProfile.service == "com.shinigamiyo.shini.light")
        precondition(AppProfile.trialPrefix == "com.shinigamiyo.shini.light.soundcheck-")
        precondition(AppProfile.voicePrefix == "com.shinigamiyo.shini.light.voice-")

        let production = support.appendingPathComponent("Shini")
        let light = support.appendingPathComponent("Shini Light")
        let manager = FileManager.default
        let archive = Library()
        let pack = PackStorage(rawValue: "asr-tiny", sources: [])
        precondition(archive.base.path == light.path + "/Meetings")
        precondition(pack.folder.path == light.path + "/Models/asr-tiny")
        precondition(WhisperTiming.root.path == light.path + "/Alignment/whisperx-ru-v1")
        precondition(SpeechModel.allCases.allSatisfy { $0.bytes > 0 })
        precondition(SpeechModel.allCases.allSatisfy { !$0.shared })

        // The same meeting ID exists in both profiles. Recovery of a .writing
        // meeting would rewrite its metadata if Light consulted the wrong root.
        var fixture = Meeting(title: "Private fixture", project: "Test", source: "Fixture")
        fixture.phase = .writing
        let original = try JSONEncoder().encode(fixture)
        let path = production.appendingPathComponent("Meetings/\(fixture.id.uuidString)/meeting.json")
        try manager.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try original.write(to: path)
        try manager.createDirectory(at: production.appendingPathComponent("Models/asr-tiny"), withIntermediateDirectories: true)
        let empty = try archive.load()
        precondition(empty.meetings.isEmpty && empty.skipped == 0 && !pack.exists)
        fixture.title = "Light fixture"
        try archive.prepare(fixture.id)
        try archive.save(fixture)
        let recovered = try archive.load()
        precondition(recovered.meetings.count == 1 && recovered.meetings[0].phase == .interrupted)
        precondition(recovered.meetings[0].title == fixture.title)
        let unchanged = try Data(contentsOf: path)
        precondition(unchanged == original)
        print("PASS isolated meeting recovery, model paths, Keychain service and temporary prefixes")
    }
}
