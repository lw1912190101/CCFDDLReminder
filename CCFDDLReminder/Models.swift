import AppKit
import Combine
import Foundation
import Network
import ServiceManagement
@preconcurrency import UserNotifications
import WidgetKit

/// 主 App 原生数据与调度层：纯 Swift 抓取 RSS、本地缓存、Widget 同步、原生通知与开机自启
@MainActor
final class DataStore: ObservableObject {
    static let shared = DataStore()

    @Published var preferences: Preferences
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
    private var isSavingPreferences = false

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        appSupportDir = home.appendingPathComponent("Library/Application Support/CCFDDLReminder")
        dataFile = appSupportDir.appendingPathComponent("conferences.json")
        preferencesFile = appSupportDir.appendingPathComponent("preferences.json")

        try? FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        preferences = Self.loadPreferences(from: preferencesFile)

        loadCachedDataFromDisk()
        refreshLaunchAtLoginStatus()
        refreshNotificationStatus()
        cleanupLegacyLaunchAgentIfNeeded()
        startNetworkMonitor()
    }

    // MARK: - 缓存读写

    private func loadCachedDataFromDisk() {
        guard let data = try? Data(contentsOf: dataFile),
              let root = try? JSONDecoder().decode(DataRoot.self, from: data) else {
            return
        }
        items = root.items
        if let savedCatalog = root.catalog, !savedCatalog.isEmpty {
            catalog = savedCatalog
        } else {
            catalog = CCFDDLParser.buildCatalog(from: root.items)
        }
        lastFetchedAt = root.fetched_at
        lastFetchedDate = Self.parseISO8601(root.fetched_at)
        syncWidgetSnapshotAsync()
    }

    private static func loadPreferences(from url: URL) -> Preferences {
        if let data = try? Data(contentsOf: url),
           let prefs = SharedDataStore.decodePreferences(data) {
            return prefs
        }
        return Preferences()
    }

    func savePreferences() {
        guard !isSavingPreferences else { return }
        isSavingPreferences = true
        defer { isSavingPreferences = false }

        let snapshot = preferences
        let prefURL = preferencesFile
        let dirURL = appSupportDir

        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: prefURL, options: .atomic)
            }
            await MainActor.run {
                self.syncWidgetSnapshotAsync()
                self.scheduleDailyNotifications()
                NotificationCenter.default.post(name: .ccfPreferencesChanged, object: nil)
            }
        }
    }

    /// 同步缓存与偏好到 Widget 沙盒目录（仅内容变化时才触发 WidgetKit 重载）
    private func syncWidgetSnapshotAsync() {
        let dataURL = dataFile
        let prefURL = preferencesFile
        let widgetDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.ccfddl.reminder.widget/Data/Library/Application Support/CCFDDLReminder")

        Task.detached(priority: .utility) {
            var changed = false
            do {
                try FileManager.default.createDirectory(at: widgetDir, withIntermediateDirectories: true)
                for file in [dataURL, prefURL] {
                    guard let data = try? Data(contentsOf: file) else { continue }
                    let destination = widgetDir.appendingPathComponent(file.lastPathComponent)
                    if (try? Data(contentsOf: destination)) != data {
                        try data.write(to: destination, options: .atomic)
                        changed = true
                    }
                }
                if changed {
                    WidgetCenter.shared.reloadTimelines(ofKind: "CCFDDLWidget")
                }
            } catch {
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

    /// 顶部菜单栏展示的最紧迫会议（优先临近窗口内，其次最近符合筛选的未来会议，最后收藏）
    func primaryStatusItem(at referenceDate: Date? = nil) -> ConferenceItem? {
        let ref = referenceDate ?? now
        if let firstUpcoming = upcomingItems(at: ref).first {
            return firstUpcoming
        }
        if let firstFiltered = filteredItems(at: ref).first {
            return firstFiltered
        }
        return starredItems(at: ref).first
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

    /// 查找某个基础会议名对应的最近一条未来截止日期（用于会议库展示）
    func nextDeadline(forBaseName baseName: String) -> ConferenceItem? {
        let key = baseName.lowercased()
        let nowTs = now.timeIntervalSince1970
        let matches = items.filter {
            ($0.deadline_ts ?? 0) > nowTs && $0.baseConferenceName.lowercased() == key
        }
        // 优先展示论文投稿 / 摘要提交，再兜底其他类型
        if let paper = matches.first(where: { $0.type == "Paper Submission" || $0.type == "Abstract Deadline" }) {
            return paper
        }
        return matches.first
    }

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

    func exportToCalendar(_ item: ConferenceItem) {
        guard let ics = item.calendarICS() else { return }
        let safeName = item.conference
            .replacingOccurrences(of: #"[^A-Za-z0-9_-]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let filename = "\(safeName.isEmpty ? "conference" : safeName)-deadline.ics"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try ics.write(to: tempURL, atomically: true, encoding: .utf8)
            NSWorkspace.shared.open(tempURL)
        } catch {
            NSLog("导出日历事件失败：\(error)")
        }
    }

    func copyDeadlineSummary(_ item: ConferenceItem) {
        var parts = ["\(item.conference) · \(item.displayType)"]
        if let ccf = item.ccf.ccf { parts[0] = "[CCF-\(ccf)] " + parts[0] }
        if let note = item.note, !note.isEmpty { parts.append("备注：\(note)") }
        if let dl = item.deadlineDate {
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd HH:mm (zzz)"
            parts.append("截止时间：\(fmt.string(from: dl))（剩余 \(item.remaining(now: now))）")
        }
        if let url = item.preferredURL { parts.append(url.absoluteString) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(parts.joined(separator: "\n"), forType: .string)
    }

    // MARK: - 原生异步 RSS 抓取

    var isDataStale: Bool {
        guard let last = lastFetchedDate else { return true }
        return Date().timeIntervalSince(last) >= staleInterval
    }

    func refreshIfStale() {
        // 如果本地旧缓存缺少完整 385 会议目录（< 200），自动静默拉取补全
        guard isDataStale || items.isEmpty || catalog.count < 200 || lastUpdateFailed else { return }
        runUpdateNow(userInitiated: false)
    }

    func runUpdateNow(userInitiated: Bool = true) {
        guard !isUpdating else { return }
        isUpdating = true
        if userInitiated {
            updateMessage = "正在从 ccfddl.com 获取最新会议数据…"
        }

        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.1.0"
        let dataURL = dataFile
        let dirURL = appSupportDir

        Task.detached(priority: userInitiated ? .userInitiated : .utility) {
            do {
                let xmlData = try await Self.fetchRSSWithRetry(appVersion: appVersion, maxAttempts: userInitiated ? 2 : 3)
                let allItems = try CCFDDLParser.parseRSS(xmlData)
                let futureItems = CCFDDLParser.filterFuture(allItems, maxDays: 365)
                let catalogEntries = CCFDDLParser.buildCatalog(from: allItems)

                let fetchedNow = Date()
                let iso = ISO8601DateFormatter()
                iso.formatOptions = [.withInternetDateTime]
                let fetchedString = iso.string(from: fetchedNow)

                let root = DataRoot(
                    fetched_at: fetchedString,
                    source: CCFDDLParser.rssURL.absoluteString,
                    count: futureItems.count,
                    items: futureItems,
                    catalog: catalogEntries
                )

                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted]
                let encoded = try encoder.encode(root)
                try encoded.write(to: dataURL, options: .atomic)

                await MainActor.run {
                    self.items = futureItems
                    self.catalog = catalogEntries
                    self.lastFetchedAt = fetchedString
                    self.lastFetchedDate = fetchedNow
                    self.isUpdating = false
                    self.lastUpdateFailed = false
                    self.updateMessage = "已更新 \(futureItems.count) 条未来截止 · 会议库 \(catalogEntries.count) 个"
                    self.now = Date()
                    self.syncWidgetSnapshotAsync()
                    self.scheduleDailyNotifications()
                    NotificationCenter.default.post(name: .ccfDataChanged, object: nil)
                }
            } catch {
                await MainActor.run {
                    self.isUpdating = false
                    self.lastUpdateFailed = true
                    self.updateMessage = "更新失败（保留本地缓存）：\(error.localizedDescription)"
                    NotificationCenter.default.post(name: .ccfDataChanged, object: nil)
                }
            }
        }
    }

    private static func fetchRSSWithRetry(appVersion: String, maxAttempts: Int) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 45
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: CCFDDLParser.rssURL)
        request.setValue("CCFDDLReminder/\(appVersion) (+macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/xml, text/xml, */*", forHTTPHeaderField: "Accept")

        var lastError: Error = URLError(.cannotLoadFromNetwork)
        for attempt in 1...max(1, maxAttempts) {
            do {
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw NSError(
                        domain: "CCFDDLReminder.Network",
                        code: http.statusCode,
                        userInfo: [NSLocalizedDescriptionKey: "服务器返回状态码 \(http.statusCode)"]
                    )
                }
                guard !data.isEmpty else {
                    throw CCFDDLParser.ParserError.emptyFeed
                }
                return data
            } catch {
                lastError = error
                if attempt < maxAttempts {
                    try? await Task.sleep(nanoseconds: UInt64(attempt) * 2_000_000_000)
                }
            }
        }
        throw lastError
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

    private var canUseUserNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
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

        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let requests = await center.pendingNotificationRequests()
            let oldIds = requests
                .map(\.identifier)
                .filter { $0.hasPrefix("ccfddl-daily-") }
            if !oldIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: oldIds)
            }

            guard prefs.notify_daily else { return }

            let calendar = Calendar.current
            let currentNow = Date()
            let idFormatter = DateFormatter()
            idFormatter.locale = Locale(identifier: "en_US_POSIX")
            idFormatter.dateFormat = "yyyyMMdd"

            for dayOffset in 0..<7 {
                guard let targetDay = calendar.date(byAdding: .day, value: dayOffset, to: currentNow) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: targetDay)
                components.hour = prefs.notify_hour
                components.minute = prefs.notify_minute
                components.second = 0

                guard let fireDate = calendar.date(from: components), fireDate > currentNow else { continue }

                let dueItems = SharedDataStore.shared.upcoming(allItems, with: prefs, now: fireDate)
                guard !dueItems.isEmpty else { continue }

                let content = UNMutableNotificationContent()
                content.title = "CCF 会议截止提醒（\(dueItems.count) 项临近）"
                content.sound = .default

                let first = dueItems[0]
                let levelTag = first.ccf.ccf.map { "[CCF-\($0)] " } ?? ""
                content.subtitle = "\(levelTag)\(first.conference) · \(first.displayType) · 剩余 \(first.remaining(now: fireDate))"

                if dueItems.count == 1 {
                    var details: [String] = []
                    if let note = first.note, !note.isEmpty { details.append(note) }
                    if let dl = first.deadlineDate {
                        let df = DateFormatter()
                        df.dateFormat = "MM-dd HH:mm"
                        details.append("本地截止：\(df.string(from: dl))")
                    }
                    content.body = details.isEmpty ? (first.full_name ?? "点击查看会议官网") : details.joined(separator: " · ")
                } else {
                    let previewLines = dueItems.dropFirst().prefix(3).map { item in
                        let tag = item.ccf.ccf.map { "[\($0)] " } ?? ""
                        return "\(tag)\(item.conference)（\(item.displayType)）· \(item.remaining(now: fireDate))"
                    }
                    var lines = previewLines
                    if dueItems.count > 4 {
                        lines.append("以及其余 \(dueItems.count - 4) 项即将截止的会议")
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
            content.title = "CCF 会议截止提醒 · 测试通知"
            if let next = self.primaryStatusItem() {
                let level = next.ccf.ccf.map { "[CCF-\($0)] " } ?? ""
                content.subtitle = "\(level)\(next.conference) · \(next.displayType)"
                content.body = "剩余 \(next.remaining(now: self.now))，点击通知可直接打开会议官网。"
                if let url = next.preferredURL {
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
        now = Date()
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
    static let ccfOpenCatalog = Notification.Name("CCFOpenCatalog")
    static let ccfClosePopover = Notification.Name("CCFClosePopover")
}
