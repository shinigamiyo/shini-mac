import Foundation
import Darwin

/// Optional, explicitly requested forced alignment. The text is authoritative.
/// No profile, file name, meeting metadata or recording path leaves the process.
package enum WhisperTiming {
    static let root = URL.applicationSupportDirectory.appendingPathComponent("Shini/Alignment/whisperx-ru-v1")
    private static let python = root.appendingPathComponent("py/bin/python")
    static let script = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Voices/align.py")

    package static var available: Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: python.path) && fm.isReadableFile(atPath: script.path) &&
            (try? String(contentsOf: root.appendingPathComponent("revision"), encoding: .utf8)) == "whisperx-3.8.6-ru-v1" &&
            fm.isReadableFile(atPath: root.appendingPathComponent("russian/pytorch_model.bin").path)
    }

    static func candidates(_ page: Meeting) -> [Int] {
        let clips = Set(page.clips.filter {
            $0.side == .system && ($0.engine?.hasPrefix("На этом Mac · Whisper") ?? false)
        }.map(\.id))
        return page.lines.indices.filter { index in
            let row = page.lines[index]
            guard row.side == .system, clips.contains(row.clip), row.words == nil, row.original == nil,
                  row.at >= 0, let end = row.end, end > row.at, end - row.at <= 35, end <= page.duration + 0.01,
                  row.text.utf8.count < 8192, row.text.contains(where: { $0.isLetter }) else { return false }
            let letters = row.text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
            return letters.filter { (0x0400...0x04FF).contains($0.value) }.count * 2 > letters.count
        }
    }

    package static func needed(for page: Meeting) -> Bool { !candidates(page).isEmpty }

    static func validated(_ values: [[Double]], row: Line) -> [TimedWord]? {
        let words = row.text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let limit = row.end, !words.isEmpty, words.count == values.count,
              words.joined(separator: " ") == row.text else { return nil }
        var result = [TimedWord]()
        var previous = 0.0
        for (text, value) in zip(words, values) {
            guard value.count == 3, value.allSatisfy(\.isFinite), value[0] >= previous, value[1] > value[0],
                  value[1] <= limit - row.at + 0.005, (0...1).contains(value[2]) else { return nil }
            let start = row.at + value[0]
            let stop = min(row.at + value[1], limit)
            guard stop > start else { return nil }
            result.append(TimedWord(text: text, at: start, end: stop))
            previous = value[1]
        }
        // Reject low-evidence alignments as a whole; never insert guessed words.
        guard values.reduce(0.0, { $0 + $1[2] }) / Double(words.count) >= 0.5 else { return nil }
        return result
    }

    private struct Header: Encodable { let text: String; let count: Int }

    static func refine(_ page: Meeting, audio: [Float], worker: URL = script) async throws -> (Meeting, Int) {
        let indices = candidates(page)
        guard !indices.isEmpty else { return (page, 0) }
        let failure = Problem("WhisperX не смог уточнить время слов. Снимите флажок WhisperX и повторите. Запись не изменена.")
        let child = Process()
        child.executableURL = python
        child.arguments = ["-I", "-B", worker.path]
        child.environment = ["HOME": root.path, "PATH": "/usr/bin:/bin"]
        let input = Pipe(), output = Pipe()
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { throw failure }
        try Task.checkCancellation()
        do { try child.run() } catch { throw failure }
        return try await withTaskCancellationHandler {
            defer {
                try? writer.close()
                if child.isRunning { child.terminate() }
                child.waitUntilExit()
            }
            do {
                for index in indices {
                    try Task.checkCancellation()
                    let row = page.lines[index]
                    guard let end = row.end else { throw failure }
                    let a = Int((row.at * 16000).rounded()), b = min(audio.count, Int((end * 16000).rounded()))
                    guard a >= 0, a < b else { throw failure }
                    var header = try JSONEncoder().encode(Header(text: row.text, count: b - a))
                    header.append(10)
                    try writer.write(contentsOf: header)
                    try audio[a..<b].withUnsafeBytes { try writer.write(contentsOf: Data($0)) }
                }
                try writer.close()
                let bytes = try output.fileHandleForReading.readToEnd() ?? Data()
                child.waitUntilExit()
                try Task.checkCancellation()
                guard child.terminationStatus == 0 else { throw failure }
                let results = try JSONDecoder().decode([[[Double]]].self, from: bytes)
                guard results.count == indices.count else { throw failure }
                var copy = page
                var count = 0
                for (i, values) in zip(indices, results) {
                    if let words = validated(values, row: page.lines[i]) {
                        copy.lines[i].words = words
                        count += words.count
                    }
                }
                return (copy, count)
            } catch {
                try Task.checkCancellation()
                throw failure
            }
        } onCancel: {
            if child.isRunning { child.terminate() }
        }
    }
}
