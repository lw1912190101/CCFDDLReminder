import Foundation

/// The publisher supplies a calendar day, not an instant in a specific time zone.
public struct Issue: Codable, Identifiable, Equatable, Sendable, Hashable {
    public var id: String
    public var journal_id: String
    public var title: String
    public var deadline: String
    public var url: String
    public var source: String
    public var discovered_at: String
    public var previous: String
    public var status: String
}

public struct IssueSource: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var journal_id: String
    public var name: String
    public var url: String
    public var checked_at: String
    public var message: String
    public var ok: Bool
    public var automatic: Bool
}

public struct IssueFeed: Codable, Equatable, Sendable {
    public var issues: [Issue]
    public var sources: [IssueSource]

    /// Only live sources can be restored. Reject damaged groups independently,
    /// and compare actual instants (the Windows cache also includes milliseconds).
    static func withCache(_ seed: IssueFeed, _ cache: IssueFeed) -> IssueFeed {
        var result = seed
        let iso = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func instant(_ value: String) -> Date? {
            guard FeedDates.validDay(String(value.prefix(10))) else { return nil }
            return iso.date(from: value) ?? fractional.date(from: value)
        }
        for (index, source) in seed.sources.enumerated() where source.automatic {
            let matches = cache.sources.filter { $0.id == source.id }
            guard matches.count == 1, let previous = matches.first, previous.automatic,
                  previous.url == source.url, previous.journal_id == source.journal_id,
                  let checked = instant(previous.checked_at),
                  checked >= (instant(source.checked_at) ?? .distantPast) else { continue }
            let records = cache.issues.filter { $0.source == source.id }
            let ids = Set(records.map(\.id))
            guard !records.isEmpty || !seed.issues.contains(where: { $0.source == source.id }),
                  ids.count == records.count, records.allSatisfy({ $0.validCacheEntry(for: source) }) else { continue }
            result.sources[index].checked_at = previous.checked_at
            result.sources[index].ok = previous.ok
            result.sources[index].message = previous.message
            let day = FeedDates.day(checked)
            result.issues.removeAll { $0.source == source.id && (ids.contains($0.id) || $0.deadline < day) }
            result.issues.append(contentsOf: records)
        }
        result.issues.sort { ($0.deadline, $0.id) < ($1.deadline, $1.id) }
        return result
    }

