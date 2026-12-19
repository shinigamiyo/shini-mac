import Foundation
import CryptoKit

/// A meeting-local annotation, never a biometric profile.
package struct SpeakerMark: Codable {
    let clip: UUID
    let at: Double
    let digest: Data
    let name: String
}

package extension Line {
    var participant: String {
        if let name { return name }
        if side == .microphone { return "Микрофон" }
        return voice == nil ? "Не определено" : speaker
    }
    var participantKey: String {
        if let name { return "name:" + name.key }
        if side == .microphone { return "mic" }
        return voice.map { "voice:\($0)" } ?? "unknown"
    }
}

package extension Meeting {
    var participantNames: [String] {
        Array(Set(lines.compactMap(\.name) + (speakerMarks ?? []).map(\.name))).sorted()
    }

    mutating func markSpeaker(_ line: Line, name: String) throws {
        guard line.side == .system, !name.clean.isEmpty, clips.contains(where: { $0.id == line.clip }) else {
            throw Problem("Выберите реплику собеседника и введите имя.")
        }
        var marks = speakerMarks ?? []
        marks.removeAll { $0.clip == line.clip && $0.at == line.at }
        marks.append(SpeakerMark(clip: line.clip, at: line.at, digest: Data(SHA256.hash(data: Data(line.text.utf8))), name: name.clean))
        speakerMarks = marks
        if let i = lines.firstIndex(where: { $0.id == line.id }) {
            lines[i].name = name.clean
            lines[i].isVoiceAnchor = true
        }
    }

    mutating func applyMarks(to clip: UUID) {
        guard let marks = speakerMarks else { return }
        for mark in marks where mark.clip == clip {
            let hits = lines.indices.filter {
                lines[$0].clip == clip && Data(SHA256.hash(data: Data(lines[$0].text.utf8))) == mark.digest && abs(lines[$0].at - mark.at) < 0.3
            }
            if hits.count == 1, let i = hits.first, lines[i].name == nil {
                lines[i].name = mark.name
                lines[i].isVoiceAnchor = true
            }
        }
    }

    mutating func nameAnchoredVoices(includeExisting: Bool = false) {
        let groups = Dictionary(grouping: lines.indices.filter { lines[$0].side == .system && lines[$0].voice != nil },
                                by: { lines[$0].voice })
        for group in groups.values {
            guard group.contains(where: {
                lines[$0].mixedVoices != true && (includeExisting ? lines[$0].name != nil : lines[$0].isVoiceAnchor == true)
            }) else { continue }
            let names = Set(group.compactMap { lines[$0].name })
            guard names.count == 1, let name = names.first else { continue }
            for i in group where lines[i].name == nil { lines[i].name = name }
        }
    }

    mutating func assignPair(local: String, remote: String) throws {
        guard !remote.clean.isEmpty, !local.clean.isEmpty, remote.key != local.key else {
            throw Problem("Укажите два разных имени.")
        }
        let names = Dictionary(uniqueKeysWithValues: lines.filter { $0.name == nil }.map {
            ($0.id, $0.side == .system ? remote.clean : local.clean)
        })
        try correct([:], names: names)
    }

    mutating func combineParticipant(_ key: String, into name: String) throws {
        guard !name.clean.isEmpty, key != "unknown" else { throw Problem("Выберите определённого участника.") }
        let names = Dictionary(uniqueKeysWithValues: lines.filter { $0.participantKey == key }.map { ($0.id, name.clean) })
        try correct([:], names: names)
    }
}
