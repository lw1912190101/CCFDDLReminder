import Foundation
import Network

@main struct ServiceTests {
    static func main() async throws {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--exchange" {
            try testExchange(base: URL(fileURLWithPath: CommandLine.arguments[2]))
            return
        }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try testSnapshots(base: base)
        try testRecovery(base: base.appendingPathComponent("recovery"))
        try testSchedule()
        try testAssets()
        try await testSubscription()
        print("✅ 3.0 自动备份、文件夹冲突处理、全天特刊、提醒时刻、本机日历订阅")
    }

    // Two live storage engines exchange one real sync file. All data stays in a test directory.
    static func testExchange(base: URL) throws {
        var prefs = Preferences()
        prefs.issue_sync = false
        prefs.art_mode = "photo"
        prefs.followed_journals = ["NW-jsac"]
        prefs.journal_profiles = ["NW-jsac": ["scope":"通信", "website":"https://example.org"]]
        let stateFile = base.appendingPathComponent("mac-state.json")
        if !FileManager.default.fileExists(atPath: stateFile.path) {
            let outbound = try FolderSync.transfer(FolderState(path: base.path), local: prefs)
            precondition(outbound.action == .publish)
            let state = FolderState(path: base.path, revision: outbound.revision, last: outbound.prefs)
            try JSONEncoder().encode(state).write(to: stateFile)
        } else {
            var state = try JSONDecoder().decode(FolderState.self, from: Data(contentsOf: stateFile))
            let inbound = try FolderSync.transfer(state, local: prefs)
            precondition(inbound.action == .receive)
            var next = FolderSync.merging(inbound.prefs, device: prefs)
            precondition(next.widget_layout == "issues" && next.followed_journals == prefs.followed_journals)
            precondition(next.art_mode == "photo" && !next.issue_sync && next.journal_profiles == prefs.journal_profiles)
            next.widget_opacity = 73
            state.revision = inbound.revision
            state.last = inbound.prefs
            let again = try FolderSync.transfer(state, local: next)
            precondition(again.action == .publish)
        }
    }

    static func testSnapshots(base: URL) throws {
        let backups = BackupStorage(directory: base.appendingPathComponent("Backups"))
        let folder = FolderState(path: base.path)
        var prefs = Preferences()
        prefs.issue_sync = false
        prefs.art_mode = "photo"
        prefs.followed_journals = ["NW-jsac"]
        prefs.journal_profiles = ["NW-jsac": ["scope":"通信", "website":"https://example.org"]]
        let file = try backups.save(prefs, automatic: false)[0].url
        for n in 0..<31 {
            var test = prefs
            test.remind_days_ahead = n+1
            try backups.save(test, automatic: true)
        }
        let records = try backups.list()
        let read = try Preferences.imported(from: Data(contentsOf: file))
        precondition(read == prefs && records.count == 31 && records.filter { $0.id.hasPrefix("CCF-Auto") }.count == 30)
        let first = try FolderSync.transfer(folder, local: prefs)
        precondition(first.action == .publish && first.prefs.art_mode == "scenery" && first.prefs.issue_sync)
        let local = FolderState(path: base.path, revision: first.revision, last: first.prefs)
        let second = try FolderSync.transfer(local, local: prefs)
        precondition(second.action == .keep && second.revision == first.revision)
        let remoteFile = base.appendingPathComponent("CCFDDLReminder-sync.json")
        let bytes = try Data(contentsOf: remoteFile)
        precondition(!String(decoding: bytes, as: UTF8.self).contains("issue_sync"))
        let clash = try FolderSync.transfer(folder, local: Preferences())
        precondition(clash.action == .conflict)
        var later = prefs
        later.theme = "dark"
        let published = try FolderSync.transfer(local, local: later)
        precondition(published.action == .publish)
        let outdated = try FolderSync.transfer(folder, local: Preferences(), force: .publish, expected: clash)
        precondition(outdated.action == .conflict)
        let incoming = try FolderSync.transfer(local, local: prefs)
        let device = FolderSync.merging(incoming.prefs, device: prefs)
        precondition(incoming.action == .receive && device == later)
        var concurrent = prefs
        concurrent.theme = "light"
        let conflict = try FolderSync.transfer(local, local: concurrent)
        precondition(conflict.action == .conflict)
        let push = try FolderSync.transfer(local, local: concurrent, force: .publish, expected: conflict)
        precondition(push.prefs.theme == "light")
        try Data("{}".utf8).write(to: remoteFile)
        let invalid = try? FolderSync.transfer(local, local: prefs)
        precondition(invalid == nil)
        try FileManager.default.removeItem(at: remoteFile)
        let missing = try? FolderSync.transfer(local, local: prefs)
        precondition(missing == nil && !FileManager.default.fileExists(atPath: remoteFile.path))
    }

    static func testRecovery(base: URL) throws {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let file = base.appendingPathComponent("preferences.json")
        let remote = base.appendingPathComponent("CCFDDLReminder-sync.json")
        var prefs = Preferences()
        prefs.included_conferences = ["CVPR"]
        prefs.followed_journals = ["AI-pami"]
        try JSONEncoder().encode(prefs).write(to: file)
        let first = try FolderSync.transfer(FolderState(path: base.path), local: prefs, localFile: file)
        var paired = FolderState(path: base.path, revision: first.revision, last: first.prefs)
        let before = try Data(contentsOf: remote)
        try FileManager.default.removeItem(at: file)
        // State written by 3.0.1, then one written by the current version.
        for flag: Bool? in [nil, true] {
            paired.hadLocalFile = flag
            let result = try? FolderSync.transfer(paired, local: Preferences(), localFile: file)
            precondition(result == nil)
            let after = try Data(contentsOf: remote)
            precondition(after == before)
        }
        try Data("{}".utf8).write(to: file)
        precondition(!FolderSync.canReadLocal(file, state: paired))
        try JSONEncoder().encode(prefs).write(to: file)
        precondition(FolderSync.canReadLocal(file, state: paired))
        for key in ["followed_journals","custom_deadlines","deadline_overrides","included_conferences","starred_ids"] {
            var obj = try JSONSerialization.jsonObject(with: before) as! [String:Any]
            var partial = obj["preferences"] as! [String:Any]
            partial.removeValue(forKey: key)
            partial["theme"] = "dark"
            obj["preferences"] = partial
            let broken = try JSONSerialization.data(withJSONObject: obj)
            try broken.write(to: remote)
            let result = try? FolderSync.transfer(paired, local: prefs, localFile: file)
            precondition(result == nil)
            let preserved = try Data(contentsOf: remote)
            precondition(preserved == broken)
        }
        print("✅ 本机丢失、配置损坏和不完整共享文件不会覆盖另一端")
    }

    static func testAssets() throws {
        func load<T: Decodable>(_ name: String) throws -> T {
            let file = URL(fileURLWithPath: "windows/assets/" + name + ".json")
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: file))
        }
        func isSource(_ name: String) -> Bool {
            guard let url = URL(string: name) else { return false }
            return url.scheme == "https" && url.host != nil
        }
        let international: JournalCatalog = try load("journals")
        let domestic: JournalCatalog = try load("domestic-journals")
        let journals = international.journals + domestic.journals
        let ids = Set(journals.map(\.id))
        let metadata: [String:JournalLink] = try load("journal-links")
        let seed: IssueFeed = try load("issues")
        let sources = Dictionary(uniqueKeysWithValues: seed.sources.map { ($0.id, $0) })
        precondition(!seed.issues.isEmpty && Set(seed.issues.map(\.id)).count == seed.issues.count)
        precondition(Set(seed.sources.filter(\.automatic).map(\.id)) == ["jsac", "jos", "tnsm", "iotj"])
        for source in seed.sources {
            precondition(ids.contains(source.journal_id) && isSource(source.url))
        }
        for item in seed.issues {
            precondition(sources[item.source]?.journal_id == item.journal_id)
            precondition(IssueSchedule.item(item, in: journals)?.id == item.id)
            precondition(item.id.hasPrefix("issue:" + item.source + ":"))
        }
        precondition(metadata.count > 100)
        for (id, profile) in metadata {
            precondition(ids.contains(id) && isSource(profile.source))
            precondition([profile.website, profile.cfp, profile.submission].allSatisfy { $0.isEmpty || isSource($0) })
            precondition(ConferenceItem.dayStart(profile.as_of) != nil)
            for metric in profile.metrics {
                precondition(isSource(metric.source) && !metric.name.isEmpty && !metric.value.isEmpty)
            }
        }
        print("✅ 期刊资料、公开指标、特刊与目录来源逐项匹配", metadata.count, seed.issues.count)
    }

    static func testSchedule() throws {
        func data(_ name: String) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: "windows/assets/\(name).json")) }
        let journals = try ["journals","domestic-journals"].flatMap { try JSONDecoder().decode(JournalCatalog.self, from: data($0)).journals }
        let feed = try JSONDecoder().decode(IssueFeed.self, from: data("issues"))
        let ids = Set(journals.map(\.id))
        precondition(feed.sources.filter(\.automatic).count >= 4 && feed.issues.allSatisfy { ids.contains($0.journal_id) && $0.url.hasPrefix("https://") })
        precondition(Set(feed.issues.map(\.id)).count == feed.issues.count)
        var prefs = Preferences()
        let sample = Issue(id: "issue:jos:demo", journal_id: "CN-11-2560-TP", title: "测试专刊", deadline: "2032-02-29",
                           url: "https://example.org/demo", source: "jos", discovered_at: "2031-05-04", previous: "", status: "open")
        let input = IssueFeed(issues: [sample, sample], sources: [])
        func selected() -> [ConferenceItem] { IssueSchedule.selected(input, journals: journals, preferences: prefs) }
        precondition(selected().isEmpty)
        prefs.followed_journals = [sample.journal_id]
        precondition(selected().count == 1)
        prefs.followed_journals = []
        prefs.starred_ids = [sample.id]
        let item = selected()[0]
        let day = ConferenceItem.dayStart(sample.deadline)!
        let cal = Calendar(identifier: .gregorian)
        let early = cal.date(byAdding: .day, value: -5, to: day)!
        precondition(item.remainingDays(now: early) == 5 && item.compactRemaining(now: day) == "今日")
        precondition(ConferenceItem.dayStart("2031-02-29") == nil)
        prefs.notify_starred = true
        prefs.notify_hour = 8
        prefs.notify_minute = 17
        let alerts = SharedDataStore.starredAlerts([item], prefs: prefs, now: early)
        precondition(alerts.map(\.hours) == [72,24,0] && alerts.allSatisfy { cal.component(.hour, from:$0.date) == 8 && cal.component(.minute,from:$0.date) == 17 })
        precondition(SharedDataStore.dailyItems([item], at: alerts[0].date, reserved: alerts).isEmpty)
        precondition(SharedDataStore.dailyItems([item], at: alerts[0].date, reserved: []) == [item])
        precondition(SharedDataStore.dailyItems([item], at: early, reserved: alerts) == [item])
        for invalid in ["2032--2-29","2032-2-029","2032-02-+1","2032-02-30"] {
            precondition(ConferenceItem.dayStart(invalid) == nil)
        }
        for (distance, category): (Int, DeadlineUrgency) in [(7,.soon), (8,.upcoming), (30,.upcoming), (31,.later)] {
            let current = cal.date(byAdding: .day, value: -distance, to: day)!
            precondition(item.urgency(now: current) == category)
        }
        var later = sample
        later.id = "issue:jos:future"
        later.deadline = "2032-03-05"
        let normal = IssueSchedule.item(later, in: journals)!
        prefs.widget_starred_only = true
        let schedule = SharedDataStore.shared.widgetSchedule([item,normal], prefs: prefs, now: early, issuesOnly: true)
        precondition(schedule.visible(at: early) == [item])
        precondition(schedule.visible(at: ConferenceItem.dayStart("2032-03-01")!) == [normal])
        prefs.hidden_ids = [item.id]
        precondition(SharedDataStore.shared.starred([item], with: prefs, now: early).isEmpty)
        prefs.hidden_ids = []
        precondition(SharedDataStore.shared.starred([item], with: prefs, now: early) == [item])
        print("✅ 收藏和摘要去重、隐藏后恢复、收藏到期后的组件切换、7/30 天日期边界")
        let ics = item.calendarICS()!
        precondition(ics.contains("DTSTART;VALUE=DATE:20320229") && ics.contains("DTEND;VALUE=DATE:20320301") && !ics.contains("23:59:59"))
        prefs.ignored_issues = [sample.id]
        precondition(selected().isEmpty)
    }

    static func testSubscription() async throws {
        let server = LocalCalendarServer()
        let config = LocalCalendarServer.Config(port: 0, token: UUID().uuidString)
        defer { server.stop() }
        server.update("BEGIN:VCALENDAR\r\nSUMMARY:日程测试\r\nEND:VCALENDAR\r\n")
        let bound: LocalCalendarServer.Config = try await withCheckedThrowingContinuation { wait in
            do { try server.start(config) { wait.resume(with: $0) } }
            catch { wait.resume(throwing: error) }
        }
        precondition(bound.port >= 1024 && bound.token == config.token)
        let client = URLSession(configuration: .ephemeral)
        let url = URL(string: bound.address)!
        let (bytes, response) = try await client.data(from: url)
        precondition((response as! HTTPURLResponse).statusCode == 200 && String(decoding: bytes, as: UTF8.self).contains("日程测试"))
        let (_, empty) = try await client.data(from: url.deletingLastPathComponent())
        precondition((empty as! HTTPURLResponse).statusCode == 404)
        server.update("BEGIN:VCALENDAR\r\nSUMMARY:Updated\r\nEND:VCALENDAR\r\n")
        let (changed, _) = try await client.data(from: url)
        precondition(String(decoding: changed, as: UTF8.self).contains("Updated"))
        var denied = URLRequest(url: url)
        denied.httpMethod = "POST"
        let (_, responseToWrite) = try await client.data(for: denied)
        precondition((responseToWrite as! HTTPURLResponse).statusCode == 404)
        server.stop()
        server.update("BEGIN:VCALENDAR\r\nSUMMARY:Restart\r\nEND:VCALENDAR\r\n")
        let restored: LocalCalendarServer.Config = try await withCheckedThrowingContinuation { wait in
            do { try server.start(bound) { wait.resume(with: $0) } }
            catch { wait.resume(throwing: error) }
        }
        precondition(restored.address == bound.address)
        let (restart, _) = try await client.data(from: url)
        precondition(String(decoding: restart, as: UTF8.self).contains("Restart"))
    }
}
