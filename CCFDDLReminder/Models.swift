import AppKit
import Combine
import Foundation
import Network
import ServiceManagement
@preconcurrency import UserNotifications
import WidgetKit
import UniformTypeIdentifiers

/// 主 App 原生数据与调度层：纯 Swift 抓取 RSS、本地缓存、Widget 同步、原生通知与开机自启
@MainActor
final class DataStore: ObservableObject {
    static let shared = DataStore()

    @Published var preferences: Preferences
    let journalCatalog = JournalCatalog.bundled()
    let domesticCatalog = JournalCatalog.bundled("domestic-journals")
    var journals: [Journal] {
        (journalCatalog?.journals ?? []) + (domesticCatalog?.journals ?? []) + preferences.custom_journals
    }

    let journalLinks = JournalLink.bundled()
    @Published var issueFeed = IssueFeed(issues: [], sources: [])
    @Published var isRefreshingIssues = false
    @Published var hasBackground = false
    @Published var backups: [BackupRecord] = []
    @Published var backupStatus = ""
    @Published var syncFolder = ""
    @Published var syncStatus = ""
    @Published var syncConflict = false
    @Published var calendarURL = ""
    @Published var calendarStatus = ""
    let calendarServer = LocalCalendarServer()
    var syncState = FolderState()
    var syncBusy = false
    var recoveringPreferences = false
    var pendingConflict: FolderSync.Result?
    var pendingSync: Task<Void, Never>?
    var issueRefreshTask: Task<Void, Never>?
    var lastIssueCheck: Date?
    var localZone = TimeZone.current.identifier
    @Published var widgetSyncMessage = ""
    private var remote: DataRoot?
    @Published var items: [ConferenceItem] = []
    @Published var catalog: [ConferenceCatalogEntry] = []
    @Published var lastFetchedDate: Date?
    @Published var lastFetchedAt: String?
    @Published var isUpdating = false
    @Published var updateMessage = ""
    @Published var lastUpdateFailed = false
    @Published var now = Date()
    @Published var notificationStatus: UNAuthorizationStatus = .notDetermined
    @Published var launchAtLoginEnabled = false
    @Published var launchAtLoginMessage = ""

    let appSupportDir: URL
    let dataFile: URL
    let preferencesFile: URL

    static let allDeadlineTypes = [
        "Paper Submission",
        "Abstract Deadline",
        "Rebuttal",
        "Notification",
        "Camera Ready",
        "Workshop",
        "Conference Opening",
        "Other",
    ]

    static let allCCFLevels = ["A", "B", "C"]

    private let staleInterval: TimeInterval = 6 * 3600
    private var pathMonitor: NWPathMonitor?
    private var wasNetworkUnavailable = false
    private let snapshotQueue = DispatchQueue(label: "com.ccfddl.reminder.snapshots", qos: .utility)
    var lastSavedPreferences: Preferences?
    private var notificationTask: Task<Void, Never>?

    let previewOnly: Bool
    init(previewDirectory: URL? = nil) {
        previewOnly = previewDirectory != nil
        let home = FileManager.default.homeDirectoryForCurrentUser
        appSupportDir = previewDirectory ?? home.appendingPathComponent("Library/Application Support/CCFDDLReminder")
        dataFile = appSupportDir.appendingPathComponent("conferences.json")
        preferencesFile = appSupportDir.appendingPathComponent("preferences.json")

        try? FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: preferencesFile.path) {
            if let bytes = try? Data(contentsOf: preferencesFile), let saved = try? Preferences.imported(from: bytes) {
                preferences = saved
            } else {
                preferences = Preferences()
                recoveringPreferences = true
            }
        } else {
            preferences = Preferences()
        }

