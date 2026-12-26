import Foundation

/// 截止紧迫度分级
public enum DeadlineUrgency: Int, Comparable, Sendable {
    case expired = 0
    case critical = 1   // < 3 天
    case soon = 2       // < 7 天
    case upcoming = 3   // < 30 天
    case later = 4      // >= 30 天

    public static func < (lhs: DeadlineUrgency, rhs: DeadlineUrgency) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// 顶部菜单栏显示模式
public enum MenuBarDisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case nameAndCountdown = "nameAndCountdown"
    case countdownOnly = "countdownOnly"
    case iconOnly = "iconOnly"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .nameAndCountdown: return "会议简称 + 倒计时"
        case .countdownOnly: return "仅显示倒计时"
        case .iconOnly: return "仅显示图标"
        }
    }
}

/// CCF 官方 10 大研究领域目录
public struct CCFDomain: Identifiable, Hashable, Sendable {
    public let abbr: String
    public let name: String
    public let shortName: String

    public var id: String { abbr }

    public static let all: [CCFDomain] = [
        CCFDomain(abbr: "AI", name: "人工智能", shortName: "人工智能"),
        CCFDomain(abbr: "SE", name: "软件工程/系统软件/程序设计语言", shortName: "软件工程与系统"),
        CCFDomain(abbr: "SC", name: "网络与信息安全", shortName: "网络与信息安全"),
        CCFDomain(abbr: "DS", name: "计算机体系结构/并行与分布计算/存储系统", shortName: "体系结构与存储"),
        CCFDomain(abbr: "CG", name: "计算机图形学与多媒体", shortName: "图形学与多媒体"),
        CCFDomain(abbr: "DB", name: "数据库/数据挖掘/内容检索", shortName: "数据库与数据挖掘"),
        CCFDomain(abbr: "NW", name: "计算机网络", shortName: "计算机网络"),
        CCFDomain(abbr: "HI", name: "人机交互与普适计算", shortName: "人机交互与普适"),
        CCFDomain(abbr: "CT", name: "计算机科学理论", shortName: "计算机科学理论"),
        CCFDomain(abbr: "MX", name: "交叉/综合/新兴", shortName: "交叉/综合/新兴"),
    ]

    public static let byAbbr: [String: CCFDomain] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.abbr, $0) }
    )

    public static func displayName(for abbr: String?) -> String? {
        guard let abbr = abbr?.uppercased() else { return nil }
        return byAbbr[abbr]?.name
    }
}

