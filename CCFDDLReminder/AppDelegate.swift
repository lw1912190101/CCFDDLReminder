import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var settingsWindow: NSWindow?
    private var minuteTimer: Timer?
    private var backgroundFetchTimer: Timer?
    private var softwareUpdateTimer: Timer?
    private var outsideClickMonitor: Any?
    private var openOnLaunch = false

    private let store = DataStore.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 菜单栏常驻应用（无 Dock 图标）
        NSApp.setActivationPolicy(.accessory)

        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().delegate = self
            store.requestNotificationPermissionIfNeeded()
        }

        applyTheme()
        setupPopover()
        setupStatusItem()
        updateStatusBarButton()

        if openOnLaunch, let button = statusItem.button { togglePopover(button) }
        if CommandLine.arguments.contains("--show-settings") {
            openSettings()
        }

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(manuallyCheckSoftwareUpdates), name: .ccfCheckSoftwareUpdate, object: nil)
        nc.addObserver(self, selector: #selector(handleStateChanged), name: .ccfPreferencesChanged, object: nil)
        nc.addObserver(self, selector: #selector(handleStateChanged), name: .ccfDataChanged, object: nil)
        nc.addObserver(self, selector: #selector(openSettings), name: .ccfOpenSettings, object: nil)
        nc.addObserver(self, selector: #selector(closePopover), name: .ccfClosePopover, object: nil)

        // 监听系统唤醒：唤醒 3 秒后若缓存已过期则自动刷新
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )

        // 启动时若无数据或已过期，立即静默刷新；同时确保原生通知已排期
        store.scheduleDailyNotifications()
        store.refreshIfStale()

        // 8 秒后检查一次软件更新，之后每 6 小时静默检查（实际受 24h 节流）
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            self?.checkForSoftwareUpdates(manual: false)
        }
        softwareUpdateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkForSoftwareUpdates(manual: false)
            }
        }

        // 本机服务仅在启用后检查；网络同步与日历输出均按需更新。
        minuteTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.store.tickNow()
                self?.store.maintainServices()
                self?.updateStatusBarButton()
            }
        }

        // 每 6 小时自动后台刷新一次最新会议数据
        backgroundFetchTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.store.refreshIfStale()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeOutsideClickMonitor()
    }

    // MARK: - StatusItem & Popover

    private func setupPopover() {
        let contentView = MenuBarPopoverView(
            store: store,
            onOpenSettings: { [weak self] in self?.openSettings() },
            onOpenCatalog: { [weak self] in self?.openCatalog() },
            onOpenJournals: { [weak self] in self?.openJournals() },
            onOpenIssues: { [weak self] in self?.openIssues() },
            onOpenCalendar: { [weak self] in self?.openCalendar() },
            onClosePopover: { [weak self] in self?.closePopover() },
            onQuit: { NSApp.terminate(nil) }
        )
        let hosting = NSHostingController(rootView: contentView)
        let pop = NSPopover()
        pop.contentSize = NSSize(width: 430, height: 580)
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.contentViewController = hosting
        popover = pop
    }

    private func applyTheme() {
        switch store.preferences.theme {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme?.lowercased() == "ccfddl" && $0.host == "open" }) else { return }
        // 冷启动时系统可能在 applicationDidFinishLaunching 之前交付链接。
        if let button = statusItem?.button {
            if !popover.isShown { togglePopover(button) }
        } else {
            openOnLaunch = true
        }
    }

    private static func summitTemplate() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            NSColor.black.set()
            NSBezierPath(ovalIn: NSRect(x: 2.5, y: 11.5, width: 4.2, height: 4.2)).fill()
            let path = NSBezierPath()
            path.lineWidth = 1.55
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: NSPoint(x: 1.5, y: 3.2))
            path.line(to: NSPoint(x: 6.9, y: 9))
            path.line(to: NSPoint(x: 10.5, y: 5.5))
            path.move(to: NSPoint(x: 8.6, y: 7.4))
            path.line(to: NSPoint(x: 12.4, y: 13.6))
            path.line(to: NSPoint(x: 18.6, y: 3.2))
            path.line(to: NSPoint(x: 1.5, y: 3.2))
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "CCF 会议截止提醒"
        return image
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = Self.summitTemplate()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    private func updateStatusBarButton() {
        guard let button = statusItem?.button else { return }
        let now = store.now
        let primary = store.primaryStatusItem(at: now)

        switch store.preferences.menuBarMode {
        case .iconOnly:
            button.title = ""
        case .countdownOnly:
            if let item = primary {
                button.title = " " + item.compactRemaining(now: now)
            } else {
                button.title = ""
            }
        case .nameAndCountdown:
            if let item = primary {
                button.title = " \(item.shortConferenceName) \(item.compactRemaining(now: now))"
            } else {
                button.title = ""
            }
        }

        // 悬停提示展示前 3 条即将截止的会议
        let topItems = store.filteredItems(at: now).prefix(3)
        if topItems.isEmpty {
            button.toolTip = "CCF 会议截止提醒\n左键打开面板 · 右键快捷菜单"
        } else {
            let lines = topItems.map { item -> String in
                let tag = item.ccf.ccf.map { "[\($0)] " } ?? ""
                return "\(tag)\(item.displayConference) (\(item.displayType)) · 剩余 \(item.remaining(now: now))"
            }
            button.toolTip = lines.joined(separator: "\n")
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            closePopover()
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: NSView) {
        if popover.isShown {
            closePopover()
        } else {
            store.tickNow()
            updateStatusBarButton()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            installOutsideClickMonitor()
        }
    }

    @objc private func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
        removeOutsideClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let updateItem = NSMenuItem(
            title: store.isUpdating ? "正在更新会议数据…" : "立即更新数据",
            action: #selector(updateNow),
            keyEquivalent: "r"
        )
        updateItem.target = self
        updateItem.isEnabled = !store.isUpdating
        menu.addItem(updateItem)

        let softwareItem = NSMenuItem(
            title: SoftwareUpdateStatus.shared.isChecking ? "正在检查软件更新…" : "检查软件更新…",
            action: #selector(manuallyCheckSoftwareUpdates),
            keyEquivalent: ""
        )
        softwareItem.target = self
        softwareItem.isEnabled = !SoftwareUpdateStatus.shared.isChecking
        menu.addItem(softwareItem)

        let catalogItem = NSMenuItem(title: "浏览会议库勾选…", action: #selector(openCatalog), keyEquivalent: "k")
        catalogItem.target = self
        menu.addItem(catalogItem)

        let journalItem = NSMenuItem(title: "浏览期刊库…", action: #selector(openJournals), keyEquivalent: "j")
        journalItem.target = self
        menu.addItem(journalItem)
        for (title, action, key) in [("发现特刊…", #selector(openIssues), "i"), ("查看日历…", #selector(openCalendar), "l")] {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.target = self
            menu.addItem(entry)
        }

        let settingsItem = NSMenuItem(title: "偏好设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "退出 CCF 会议截止提醒", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: - 事件回调

    @objc private func updateNow() {
        store.runUpdateNow(userInitiated: true)
    }

    @objc private func handleStateChanged() {
        applyTheme()
        updateStatusBarButton()
    }

    @objc private func handleSystemWake() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            Task { @MainActor [weak self] in
                self?.store.tickNow()
                self?.store.maintainServices()
                self?.updateStatusBarButton()
                self?.store.refreshIfStale()
            }
        }
    }

    @objc private func openCatalog() {
        showSettingsWindow(initialPane: .catalog)
        NotificationCenter.default.post(name: .ccfOpenCatalog, object: nil)
    }

    @objc private func openJournals() {
        showSettingsWindow(initialPane: .journals)
        NotificationCenter.default.post(name: .ccfOpenJournals, object: nil)
    }

    @objc private func openIssues() {
        showSettingsWindow(initialPane: .issues)
        NotificationCenter.default.post(name: .ccfOpenIssues, object: nil)
    }

    @objc private func openCalendar() {
        showSettingsWindow(initialPane: .calendar)
        NotificationCenter.default.post(name: .ccfOpenCalendar, object: nil)
    }

    @objc private func openSettings() {
        showSettingsWindow(initialPane: .filters)
        NotificationCenter.default.post(name: .ccfShowFilters, object: nil)
    }

    private func showSettingsWindow(initialPane: SettingsPane) {
        closePopover()
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(store: store, initialPane: initialPane))
            let window = NSWindow(contentViewController: hosting)
            window.title = "CCF 截止提醒 · 会议与期刊"
            window.setContentSize(NSSize(width: 900, height: 720))
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.minSize = NSSize(width: 820, height: 640)
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        store.refreshNotificationStatus()
        store.refreshLaunchAtLoginStatus()
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let urlString = response.notification.request.content.userInfo["url"] as? String
        Task { @MainActor in
            if let urlString = urlString, let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            } else if let button = self.statusItem?.button {
                self.togglePopover(button)
            }
            completionHandler()
        }
    }
}

