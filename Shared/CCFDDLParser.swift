import Foundation

/// 纯 Swift 原生 ccfddl.com RSS 解析器（零 Python 依赖）
public enum CCFDDLParser {
    public static let rssURL = URL(string: "https://ccfddl.com/conference/deadlines/deadlines_en.xml")!

    public enum ParserError: LocalizedError {
        case invalidXML(String)
        case emptyFeed

        public var errorDescription: String? {
            switch self {
            case .invalidXML(let detail): return "RSS 解析失败：\(detail)"
            case .emptyFeed: return "未从数据源解析到有效会议条目"
            }
        }
    }

    // MARK: - 公开入口

    /// 解析完整 RSS XML 数据
    public static func parseRSS(_ data: Data) throws -> [ConferenceItem] {
        let delegate = RSSXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else {
            let reason = parser.parserError?.localizedDescription ?? "XML 格式异常"
            throw ParserError.invalidXML(reason)
        }
        guard !delegate.items.isEmpty else {
            throw ParserError.emptyFeed
        }
        return disambiguated(delegate.items)
    }

    // 仅对跨领域重名的会议追加领域，保留原始会议名、GUID 和历史用户选择。
    private static func disambiguated(_ items: [ConferenceItem]) -> [ConferenceItem] {
        var domains: [String: Set<String>] = [:]
        let bases = items.map(\.plainName)
        for (item, base) in zip(items, bases) {
            if let domain = item.category.abbr {
                domains[base.lowercased(), default: []].insert(domain)
            }
        }
        var result = items
        for (i, base) in bases.enumerated() where (domains[base.lowercased()]?.count ?? 0) > 1 {
            if let domain = items[i].category.abbr {
                result[i].catalog_name = "\(base) (\(domain))"
            }
        }
        return result
    }

    /// 过滤未来尚未截止的条目，可限制最大天数，并按截止时间升序排列
    public static func filterFuture(
        _ items: [ConferenceItem],
        now: Date = Date(),
        maxDays: Int? = 365
    ) -> [ConferenceItem] {
        let nowTs = now.timeIntervalSince1970
        let maxTs = maxDays.map { nowTs + Double($0) * 86400 }
        return items.filter { item in
            guard let ts = item.deadline_ts, ts.isFinite, ts >= nowTs else { return false }
            if let limit = maxTs, ts > limit { return false }
            return true
        }.sorted { ($0.deadline_ts ?? 0) < ($1.deadline_ts ?? 0) }
    }

