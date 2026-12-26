import Foundation

/// Compile alongside Shared/IssueFeed.swift. Fixtures use invented topics and dates.
@main
struct IssueFeedTests {
    enum Mode { case normal, offline, changed, conflict, missing, closed, duplicate, malformed, deleted }

    private static let day = "2091-05-07"
    private static let later = "2091-05-09"
    private static let now = ISO8601DateFormatter().date(from: "2091-01-12T09:00:00Z")!
    private static let endpoints = [
        ("jsac", "NW-jsac"), ("tnsm", "NW-tnsm"), ("jos", "CN-11-2560-TP"), ("iotj", "NW-iotj")
    ]

    private static func fixture(_ request: URLRequest, mode: Mode) throws -> String {
        if mode == .offline { throw URLError(.notConnectedToInternet) }
        let url = request.url!
        precondition(url.scheme == "https")
        // A publication date in the second cell must never become the submission date.
        switch (url.host!, url.lastPathComponent) {
        case ("www.comsoc.org", "cfp"):
            if mode == .malformed { return "<html>Service unavailable</html>" }
            let key = url.path.contains("ieee-tnsm") ? "tnsm" : "jsac"
            let active = key == "jsac" && mode != .closed
            let label = active ? (mode == .changed ? "9 May 2091" : "7 May 2091") : "Closed"
            let row = """
                <tr><td><a href="/publications/journals/ieee-\(key)/cfp/test-topic">Test &amp; sample</a></td>
                <td>1 March 2092</td><td class="manuscript-submission-date">\(label)</td></tr>
                """
            return "<h2>Special Issue</h2><table><th>Manuscript Submission Deadline</th>" +
                row + (mode == .duplicate ? row : "") + "</table>"
        case ("www.comsoc.org", "test-topic"):
            let date = mode == .changed || mode == .conflict ? "9 May 2091" : "7 May 2091"
            return "<b>Manuscript Submission Deadline:</b> \(date)<br>Notification: 12 May 2091"
        case ("www.jos.org.cn", "news_search"):
            precondition(request.httpMethod == "POST")
            precondition(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("category_id=zkzw"))
            let id = mode == .missing ? "999" : "123"
            return """
                {"rows":[{"id":"\(id)","title":"专刊征文：样例（截稿时间延长至：2091年5月7日）","send_time":"2090-12-12"}]}
                """
        case ("www.jos.org.cn", "123"), ("www.jos.org.cn", "999"):
            let original = mode == .deleted ? "<s>2091年4月1日</s>" : ""
            return """
                <body><div class="news_title">截稿时间：2091年1月1日</div>
                论文截稿时间：\(original) 2091年5月7日<br>提交修改稿时间：2091年7月15日</body>
                """
        case ("ieee-iotj.org", "special-issues"):
            return """
                <h4>Upcoming Special Issues</h4>
                <li><a href="https://ieee-iotj.org/wp-content/uploads/2090/12/Topic_One.pdf">Test</a>
                <br>Submission Deadline: Extended to May 7th, 2091</li>
                <h4>Closed Special Issues</h4>
                """
        default:
            fatalError("Unexpected network target \(url)")
        }
    }

    private static func run(_ input: IssueFeed, _ mode: Mode) async -> IssueFeed {
        await IssueFeed.refresh(input, now: now) { request in try fixture(request, mode: mode) }
    }

    private static func cacheChecks(_ baseline: IssueFeed) {
        let index = baseline.issues.firstIndex { $0.source == "jsac" }!
        let sourceIndex = baseline.sources.firstIndex { $0.id == "jsac" }!
        var cached = baseline
        cached.issues[index].title = "Changed in cache"
        cached.sources[sourceIndex].checked_at = "2091-01-12T09:00:00.123Z"
        precondition(IssueFeed.withCache(baseline, cached).issues[index].title == "Changed in cache")
        for date in ["2091-01-12T08:59:59Z", "2091-02-29T09:00:00Z", ""] {
            var stale = cached
            stale.sources[sourceIndex].checked_at = date
            precondition(IssueFeed.withCache(baseline, stale) == baseline)
        }
        var invalid = cached
        invalid.sources[sourceIndex].journal_id = "AI-pr"
        precondition(IssueFeed.withCache(baseline, invalid) == baseline)
        invalid = cached
        invalid.issues[index].url += "-other"
        precondition(IssueFeed.withCache(baseline, invalid) == baseline)
        invalid = cached
        invalid.issues[index].previous = "2091-02-29"
        precondition(IssueFeed.withCache(baseline, invalid) == baseline)
        invalid = cached
        invalid.issues.append(invalid.issues[index])
        precondition(IssueFeed.withCache(baseline, invalid) == baseline)
        invalid = cached
        invalid.issues.removeAll()
        precondition(IssueFeed.withCache(baseline, invalid) == baseline)
        var extra = baseline.issues[index]
        extra.url += "-other"
        extra.id += "-other"
        var partial = cached
        partial.issues.append(extra)
        partial.issues.remove(at: index)
        let combined = IssueFeed.withCache(baseline, partial)
        precondition(combined.issues.contains(extra) && combined.issues.contains(baseline.issues[index]))
    }

