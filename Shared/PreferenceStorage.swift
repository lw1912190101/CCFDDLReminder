import Foundation

struct BackupRecord: Identifiable, Sendable {
    let url: URL
    let date: Date
    let size: Int
    var id: String { url.lastPathComponent }
}

struct BackupStorage {
    let directory: URL

    func list() throws -> [BackupRecord] {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fields: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
        return try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(fields))
            .compactMap { file -> BackupRecord? in
                guard file.pathExtension == "json", file.lastPathComponent.hasPrefix("CCF-"),
                      let values = try? file.resourceValues(forKeys: fields), values.isRegularFile == true,
                      values.isSymbolicLink != true, let date = values.contentModificationDate else { return nil }
                return BackupRecord(url: file, date: date, size: values.fileSize ?? 0)
            }.sorted { $0.date > $1.date }
    }

    @discardableResult
    func save(_ preferences: Preferences, automatic: Bool) throws -> [BackupRecord] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(preferences)
        let decoded = try Preferences.imported(from: data)
        guard decoded == preferences else { throw CocoaError(.fileWriteUnknown) }
        let kind = automatic ? "Auto" : "Manual"
        _ = try list()
        let file = directory.appendingPathComponent("CCF-\(kind)-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).json")
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        let records = try list()
        for old in records.filter({ $0.id.hasPrefix("CCF-Auto-") }).dropFirst(30) {
            try? FileManager.default.removeItem(at: old.url)
        }
        return try list()
    }
}

struct FolderState: Codable, Sendable {
    var path = ""
    var revision = ""
    var last: Preferences?
    var hadLocalFile: Bool? = nil
}

struct PreferenceEnvelope: Codable, Sendable {
    let schema: Int
    let revision: String
    let updated_at: String
    var preferences: Preferences
}

enum FolderSync {
    enum Action: Equatable { case keep, publish, receive, conflict }
    struct Result: Sendable {
        let action: Action
        let revision: String
        let prefs: Preferences
    }

    static func portable(_ input: Preferences) -> Preferences {
        var snapshot = input
        snapshot.issue_sync = true
        if snapshot.art_mode == "photo" { snapshot.art_mode = "scenery" }
        return snapshot
    }

    static func merging(_ incoming: Preferences, device: Preferences) -> Preferences {
        var local = incoming
        local.issue_sync = device.issue_sync
        if device.art_mode == "photo" { local.art_mode = "photo" }
        return local
    }

    // A missing local file after pairing is not an intentional reset to the defaults.
    static func canReadLocal(_ file: URL, state: FolderState) -> Bool {
        if FileManager.default.fileExists(atPath: file.path) {
            guard let data = try? Data(contentsOf: file) else { return false }
            return (try? Preferences.imported(from: data)) != nil
        }
        if state.revision.isEmpty { return true }
        return state.hadLocalFile != true && state.last == portable(Preferences())
    }

    // Schema 1 is a complete portable snapshot. Manual imports still accept older partial files.
    private static func validSnapshot(_ obj: [String: Any], stamp: String) throws -> Bool {
        let clock = ISO8601DateFormatter()
        if stamp.contains(".") { clock.formatOptions.insert(.withFractionalSeconds) }
        guard clock.date(from: stamp) != nil,
            let defaults = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Preferences())) as? [String:Any]
        else { return false }
        return defaults.keys.allSatisfy { key in
            key == "issue_sync" || key == "skipped_release_version" || (obj[key] != nil && !(obj[key] is NSNull))
        }
    }

    static func transfer(_ state: FolderState, local: Preferences, force: Action? = nil,
                         expected: Result? = nil, localFile: URL? = nil) throws -> Result {
        if let localFile, !canReadLocal(localFile, state: state) {
            throw CocoaError(.fileReadCorruptFile)
        }
        let dir = URL(fileURLWithPath: state.path, isDirectory: true)
        let file = dir.appendingPathComponent("CCFDDLReminder-sync.json")
        let fm = FileManager.default
        let prefs = portable(local)
        guard !state.path.isEmpty, try dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw CocoaError(.fileNoSuchFile)
        }
        let original: Data?
        if fm.fileExists(atPath: file.path) {
            let meta = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard meta.isRegularFile == true, meta.isSymbolicLink != true, (meta.fileSize ?? 0) <= 5*1024*1024 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let data = try Data(contentsOf: file)
            let remote = try JSONDecoder().decode(PreferenceEnvelope.self, from: data)
            guard remote.schema == 1, UUID(uuidString: remote.revision) != nil,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String:Any],
                  let obj = json["preferences"] as? [String:Any],
                  try validSnapshot(obj, stamp: remote.updated_at) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let other = portable(remote.preferences)
            if force != nil && (expected?.revision != remote.revision || expected?.prefs != other) {
                return Result(action: .conflict, revision: remote.revision, prefs: other)
            }
            if prefs == other {
                return Result(action: .keep, revision: remote.revision, prefs: prefs)
            }
            let remoteChanged = state.revision != remote.revision || state.last != other
            let localChanged = state.last != prefs
            if force == nil && remoteChanged && localChanged {
                return Result(action: .conflict, revision: remote.revision, prefs: other)
            }
            if force == .receive || (force == nil && remoteChanged) {
                return Result(action: .receive, revision: remote.revision, prefs: other)
            }
            original = data
        } else {
            // A missing cloud file after a successful sync may only be temporarily unavailable.
            guard state.revision.isEmpty, force == nil else { throw CocoaError(.fileNoSuchFile) }
            original = nil
        }

        let envelope = PreferenceEnvelope(schema: 1, revision: UUID().uuidString,
            updated_at: ISO8601DateFormatter().string(from: Date()), preferences: prefs)
        guard var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(envelope)) as? [String:Any],
              var shared = json["preferences"] as? [String:Any] else { throw CocoaError(.fileWriteUnknown) }
        shared.removeValue(forKey: "issue_sync")
        json["preferences"] = shared
        let bytes = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .prettyPrinted])
        guard bytes.count <= 5 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        if let original {
            guard try Data(contentsOf: file) == original else { throw CocoaError(.fileWriteFileExists) }
            try bytes.write(to: file, options: .atomic)
        } else {
            try bytes.write(to: file, options: .withoutOverwriting)
        }
        return Result(action: .publish, revision: envelope.revision, prefs: prefs)
    }
}