// MARK: - Software Updates

extension AppDelegate {
    @objc private func manuallyCheckSoftwareUpdates() {
        checkForSoftwareUpdates(manual: true)
    }

    private func checkForSoftwareUpdates(manual: Bool) {
        guard !SoftwareUpdateStatus.shared.isChecking else { return }
        let defaults = UserDefaults.standard
        if !manual {
            guard defaults.object(forKey: "automaticallyCheckForUpdates") as? Bool ?? true else { return }
            if let last = defaults.object(forKey: "lastSoftwareUpdateCheck") as? Date,
               Date().timeIntervalSince(last) < 86400 {
                return
            }
        }
        guard let repo = Bundle.main.object(forInfoDictionaryKey: "GitHubRepository") as? String,
              repo.split(separator: "/").count == 2,
              let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest"),
              let downloadPage = URL(string: "https://github.com/\(repo)/releases/latest") else {
            if manual {
                showSoftwareUpdateMessage("尚未配置更新地址", detail: "请从项目的 GitHub Releases 页面获取新版。")
            }
            return
        }

        SoftwareUpdateStatus.shared.isChecking = true
        SoftwareUpdateStatus.shared.message = "正在连接 GitHub，检查最新稳定版本…"

        var request = URLRequest(url: api, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CCFDDLReminder", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                SoftwareUpdateStatus.shared.isChecking = false

                guard error == nil, let http = response as? HTTPURLResponse else {
                    SoftwareUpdateStatus.shared.message = "无法连接 GitHub，请确认网络后重试。"
                    if manual {
                        self.showSoftwareUpdateMessage(
                            "暂时无法检查更新",
                            detail: "网络连接异常，请稍后重试，或直接访问 GitHub 发布页查看。",
                            page: downloadPage
                        )
                    }
                    return
                }

                guard http.statusCode == 200,
                      let data = data,
                      let release = try? JSONDecoder().decode(SoftwareRelease.self, from: data),
                      !release.draft, !release.prerelease,
                      SoftwareRelease.versionParts(release.tag_name) != nil else {
                    let detail = http.statusCode == 403
                        ? "GitHub API 访问频率受限，请稍后再试，或直接打开发布页。"
                        : "获取发布信息失败（HTTP \(http.statusCode)），请稍后重试。"
                    SoftwareUpdateStatus.shared.message = detail
                    if manual {
                        self.showSoftwareUpdateMessage("暂时无法检查更新", detail: detail, page: downloadPage)
                    }
                    return
                }

                let checkedAt = Date()
                let storeDefaults = UserDefaults.standard
                storeDefaults.set(checkedAt, forKey: "lastSoftwareUpdateCheck")
                storeDefaults.set(release.tag_name, forKey: "lastKnownLatestVersion")
                SoftwareUpdateStatus.shared.lastChecked = checkedAt
                SoftwareUpdateStatus.shared.latestVersion = release.tag_name
                SoftwareUpdateStatus.shared.notes = release.body ?? ""

                let current = SoftwareUpdateStatus.shared.currentVersion
                if SoftwareRelease.isNewer(release.tag_name, than: current) {
                    SoftwareUpdateStatus.shared.message = "新版本 \(release.tag_name) 已发布，可以下载安装。"
                    let isSkipped = !manual && self.store.preferences.skipped_release_version == release.tag_name
                    if isSkipped {
                        SoftwareUpdateStatus.shared.message = "已跳过 \(release.tag_name)"
                    }
                    if manual {
                        let notes = String((release.body ?? "新版本已发布。").prefix(1600))
                        self.showSoftwareUpdateMessage(
                            "发现新版本 \(release.tag_name)",
                            detail: "当前版本：\(current)\n\n\(notes)\n\n下载后退出应用，将新版替换到原安装位置，你的偏好和会议数据会完整保留。",
                            page: downloadPage,
                            skippableTag: release.tag_name
                        )
                    }
                } else {
                    SoftwareUpdateStatus.shared.message = "当前已是最新稳定版本（v\(current)）。"
                    if manual {
                        self.showSoftwareUpdateMessage("当前已是最新版本", detail: "当前版本：v\(current)")
                    }
                }
            }
        }.resume()
    }

    private func showSoftwareUpdateMessage(
        _ title: String,
        detail: String,
        page: URL? = nil,
        skippableTag: String? = nil
    ) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.alertStyle = .informational
        if page != nil { alert.addButton(withTitle: "打开下载页") }
        alert.addButton(withTitle: "稍后")
        if skippableTag != nil { alert.addButton(withTitle: "跳过此版本") }
        NSApp.activate(ignoringOtherApps: true)

        let response = alert.runModal()
        if page != nil && response == .alertFirstButtonReturn, let page = page {
            NSWorkspace.shared.open(page)
        } else if let tag = skippableTag,
                  ((page != nil && response == .alertThirdButtonReturn) || (page == nil && response == .alertSecondButtonReturn)) {
            store.preferences.skipped_release_version = tag
            store.savePreferences()
        }
    }
}

/// 菜单栏面板与设置窗口共享的软件更新状态
@MainActor
final class SoftwareUpdateStatus: ObservableObject {
    static let shared = SoftwareUpdateStatus()

    @Published var isChecking = false
    @Published var latestVersion: String? = UserDefaults.standard.string(forKey: "lastKnownLatestVersion")
    @Published var lastChecked: Date? = UserDefaults.standard.object(forKey: "lastSoftwareUpdateCheck") as? Date
    @Published var notes = ""
    @Published var message = "可以立即检查是否有新版本。"

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var hasUpdate: Bool {
        guard let latestVersion, latestVersion != DataStore.shared.preferences.skipped_release_version else { return false }
        return SoftwareRelease.isNewer(latestVersion, than: currentVersion)
    }

    var downloadPage: URL? {
        guard let repo = Bundle.main.object(forInfoDictionaryKey: "GitHubRepository") as? String else { return nil }
        return URL(string: "https://github.com/\(repo)/releases/latest")
    }
}