        hasBackground = !previewOnly && FileManager.default.fileExists(atPath: SharedDataStore.shared.backgroundFile.path)
        issueFeed = IssueSchedule.load(cache: appSupportDir.appendingPathComponent("issues.json"))
        if previewOnly {
            lastSavedPreferences = preferences
            rebuildItems()
            return
        }
        loadCachedDataFromDisk()
        lastSavedPreferences = preferences
        startLocalServices()
        refreshLaunchAtLoginStatus()
        refreshNotificationStatus()
        cleanupLegacyLaunchAgentIfNeeded()
        startNetworkMonitor()
    }

    // MARK: - 缓存读写

    private func loadCachedDataFromDisk() {
        if let root = SharedDataStore.shared.loadData(), !root.items.isEmpty {
            applyFeed(root)
            syncWidgetSnapshotAsync()
            return
        }
        if let url = Bundle.main.url(forResource: "baseline", withExtension: "json"),
           let data = try? Data(contentsOf: url), let snapshot = try? JSONDecoder().decode(DataRoot.self, from: data) {
            catalog = snapshot.catalog ?? []
            preferences.expandAmbiguousNames(in: catalog)
            updateMessage = "正在使用内置会议目录，联网后将获取截止时间。"
        }
        rebuildItems()
        syncWidgetSnapshotAsync()
    }

    private func applyFeed(_ root: DataRoot) {
        remote = root
        catalog = root.catalog.flatMap { $0.isEmpty ? nil : $0 } ?? CCFDDLParser.buildCatalog(from: root.items)
        preferences.expandAmbiguousNames(in: catalog)
        rebuildItems()
        lastFetchedAt = root.fetched_at
        lastFetchedDate = Self.parseISO8601(root.fetched_at)
    }

    func rebuildItems() {
        let subscribed = IssueSchedule.selected(issueFeed, journals: journals, preferences: preferences)
        items = preferences.applyingLocalChanges(to: remote?.items ?? []) + subscribed
    }

    func savePreferences() {
        guard recoveringPreferences || preferences != lastSavedPreferences else { return }
        if preferences.included_conferences != lastSavedPreferences?.included_conferences ||
            preferences.excluded_conferences != lastSavedPreferences?.excluded_conferences {
            preferences.expandAmbiguousNames(in: catalog)
        }
        let previous = lastSavedPreferences
        let subscriptionsChanged = previous?.followed_journals != preferences.followed_journals ||
            previous?.ignored_issues != preferences.ignored_issues || previous?.starred_ids != preferences.starred_ids
        if !previewOnly { backupIfNeeded() }
        // 偏好文件很小，按主线程的修改顺序原子写入，避免快速勾选或退出时旧值覆盖新值。
        do {
            if recoveringPreferences {
                // Keep the original bytes and require a fresh sync comparison after recovery.
                let copy = storage.directory.appendingPathComponent("Unreadable-" + UUID().uuidString + ".json")
                _ = try storage.list()
                if FileManager.default.fileExists(atPath: preferencesFile.path) {
                    try FileManager.default.copyItem(at: preferencesFile, to: copy)
                    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
                }
                if !syncFolder.isEmpty {
                    syncState = FolderState(path: syncFolder)
                    try JSONEncoder().encode(syncState).write(to: syncSettings, options: .atomic)
                }
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(preferences).write(to: preferencesFile, options: .atomic)
            recoveringPreferences = false
            if subscriptionsChanged || preferences.custom_deadlines != lastSavedPreferences?.custom_deadlines ||
                preferences.deadline_overrides != lastSavedPreferences?.deadline_overrides {
                rebuildItems()
            }
            lastSavedPreferences = preferences
            if !syncFolder.isEmpty && !syncBusy && !syncConflict {
                pendingSync?.cancel()
                pendingSync = Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if !Task.isCancelled && !syncConflict { syncNow() }
                }
            }
            if subscriptionsChanged || previous?.widgetPreferences != preferences.widgetPreferences { syncWidgetSnapshotAsync() }
            if !previewOnly && preferences.issue_sync != previous?.issue_sync {
                if preferences.issue_sync { refreshIssues() }
                else { issueRefreshTask?.cancel(); isRefreshingIssues = false }
            }
        } catch {
            if let previous = lastSavedPreferences { preferences = previous }
            NSLog("偏好保存失败：\(error)")
            updateMessage = "偏好保存失败：\(error.localizedDescription)"
        }
        tickNow()
        NotificationCenter.default.post(name: .ccfPreferencesChanged, object: nil)
        if subscriptionsChanged || preferences.affectsReminders(comparedTo: previous) { scheduleDailyNotifications() }
    }

    /// 同步缓存与偏好到 Widget 沙盒目录（仅内容变化时才触发 WidgetKit 重载）
    func syncWidgetSnapshotAsync() {
        guard !previewOnly else { return }
        let feed = remote
        let subscribed = items.filter { $0.isIssue }
        let prefs = preferences.widgetPreferences
        let widgetDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.ccfddl.reminder.widget/Data/Library/Application Support/CCFDDLReminder")

        snapshotQueue.async {
            var changed = false
            do {
                try FileManager.default.createDirectory(at: widgetDir, withIntermediateDirectories: true)
                // Widget 只需要未来节点。保留被本地改期的旧节点，以便在沙盒中应用延期。
                let now = Date().timeIntervalSince1970
                let upcoming = ((feed?.items ?? []) + subscribed).filter {
                    ($0.deadline_ts ?? 0) > now || prefs.deadline_overrides[$0.id] != nil
                }
                let snapshot = DataRoot(fetched_at: nil, source: feed?.source, count: upcoming.count, items: upcoming)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                for (name, data) in [("conferences.json", try encoder.encode(snapshot)),
                                     ("preferences.json", try encoder.encode(prefs))] {
                    let destination = widgetDir.appendingPathComponent(name)
                    if (try? Data(contentsOf: destination)) != data {
                        try data.write(to: destination, options: .atomic)
                        changed = true
                    }
                }
                let photo = SharedDataStore.shared.backgroundFile
                let destination = widgetDir.appendingPathComponent(photo.lastPathComponent)
                if prefs.art_mode == "photo", let image = try? Data(contentsOf: photo) {
                    if (try? Data(contentsOf: destination)) != image {
                        try image.write(to: destination, options: .atomic)
                        changed = true
                    }
                } else if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                    changed = true
                }
                if changed { WidgetCenter.shared.reloadAllTimelines() }
                Task { @MainActor in self.widgetSyncMessage = "" }
            } catch {
                let reason = error.localizedDescription
                Task { @MainActor in self.widgetSyncMessage = "小组件同步失败，请检查文件访问权限。\(reason)" }
                NSLog("小组件缓存同步失败：\(error)")
            }
        }
    }

    // MARK: - 筛选与快捷操作

    func filteredItems(at referenceDate: Date? = nil) -> [ConferenceItem] {
        SharedDataStore.shared.filter(items, with: preferences, now: referenceDate ?? now)
    }

    func upcomingItems(at referenceDate: Date? = nil) -> [ConferenceItem] {
        SharedDataStore.shared.upcoming(items, with: preferences, now: referenceDate ?? now)
    }

    func starredItems(at referenceDate: Date? = nil) -> [ConferenceItem] {
        SharedDataStore.shared.starred(items, with: preferences, now: referenceDate ?? now)
    }

    /// 筛选结果已按时间排序，提醒窗口只决定通知范围。
    func primaryStatusItem(at referenceDate: Date? = nil) -> ConferenceItem? {
        let ref = referenceDate ?? now
        if let first = filteredItems(at: ref).first { return first }
        return preferences.hasSelection ? nil : starredItems(at: ref).first
    }

    func isStarred(_ item: ConferenceItem) -> Bool {
        preferences.starred_ids.contains(item.id)
    }

    func toggleStar(_ item: ConferenceItem) {
        if let idx = preferences.starred_ids.firstIndex(of: item.id) {
            preferences.starred_ids.remove(at: idx)
        } else {
            preferences.starred_ids.append(item.id)
        }
        savePreferences()
    }

    func hideItem(_ item: ConferenceItem) {
        if item.isIssue {
            if !preferences.ignored_issues.contains(item.id) {
                preferences.ignored_issues.append(item.id)
                savePreferences()
            }
            return
        }
        if !preferences.hidden_ids.contains(item.id) {
            preferences.hidden_ids.append(item.id)
            savePreferences()
        }
    }

    func restoreAllHiddenItems() {
        guard !preferences.hidden_ids.isEmpty else { return }
        preferences.hidden_ids.removeAll()
        savePreferences()
    }

    // MARK: - 会议库可视化勾选辅助

    func isConferenceInList(_ baseName: String, excludeMode: Bool) -> Bool {
        let list = excludeMode ? preferences.excluded_conferences : preferences.included_conferences
        return list.contains { $0.caseInsensitiveCompare(baseName) == .orderedSame }
    }

    func toggleConferenceInList(_ baseName: String, excludeMode: Bool) {
        if excludeMode {
            if let idx = preferences.excluded_conferences.firstIndex(where: { $0.caseInsensitiveCompare(baseName) == .orderedSame }) {
                preferences.excluded_conferences.remove(at: idx)
            } else {
                preferences.excluded_conferences.append(baseName)
            }
        } else {
            if let idx = preferences.included_conferences.firstIndex(where: { $0.caseInsensitiveCompare(baseName) == .orderedSame }) {
                preferences.included_conferences.remove(at: idx)
            } else {
                preferences.included_conferences.append(baseName)
            }
        }
        savePreferences()
    }

    func addConferencesToList(_ baseNames: [String], excludeMode: Bool) {
        var list = excludeMode ? preferences.excluded_conferences : preferences.included_conferences
        var changed = false
        for name in baseNames {
            if !list.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                list.append(name)
                changed = true
            }
        }
        guard changed else { return }
        if excludeMode {
            preferences.excluded_conferences = list
        } else {
            preferences.included_conferences = list
        }
        savePreferences()
    }

    func clearConferenceList(excludeMode: Bool) {
        if excludeMode {
            guard !preferences.excluded_conferences.isEmpty else { return }
            preferences.excluded_conferences.removeAll()
        } else {
            guard !preferences.included_conferences.isEmpty else { return }
            preferences.included_conferences.removeAll()
        }
        savePreferences()
    }

    func timeline(for item: ConferenceItem) -> [ConferenceItem] {
        SharedDataStore.timeline(for: item, in: items)
    }

    func toggleJournal(_ journal: Journal) {
        if preferences.followed_journals.contains(journal.id) {
            preferences.followed_journals.removeAll { $0 == journal.id }
        } else {
            preferences.followed_journals.append(journal.id)
        }
        savePreferences()
    }

    func saveJournal(_ journal: Journal) {
        guard journal.validPersonalEntry else { return }
        if let index = preferences.custom_journals.firstIndex(where: { $0.id == journal.id }) {
            preferences.custom_journals[index] = journal
        } else {
            preferences.custom_journals.append(journal)
        }
        savePreferences()
    }

    // 移除个人期刊只影响目录与关注，已创建的特刊有独立标题、备注和时间。
    func deleteJournal(id: String) {
        guard preferences.custom_journals.contains(where: { $0.id == id }) else { return }
        preferences.custom_journals.removeAll { $0.id == id }
        preferences.journal_profiles.removeValue(forKey: id)
        preferences.followed_journals.removeAll { $0 == id }
        savePreferences()
    }

    func saveCustomDeadline(id: String?, title: String, date: Date, note: String, journalID: String? = nil) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, Preferences.validTime(floor(date.timeIntervalSince1970)) else { return }
        let existing = preferences.custom_deadlines.first { $0.id == id }
        let journal = journalID ?? existing?.journal_id
        guard journal.map(Journal.validID) ?? true else { return }
        let entry = CustomDeadline(id: id ?? "custom:" + UUID().uuidString, title: title,
                                   deadline_ts: floor(date.timeIntervalSince1970),
                                   note: note.trimmingCharacters(in: .whitespacesAndNewlines), journal_id: journal)
        if let index = preferences.custom_deadlines.firstIndex(where: { $0.id == entry.id }) {
            preferences.custom_deadlines[index] = entry
        } else {
            preferences.custom_deadlines.append(entry)
        }
        savePreferences()
    }

    func deleteCustomDeadline(id: String) {
        guard preferences.custom_deadlines.contains(where: { $0.id == id }) else { return }
        preferences.custom_deadlines.removeAll { $0.id == id }
        preferences.starred_ids.removeAll { $0 == id }
        preferences.hidden_ids.removeAll { $0 == id }
        savePreferences()
    }

    func setOverride(for item: ConferenceItem, date: Date?, note: String) {
        guard !item.isCustom, !item.isIssue, date.map({ Preferences.validTime(floor($0.timeIntervalSince1970)) }) ?? true else { return }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if date == nil && text.isEmpty {
            preferences.deadline_overrides.removeValue(forKey: item.id)
        } else {
            preferences.deadline_overrides[item.id] = DeadlineOverride(
                deadline_ts: date.map { floor($0.timeIntervalSince1970) }, note: text.isEmpty ? nil : text)
        }
        savePreferences()
    }

    private func saveFile(_ data: Data, name: String, type: UTType) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            updateMessage = "已导出 \(url.lastPathComponent)"
        } catch { NSAlert(error: error).runModal() }
    }

    func exportCalendar(_ events: [ConferenceItem]) {
        guard let calendar = ConferenceItem.calendarICS(for: events) else { return }
        saveFile(Data(calendar.utf8), name: "CCF-Calendar.ics", type: UTType(filenameExtension: "ics") ?? .data)
    }

    func exportCalendar(starredOnly: Bool) {
        let events = starredOnly ? starredItems(at: Date()) : filteredItems(at: Date())
        guard let calendar = ConferenceItem.calendarICS(for: events) else {
            updateMessage = "当前没有可导出的未来截止"
            return
        }
        saveFile(Data(calendar.utf8), name: starredOnly ? "CCF-Starred.ics" : "CCF-Deadlines.ics",
                 type: UTType(filenameExtension: "ics") ?? .data)
    }

    func exportPreferences() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            saveFile(try encoder.encode(preferences), name: "preferences.json", type: .json)
        } catch { NSAlert(error: error).runModal() }
    }

    func importPreferences() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            var candidate = try Preferences.imported(from: data)
            candidate.expandAmbiguousNames(in: catalog)
            if candidate.art_mode == "photo" && !hasBackground { candidate.art_mode = "scenery" }
            let warning = NSAlert()
            warning.messageText = "用文件中的偏好替换当前设置？"
            warning.informativeText = "文件中的外观、关注名单、收藏和提醒将替换现有设置。包含 \(candidate.custom_journals.count) 本个人期刊、\(candidate.custom_deadlines.count) 项个人截止和 \(candidate.deadline_overrides.count) 项改期或备注。"
            warning.addButton(withTitle: "导入")
            warning.addButton(withTitle: "取消")
            guard warning.runModal() == .alertFirstButtonReturn else { return }
            try backupBeforeReplacement()
            preferences = candidate
            savePreferences()
            if preferences == lastSavedPreferences { updateMessage = "已导入偏好设置" }
        } catch { NSAlert(error: error).runModal() }
    }

    func exportToCalendar(_ item: ConferenceItem) {
        guard let ics = item.calendarICS() else { return }
        let safeName = item.conference
            .replacingOccurrences(of: #"[^A-Za-z0-9_-]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let filename = "\(safeName.isEmpty ? "conference" : String(safeName.prefix(128)))-deadline.ics"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try ics.write(to: tempURL, atomically: true, encoding: .utf8)
            if !NSWorkspace.shared.open(tempURL) {
                saveFile(Data(ics.utf8), name: filename, type: UTType(filenameExtension: "ics") ?? .data)
            }
        } catch {
            NSLog("导出日历事件失败：\(error)")
        }
    }

    @discardableResult
    func copyDeadlineSummary(_ item: ConferenceItem) -> Bool {
        var parts = ["\(item.displayConference) · \(item.displayType)"]
        if let ccf = item.ccf.ccf { parts[0] = "[CCF-\(ccf)] " + parts[0] }
        if let note = item.note, !note.isEmpty { parts.append("备注：\(note)") }
        if let day = item.issue_day { parts.append("截稿日 \(day)，具体时刻以官网为准") }
        else if let dl = item.deadlineDate {
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd HH:mm (zzz)"
            parts.append("截止时间：\(fmt.string(from: dl))（剩余 \(item.remaining(now: now))）")
        }
        if let raw = item.originalDeadlineText { parts.append("原始截止时间：\(raw)") }
        if let url = item.preferredURL { parts.append(url.absoluteString) }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(parts.joined(separator: "\n"), forType: .string)
    }

    // MARK: - 原生异步 RSS 抓取

    var isDataStale: Bool {
        guard let last = lastFetchedDate else { return true }
        return Date().timeIntervalSince(last) >= staleInterval
    }

    func refreshIfStale() {
        refreshIssuesIfStale()
        // 旧缓存未记录原始时区和历史节点，升级后主动补齐一次。
        guard isDataStale || remote?.items.first?.raw_deadline == nil || catalog.count < 200 || lastUpdateFailed else { return }
        runUpdateNow(userInitiated: false)
    }

    func runUpdateNow(userInitiated: Bool = true) {
        guard !isUpdating else { return }
        isUpdating = true
        if userInitiated {
            if preferences.issue_sync { refreshIssues() }
            updateMessage = "正在从 ccfddl.com 获取最新会议数据…"
        }

        let appVersion = SoftwareUpdateStatus.shared.currentVersion
        let dataURL = dataFile
        let previous = remote

        Task.detached(priority: userInitiated ? .userInitiated : .utility) {
            do {
                let root = try await FeedClient.refresh(previous: previous, version: appVersion, attempts: userInitiated ? 1 : 2)
                try JSONEncoder().encode(root).write(to: dataURL, options: .atomic)
                let count = CCFDDLParser.filterFuture(root.items, maxDays: nil).count
                await MainActor.run {
                    self.applyFeed(root)
                    self.isUpdating = false
                    self.lastUpdateFailed = false
                    let prefix = root.source == FeedClient.mirror.absoluteString ? "已通过 GitHub 备用源更新" : "已更新"
                    self.updateMessage = "\(prefix) \(count) 条未来截止 · 会议库 \(self.catalog.count) 个"
                    self.now = Date()
                    self.updateCalendarFeed()
                    self.syncWidgetSnapshotAsync()
                    self.scheduleDailyNotifications()
                    NotificationCenter.default.post(name: .ccfDataChanged, object: nil)
                }
            } catch {
                await MainActor.run {
                    self.isUpdating = false
                    self.lastUpdateFailed = true
                    let fallback = self.remote == nil ? "使用内置会议目录" : "保留本地缓存"
                    self.updateMessage = "更新失败（\(fallback)）：\(error.localizedDescription)"
                    self.scheduleDailyNotifications()
                    NotificationCenter.default.post(name: .ccfDataChanged, object: nil)
                }
            }
        }
    }

    // MARK: - 网络恢复监听

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if path.status == .satisfied {
                    if self.wasNetworkUnavailable || self.lastUpdateFailed || self.items.isEmpty {
                        self.wasNetworkUnavailable = false
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        self.refreshIfStale()
                    }
                } else {
                    self.wasNetworkUnavailable = true
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.ccfddl.reminder.network", qos: .utility))
        pathMonitor = monitor
    }

    // MARK: - 原生 UNUserNotificationCenter 通知调度

    var canUseUserNotifications: Bool {
        !previewOnly && Bundle.main.bundleURL.pathExtension == "app"
    }

    func requestNotificationPermissionIfNeeded() {
        guard canUseUserNotifications else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            self.refreshNotificationStatus()
            self.scheduleDailyNotifications()
        }
    }

    func refreshNotificationStatus() {
        guard canUseUserNotifications else { return }
        Task { @MainActor in
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            self.notificationStatus = settings.authorizationStatus
        }
    }

    /// 预排未来 7 天的每日截止提醒（即使应用关闭或离线也能准时弹出原生通知）
    func scheduleDailyNotifications() {
        guard canUseUserNotifications else { return }
        let prefs = preferences
        let allItems = items

        notificationTask?.cancel()
        notificationTask = Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let requests = await center.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            let oldIds = requests
                .map(\.identifier)
                .filter { $0.hasPrefix("ccfddl-daily-") || $0.hasPrefix("ccfddl-star-") }
            if !oldIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: oldIds)
            }

            // 为每日摘要预留 7 个名额，优先排期最近的节点。系统按绝对时间触发。
            let alerts = SharedDataStore.starredAlerts(allItems, prefs: prefs, now: Date())
            var reserved: [(item: ConferenceItem, hours: Int, date: Date)] = []
            for alert in alerts.prefix(56) {
                guard !Task.isCancelled else { return }
                let content = UNMutableNotificationContent()
                content.title = "收藏提醒 · 距截止 \(alert.hours) 小时"
                if alert.item.isIssue {
                    content.title = alert.hours == 0 ? "收藏特刊 · 今日截稿" : "收藏特刊 · 距截稿日 \(alert.hours / 24) 天"
                }
                content.subtitle = "\(alert.item.displayConference) · \(alert.item.displayType)"
                guard let dl = alert.item.deadlineDate else { continue }
                content.body = "本地截止 \(dl.formatted(date: .abbreviated, time: .shortened))"
                if let day = alert.item.issue_day { content.body = "截稿日 \(day)，具体时刻请核对征稿原文。" }
                if let raw = alert.item.originalDeadlineText { content.body += " · 原 \(raw)" }
                if let url = alert.item.preferredURL { content.userInfo = ["url": url.absoluteString] }
                content.sound = .default
                var utc = Calendar(identifier: .gregorian)
                utc.timeZone = TimeZone(secondsFromGMT: 0)!
                let parts = utc.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: alert.date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                let identifier = "ccfddl-star-\(alert.hours)-\(alert.item.id)"
                do {
                    try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
                    reserved.append(alert)
                } catch {
                    NSLog("收藏提醒排期失败：\(error)")
                }
            }

            guard prefs.notify_daily else { return }

            let calendar = Calendar.current
            let currentNow = Date()
            let idFormatter = DateFormatter()
            idFormatter.locale = Locale(identifier: "en_US_POSIX")
            idFormatter.dateFormat = "yyyyMMdd"

            for dayOffset in 0..<7 {
                guard !Task.isCancelled else { return }
                guard let targetDay = calendar.date(byAdding: .day, value: dayOffset, to: currentNow) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: targetDay)
                components.hour = prefs.notify_hour
                components.minute = prefs.notify_minute
                components.second = 0

                guard let fireDate = calendar.date(from: components), fireDate > currentNow else { continue }

                let dueItems = SharedDataStore.dailyItems(
                    SharedDataStore.shared.upcoming(allItems, with: prefs, now: fireDate),
                    at: fireDate, reserved: reserved)
                guard !dueItems.isEmpty else { continue }

                let content = UNMutableNotificationContent()
                content.title = "CCF 截止提醒（\(dueItems.count) 项临近）"
                content.sound = .default

                let first = dueItems[0]
                let levelTag = first.ccf.ccf.map { "[CCF-\($0)] " } ?? ""
                content.subtitle = "\(levelTag)\(first.displayConference) · \(first.displayType) · 剩余 \(first.remaining(now: fireDate))"

                if dueItems.count == 1 {
                    var details: [String] = []
                    if let note = first.note, !note.isEmpty { details.append(note) }
                    if let day = first.issue_day { details.append("截稿日 \(day)，请核对征稿原文") }
                    else if let dl = first.deadlineDate {
                        let df = DateFormatter()
                        df.dateFormat = "MM-dd HH:mm"
                        details.append("本地截止：\(df.string(from: dl))")
                    }
                    content.body = details.isEmpty ? (first.full_name ?? "点击查看会议官网") : details.joined(separator: " · ")
                } else {
                    let previewLines = dueItems.dropFirst().prefix(3).map { item in
                        let tag = item.ccf.ccf.map { "[\($0)] " } ?? ""
                        return "\(tag)\(item.displayConference)（\(item.displayType)）· \(item.remaining(now: fireDate))"
                    }
                    var lines = previewLines
                    if dueItems.count > 4 {
                        lines.append("以及其余 \(dueItems.count - 4) 项即将截止")
                    }
                    content.body = lines.joined(separator: "\n")
                }

                if let url = first.preferredURL {
                    content.userInfo = ["url": url.absoluteString]
                }

                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                let req = UNNotificationRequest(
                    identifier: "ccfddl-daily-\(idFormatter.string(from: fireDate))",
                    content: content,
                    trigger: trigger
                )
                do {
                    try await center.add(req)
                } catch {
                    NSLog("调度本地通知失败：\(error)")
                }
            }
        }
    }

    /// 发送一条立即触发的测试通知，验证系统权限与点击跳转
    func sendTestNotification() {
        guard canUseUserNotifications else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            self.refreshNotificationStatus()
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "CCF 截止提醒 · 测试通知"
            if let next = self.primaryStatusItem() {
                let level = next.ccf.ccf.map { "[CCF-\($0)] " } ?? ""
                content.subtitle = "\(level)\(next.displayConference) · \(next.displayType)"
                content.body = "剩余 \(next.remaining(now: self.now))。"
                if let url = next.preferredURL {
                    content.body += "点击通知打开官网。"
                    content.userInfo = ["url": url.absoluteString]
                }
            } else {
                content.body = "通知工作正常！后续将在每天 \(String(format: "%02d:%02d", self.preferences.notify_hour, self.preferences.notify_minute)) 提醒临近截稿。"
            }
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            let req = UNNotificationRequest(identifier: "ccfddl-test-\(UUID().uuidString)", content: content, trigger: trigger)
            try? await center.add(req)
        }
    }

    func openSystemNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - 登录时自动启动（SMAppService）

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            launchAtLoginEnabled = true
            launchAtLoginMessage = "已开启登录时自动启动"
        case .requiresApproval:
            launchAtLoginEnabled = true
            launchAtLoginMessage = "请在“系统设置 → 通用 → 登录项”中允许启用"
        case .notRegistered, .notFound:
            launchAtLoginEnabled = false
            launchAtLoginMessage = ""
        @unknown default:
            launchAtLoginEnabled = false
            launchAtLoginMessage = ""
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
        } catch {
            refreshLaunchAtLoginStatus()
            launchAtLoginMessage = "设置失败：\(error.localizedDescription)"
        }
    }

    func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - 清理旧版 Python launchd 任务（平滑从 v1.3 迁移）

    private func cleanupLegacyLaunchAgentIfNeeded() {
        let plistURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.ccfddl.reminder.plist")
        guard FileManager.default.fileExists(atPath: plistURL.path) else { return }

        Task.detached(priority: .utility) {
            let uid = getuid()
            let bootout = Process()
            bootout.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            bootout.arguments = ["bootout", "gui/\(uid)", plistURL.path]
            try? bootout.run()
            bootout.waitUntilExit()

            if bootout.terminationStatus != 0 {
                let unload = Process()
                unload.executableURL = URL(fileURLWithPath: "/bin/launchctl")
                unload.arguments = ["unload", plistURL.path]
                try? unload.run()
                unload.waitUntilExit()
            }
            try? FileManager.default.removeItem(at: plistURL)
            NSLog("已平滑移除旧版 Python 定时任务 com.ccfddl.reminder.plist")
        }
    }

    // MARK: - 工具方法

    func tickNow() {
        let changedZone = localZone != TimeZone.current.identifier
        if changedZone {
            localZone = TimeZone.current.identifier
            rebuildItems()
            syncWidgetSnapshotAsync()
            scheduleDailyNotifications()
        }
        now = Date()
        updateCalendarFeed()
    }

    static func parseISO8601(_ raw: String?) -> Date? {
        guard let raw = raw, !raw.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: raw)
    }
}

extension Notification.Name {
    static let ccfPreferencesChanged = Notification.Name("CCFPreferencesChanged")
    static let ccfDataChanged = Notification.Name("CCFDataChanged")
    static let ccfCheckSoftwareUpdate = Notification.Name("CCFCheckSoftwareUpdate")
    static let ccfOpenSettings = Notification.Name("CCFOpenSettings")
    static let ccfShowFilters = Notification.Name("CCFShowFilters")
    static let ccfOpenCatalog = Notification.Name("CCFOpenCatalog")
    static let ccfOpenJournals = Notification.Name("CCFOpenJournals")
    static let ccfOpenIssues = Notification.Name("CCFOpenIssues")
    static let ccfOpenCalendar = Notification.Name("CCFOpenCalendar")
    static let ccfClosePopover = Notification.Name("CCFClosePopover")
}