    /// 从全量 RSS 条目中聚合去重后的 CCF 会议库目录（含历史会议，供离线选择）
    public static func buildCatalog(from items: [ConferenceItem]) -> [ConferenceCatalogEntry] {
        var map: [String: ConferenceCatalogEntry] = [:]

        for item in disambiguated(items) {
            let base = item.baseConferenceName
            guard !base.isEmpty else { continue }
            let key = base.lowercased()

            let yearMatch = firstMatch(pattern: #"\b(20\d{2})\b"#, in: item.conference)
            let year = yearMatch.flatMap { Int($0[1]) }
            let website = (item.website?.isEmpty == false) ? item.website : (item.link.isEmpty ? nil : item.link)

            if let existing = map[key] {
                let existingYear = existing.latest_year ?? 0
                let newYear = year ?? 0
                let preferNew = newYear >= existingYear
                map[key] = ConferenceCatalogEntry(
                    name: preferNew ? base : existing.name,
                    full_name: (preferNew ? item.full_name : existing.full_name) ?? existing.full_name ?? item.full_name,
                    category: existing.category.abbr != nil ? existing.category : item.category,
                    ccf: ConferenceItem.Levels(
                        ccf: (preferNew ? item.ccf.ccf : existing.ccf.ccf) ?? existing.ccf.ccf ?? item.ccf.ccf,
                        core: (preferNew ? item.ccf.core : existing.ccf.core) ?? existing.ccf.core ?? item.ccf.core,
                        thcpl: (preferNew ? item.ccf.thcpl : existing.ccf.thcpl) ?? existing.ccf.thcpl ?? item.ccf.thcpl
                    ),
                    website: preferNew ? (website ?? existing.website) : (existing.website ?? website),
                    dblp: item.dblp ?? existing.dblp,
                    latest_year: max(existingYear, newYear) > 0 ? max(existingYear, newYear) : nil
                )
            } else {
                map[key] = ConferenceCatalogEntry(
                    name: base,
                    full_name: item.full_name,
                    category: item.category,
                    ccf: item.ccf,
                    website: website,
                    dblp: item.dblp,
                    latest_year: year
                )
            }
        }

        func rankOrder(_ ccf: String?) -> Int {
            switch ccf?.uppercased() {
            case "A": return 0
            case "B": return 1
            case "C": return 2
            default: return 3
            }
        }

        return map.values.sorted { lhs, rhs in
            let r1 = rankOrder(lhs.ccf.ccf)
            let r2 = rankOrder(rhs.ccf.ccf)
            if r1 != r2 { return r1 < r2 }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: - 字段解析（供单元测试复用）

    /// 解析 `Deadline (TZ): YYYY-MM-DD HH:MM:SS`，支持 AoE / UTC±H[:MM] / PT / ET / CET / IANA 等时区
    public static func parseDeadlineDate(from text: String) -> Date? {
        parseDeadline(from: text)?.date
    }

    fileprivate static func parseDeadline(from text: String) -> (raw: String, zone: String, date: Date?)? {
        guard let match = firstMatch(
            pattern: #"Deadline\s*\(([^)]+)\):\s*(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})"#,
            in: text
        ) else { return nil }
        let zone = match[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = "\(match[2]) \(match[3])"
        guard let timeZone = resolveTimeZone(zone) else { return (raw, zone, nil) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return (raw, zone, formatter.date(from: raw))
    }

    /// 解析 RFC 2822 pubDate 作为兜底
    public static func parsePubDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter.date(from: trimmed)
    }

    /// 将时区标签解析为 Foundation `TimeZone`（含夏令时支持）
    public static func resolveTimeZone(_ rawLabel: String) -> TimeZone? {
        let label = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = label.uppercased()

        if upper == "AOE" {
            return TimeZone(secondsFromGMT: -12 * 3600)
        }
        if upper == "UTC" || upper == "GMT" || upper == "Z" {
            return TimeZone(secondsFromGMT: 0)
        }

        // UTC+8 / UTC-12 / UTC+5:30 / GMT-7 / GMT+08:00
        if let m = firstMatch(pattern: #"^(?:UTC|GMT)([+-])(\d{1,2})(?::(\d{2}))?$"#, in: upper) {
            let sign = m[1] == "-" ? -1 : 1
            guard let hours = Int(m[2]), (0...14).contains(hours) else { return nil }
            let minutes = m[3].isEmpty ? 0 : (Int(m[3]) ?? -1)
            guard (0...59).contains(minutes) else { return nil }
            let seconds = sign * (hours * 3600 + minutes * 60)
            return TimeZone(secondsFromGMT: seconds)
        }

        // 常见地区时区缩写（使用 IANA 标识以自动处理夏令时）
        let regionalIdentifiers: [String: String] = [
            "PT": "America/Los_Angeles",
            "PACIFIC": "America/Los_Angeles",
            "ET": "America/New_York",
            "EASTERN": "America/New_York",
            "CT": "America/Chicago",
            "CENTRAL": "America/Chicago",
            "MT": "America/Denver",
            "MOUNTAIN": "America/Denver",
            "CET": "Europe/Paris",
            "UK": "Europe/London",
            "BST": "Europe/London",
            "JST": "Asia/Tokyo",
            "KST": "Asia/Seoul",
            "HKT": "Asia/Hong_Kong",
            "SGT": "Asia/Singapore",
            "IST": "Asia/Kolkata",
            "AEST": "Australia/Sydney",
            "AEDT": "Australia/Sydney",
        ]
        if let identifier = regionalIdentifiers[upper], let tz = TimeZone(identifier: identifier) {
            return tz
        }

        // 明确固定偏移缩写
        let fixedOffsetsHours: [String: Int] = [
            "PST": -8, "PDT": -7,
            "EST": -5, "EDT": -4,
            "CST": -6, "CDT": -5,
            "MST": -7, "MDT": -6,
            "CEST": 2, "WET": 0, "WEST": 1,
            "EET": 2, "EEST": 3,
        ]
        if let offsetHours = fixedOffsetsHours[upper] {
            return TimeZone(secondsFromGMT: offsetHours * 3600)
        }

        // 完整 IANA 时区名称（如 America/Los_Angeles, Asia/Shanghai）
        if label.contains("/"), let tz = TimeZone(identifier: label) {
            return tz
        }

        return nil
    }

    /// 提取干净会议名与方括号中的轮次/赛道备注
    public static func parseConferenceNameAndNote(from title: String) -> (conference: String, note: String?) {
        var notes: [String] = []
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]"#) {
            let range = NSRange(title.startIndex..., in: title)
            for match in regex.matches(in: title, range: range) {
                if let r = Range(match.range(at: 1), in: title) {
                    let text = title[r].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { notes.append(text) }
                }
            }
        }

        var name = replacing(pattern: #"\[[^\]]*\]"#, in: title, with: " ")

        let suffixes = [
            "abstract deadline",
            "abstract submission",
            "rebuttal submission",
            "author response",
            "final decisions",
            "final decision",
            "author notification",
            "notification",
            "decisions",
            "decision",
            "acceptance",
            "camera-ready deadline",
            "camera ready deadline",
            "camera-ready",
            "camera ready",
            "conference opening",
            "paper submission deadline",
            "paper submission",
            "submission deadline",
            "submission",
            "workshop deadline",
            "workshop",
            "abstract",
            "rebuttal",
            "opening",
            "deadline",
        ]

        // 可能需要剥离两层后缀（如 "Round 1 Deadline"）
        for _ in 0..<2 {
            var changed = false
            for suffix in suffixes {
                let pattern = #"(?i)\s+"# + NSRegularExpression.escapedPattern(for: suffix) + #"\s*$"#
                let updated = replacing(pattern: pattern, in: name, with: "")
                if updated != name {
                    name = updated
                    changed = true
                }
            }
            let roundStripped = replacing(pattern: #"(?i)\s+round\s*\d+\s*$"#, in: name, with: "")
            if roundStripped != name {
                name = roundStripped
                changed = true
            }
            if !changed { break }
        }

        name = replacing(pattern: #"\s{2,}"#, in: name, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let combinedNote = notes.isEmpty ? nil : notes.joined(separator: " · ")
        return (conference: name.isEmpty ? title : name, note: combinedNote)
    }

    /// 精准识别截止条目类型（优先依据结构化 guid，再回退到剥离备注后的标题，彻底解决主截稿误落入 "Deadline" 问题）
    public static func detectType(
        title: String,
        guid: String,
        description: String,
        note: String?
    ) -> String {
        let noteLower = (note ?? "").lowercased()

        // 1. 优先解析 ccfddl.com 规范 guid（如 AAAI-2027-deadline-... / -abstract- / -decision- / -rebuttal-）
        if let m = firstMatch(pattern: #"-\d{4}-([a-zA-Z_-]+)-\d{4}-"#, in: guid) {
            switch m[1].lowercased() {
            case "abstract":
                return "Abstract Deadline"
            case "rebuttal":
                return "Rebuttal"
            case "decision", "notification":
                return "Notification"
            case "camera_ready", "cameraready", "camera-ready":
                return "Camera Ready"
            case "opening":
                return "Conference Opening"
            case "workshop":
                return "Workshop"
            case "deadline", "submission", "paper":
                if noteLower.contains("camera-ready") || noteLower.contains("camera ready") {
                    return "Camera Ready"
                }
                if noteLower.contains("workshop") && !noteLower.contains("main") && !noteLower.contains("conference") {
                    return "Workshop"
                }
                return "Paper Submission"
            default:
                break
            }
        }

        // 2. 回退到剥离方括号备注后的纯标题，避免备注中的 "notification date is approximate" 误触发
        let cleanTitleLower = replacing(pattern: #"\[[^\]]*\]"#, in: title, with: " ").lowercased()
        let orderedKeywords: [(String, [String])] = [
            ("Abstract Deadline", ["abstract"]),
            ("Rebuttal", ["rebuttal", "author response"]),
            ("Notification", ["final decisions", "final decision", "notification", "decision", "acceptance"]),
            ("Conference Opening", ["conference opening", "opening"]),
            ("Camera Ready", ["camera ready", "camera-ready"]),
            ("Workshop", ["workshop"]),
            ("Paper Submission", ["paper submission", "submission", "deadline"]),
        ]

        for (typeName, keywords) in orderedKeywords {
            if keywords.contains(where: { cleanTitleLower.contains($0) }) {
                return typeName
            }
        }

        let descLower = description.lowercased()
        for (typeName, keywords) in orderedKeywords where typeName != "Paper Submission" {
            if keywords.contains(where: { descLower.contains($0) }) {
                return typeName
            }
        }

        return "Other"
    }

    public static func parseCategory(from text: String) -> ConferenceItem.Category {
        guard let m = firstMatch(pattern: #"(?m)^Category:\s*(.+)$"#, in: text) else {
            return ConferenceItem.Category(abbr: nil, name: nil)
        }
        let raw = m[1].trimmingCharacters(in: .whitespacesAndNewlines)
        if let m2 = firstMatch(pattern: #"\(([A-Z]{2,})\)\s*$"#, in: raw) {
            let abbr = m2[1].uppercased()
            let strippedName = replacing(pattern: #"\s*\([A-Z]{2,}\)\s*$"#, in: raw, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName = strippedName.isEmpty
                ? (CCFDomain.displayName(for: abbr) ?? abbr)
                : strippedName
            return ConferenceItem.Category(abbr: abbr, name: resolvedName)
        }
        return ConferenceItem.Category(abbr: nil, name: raw.isEmpty ? nil : raw)
    }

    public static func parseCCFLevels(from text: String) -> ConferenceItem.Levels {
        let ccf = firstMatch(pattern: #"(?i)\bCCF\s+([ABC])\b"#, in: text)?[1].uppercased()
        let core = firstMatch(pattern: #"(?i)\bCORE\s+(A\*|[ABC])(?=\s|,|$)"#, in: text)?[1].uppercased()
        let thcpl = firstMatch(pattern: #"(?i)\bTHCPL\s+([ABC])\b"#, in: text)?[1].uppercased()
        return ConferenceItem.Levels(ccf: ccf, core: core, thcpl: thcpl)
    }

    public static func parseDescriptionMetadata(from description: String) -> (
        fullName: String?, date: String?, location: String?, website: String?, dblp: String?
    ) {
        let lines = description
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let fullName = lines.first

        let date = firstMatch(pattern: #"(?m)^Date:\s*(.+)$"#, in: description)?[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let location = firstMatch(pattern: #"(?m)^Location:\s*(.+)$"#, in: description)?[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let website = firstMatch(pattern: #"(?m)^Conference Website:\s*(.+)$"#, in: description)?[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let dblp = firstMatch(pattern: #"(?m)^DBLP:\s*(.+)$"#, in: description)?[1].trimmingCharacters(in: .whitespacesAndNewlines)
        return (fullName, date, location, website, dblp)
    }

    // MARK: - 内部正则工具

    // XML 中数千条记录共用同一组模式。NSRegularExpression 可以跨线程复用。
    private static let regexCache = NSCache<NSString, NSRegularExpression>()

    private static func regex(for pattern: String) -> NSRegularExpression? {
        if let cached = regexCache.object(forKey: pattern as NSString) { return cached }
        guard let compiled = try? NSRegularExpression(pattern: pattern) else { return nil }
        regexCache.setObject(compiled, forKey: pattern as NSString)
        return compiled
    }

    private static func firstMatch(pattern: String, in text: String) -> [String]? {
        guard let regex = regex(for: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        return (0..<match.numberOfRanges).map { idx in
            let r = match.range(at: idx)
            guard r.location != NSNotFound, let swiftRange = Range(r, in: text) else { return "" }
            return String(text[swiftRange])
        }
    }

    private static func replacing(pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = regex(for: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
    }
}

// MARK: - XMLParser Delegate

private final class RSSXMLDelegate: NSObject, XMLParserDelegate {
    var items: [ConferenceItem] = []

    private var inItem = false
    private var currentElement = ""
    private var buffer = ""

    private var title = ""
    private var link = ""
    private var descriptionText = ""
    private var pubDate = ""
    private var guid = ""

    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "item" {
            inItem = true
            title = ""
            link = ""
            descriptionText = ""
            pubDate = ""
            guid = ""
        } else if inItem {
            currentElement = elementName
            buffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inItem else { return }
        buffer.append(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard inItem, let text = String(data: CDATABlock, encoding: .utf8) else { return }
        buffer.append(text)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard inItem else { return }

        if elementName == "item" {
            inItem = false
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedLink = link.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedGuid = guid.trimmingCharacters(in: .whitespacesAndNewlines)

            let parsedName = CCFDDLParser.parseConferenceNameAndNote(from: trimmedTitle)
            let detectedType = CCFDDLParser.detectType(
                title: trimmedTitle,
                guid: trimmedGuid,
                description: trimmedDesc,
                note: parsedName.note
            )
            let original = CCFDDLParser.parseDeadline(from: trimmedDesc)
            let deadlineDate = original?.date
                ?? CCFDDLParser.parsePubDate(pubDate)
            let meta = CCFDDLParser.parseDescriptionMetadata(from: trimmedDesc)

            let item = ConferenceItem(
                title: trimmedTitle,
                conference: parsedName.conference,
                type: detectedType,
                link: trimmedLink,
                guid: trimmedGuid,
                deadline: deadlineDate.map { isoFormatter.string(from: $0) },
                deadline_ts: deadlineDate?.timeIntervalSince1970,
                full_name: meta.fullName,
                date: meta.date,
                location: meta.location,
                website: meta.website,
                dblp: meta.dblp,
                note: parsedName.note,
                raw_deadline: original?.raw,
                raw_timezone: original?.zone,
                category: CCFDDLParser.parseCategory(from: trimmedDesc),
                ccf: CCFDDLParser.parseCCFLevels(from: trimmedDesc)
            )
            items.append(item)
            return
        }

        switch elementName {
        case "title": title = buffer
        case "link": link = buffer
        case "description": descriptionText = buffer
        case "pubDate": pubDate = buffer
        case "guid": guid = buffer
        default: break
        }
        currentElement = ""
        buffer = ""
    }
}

// ccfddl/ccf-deadlines 将生成的 RSS 发布到 ccfddl.github.io 的 page 分支。
enum FeedClient {
    static let mirror = URL(string: "https://raw.githubusercontent.com/ccfddl/ccfddl.github.io/page/conference/deadlines/deadlines_en.xml")!

    static func request(for url: URL, previous: DataRoot?, version: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("CCFDDLReminder/\(version) (+macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/xml, text/xml, */*", forHTTPHeaderField: "Accept")
        // URLSession 自动协商和解压 gzip。仅向相同的资源发送验证头。
        if let previous, previous.source == url.absoluteString, !previous.items.isEmpty {
            request.setValue(previous.etag, forHTTPHeaderField: "If-None-Match")
            request.setValue(previous.last_modified, forHTTPHeaderField: "If-Modified-Since")
        }
        return request
    }

    static func read(_ data: Data, response: HTTPURLResponse, url: URL,
                     previous: DataRoot?, now: Date = Date()) throws -> DataRoot {
        let timestamp = ISO8601DateFormatter().string(from: now)
        var result: DataRoot
        switch response.statusCode {
        case 304:
            guard let previous, previous.source == url.absoluteString, !previous.items.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            result = previous
            result.fetched_at = timestamp
        case 200:
            let items = try CCFDDLParser.parseRSS(data)
            guard items.contains(where: { $0.deadlineDate != nil && !$0.conference.isEmpty }) else {
                throw CCFDDLParser.ParserError.emptyFeed
            }
            let catalog = CCFDDLParser.buildCatalog(from: items)
            if let old = previous?.catalog, catalog.count * 2 < old.count {
                throw CCFDDLParser.ParserError.invalidXML("会议目录异常缩减，保留原有缓存")
            }
            result = DataRoot(fetched_at: timestamp, source: url.absoluteString, count: items.count,
                              items: items, catalog: catalog)
        default:
            throw NSError(domain: "CCFDDLReminder.Network", code: response.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "服务器返回状态码 \(response.statusCode)"])
        }
        result.etag = response.value(forHTTPHeaderField: "ETag") ?? result.etag
        result.last_modified = response.value(forHTTPHeaderField: "Last-Modified") ?? result.last_modified
        return result
    }

    static func refresh(previous: DataRoot?, version: String, attempts: Int) async throws -> DataRoot {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let urls = Array(repeating: CCFDDLParser.rssURL, count: max(1, attempts)) + [mirror]
        var lastError: Error = URLError(.cannotLoadFromNetwork)
        for (index, url) in urls.enumerated() {
            if index > 0 && url != mirror { try await Task.sleep(nanoseconds: 1_500_000_000) }
            do {
                let (data, response) = try await session.data(for: request(for: url, previous: previous, version: version))
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                return try read(data, response: http, url: url, previous: previous)
            } catch {
                try Task.checkCancellation()
                lastError = error
            }
        }
        throw lastError
    }
}