/// 会议 DDL 条目模型
public struct ConferenceItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String {
        if !guid.isEmpty { return guid }
        return "\(conference)|\(type)|\(Int(deadline_ts ?? 0))"
    }

    public let title: String
    public let conference: String
    public let type: String
    public let link: String
    public let guid: String
    public var deadline: String?
    public var deadline_ts: Double?
    public var raw_deadline: String?
    public var raw_timezone: String?
    public var catalog_name: String?
    public var journal_id: String?
    /// Publisher supplied date only. The internal last second is strictly for sorting/expiry.
    public var issue_day: String?
    public var isIssue: Bool { issue_day != nil && guid.hasPrefix("issue:") }

    public static func dayStart(_ day: String) -> Date? {
        let fields = day.split(separator: "-", omittingEmptySubsequences: false)
        guard fields.map({ $0.utf8.count }) == [4,2,2],
              fields.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        let parts = fields.compactMap { Int($0) }
        guard parts.count == 3, (1900...9999).contains(parts[0]),
              (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        let cal = Calendar(identifier: .gregorian)
        let comp = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard comp.isValidDate(in: cal) else { return nil }
        return cal.date(from: comp)
    }

    func issueDays(_ now: Date) -> Int? {
        guard let day = issue_day, let target = Self.dayStart(day) else { return nil }
        let cal = Calendar(identifier: .gregorian)
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: target).day
    }

    public var originalDeadlineText: String? {
        guard let raw = raw_deadline, let tz = raw_timezone else { return nil }
        return "\(tz) \(raw)"
    }

    public var isCustom: Bool { guid.hasPrefix("custom:") }

    public var displayConference: String {
        guard let name = catalog_name, name.hasPrefix(plainName + " (") else { return conference }
        return conference + name.dropFirst(plainName.count)
    }

    public var plainName: String {
        Self.extractBaseConferenceName(conference)
    }

    public let full_name: String?
    public let date: String?
    public let location: String?
    public let website: String?
    public let dblp: String?
    public var note: String?

    public struct Category: Codable, Hashable, Sendable {
        public let abbr: String?
        public let name: String?

        public init(abbr: String?, name: String?) {
            self.abbr = abbr
            self.name = name
        }
    }
    public let category: Category

    public struct Levels: Codable, Hashable, Sendable {
        public let ccf: String?
        public let core: String?
        public let thcpl: String?

        public init(ccf: String?, core: String? = nil, thcpl: String? = nil) {
            self.ccf = ccf
            self.core = core
            self.thcpl = thcpl
        }
    }
    public let ccf: Levels

    public init(
        title: String,
        conference: String,
        type: String,
        link: String,
        guid: String,
        deadline: String?,
        deadline_ts: Double?,
        full_name: String?,
        date: String?,
        location: String?,
        website: String?,
        dblp: String?,
        note: String? = nil,
        raw_deadline: String? = nil,
        raw_timezone: String? = nil,
        journal_id: String? = nil,
        category: Category,
        ccf: Levels
    ) {
        self.title = title
        self.conference = conference
        self.type = type
        self.link = link
        self.guid = guid
        self.deadline = deadline
        self.deadline_ts = deadline_ts
        self.full_name = full_name
        self.date = date
        self.location = location
        self.website = website
        self.dblp = dblp
        self.note = note
        self.raw_deadline = raw_deadline
        self.raw_timezone = raw_timezone
        self.journal_id = journal_id
        self.category = category
        self.ccf = ccf
    }

    public var deadlineDate: Date? {
        guard let ts = deadline_ts, ts.isFinite else { return nil }
        return Date(timeIntervalSince1970: ts)
    }

    /// 优先返回会议官网，其次回退到 RSS 条目链接（仅允许 http/https）
    public var preferredURL: URL? {
        for raw in [website, link] {
            guard let candidate = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !candidate.isEmpty,
                  let url = URL(string: candidate),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                continue
            }
            return url
        }
        return nil
    }

    public var dblpURL: URL? {
        guard let raw = dblp?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    /// 统一中文截止类型文案
    public var displayType: String {
        if isIssue { return "特刊截稿" }
        guard isCustom else { return Self.localizedDeadlineType(type) }
        return journal_id == nil ? "自定义" : "期刊特刊"
    }

    public static func localizedDeadlineType(_ raw: String) -> String {
        switch raw {
        case "Paper Submission": return "论文投稿"
        case "Abstract Deadline": return "摘要提交"
        case "Rebuttal": return "作者答辩"
        case "Notification": return "录用通知"
        case "Conference Opening": return "会议开幕"
        case "Camera Ready": return "终稿提交"
        case "Workshop": return "研讨会"
        case "Deadline": return "投稿截止"
        case "Other": return "其他"
        default: return raw
        }
    }

    /// 去掉末尾年份后的基础会议简称（如 "CVPR 2027" -> "CVPR"，用于会议库聚合与精确匹配）
    public var baseConferenceName: String {
        isCustom ? conference : (catalog_name ?? plainName)
    }

    public static func extractBaseConferenceName(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: #"\s+20\d{2}$"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    fileprivate static let organizationPrefixes = ["ACM/IEEE ", "IEEE/ACM ", "IEEE/CVF ", "ACM ", "IEEE ", "USENIX ", "IFIP ", "SIAM "]

    /// 用于顶部菜单栏的精简会议名（如 "ACM SIGGRAPH 2027" -> "SIGGRAPH"，"ICML 2027" -> "ICML"）
    public var shortConferenceName: String {
        if isCustom || isIssue { return conference.count > 14 ? String(conference.prefix(13)) + "…" : conference }
        var text = baseConferenceName
        // 去掉常见前缀机构词
        for prefix in Self.organizationPrefixes {
            if text.hasPrefix(prefix) && text.count > prefix.count + 2 {
                text = String(text.dropFirst(prefix.count))
                break
            }
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > 14 {
            return String(text.prefix(13)) + "…"
        }
        return text.isEmpty ? conference : text
    }

    /// 剩余时间详细描述（如 "3 天 5 时"、"12 小时"、"45 分钟"）
    public func remaining(now: Date = Date()) -> String {
        if let days = issueDays(now) { return days < 0 ? "已截止" : days == 0 ? "今日" : "\(days) 天" }
        guard let dl = deadlineDate else { return "未知" }
        let delta = dl.timeIntervalSince(now)
        if delta <= 0 { return "已截止" }
        if delta < 60 { return "不足 1 分钟" }
        let totalSeconds = Int(delta)
        let days = totalSeconds / 86400
        let hours = (totalSeconds % 86400) / 3600
        if days > 0 {
            return hours > 0 ? "\(days) 天 \(hours) 时" : "\(days) 天"
        }
        if hours > 0 {
            let minutes = (totalSeconds % 3600) / 60
            return minutes > 0 && hours < 6 ? "\(hours) 时 \(minutes) 分" : "\(hours) 小时"
        }
        let minutes = totalSeconds / 60
        return "\(minutes) 分钟"
    }

    /// 顶部菜单栏紧凑倒计时（如 "3天"、"12时"、"45分"）
    public func compactRemaining(now: Date = Date()) -> String {
        if let days = issueDays(now) { return days < 0 ? "已过" : days == 0 ? "今日" : "\(days)天" }
        guard let dl = deadlineDate else { return "" }
        let delta = dl.timeIntervalSince(now)
        if delta <= 0 { return "已截止" }
        if delta < 60 { return "<1分" }
        let totalSeconds = Int(delta)
        let days = totalSeconds / 86400
        if days >= 1 {
            return "\(days)天"
        }
        let hours = totalSeconds / 3600
        if hours >= 1 {
            return "\(hours)时"
        }
        let minutes = max(1, totalSeconds / 60)
        return "\(minutes)分"
    }

    /// 剩余天数（用于小组件大字倒计时）
    public func remainingDays(now: Date = Date()) -> Int {
        if let days = issueDays(now) { return max(0, days) }
        guard let dl = deadlineDate else { return 0 }
        let delta = dl.timeIntervalSince(now)
        return max(0, Int(delta) / 86400)
    }

    /// 紧迫度分级
    public func urgency(now: Date = Date()) -> DeadlineUrgency {
        if let days = issueDays(now) {
            if days < 0 { return .expired }
            if days < 3 { return .critical }
            if days <= 7 { return .soon }
            if days <= 30 { return .upcoming }
            return .later
        }
        guard let dl = deadlineDate else { return .later }
        let delta = dl.timeIntervalSince(now)
        if delta <= 0 { return .expired }
        if delta < 3 * 86400 { return .critical }
        if delta < 7 * 86400 { return .soon }
        if delta < 30 * 86400 { return .upcoming }
        return .later
    }

    /// 生成标准 RFC 5545 iCalendar (.ics) 文本，便于一键导入 Apple 日历
    public func calendarICS(now: Date = Date()) -> String? {
        Self.calendarICS(for: [self], now: now)
    }

    public static func calendarICS(for items: [ConferenceItem], now: Date = Date()) -> String? {
        var seen = Set<String>()
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//CCFDDLReminder//Calendar//ZH", "CALSCALE:GREGORIAN"]
        for item in items where seen.insert(item.id).inserted {
            if let event = item.calendarEvent(now: now) { lines += event }
        }
        guard lines.count > 4 else { return nil }
        lines.append("END:VCALENDAR")
        return lines.map(foldLine).joined(separator: "\r\n") + "\r\n"
    }

    // RFC 5545 counts UTF-8 octets, not characters. Never split a multibyte scalar.
    private static func foldLine(_ line: String) -> String {
        guard line.utf8.count > 75 else { return line }
        var output = ""
        var length = 0
        for scalar in line.unicodeScalars {
            let size = scalar.utf8.count
            if length + size > 75 {
                output += "\r\n "
                length = 1
            }
            output.unicodeScalars.append(scalar)
            length += size
        }
        return output
    }

    private func calendarEvent(now: Date) -> [String]? {
        guard let dl = deadlineDate else { return nil }
        let utcFmt = DateFormatter()
        utcFmt.locale = Locale(identifier: "en_US_POSIX")
        utcFmt.timeZone = TimeZone(secondsFromGMT: 0)
        utcFmt.dateFormat = "yyyyMMdd'T'HHmmss'Z'"

        let start = dl.addingTimeInterval(-3600)
        let dtStamp = utcFmt.string(from: now)
        let dtStart = utcFmt.string(from: start)
        let dtEnd = utcFmt.string(from: dl)

        func escape(_ raw: String) -> String {
            raw
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: "\r\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\n")
                .replacingOccurrences(of: "\n", with: "\\n")
        }

        let levelPrefix = ccf.ccf.map { "[CCF-\($0)] " } ?? ""
        let summary = "\(levelPrefix)\(displayConference) · \(displayType)"

        var descParts: [String] = []
        if let full = full_name, !full.isEmpty { descParts.append(full) }
        if let note = note, !note.isEmpty { descParts.append("备注：\(note)") }
        if let date = date, !date.isEmpty { descParts.append("会议日期：\(date)") }
        if let loc = location, !loc.isEmpty { descParts.append("地点：\(loc)") }
        let local = DateFormatter()
        local.dateFormat = "yyyy-MM-dd HH:mm:ss ZZZZ"
        if let day = issue_day { descParts.append("截稿日 \(day)（仅公布日期，具体时区请核对征稿原文）") }
        else { descParts.append("本地截止时间：\(local.string(from: dl))") }
        if let raw = originalDeadlineText { descParts.append("原始截止时间：\(raw)") }
        if let url = preferredURL { descParts.append("官网：\(url.absoluteString)") }
        let description = descParts.joined(separator: "\n")

        let uidRaw = id.replacingOccurrences(of: " ", with: "_")
        var lines = [
            "BEGIN:VEVENT",
            "UID:\(escape(uidRaw))@ccfddlreminder",
            "DTSTAMP:\(dtStamp)",
            "DTSTART:\(dtStart)",
            "DTEND:\(dtEnd)",
            "SUMMARY:\(escape(summary))",
        ]
        if let day = issue_day, let start = Self.dayStart(day),
           let next = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: start) {
            local.locale = Locale(identifier: "en_US_POSIX")
            local.calendar = Calendar(identifier: .gregorian)
            local.dateFormat = "yyyyMMdd"
            lines[3] = "DTSTART;VALUE=DATE:" + local.string(from: start)
            lines[4] = "DTEND;VALUE=DATE:" + local.string(from: next)
            lines.append("TRANSP:TRANSPARENT")
        }
        if !description.isEmpty {
            lines.append("DESCRIPTION:\(escape(description))")
        }
        if let loc = location, !loc.isEmpty {
            lines.append("LOCATION:\(escape(loc))")
        }
        if let url = preferredURL {
            lines.append("URL:\(url.absoluteString)")
        }
        lines.append(contentsOf: [
            "BEGIN:VALARM",
            isIssue ? "TRIGGER:-P3D" : "TRIGGER;RELATED=END:-P3D",
            "ACTION:DISPLAY",
            "DESCRIPTION:\(escape(summary)) 还有 3 天截止",
            "END:VALARM",
            "BEGIN:VALARM",
            isIssue ? "TRIGGER:-P1D" : "TRIGGER;RELATED=END:-P1D",
            "ACTION:DISPLAY",
            "DESCRIPTION:\(escape(summary)) 明天截止",
            "END:VALARM",
            "END:VEVENT",
        ])
        return lines
    }
}