    private static func parserChecks(_ baseline: IssueFeed) async {
        let topic = baseline.issues.first { $0.source == "jsac" }!
        for mismatch in [false, true] {
            let updated = await IssueFeed.refresh(baseline, now: now) { request in
                let original = try fixture(request, mode: .normal)
                if request.url!.lastPathComponent == "test-topic" && mismatch { return original }
                return original.replacingOccurrences(of: "7 May 2091", with: "4 January 2091")
            }
            let item = updated.issues.first { $0.id == topic.id }!
            precondition(item.status == (mismatch ? "check" : "closed"))
            precondition(item.deadline == (mismatch ? topic.deadline : "2091-01-04"))
            precondition(item.previous == (mismatch ? "" : topic.deadline))
        }
        let duplicate = await IssueFeed.refresh(baseline, now: now) { request in
            try fixture(request, mode: .normal).replacingOccurrences(of: "</table>", with: """
                <tr><td><a href="/publications/journals/ieee-jsac/cfp/test-topic">Test &amp; sample</a></td>
                <td>1 March 2092</td><td class="manuscript-submission-date">Closed</td></tr></table>
                """)
        }
        precondition(duplicate.issues.first { $0.id == topic.id }?.status == "check")
        let changed = await IssueFeed.refresh(baseline, now: now) { request in
            switch request.url!.lastPathComponent {
            case "news_search":
                return #"{"rows":[{"id":123,"title":"专刊征文：样例（截稿时间延期至：2091年5月10日）"}]}"#
            case "123":
                return """
                    <body><div class='notice news_title'>截稿时间：2091年5月7日</div>
                    论文截稿时间延期至：<span style="text-decoration: line-through">2091年5月7日</span>2091 年 5 月 10 日</body>
                    """
            default: return try fixture(request, mode: .normal)
            }
        }
        let changedItem = changed.issues.first { $0.id == "issue:jos:123" }!
        precondition(changedItem.deadline == "2091-05-10" && changedItem.previous == day)
        let noBody = await IssueFeed.refresh(baseline, now: now) { request in
            if request.url!.lastPathComponent == "123" {
                return "<body><div class='notice news_title'>截稿日期：2091年5月7日</div></body>"
            }
            return try fixture(request, mode: .normal)
        }
        precondition(noBody.issues.first { $0.source == "jos" }?.status == "check")
    }

    static func main() async {
        let manual = Issue(id: "issue:curated:static", journal_id: "AI-pr", title: "Static", deadline: day,
                           url: "https://example.org/test", source: "curated", discovered_at: "2090-10-01",
                           previous: "", status: "open")
        let sources = (endpoints + [("curated", "AI-pr")]).map { key, journal in
            let url = "https://www.comsoc.org/publications/journals/ieee-\(key)/cfp"
            return IssueSource(id: key, journal_id: journal, name: key, url: url,
                        checked_at: "", message: "", ok: true, automatic: key != "curated")
        }
        let baseline = await run(IssueFeed(issues: [manual], sources: sources), .normal)
        precondition(baseline.sources.allSatisfy(\.ok) && baseline.issues.count == 4)
        precondition(baseline.issues.allSatisfy { $0.deadline == day && $0.status == "open" })
        precondition(baseline.issues.contains(manual) && baseline.sources.last == sources.last)
        precondition(baseline.issues.contains { $0.id == "issue:iotj:Topic_One" })
        let jsac = baseline.issues.first { $0.source == "jsac" }!
        precondition(jsac.title == "Test & sample")

        let disconnected = await run(baseline, .offline)
        precondition(disconnected.issues == baseline.issues)
        precondition(disconnected.sources.filter(\.automatic).allSatisfy { !$0.ok })
        precondition(disconnected.sources.map(\.checked_at) == baseline.sources.map(\.checked_at))
        let duplicate = await run(baseline, .duplicate)
        precondition(duplicate == baseline)
        let changed = await run(baseline, .changed)
        let shifted = changed.issues.first { $0.id == jsac.id }!
        precondition(shifted.deadline == later && shifted.previous == day)
        precondition(shifted.discovered_at == jsac.discovered_at)
        let repeated = await run(changed, .changed)
        precondition(repeated == changed)
        let conflict = await run(baseline, .conflict)
        let unconfirmed = conflict.issues.first { $0.id == jsac.id }!
        precondition(unconfirmed.status == "check" && unconfirmed.deadline == day)
        precondition(conflict.issues.filter { $0.id != jsac.id } == baseline.issues.filter { $0.id != jsac.id })
        let missing = await run(baseline, .missing)
        precondition(missing.issues.first { $0.id == "issue:jos:123" }?.status == "check")
        let closed = await run(baseline, .closed)
        precondition(closed.issues.first { $0.id == jsac.id }?.status == "closed")
        let invalid = await run(baseline, .malformed)
        precondition(invalid.sources.first { $0.id == "jsac" }?.ok == false && invalid.issues == baseline.issues)
        let deleted = await run(baseline, .deleted)
        precondition(deleted == baseline)
        let recovered = await run(conflict, .normal)
        precondition(recovered == baseline)
        cacheChecks(baseline)
        await parserChecks(baseline)
        print("✅ 特刊来源、改期、冲突、去重与离线缓存校验通过")
    }
}
