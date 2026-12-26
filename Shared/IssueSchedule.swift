import Foundation

struct JournalMetric: Decodable, Hashable, Sendable {
    let name, value, year, source: String
}

struct JournalLink: Decodable, Sendable {
    let website, submission, source, as_of, cfp: String
    let metrics: [JournalMetric]

    enum Keys: String, CodingKey { case website, submission, source, as_of, cfp, metrics }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        func field(_ key: Keys) throws -> String { try c.decodeIfPresent(String.self, forKey: key) ?? "" }
        website = try field(.website)
        submission = try field(.submission)
        cfp = try field(.cfp)
        source = try field(.source)
        as_of = try field(.as_of)
        metrics = try c.decodeIfPresent([JournalMetric].self, forKey: .metrics) ?? []
    }

    static func bundled() -> [String:JournalLink] {
        guard let file = Bundle.main.url(forResource: "journal-links", withExtension: "json"),
              let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String:JournalLink].self, from: data)) ?? [:]
    }
}

enum IssueSchedule {
    static func load(cache: URL, bundle: Bundle = .main) -> IssueFeed {
        func read(_ file: URL?) -> IssueFeed? {
            guard let file, let data = try? Data(contentsOf: file),
                  let feed = try? JSONDecoder().decode(IssueFeed.self, from: data),
                  Set(feed.sources.map(\.id)).count == feed.sources.count,
                  Set(feed.issues.map(\.id)).count == feed.issues.count else { return nil }
            return feed
        }
        let bundled = read(bundle.url(forResource: "issues", withExtension: "json")) ?? IssueFeed(issues: [], sources: [])
        guard let cached = read(cache) else { return bundled }
        // Each release supplies fresh editorial entries. Preserve the history of live sources.
        var combined = bundled
        for old in cached.sources where old.automatic {
            guard let index = combined.sources.firstIndex(where: { $0.id == old.id && $0.automatic && $0.url == old.url }) else { continue }
            if old.checked_at < combined.sources[index].checked_at && !old.checked_at.isEmpty { continue }
            combined.sources[index] = old
            combined.issues.removeAll { $0.source == old.id }
            combined.issues += cached.issues.filter { $0.source == old.id && $0.journal_id == old.journal_id }
        }
        return combined
    }

    static func item(_ issue: Issue, in journals: [Journal]) -> ConferenceItem? {
        guard let start = ConferenceItem.dayStart(issue.deadline),
              let end = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: start),
              let journal = journals.first(where: { $0.id == issue.journal_id }),
              issue.id.hasPrefix("issue:"), !issue.title.isEmpty,
              let url = URL(string: issue.url), url.scheme == "https", url.host != nil else { return nil }
        let title = journal.displayName + " · " + issue.title
        let note = issue.previous.isEmpty ? nil : "原截稿日 " + issue.previous
        var item = ConferenceItem(title: title, conference: title, type: "Special Issue", link: issue.url,
            guid: issue.id, deadline: nil, deadline_ts: end.timeIntervalSince1970 - 1,
            full_name: journal.title, date: nil, location: nil, website: issue.url, dblp: nil,
            note: note, journal_id: journal.id,
            category: .init(abbr: journal.category.isEmpty ? nil : journal.category, name: CCFDomain.displayName(for: journal.category)),
            ccf: .init(ccf: ["A", "B", "C"].contains(journal.level) ? journal.level : nil))
        item.issue_day = issue.deadline
        return item
    }

    static func selected(_ feed: IssueFeed, journals: [Journal], preferences: Preferences) -> [ConferenceItem] {
        let followed = Set(preferences.followed_journals)
        let stars = Set(preferences.starred_ids)
        let ignored = Set(preferences.ignored_issues)
        var seen = Set<String>()
        return feed.issues.compactMap { issue in
            guard issue.status == "open", !ignored.contains(issue.id),
                  followed.contains(issue.journal_id) || stars.contains(issue.id),
                  seen.insert(issue.id).inserted else { return nil }
            return item(issue, in: journals)
        }
    }
}
