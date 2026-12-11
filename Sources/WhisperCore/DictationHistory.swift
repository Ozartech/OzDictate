import Foundation

public enum HistorySaving: String, CaseIterable, Sendable {
    case off, transcripts, recordings

    public var title: String {
        switch self {
        case .off: "Off"
        case .transcripts: "Transcripts only"
        case .recordings: "Transcripts and audio"
        }
    }
}

public struct HistoryEntry: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let transcript: String
    public let isPartial: Bool
    public let audioDuration: TimeInterval?
    public let audioWasLimited: Bool

    public init(id: UUID, date: Date, transcript: String, isPartial: Bool,
                audioDuration: TimeInterval?, audioWasLimited: Bool) {
        self.id = id
        self.date = date
        self.transcript = transcript
        self.isPartial = isPartial
        self.audioDuration = audioDuration
        self.audioWasLimited = audioWasLimited
    }
}

public actor DictationHistory {
    public static let retentionDays = 14
    public static let byteLimit = 512 * 1024 * 1024
    private static let metadataByteLimit = 1024 * 1024

    private let root: URL
    private let retention: TimeInterval
    private let maximumBytes: Int
    private let files = FileManager.default

    public init(root: URL = URL.applicationSupportDirectory
                    .appending(path: "Open Whisper/History", directoryHint: .isDirectory),
                retention: TimeInterval = TimeInterval(retentionDays * 24 * 60 * 60),
                maximumBytes: Int = byteLimit) {
        self.root = root
        self.retention = retention
        self.maximumBytes = maximumBytes
    }

    public func entries(now: Date = .now) throws -> [HistoryEntry] {
        var bytes = 0
        var retained: [HistoryEntry] = []
        for (entry, size) in try storedEntries() {
            if now.timeIntervalSince(entry.date) > retention || size > maximumBytes - bytes {
                try remove(entry.id)
            } else {
                bytes += size
                retained.append(entry)
            }
        }
        return retained
    }

    @discardableResult
    public func save(id: UUID, date: Date, transcript: String, isPartial: Bool, audio: DictationAudio?) throws -> [HistoryEntry] {
        let destination = folder(id)
        guard !transcript.isEmpty else { return try entries() }

        if try !historyDirectoryExists() {
            try files.createDirectory(at: root, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
        }
        guard !files.fileExists(atPath: destination.path) else { return try entries() }
        let stage = root.appending(path: ".pending-" + UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stage) }

        var savedAudio: DictationAudio?
        if let audio {
            let audioFile = stage.appending(path: "audio.wav")
            do {
                try audio.write(to: audioFile)
                try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: audioFile.path)
                savedAudio = audio
            } catch {
                // A recording write must not prevent the transcript from being saved.
                if files.fileExists(atPath: audioFile.path) { try files.removeItem(at: audioFile) }
            }
        }
        let entry = HistoryEntry(id: id, date: date, transcript: transcript, isPartial: isPartial,
                                 audioDuration: savedAudio?.duration, audioWasLimited: savedAudio?.isLimited ?? false)
        let metadata = try JSONEncoder().encode(entry)
        guard metadata.count <= Self.metadataByteLimit else { throw CocoaError(.fileWriteUnknown) }
        let metadataFile = stage.appending(path: "entry.json")
        try metadata.write(to: metadataFile, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: metadataFile.path)
        try files.moveItem(at: stage, to: destination)
        return try entries()
    }

    public func remove(_ id: UUID) throws {
        let entry = folder(id)
        guard try historyDirectoryExists(), Self.isDirectory(entry) else { return }
        do { try files.removeItem(at: entry) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { }
    }

    public func audioURL(for id: UUID) -> URL? {
        let entry = folder(id)
        guard (try? historyDirectoryExists()) == true, Self.isDirectory(entry) else { return nil }
        let audio = entry.appending(path: "audio.wav")
        return Self.regularFileSize(audio) == nil ? nil : audio
    }

    private func folder(_ id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func storedEntries() throws -> [(HistoryEntry, Int)] {
        guard try historyDirectoryExists() else { return [] }
        let directories = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        for directory in directories {
            let name = directory.lastPathComponent
            if name.hasPrefix(".pending-"), UUID(uuidString: String(name.dropFirst(".pending-".count))) != nil,
               Self.isDirectory(directory) {
                // An interrupted save can leave its private staging directory.
                try files.removeItem(at: directory)
            }
        }
        return directories.compactMap { directory -> (HistoryEntry, Int)? in
            guard let id = UUID(uuidString: directory.lastPathComponent), Self.isDirectory(directory) else { return nil }
            let metadata = directory.appending(path: "entry.json")
            guard let size = Self.regularFileSize(metadata), size <= Self.metadataByteLimit,
                  let data = try? Data(contentsOf: metadata),
                  let entry = try? JSONDecoder().decode(HistoryEntry.self, from: data),
                  entry.id == id else { return nil }
            let audioSize = Self.regularFileSize(directory.appending(path: "audio.wav")) ?? 0
            return (entry, audioSize + data.count)
        }.sorted { $0.0.date > $1.0.date }
    }

    private func historyDirectoryExists() throws -> Bool {
        do {
            let info = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink == false else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            return true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return false
        }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return info?.isDirectory == true && info?.isSymbolicLink == false
    }

    private static func regularFileSize(_ url: URL) -> Int? {
        let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info?.isRegularFile == true, info?.isSymbolicLink == false else { return nil }
        return info?.fileSize
    }
}