/// 全量会议库目录条目（从 RSS 全部历史与未来条目聚合，供“会议库选择界面”浏览勾选）
public struct ConferenceCatalogEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: String { name.lowercased() }

    public let name: String
    public let full_name: String?
    public let category: ConferenceItem.Category
    public let ccf: ConferenceItem.Levels
    public let website: String?
    public let dblp: String?
    public let latest_year: Int?

    public init(
        name: String,
        full_name: String?,
        category: ConferenceItem.Category,
        ccf: ConferenceItem.Levels,
        website: String?,
        dblp: String?,
        latest_year: Int?
    ) {
        self.name = name
        self.full_name = full_name
        self.category = category
        self.ccf = ccf
        self.website = website
        self.dblp = dblp
        self.latest_year = latest_year
    }

    public var preferredURL: URL? {
        guard let raw = website?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    public var dblpURL: URL? {
        guard let raw = dblp?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }
}

/// 数据文件根结构
public struct DataRoot: Codable, Sendable {
    public var fetched_at: String?
    public let source: String?
    public let count: Int?
    public let items: [ConferenceItem]
    public let catalog: [ConferenceCatalogEntry]?
    public var etag: String?
    public var last_modified: String?

    public init(
        fetched_at: String?,
        source: String?,
        count: Int?,
        items: [ConferenceItem],
        catalog: [ConferenceCatalogEntry]? = nil
    ) {
        self.fetched_at = fetched_at
        self.source = source
        self.count = count
        self.items = items
        self.catalog = catalog
    }
}