    public static func refresh(_ previous: IssueFeed) async -> IssueFeed {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 22
        let session = URLSession(configuration: config, delegate: DirectRequests(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        return await refresh(previous, now: Date()) { request in
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.expectedContentLength <= 4_000_000 else { throw FeedProblem.unavailable }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 4_000_000 else { throw FeedProblem.unavailable }
                data.append(byte)
            }
            guard let text = String(data: data, encoding: .utf8) else { throw FeedProblem.layout }
            return text
        }
    }

    // The loader is replaceable so a test can replay list pages and notices offline.
    static func refresh(_ previous: IssueFeed, now: Date, load: @escaping IssueLoader) async -> IssueFeed {
        let day = FeedDates.day(now)
        let stamp = ISO8601DateFormatter().string(from: now)
        var result = previous
        var byID = Dictionary(previous.issues.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        await withTaskGroup(of: (Int, IssueSource, [Issue]).self) { group in
            for (index, source) in previous.sources.enumerated() where source.automatic {
                let cache = byID.values.filter { $0.source == source.id }
                group.addTask {
                    let reader = IssueReader(source: source, day: day, load: load)
                    let (updated, records) = await reader.read(cache: cache, stamp: stamp)
                    return (index, updated, records)
                }
            }
            for await (index, source, records) in group {
                result.sources[index] = source
                for item in records { byID[item.id] = item }
            }
        }
        if Task.isCancelled { return previous }
        result.issues = byID.values.sorted { ($0.deadline, $0.id) < ($1.deadline, $1.id) }
        return result
    }
}

private extension Issue {
    func validCacheEntry(for source: IssueSource) -> Bool {
        guard journal_id == source.journal_id, ["open", "check", "closed"].contains(status),
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              FeedDates.validDay(deadline), FeedDates.validDay(discovered_at),
              previous.isEmpty || FeedDates.validDay(previous) else { return false }
        let slug: String?
        switch source.id {
        case "jos":
            slug = url.captures(#"^https://www\.jos\.org\.cn/jos/news/view/([0-9]{1,32})$"#).first
        case "iotj":
            slug = url.captures(#"^https://ieee-iotj\.org/wp-content/uploads/20[0-9]{2}/[0-9]{2}/([A-Za-z0-9_-]+)\.pdf$"#).first
        case "jsac", "tnsm":
            guard url.hasPrefix(source.url + "/") else { return false }
            slug = String(url.dropFirst(source.url.count + 1)).captures(#"^([A-Za-z0-9_-]+)$"#).first
        default: return false
        }
        guard let slug, !url.contains(where: { $0.isWhitespace }) else { return false }
        return id == "issue:\(source.id):\(slug)"
    }
}

typealias IssueLoader = @Sendable (URLRequest) async throws -> String

// Only the hard-coded HTTPS endpoints below can be fetched. Neither saved URLs
// nor arbitrary links/redirects supplied by a publisher become network targets.
private final class DirectRequests: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private enum FeedProblem: Error {
    case unavailable, layout, conflict
}

private enum FeedDates {
    static func day(_ now: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func validDay(_ value: String) -> Bool {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, value.count == 10 else { return false }
        let calendar = Calendar(identifier: .gregorian)
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let date = calendar.date(from: components) else { return false }
        return day(date) == value
    }

    private static func uniqueDate(_ dates: [String], format: String) throws -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.isLenient = false
        formatter.dateFormat = format
        guard !dates.isEmpty else { throw FeedProblem.layout }
        let values = try Set(dates.map { text -> Date in
            let value = format == cnFormat ? text.replacingOccurrences(of: " ", with: "") : text
            guard let date = formatter.date(from: value) else {
                throw FeedProblem.layout
            }
            return date
        })
        guard values.count == 1, let date = values.first else { throw FeedProblem.conflict }
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static let cnFormat = "yyyy年M月d日"

    static func chinese(_ text: String) throws -> String {
        let dates = text.captures(#"截稿(?:时间|日期)?(?:延长至|延期至|延至)?\s*[：:]?\s*(20[0-9]{2}\s*年\s*[0-9]{1,2}\s*月\s*[0-9]{1,2}\s*日)"#)
        return try uniqueDate(dates, format: cnFormat)
    }

    static func internetOfThings(_ text: String) throws -> String {
        let normalized = text.replacingOccurrences(of: #"(?i)([0-9])(st|nd|rd|th),"#, with: "$1,",
                                                   options: .regularExpression)
        let dates = normalized.captures(#"Submission Deadline:\s*(?:Extended to\s+)?([A-Za-z]+ [0-9]{1,2}, 20[0-9]{2})"#)
        return try uniqueDate(dates, format: "MMMM d, yyyy")
    }

    static func english(_ text: String, notice: Bool = false) throws -> String {
        let prefix = notice ? #"Manuscript Submission(?: Deadline)?\s*:\s*"# : ""
        let dates = text.captures(prefix + #"\b([0-9]{1,2} [A-Za-z]+ 20[0-9]{2})\b"#)
        return try uniqueDate(dates, format: "d MMMM yyyy")
    }
}

private extension String {
    func captures(_ pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).compactMap {
            guard let range = Range($0.range(at: 1), in: self) else { return nil }
            return String(self[range])
        }
    }

    func removingHTML(_ pattern: String) -> String {
        replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
    }

    var visibleText: String {
        // Some notices include the original date crossed out next to the extension.
        removingHTML(#"(?s)<!--.*?-->"#)
            .removingHTML(#"(?is)<span\b[^>]*\bstyle=["'][^"']*line-through[^"']*["'][^>]*>.*?</span>"#)
            .removingHTML(#"(?is)<(s|del|strike|script|style)\b[^>]*>.*?</\1\s*>"#)
            .removingHTML(#"<[^>]+>"#)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&#160;", with: " ")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

private struct Listing: Equatable {
    let slug: String
    let title: String
    let url: String
    let deadline: String?
    var closed = false
}

private struct IssueReader: Sendable {
    let source: IssueSource
    let day: String
    let load: IssueLoader
    private let comsoc = "https://www.comsoc.org"
    private let jos = "https://www.jos.org.cn"

    private func fetch(_ address: String, form: String? = nil) async throws -> String {
        try Task.checkCancellation()
        guard let url = URL(string: address) else { throw FeedProblem.layout }
        var request = URLRequest(url: url)
        if let form {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(form.utf8)
        }
        return try await load(request)
    }

    private func communications() async throws -> [Listing] {
        let path = "/publications/journals/ieee-\(source.id)/cfp"
        let doc = try await fetch(comsoc + path)
        guard let table = doc.captures(#"<h2[^>]*>\s*Special Issue\s*</h2>.*?<table\b[^>]*>(.*?)</table>"#).first,
              table.visibleText.contains("Manuscript Submission Deadline") else { throw FeedProblem.layout }
        var listings = [Listing]()
        for row in table.captures(#"<tr\b[^>]*>(.*?)</tr>"#) {
            let cells = row.captures(#"<td\b[^>]*>(.*?)</td>"#)
            if cells.isEmpty { continue }
            let pattern = #"href=["']"# + path + #"/([a-zA-Z0-9_-]+)["']"#
            let attributes = row.captures(#"<td\b([^>]*)>"#)
            guard cells.count == 3, attributes.count == 3, attributes[2].contains("manuscript-submission-date"),
                  let slug = cells[0].captures(pattern).first else { throw FeedProblem.layout }
            let label = cells[2].visibleText
            let closed = label.lowercased() == "closed"
            let deadline = closed ? nil : try? FeedDates.english(label)
            listings.append(Listing(slug: slug, title: cells[0].visibleText,
                                    url: comsoc + path + "/" + slug, deadline: deadline, closed: closed))
        }
        return listings
    }

    // The IoT Journal publishes dates on its HTML list. The linked PDF is for
    // the reader. A source badge distinguishes this from a two-page comparison.
    private func internetOfThings() async throws -> [Listing] {
        let html = try await fetch("https://ieee-iotj.org/special-issues/")
            .removingHTML(#"(?s)<!--.*?-->"#)
        let heading = #"<h4\b[^>]*>\s*Closed Special Issues\s*</h4>"#
        guard let boundary = html.range(of: heading, options: [.regularExpression, .caseInsensitive]),
              let upcoming = String(html[..<boundary.lowerBound]).captures(
                #"<h4\b[^>]*>\s*Upcoming Special Issues\s*</h4>(.*)"#).first else {
            throw FeedProblem.layout
        }
        let link = #"href=["'](https://ieee-iotj\.org/wp-content/uploads/20[0-9]{2}/[0-9]{2}/[A-Za-z0-9_-]+\.pdf)["']"#
        var listings = [Listing]()
        for row in upcoming.captures(#"<li\b[^>]*>(.*?)</li>"#) {
            guard row.localizedCaseInsensitiveContains("Submission Deadline") else { continue }
            guard let url = row.captures(link).first,
                  let title = row.captures(#"<a\b[^>]*>(.*?)</a>"#).first?.visibleText,
                  let slug = URL(string: url)?.deletingPathExtension().lastPathComponent else {
                throw FeedProblem.layout
            }
            let deadline = try? FeedDates.internetOfThings(row.visibleText)
            listings.append(Listing(slug: slug, title: title, url: url, deadline: deadline))
        }
        guard !listings.isEmpty else { throw FeedProblem.layout }
        let current = Set(listings.map(\.slug))
        for url in String(html[boundary.upperBound...]).captures(link) {
            if let slug = URL(string: url)?.deletingPathExtension().lastPathComponent, !current.contains(slug) {
                listings.append(Listing(slug: slug, title: slug, url: url, deadline: nil, closed: true))
            }
        }
        return listings
    }

    private struct News: Decodable {
        struct Row: Decodable {
            let id, title: String
            let send_time: String?
            private enum Keys: CodingKey { case id, title, send_time }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                if let text = try? c.decode(String.self, forKey: .id) {
                    id = text
                } else {
                    let value = try c.decode(Int.self, forKey: .id)
                    guard (0...9_007_199_254_740_991).contains(value) else { throw FeedProblem.layout }
                    id = String(value)
                }
                title = try c.decode(String.self, forKey: .title)
                send_time = try c.decodeIfPresent(String.self, forKey: .send_time)
            }
        }
        let rows: [Row]
    }

    private func software() async throws -> [Listing] {
        let data = try await fetch(jos + "/jos/ajax/news_search",
                                   form: "title=&page=1&field=content&category_id=zkzw&page_size=20")
        let news = try JSONDecoder().decode(News.self, from: Data(data.utf8))
        var listings = [Listing]()
        for row in news.rows.prefix(20) where row.title.contains("专刊征文") {
            guard row.id.range(of: #"^[0-9]{1,32}$"#, options: .regularExpression) != nil else {
                throw FeedProblem.layout
            }
            let title = row.title.visibleText
            if !title.contains("截稿"), let sent = row.send_time, let year = Int(sent.prefix(4)),
               let current = Int(day.prefix(4)), year < current - 1 { continue }
            let name = title.captures(#"专刊征文\s*[：:]?\s*(.+?)[（(](?:论文)?截稿"#).first
            listings.append(Listing(slug: row.id, title: name ?? "", url: jos + "/jos/news/view/" + row.id,
                                    deadline: try? FeedDates.chinese(title)))
        }
        return listings
    }

    private func confirm(_ listing: Listing) async throws -> String {
        let html = try await fetch(listing.url)
        if source.id == "jos" {
            // Exclude <title>, metadata and the repeated headline from the cross-check.
            guard let body = html.captures(#"<body\b[^>]*>(.*?)</body>"#).first else { throw FeedProblem.layout }
            let content = body.removingHTML(#"(?is)<div\b[^>]*\bclass\s*=\s*["'][^"']*\bnews_title\b[^"']*["'][^>]*>.*?</div>"#)
            return try FeedDates.chinese(content.visibleText)
        }
        return try FeedDates.english(html.visibleText, notice: true)
    }

    func read(cache: [Issue], stamp: String) async -> (IssueSource, [Issue]) {
        var updated = source
        do {
            let listings: [Listing]
            switch (source.id, source.journal_id) {
            case ("jsac", "NW-jsac"), ("tnsm", "NW-tnsm"): listings = try await communications()
            case ("jos", "CN-11-2560-TP"): listings = try await software()
            case ("iotj", "NW-iotj"): listings = try await internetOfThings()
            default: throw FeedProblem.layout
            }
            guard !listings.isEmpty else { throw FeedProblem.layout }
            var entries = Dictionary(uniqueKeysWithValues: cache.map { ($0.id, $0) })
            // Disappearance from a list is not enough evidence to erase a saved date.
            for item in cache where item.status != "closed" {
                entries[item.id]?.status = item.deadline < day ? "closed" : "check"
            }
            var conflicts = 0
            var requests = 0
            let grouped = Dictionary(grouping: listings, by: \.slug)
            for slug in grouped.keys.sorted() {
                let id = "issue:\(source.id):\(slug)"
                guard let matches = grouped[slug], let listing = matches.first,
                      matches.allSatisfy({ $0 == listing }), !listing.title.isEmpty else {
                    conflicts += 1
                    continue
                }
                if listing.closed {
                    entries[id]?.status = "closed"
                    continue
                }
                guard let deadline = listing.deadline else {
                    conflicts += 1
                    continue
                }
                let old = entries[id]
                if deadline < day, old == nil || old?.deadline == deadline {
                    entries[id]?.status = "closed"
                    continue
                }
                if source.id != "iotj" {
                    // A changed page layout must not trigger an unbounded crawl.
                    requests += 1
                    guard requests <= 24 else { throw FeedProblem.layout }
                    do {
                        guard try await confirm(listing) == deadline else { throw FeedProblem.conflict }
                    } catch FeedProblem.layout, FeedProblem.conflict {
                        conflicts += 1
                        continue
                    }
                }
                let previous = old.map { $0.deadline == deadline ? $0.previous : $0.deadline } ?? ""
                entries[id] = Issue(id: id, journal_id: source.journal_id, title: listing.title,
                                    deadline: deadline, url: listing.url, source: source.id,
                                    discovered_at: old?.discovered_at ?? day, previous: previous,
                                    status: deadline < day ? "closed" : "open")
            }
            let count = entries.values.filter { $0.status == "open" }.count
            let missing = entries.values.filter { $0.status == "check" }.count
            updated.ok = conflicts == 0
            if updated.ok {
                updated.checked_at = stamp
                updated.message = count == 0 ? "暂无开放征稿" : "\(count) 项开放征稿"
                if source.id == "iotj" { updated.message = "官网列表 · " + updated.message }
                if missing > 0 { updated.message += "，\(missing) 项待核对" }
            } else {
                updated.message = "\(conflicts) 项日期未能核对，保留上次记录"
            }
            return (updated, Array(entries.values))
        } catch {
            updated.ok = false
            switch error {
            case FeedProblem.conflict: updated.message = "官网日期不一致，保留上次记录"
            case FeedProblem.layout, is DecodingError: updated.message = "无法核对官网格式，保留上次记录"
            default: updated.message = "暂时无法访问官网，保留上次记录"
            }
            return (updated, cache)
        }
    }
}
