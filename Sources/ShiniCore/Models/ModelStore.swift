import Darwin
import Foundation
import CryptoKit

package enum ModelPack: String, CaseIterable, Identifiable {
    case speech, voices, summary

    package var id: String { rawValue }
    package var title: String {
        switch self {
        case .speech: return "Речь · Whisper Large v3 Turbo"
        case .voices: return "Голоса · SpeakerKit"
        case .summary: return "Конспект · Qwen3 4B"
        }
    }

    private var sources: [ModelSource] {
        switch self {
        case .speech: return [.whisper, .tokenizer]
        case .voices: return [.speakers]
        case .summary: return [.qwen]
        }
    }

    private var storage: PackStorage { PackStorage(rawValue: rawValue, sources: sources) }
    package var bytes: Int64 { storage.bytes }
    package var exists: Bool { storage.exists }
    package var available: Bool { storage.available }
    package func trash() throws { try storage.trash() }
    package func install(progress: @escaping (Int64, String) async -> Void) async throws {
        try await storage.install(progress: progress)
    }

    func ready() throws -> URL {
        guard available else { throw Problem("Установите комплект «\(title)» в настройках.") }
        return storage.folder
    }
}

struct PackStorage {
    let rawValue: String
    let sources: [ModelSource]
    var bytes: Int64 { sources.flatMap(\.files).reduce(0) { $0 + $1.size } }
    private var version: String { sources.map(\.revision).joined(separator: "\n") }
    private var base: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Shini/Models", isDirectory: true)
    }
    var folder: URL { base.appendingPathComponent(rawValue, isDirectory: true) }
    package var exists: Bool { FileManager.default.fileExists(atPath: folder.path) }

    package var available: Bool {
        guard (try? String(contentsOf: folder.appendingPathComponent("revision"), encoding: .utf8)) == version
        else { return false }
        return sources.allSatisfy { source in
            let root = base.appendingPathComponent(source.destination)
            return source.files.allSatisfy { file in
                let url = root.appendingPathComponent(file.path)
                guard let info = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                      let length = info.fileSize, info.isRegularFile == true else { return false }
                return Int64(length) == file.size
            }
        }
    }

    package func trash() throws {
        try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
    }

    package func install(progress: @escaping (Int64, String) async -> Void) async throws {
        let fm = FileManager.default
        guard !exists else { throw Problem("Сначала уберите предыдущий комплект в Корзину.") }
        let staging = base.appendingPathComponent("." + UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }
        let free = try base.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        guard let free, Int64(free) > bytes + 536_870_912 else { throw Problem("Недостаточно места для комплекта и запаса 512 МБ.") }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var done: Int64 = 0
        for source in sources {
            let root = staging.appendingPathComponent(source.destination)
            for asset in source.files {
                try Task.checkCancellation()
                let path = source.prefix + asset.path
                guard let url = URL(string: "https://huggingface.co/\(source.repository)/resolve/\(source.revision)/\(path)") else {
                    throw Problem("Некорректный адрес комплекта.")
                }
                await progress(done, asset.path)
                let watcher = DownloadProgress(offset: done, name: asset.path, report: progress)
                let (tmp, response) = try await session.download(from: url, delegate: watcher)
                defer { try? fm.removeItem(at: tmp) }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      http.url?.scheme == "https", try asset.matches(tmp) else {
                    throw Problem("Не удалось проверить файл \(asset.path). Комплект не установлен.")
                }
                let destination = root.appendingPathComponent(asset.path)
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: tmp, to: destination)
                done += asset.size
                await progress(done, asset.path)
            }
        }
        try Task.checkCancellation()
        var prepared = staging.appendingPathComponent(rawValue)
        try version.write(to: prepared.appendingPathComponent("revision"), atomically: true, encoding: .utf8)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try prepared.setResourceValues(values)
        try fm.moveItem(at: prepared, to: folder)
    }
}

extension Asset {
    func matches(_ url: URL) throws -> Bool {
        guard let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              Int64(length) == size else { return false }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var sha = SHA256()
        var git = Insecure.SHA1()
        git.update(data: Data("blob \(size)\0".utf8))
        // A new Foundation Data per read can retain hundreds of MB until the
        // autorelease pool drains. Stream the same bytes through one buffer.
        let useSHA256 = digest.count == 64
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        var total: Int64 = 0
        try buffer.withUnsafeMutableBytes { raw in
            while true {
                try Task.checkCancellation()
                let n = Darwin.read(handle.fileDescriptor, raw.baseAddress, raw.count)
                if n == 0 { break }
                if n < 0 {
                    let code = errno
                    if code == EINTR { continue }
                    throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
                }
                total += Int64(n)
                let bytes = UnsafeRawBufferPointer(start: raw.baseAddress, count: n)
                if useSHA256 { sha.update(bufferPointer: bytes) } else { git.update(bufferPointer: bytes) }
            }
        }
        guard total == size else { return false }
        let result = digest.count == 64 ? Array(sha.finalize()) : Array(git.finalize())
        return result.map { String(format: "%02x", $0) }.joined() == digest
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let offset: Int64
    let name: String
    let report: (Int64, String) async -> Void
    // URLSession delivers callbacks serially for each download.
    private var last: Int64 = 0

    init(offset: Int64, name: String, report: @escaping (Int64, String) async -> Void) {
        self.offset = offset
        self.name = name
        self.report = report
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesWritten - last >= 1_048_576 else { return }
        last = totalBytesWritten
        Task { await report(offset + totalBytesWritten, name) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