/// 同刊可在不同方向独立收录。目录 ID 包含领域，个人期刊用 journal: 命名空间。
public struct Journal: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let abbr: String
    public let title: String
    public let category: String
    public let level: String
    public let publisher: String
    public let url: String
    public let source: String

    public var cn: String? = nil
    public var language: String? = nil

    public var isDomestic: Bool { id.hasPrefix("CN-") }
    public var isCustom: Bool { id.hasPrefix("journal:") }
    public var displayName: String { abbr.isEmpty ? title : abbr }

    public var preferredURL: URL? {
        guard !url.contains("\\"), !url.contains(where: { $0.isWhitespace }),
              let value = URL(string: url), ["http", "https"].contains(value.scheme?.lowercased()),
              value.host?.isEmpty == false, value.user == nil, value.password == nil else { return nil }
        return value
    }

    public var linkLabel: String {
        let host = preferredURL?.host?.lowercased() ?? ""
        return ["dblp.org", "dblp.uni-trier.de", "www.dblp.org"].contains(host) ? "DBLP" : "期刊网站"
    }

    static func validID(_ id: String) -> Bool {
        id.range(of: #"^(journal:|[A-Z]{2}-)[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil
    }

    var validPersonalEntry: Bool {
        isCustom && Self.validID(id) && source.isEmpty &&
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (category.isEmpty || CCFDomain.byAbbr[category] != nil) &&
        ["SCI", "SCIE", "EI", "CSSCI", "其他", "未标注"].contains(level) &&
        (url.isEmpty || preferredURL != nil)
    }
}

public struct JournalCatalog: Decodable, Sendable {
    public let edition: String
    public let source: String
    public let fetched_at: String
    public let journals: [Journal]

    static func bundled(_ name: String = "journals", in bundle: Bundle = .main) -> JournalCatalog? {
        guard let url = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(JournalCatalog.self, from: data)
    }
}

/// 用户记录与 RSS 缓存分开保存。时间戳在两个平台均为 Unix 秒。
public struct CustomDeadline: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let deadline_ts: Double
    public let note: String
    public var journal_id: String? = nil

    public var item: ConferenceItem {
        ConferenceItem(title: title, conference: title, type: "Custom", link: "", guid: id,
                       deadline: nil, deadline_ts: deadline_ts, full_name: nil, date: nil,
                       location: nil, website: nil, dblp: nil, note: note.isEmpty ? nil : note,
                       journal_id: journal_id, category: .init(abbr: nil, name: nil), ccf: .init(ccf: nil))
    }
}

public struct DeadlineOverride: Codable, Equatable, Sendable {
    public let deadline_ts: Double?
    public let note: String?
}

/// 用户偏好设置（完全兼容旧版 preferences.json，支持缺失字段自动补齐）
public struct Preferences: Codable, Equatable, Sendable {
    public var ccf_levels: [String] = ["A", "B"]
    public var include_no_ccf: Bool = false
    public var categories: [String] = []
    public var keywords: [String] = []
    public var excluded_conferences: [String] = []
    public var included_conferences: [String] = []
    public var deadline_types: [String] = ["Paper Submission", "Abstract Deadline"]
    public var remind_days_ahead: Int = 7
    public var notify_daily: Bool = true
    public var notify_hour: Int = 9
    public var notify_minute: Int = 0
    public var max_menu_items: Int = 10
    public var menubar_display_mode: String = MenuBarDisplayMode.nameAndCountdown.rawValue
    public var starred_ids: [String] = []
    public var hidden_ids: [String] = []
    public var widget_starred_only: Bool = false
    public var skipped_release_version: String? = nil
    public var theme = "system"
    public var list_style = "scenery"
    public static let artScenes = ["glacier", "karst", "alpine", "canyon", "sakura", "falls",
                                   "volcano", "autumn", "coast", "dunes", "winter", "cloudsea"]
    public static let extraScenes = ["spring","summer","fall","frost","bamboo","moonlake",
                                     "snowpeak","lavender","grassland","aurora","bay","maple"]
    public var issue_sync = true
    public var ignored_issues: [String] = []
    public var journal_profiles: [String: [String: String]] = [:]
    public var widget_scale = 100
    public var widget_opacity = 100
    public var widget_layout = "standard"
    public var art_mode = "scenery"
    public var art_scene = "auto"
    public var followed_journals: [String] = []
    public var custom_journals: [Journal] = []
    public var notify_starred = false
    public var custom_deadlines: [CustomDeadline] = []
    public var deadline_overrides: [String: DeadlineOverride] = [:]

