import Foundation

/// 会议 DDL 条目模型（与 Python 抓取脚本输出的 JSON 结构一致）
public struct ConferenceItem: Codable, Identifiable, Hashable {
    public var id: String { guid.isEmpty ? "\(conference)|\(type)|\(deadline_ts ?? 0)" : guid }

    public let title: String
    public let conference: String
    public let type: String
    public let link: String
    public let guid: String
    public let deadline: String?
    public let deadline_ts: Double?
    public let full_name: String?
    public let date: String?
    public let location: String?
    public let website: String?
    public let dblp: String?

    public struct Category: Codable, Hashable {
        public let abbr: String?
        public let name: String?
    }
    public let category: Category

    public struct Levels: Codable, Hashable {
        public let ccf: String?
        public let core: String?
        public let thcpl: String?
    }
    public let ccf: Levels

    /// 剩余时间描述
    public func remaining(now: Date = Date()) -> String {
        guard let ts = deadline_ts else { return "未知" }
        let dl = Date(timeIntervalSince1970: ts)
        let delta = dl.timeIntervalSince(now)
        if delta <= 0 { return "已截止" }
        if delta < 60 { return "不足 1 分钟" }
        let days = Int(delta) / 86400
        let hours = (Int(delta) % 86400) / 3600
        if days > 0 {
            return hours > 0 ? "\(days) 天 \(hours) 时" : "\(days) 天"
        }
        if hours > 0 { return "\(hours) 小时" }
        let minutes = Int(delta) / 60
        return "\(minutes) 分钟"
    }

    /// 剩余天数（用于倒计时大字）
    public func remainingDays(now: Date = Date()) -> Int {
        guard let ts = deadline_ts else { return 0 }
        let delta = Date(timeIntervalSince1970: ts).timeIntervalSince(now)
        return max(0, Int(delta) / 86400)
    }
}

/// 数据文件根结构
public struct DataRoot: Codable {
    public let fetched_at: String?
    public let source: String?
    public let count: Int?
    public let items: [ConferenceItem]
}

/// 用户偏好设置（与 Python storage.py 保持一致）
public struct Preferences: Codable, Equatable {
    public var ccf_levels: [String] = ["A", "B"]
    public var include_no_ccf: Bool = false
    public var keywords: [String] = []
    public var excluded_conferences: [String] = []
    public var included_conferences: [String] = []
    public var deadline_types: [String] = ["Paper Submission", "Abstract Deadline"]
    public var remind_days_ahead: Int = 7
    public var notify_daily: Bool = true
    public var notify_hour: Int = 9
    public var notify_minute: Int = 0
    public var max_menu_items: Int = 10
    public var countdown_max_days: Int = 30
    public var desktop_widget_enabled: Bool = false
    public var desktop_widget_size: String = "medium"
    public var desktop_widget_floating: Bool = false

    public init() {}
}

/// 数据访问层：主 App 与 Widget 共享，从 Application Support 读取 JSON
public final class SharedDataStore {
    public static let shared = SharedDataStore()

    public let appSupportDir: URL
    public let dataFile: URL
    public let preferencesFile: URL

    private init() {
        let home: URL
        if Bundle.main.bundleIdentifier == "com.ccfddl.reminder.widget" {
            home = URL(fileURLWithPath: NSHomeDirectory())
        } else {
            home = FileManager.default.homeDirectoryForCurrentUser
        }
        appSupportDir = home.appendingPathComponent(
            "Library/Application Support/CCFDDLReminder")
        dataFile = appSupportDir.appendingPathComponent("conferences.json")
        preferencesFile = appSupportDir.appendingPathComponent("preferences.json")
    }

    /// 读取会议数据
    public func loadData() -> DataRoot? {
        guard let data = try? Data(contentsOf: dataFile) else { return nil }
        return try? JSONDecoder().decode(DataRoot.self, from: data)
    }

    /// 读取偏好
    public func loadPreferences() -> Preferences {
        if let data = try? Data(contentsOf: preferencesFile),
           let prefs = Self.decodePreferences(data) {
            return prefs
        }
        return Preferences()
    }

    public static func decodePreferences(_ data: Data) -> Preferences? {
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaults = try? JSONEncoder().encode(Preferences()),
              var merged = try? JSONSerialization.jsonObject(with: defaults) as? [String: Any] else { return nil }
        merged.merge(saved) { _, new in new }
        guard let combined = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
        return try? JSONDecoder().decode(Preferences.self, from: combined)
    }

    /// 按偏好过滤会议（与 Python 过滤逻辑一致）
    public func filter(_ items: [ConferenceItem], with prefs: Preferences) -> [ConferenceItem] {
        let levels = Set(prefs.ccf_levels)
        let types = Set(prefs.deadline_types)
        let included = prefs.included_conferences.map { $0.lowercased() }
        let excluded = prefs.excluded_conferences.map { $0.lowercased() }
        let keywords = prefs.keywords.map { $0.lowercased() }

        return items.filter { item in
            guard let ts = item.deadline_ts, ts.isFinite, ts > Date().timeIntervalSince1970 else { return false }
            // 级别
            if let ccf = item.ccf.ccf {
                if !levels.isEmpty && !levels.contains(ccf) { return false }
            } else {
                if !prefs.include_no_ccf { return false }
            }
            // 类型
            if !types.isEmpty && !types.contains(item.type) { return false }
            // 黑白名单
            let conf = item.conference.lowercased()
            if !included.isEmpty {
                if !included.contains(where: { conf.contains($0) }) { return false }
            } else if !excluded.isEmpty {
                if excluded.contains(where: { conf.contains($0) }) { return false }
            }
            // 关键词
            if !keywords.isEmpty {
                let haystack = [
                    item.conference, item.full_name ?? "",
                    item.category.name ?? "", item.category.abbr ?? "", item.title,
                ].joined(separator: " ").lowercased()
                if !keywords.contains(where: { haystack.contains($0) }) { return false }
            }
            return true
        }.sorted { ($0.deadline_ts ?? 0) < ($1.deadline_ts ?? 0) }
    }

    /// 即将到期（在 remind_days_ahead 天内）
    public func upcoming(now: Date = Date()) -> [ConferenceItem] {
        guard let root = loadData() else { return [] }
        return filter(root.items, with: loadPreferences())
    }
}

/// GitHub stable-release metadata; shared so version parsing can be tested without UI.
struct SoftwareRelease: Decodable {
    let tag_name: String
    let body: String?
    let draft: Bool
    let prerelease: Bool

    static func versionParts(_ value: String) -> [Int]? {
        let text = value.hasPrefix("v") ? String(value.dropFirst()) : value
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        return numbers + Array(repeating: 0, count: 3 - numbers.count)
    }

    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard let remote = versionParts(candidate), let local = versionParts(installed) else { return false }
        return local.lexicographicallyPrecedes(remote)
    }
}