    // Widget 只需要截止项与展示偏好，不复制期刊资料和独立关注名单。
    var widgetPreferences: Preferences {
        var copy = self
        copy.custom_journals = []
        copy.followed_journals = []
        copy.journal_profiles = [:]
        copy.ignored_issues = []
        return copy
    }

    // 调整主题、预览山景或关注期刊时不取消和重新添加已排期的系统通知。
    func affectsReminders(comparedTo previous: Preferences?) -> Bool {
        guard var previous else { return true }
        previous.theme = theme
        previous.list_style = list_style
        previous.art_mode = art_mode
        previous.art_scene = art_scene
        previous.widget_starred_only = widget_starred_only
        previous.widget_scale = widget_scale
        previous.widget_opacity = widget_opacity
        previous.widget_layout = widget_layout
        previous.issue_sync = issue_sync
        previous.menubar_display_mode = menubar_display_mode
        previous.max_menu_items = max_menu_items
        previous.skipped_release_version = skipped_release_version
        return previous.widgetPreferences != widgetPreferences
    }

    public func applyingLocalChanges(to remote: [ConferenceItem]) -> [ConferenceItem] {
        var result = remote
        if !deadline_overrides.isEmpty {
            for index in result.indices {
                guard !result[index].isIssue, let change = deadline_overrides[result[index].id] else { continue }
                if let date = change.deadline_ts {
                    result[index].deadline_ts = date
                    result[index].deadline = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: date))
                }
                if let note = change.note, !note.isEmpty {
                    let original = result[index].note
                    result[index].note = [original, note].compactMap { $0 }.joined(separator: " · ")
                }
            }
        }
        result.append(contentsOf: custom_deadlines.map(\.item))
        return result
    }

    // 旧版纯简称代表同名的全部学科。展开后允许独立取消其中一个。
    public mutating func expandAmbiguousNames(in catalog: [ConferenceCatalogEntry]) {
        var variants: [String: [String]] = [:]
        let names = Set(catalog.map(\.id))
        for entry in catalog {
            if let domain = entry.category.abbr, entry.name.hasSuffix(" (\(domain))") {
                let key = String(entry.id.dropLast(domain.count + 3))
                variants[key, default: []].append(entry.name)
            } else if let prefix = ConferenceItem.organizationPrefixes.first(where: entry.name.hasPrefix) {
                let short = String(entry.id.dropFirst(prefix.count))
                if !names.contains(short) {
                    variants[short, default: []].append(entry.name)
                }
            }
        }
        func expanded(_ names: [String]) -> [String] {
            var seen = Set<String>()
            return names.flatMap { name in
                variants[name.trimmingCharacters(in: .whitespaces).lowercased()] ?? [name]
            }.filter { seen.insert($0.lowercased()).inserted }
        }
        included_conferences = expanded(included_conferences)
        excluded_conferences = expanded(excluded_conferences)
    }

    public init() {}

    static func validProfile(_ fields: [String:String]) -> Bool {
        let allowed = Set(["website","submission","scope","indexing","cas","jcr","impact","year","oa","fee","review","source"])
        guard Set(fields.keys).isSubset(of: allowed) else { return false }
        for key in ["website", "submission", "source"] {
            guard let value = fields[key], !value.isEmpty else { continue }
            guard !value.contains("\\"), let url = URL(string: value), url.host?.isEmpty == false,
                  ["http", "https"].contains(url.scheme?.lowercased()), url.user == nil, url.password == nil,
                  !value.contains(where: { $0.isWhitespace }) else { return false }
        }
        return true
    }

    public static func validTime(_ ts: Double) -> Bool {
        ts.isFinite && ts > 0 && ts < 253402300800
    }

    public static func imported(from data: Data) throws -> Preferences {
        guard let keys = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              keys.contains(where: { CodingKeys(rawValue: $0.key) != nil && !($0.value is NSNull) }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "不是有效的 CCFDDLReminder 偏好文件。"))
        }
        return try JSONDecoder().decode(Preferences.self, from: data)
    }

    public var hasSelection: Bool {
        included_conferences.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public func acceptsDeadlineType(_ type: String) -> Bool {
        deadline_types.isEmpty || deadline_types.contains(type)
            || (type == "Deadline" && deadline_types.contains("Paper Submission"))
    }

    public var menuBarMode: MenuBarDisplayMode {
        get { MenuBarDisplayMode(rawValue: menubar_display_mode) ?? .nameAndCountdown }
        set { menubar_display_mode = newValue.rawValue }
    }

    private enum CodingKeys: String, CodingKey {
        case ccf_levels, include_no_ccf, categories, keywords
        case excluded_conferences, included_conferences, deadline_types
        case remind_days_ahead, notify_daily, notify_hour, notify_minute
        case max_menu_items, menubar_display_mode
        case starred_ids, hidden_ids, widget_starred_only, skipped_release_version
        case theme, list_style, notify_starred, custom_deadlines, deadline_overrides
        case art_mode, art_scene, followed_journals, custom_journals
        case issue_sync, ignored_issues, journal_profiles, widget_scale, widget_opacity, widget_layout
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Preferences()
        ccf_levels = try c.decodeIfPresent([String].self, forKey: .ccf_levels) ?? d.ccf_levels
        include_no_ccf = try c.decodeIfPresent(Bool.self, forKey: .include_no_ccf) ?? d.include_no_ccf
        categories = try c.decodeIfPresent([String].self, forKey: .categories) ?? d.categories
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? d.keywords
        excluded_conferences = try c.decodeIfPresent([String].self, forKey: .excluded_conferences) ?? d.excluded_conferences
        included_conferences = try c.decodeIfPresent([String].self, forKey: .included_conferences) ?? d.included_conferences
        deadline_types = try c.decodeIfPresent([String].self, forKey: .deadline_types) ?? d.deadline_types
        remind_days_ahead = try c.decodeIfPresent(Int.self, forKey: .remind_days_ahead) ?? d.remind_days_ahead
        notify_daily = try c.decodeIfPresent(Bool.self, forKey: .notify_daily) ?? d.notify_daily
        notify_hour = try c.decodeIfPresent(Int.self, forKey: .notify_hour) ?? d.notify_hour
        notify_minute = try c.decodeIfPresent(Int.self, forKey: .notify_minute) ?? d.notify_minute
        max_menu_items = try c.decodeIfPresent(Int.self, forKey: .max_menu_items) ?? d.max_menu_items
        menubar_display_mode = try c.decodeIfPresent(String.self, forKey: .menubar_display_mode) ?? d.menubar_display_mode
        starred_ids = try c.decodeIfPresent([String].self, forKey: .starred_ids) ?? d.starred_ids
        hidden_ids = try c.decodeIfPresent([String].self, forKey: .hidden_ids) ?? d.hidden_ids
        widget_starred_only = try c.decodeIfPresent(Bool.self, forKey: .widget_starred_only) ?? d.widget_starred_only
        skipped_release_version = try c.decodeIfPresent(String.self, forKey: .skipped_release_version) ?? d.skipped_release_version
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? d.theme
        list_style = try c.decodeIfPresent(String.self, forKey: .list_style) ?? d.list_style
        art_mode = try c.decodeIfPresent(String.self, forKey: .art_mode) ?? d.art_mode
        art_scene = try c.decodeIfPresent(String.self, forKey: .art_scene) ?? d.art_scene
        issue_sync = try c.decodeIfPresent(Bool.self, forKey: .issue_sync) ?? true
        ignored_issues = try c.decodeIfPresent([String].self, forKey: .ignored_issues) ?? []
        journal_profiles = try c.decodeIfPresent([String:[String:String]].self, forKey: .journal_profiles) ?? [:]
        widget_scale = try c.decodeIfPresent(Int.self, forKey: .widget_scale) ?? 100
        widget_opacity = try c.decodeIfPresent(Int.self, forKey: .widget_opacity) ?? 100
        widget_layout = try c.decodeIfPresent(String.self, forKey: .widget_layout) ?? "standard"
        followed_journals = try c.decodeIfPresent([String].self, forKey: .followed_journals) ?? []
        custom_journals = try c.decodeIfPresent([Journal].self, forKey: .custom_journals) ?? []
        notify_starred = try c.decodeIfPresent(Bool.self, forKey: .notify_starred) ?? d.notify_starred
        custom_deadlines = try c.decodeIfPresent([CustomDeadline].self, forKey: .custom_deadlines) ?? []
        deadline_overrides = try c.decodeIfPresent([String: DeadlineOverride].self, forKey: .deadline_overrides) ?? [:]
        guard ["system", "light", "dark"].contains(theme), ["scenery", "plain"].contains(list_style),
              ["scenery", "daylight", "minimal", "season", "ink", "solid", "glass", "photo"].contains(art_mode),
              ["standard", "compact", "issues"].contains(widget_layout),
              (85...125).contains(widget_scale), (30...100).contains(widget_opacity),
              ignored_issues.allSatisfy({ $0.hasPrefix("issue:") }),
              journal_profiles.keys.allSatisfy(Journal.validID),
              journal_profiles.values.allSatisfy(Self.validProfile),
              art_scene == "auto" || Self.artScenes.contains(art_scene) || Self.extraScenes.contains(art_scene),
              Set(followed_journals).count == followed_journals.count,
              followed_journals.allSatisfy(Journal.validID),
              Set(custom_journals.map(\.id)).count == custom_journals.count,
              custom_journals.allSatisfy(\.validPersonalEntry),
              custom_deadlines.allSatisfy({ $0.journal_id.map(Journal.validID) ?? true }),
              MenuBarDisplayMode(rawValue: menubar_display_mode) != nil,
              (1...365).contains(remind_days_ahead), (1...50).contains(max_menu_items),
              (0...23).contains(notify_hour), (0...59).contains(notify_minute),
              Set(custom_deadlines.map(\.id)).count == custom_deadlines.count,
              custom_deadlines.allSatisfy({ $0.id.range(of: #"^custom:[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil && Self.validTime($0.deadline_ts)
                  && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              deadline_overrides.values.allSatisfy({ $0.deadline_ts.map(Self.validTime) ?? true }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "请检查外观选项、期刊信息及自定义截止时间和标识符。"))
        }
    }
}

/// 数据访问层：主 App 与 Widget 共享，从 Application Support 读取 JSON
public final class SharedDataStore {
    public static let shared = SharedDataStore()

    public let appSupportDir: URL
    public let dataFile: URL
    public let preferencesFile: URL
    public var backgroundFile: URL { appSupportDir.appendingPathComponent("background.jpg") }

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

    public func loadData() -> DataRoot? {
        guard let data = try? Data(contentsOf: dataFile) else { return nil }
        return try? JSONDecoder().decode(DataRoot.self, from: data)
    }

    public func loadPreferences() -> Preferences {
        if let data = try? Data(contentsOf: preferencesFile),
           let prefs = Self.decodePreferences(data) {
            return prefs
        }
        return Preferences()
    }

    public static func decodePreferences(_ data: Data) -> Preferences? {
        try? JSONDecoder().decode(Preferences.self, from: data)
    }

    public static func timeline(for item: ConferenceItem, in items: [ConferenceItem]) -> [ConferenceItem] {
        if item.isCustom || item.isIssue { return [item] }
        return items.filter {
            !$0.isCustom && $0.conference == item.conference && $0.category.abbr == item.category.abbr
                && $0.deadline_ts != nil
        }.sorted { ($0.deadline_ts ?? 0) < ($1.deadline_ts ?? 0) }
    }

    public static func starredAlerts(_ items: [ConferenceItem], prefs: Preferences, now: Date)
        -> [(item: ConferenceItem, hours: Int, date: Date)] {
        guard prefs.notify_starred else { return [] }
        let ids = Set(prefs.starred_ids).subtracting(prefs.hidden_ids)
        var alerts: [(item: ConferenceItem, hours: Int, date: Date)] = []
        for item in items where ids.contains(item.id) {
            guard let deadline = item.deadlineDate else { continue }
            if let day = item.issue_day, let start = ConferenceItem.dayStart(day) {
                let cal = Calendar(identifier: .gregorian)
                for days in [3, 1, 0] {
                    guard let on = cal.date(byAdding: .day, value: -days, to: start),
                          let when = cal.date(bySettingHour: prefs.notify_hour, minute: prefs.notify_minute, second: 0, of: on),
                          when > now else { continue }
                    alerts.append((item, days * 24, when))
                }
                continue
            }
            for hours in [72, 24, 6, 1] {
                let date = deadline.addingTimeInterval(-Double(hours * 3600))
                if date > now { alerts.append((item, hours, date)) }
            }
        }
        return alerts.sorted { $0.date < $1.date }
    }

    /// Suppress a duplicate only when a real notification slot has been reserved for the same issue.
    static func dailyItems(_ items: [ConferenceItem], at fireDate: Date,
                           reserved: [(item: ConferenceItem, hours: Int, date: Date)]) -> [ConferenceItem] {
        let covered = Set(reserved.filter { $0.item.isIssue && $0.date == fireDate }.map { $0.item.id })
        return items.filter { !covered.contains($0.id) }
    }

    /// 按偏好过滤未来会议条目
    public func filter(
        _ items: [ConferenceItem],
        with prefs: Preferences,
        now: Date = Date(),
        respectHidden: Bool = true
    ) -> [ConferenceItem] {
        let nowTs = now.timeIntervalSince1970
        let levels = Set(prefs.ccf_levels.map { $0.uppercased() })
        let categories = Set(prefs.categories.map { $0.uppercased() })
        let included = Set(prefs.included_conferences.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        let excluded = Set(prefs.excluded_conferences.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        let keywords = prefs.keywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
        let hidden = respectHidden ? Set(prefs.hidden_ids) : Set<String>()

        return items.filter { item in
            guard let ts = item.deadline_ts, ts.isFinite, ts > nowTs else { return false }
            if !hidden.isEmpty && hidden.contains(item.id) { return false }

            if item.isCustom || item.isIssue { return true }
            guard prefs.acceptsDeadlineType(item.type) else { return false }

            // 手动关注优先于自动发现规则。隐藏和截止类型对两种模式都生效。
            if !included.isEmpty {
                return Self.matchesConferenceName(item.conference, baseName: item.baseConferenceName, names: included)
            }
            if !excluded.isEmpty && Self.matchesConferenceName(item.conference, baseName: item.baseConferenceName, names: excluded) {
                return false
            }

            // CCF 级别
            if let ccf = item.ccf.ccf?.uppercased(), !ccf.isEmpty {
                if !levels.isEmpty && !levels.contains(ccf) { return false }
            } else {
                if !prefs.include_no_ccf { return false }
            }

            // CCF 官方学科领域
            if !categories.isEmpty {
                let abbr = item.category.abbr?.uppercased() ?? ""
                if !categories.contains(abbr) { return false }
            }

            // 关键词
            if !keywords.isEmpty {
                let haystack = [
                    item.conference,
                    item.full_name ?? "",
                    item.category.name ?? "",
                    item.category.abbr ?? "",
                    item.title,
                    item.note ?? "",
                ].joined(separator: " ").lowercased()
                if !keywords.contains(where: { haystack.contains($0) }) { return false }
            }

            return true
        }.sorted { ($0.deadline_ts ?? 0) < ($1.deadline_ts ?? 0) }
    }

    /// 临近到期（在 remind_days_ahead 天内截止）
    public func upcoming(_ items: [ConferenceItem], with prefs: Preferences, now: Date = Date()) -> [ConferenceItem] {
        let nowTs = now.timeIntervalSince1970
        let horizon = nowTs + Double(max(1, prefs.remind_days_ahead)) * 86400
        return filter(items, with: prefs, now: now).filter { item in
            guard let ts = item.deadline_ts else { return false }
            if let days = item.issueDays(now) { return (0...prefs.remind_days_ahead).contains(days) }
            return ts > nowTs && ts <= horizon
        }
    }

    /// 已收藏的未来会议（不受筛选条件隐藏，但自动剔除已过期）
    public func starred(_ items: [ConferenceItem], with prefs: Preferences, now: Date = Date()) -> [ConferenceItem] {
        let nowTs = now.timeIntervalSince1970
        let starredSet = Set(prefs.starred_ids).subtracting(prefs.hidden_ids)
        guard !starredSet.isEmpty else { return [] }
        return items.filter { item in
            guard let ts = item.deadline_ts, ts.isFinite, ts > nowTs else { return false }
            return starredSet.contains(item.id)
        }.sorted { ($0.deadline_ts ?? 0) < ($1.deadline_ts ?? 0) }
    }

    /// A timeline must retain the ordinary schedule after the last favorite expires.
    struct WidgetSchedule {
        let favorites: [ConferenceItem]
        let ordinary: [ConferenceItem]

        func visible(at date: Date) -> [ConferenceItem] {
            let stamp = date.timeIntervalSince1970
            let current = favorites.filter { ($0.deadline_ts ?? 0) > stamp }
            return current.isEmpty ? ordinary.filter { ($0.deadline_ts ?? 0) > stamp } : current
        }
    }

    func widgetSchedule(_ remote: [ConferenceItem], prefs: Preferences, now: Date, issuesOnly: Bool) -> WidgetSchedule {
        var items = prefs.applyingLocalChanges(to: remote)
        if issuesOnly || prefs.widget_layout == "issues" { items.removeAll { $0.journal_id == nil } }
        return WidgetSchedule(favorites: prefs.widget_starred_only ? starred(items, with: prefs, now: now) : [],
                              ordinary: filter(items, with: prefs, now: now))
    }

    public func widgetItems(now: Date = Date(), issuesOnly: Bool = false) -> [ConferenceItem] {
        widgetSchedule(loadData()?.items ?? [], prefs: loadPreferences(), now: now, issuesOnly: issuesOnly)
            .visible(at: now)
    }

    /// 兼容旧调用：返回桌面小组件条目
    public func upcoming(now: Date = Date()) -> [ConferenceItem] {
        widgetItems(now: now)
    }

    /// 只允许完整简称、带年份的名称及省略机构前缀的简称，避免 SIGIR 命中 SIGIR-AP。
    public static func matchesConferenceName(_ conference: String, baseName: String, query: String) -> Bool {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !key.isEmpty && matchesConferenceName(conference, baseName: baseName, names: [key])
    }

    private static func matchesConferenceName(_ conference: String, baseName: String, names: Set<String>) -> Bool {
        conferenceNames(conference, baseName: baseName).contains(where: names.contains)
    }

    private static func conferenceNames(_ conference: String, baseName: String) -> [String] {
        let base = baseName.lowercased()
        var names = [base, conference.lowercased()]
        if base.hasSuffix(")") { names.append(ConferenceItem.extractBaseConferenceName(conference).lowercased()) }
        if let prefix = ConferenceItem.organizationPrefixes.first(where: { base.hasPrefix($0.lowercased()) }) {
            names.append(String(base.dropFirst(prefix.count)))
        }
        return names
    }

    public static func missingConferences(_ names: [String], in items: [ConferenceItem]) -> [String] {
        let visible = Set(items.filter { !$0.isCustom && !$0.isIssue }.flatMap { conferenceNames($0.conference, baseName: $0.baseConferenceName) })
        return names.filter { !visible.contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }
    }

    /// 会议库预览与勾选后的结果使用相同的截止类型、隐藏规则和时间边界。
    public func catalogDeadlines(_ items: [ConferenceItem], with prefs: Preferences, now: Date) -> [String: ConferenceItem] {
        let hidden = Set(prefs.hidden_ids)
        var result: [String: ConferenceItem] = [:]
        for item in items {
            guard !item.isCustom, !item.isIssue, let ts = item.deadline_ts, ts.isFinite, ts > now.timeIntervalSince1970,
                  prefs.acceptsDeadlineType(item.type), !hidden.contains(item.id) else { continue }
            let key = item.baseConferenceName.lowercased()
            if ts < (result[key]?.deadline_ts ?? .infinity) {
                result[key] = item
            }
        }
        return result
    }
}

/// GitHub 稳定版本元数据与语义化版本比较
public struct SoftwareRelease: Decodable, Sendable {
    public let tag_name: String
    public let body: String?
    public let draft: Bool
    public let prerelease: Bool

    public static func versionParts(_ value: String) -> [Int]? {
        let text = value.hasPrefix("v") ? String(value.dropFirst()) : value
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        return numbers + Array(repeating: 0, count: 3 - numbers.count)
    }

    public static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard let remote = versionParts(candidate), let local = versionParts(installed) else { return false }
        return local.lexicographicallyPrecedes(remote)
    }
}
