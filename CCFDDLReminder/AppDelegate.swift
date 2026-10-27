import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var refreshTimer: Timer?
    private var softwareUpdateTimer: Timer?

    private let store = DataStore.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 菜单栏应用（无 Dock 图标）
        NSApp.setActivationPolicy(.accessory)

        // 请求通知权限
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        setupStatusItem()
        setupMenu()
        if CommandLine.arguments.contains("--show-settings") { openSettings() }
        NotificationCenter.default.addObserver(self, selector: #selector(manuallyCheckSoftwareUpdates), name: .init("CCFCheckSoftwareUpdate"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(preferencesChanged), name: .init("CCFPreferencesChanged"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(dataChanged), name: .init("CCFDataChanged"), object: nil)

        // 首次启动安装定时任务
        store.installLaunchAgent()

        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            self?.checkForSoftwareUpdates(manual: false)
        }
        softwareUpdateTimer = Timer.scheduledTimer(withTimeInterval: 21600, repeats: true) { [weak self] _ in
            self?.checkForSoftwareUpdates(manual: false)
        }

        // 每分钟重新读取本地缓存
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.store.loadData()
            self?.setupMenu()
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "calendar.badge.clock",
                                   accessibilityDescription: "CCF 会议 DDL 提醒")
            button.image?.isTemplate = true
            button.title = ""
        }
    }

    private func setupMenu() {
        let menu = NSMenu()
        store.loadData()

        let upcoming = store.upcomingItems()
        let maxItems = store.preferences.max_menu_items
        statusItem.button?.title = upcoming.first.map { " " + $0.remaining() } ?? ""

        // 标题区：即将到期
        let titleItem = NSMenuItem(title: "📅 近期会议截止提醒", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)

        if upcoming.isEmpty {
            let empty = NSMenuItem(title: "  近期无需要提醒的会议", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for item in upcoming.prefix(maxItems) {
                let ccf = item.ccf.ccf ?? ""
                let levelTag = ccf.isEmpty ? "" : "[\(ccf)] "
                let title = "  \(levelTag)\(item.conference) · \(item.type)"
                let remain = item.remaining()

                let menuItem = NSMenuItem(title: title, action: #selector(openConference(_:)), keyEquivalent: "")
                menuItem.representedObject = item.link
                menuItem.target = self

                // 副标题用 attributedTitle 显示剩余时间
                let subtitle = NSAttributedString(
                    string: "\n     ⏰ \(remain)",
                    attributes: [.foregroundColor: NSColor.secondaryLabelColor,
                                 .font: NSFont.systemFont(ofSize: 11)])
                let combined = NSMutableAttributedString(string: title)
                combined.append(subtitle)
                menuItem.attributedTitle = combined

                menu.addItem(menuItem)
            }
        }

        menu.addItem(NSMenuItem.separator())

        // 数据更新时间
        if let fetchedAt = store.lastFetchedAt {
            let fetched = NSMenuItem(
                title: "  数据更新：\(formatFetchedAt(fetchedAt))",
                action: nil, keyEquivalent: "")
            fetched.isEnabled = false
            menu.addItem(fetched)
            menu.addItem(NSMenuItem.separator())
        }

        // 操作项
        let updateItem = NSMenuItem(title: store.isUpdating ? "正在更新…" : "立即更新数据", action: #selector(updateNow), keyEquivalent: "")
        updateItem.target = self
        updateItem.isEnabled = !store.isUpdating
        menu.addItem(updateItem)

        let softwareItem = NSMenuItem(title: SoftwareUpdateStatus.shared.isChecking ? "正在检查软件更新…" : "检查软件更新…", action: #selector(manuallyCheckSoftwareUpdates), keyEquivalent: "")
        softwareItem.target = self
        softwareItem.isEnabled = !SoftwareUpdateStatus.shared.isChecking
        menu.addItem(softwareItem)

        let settingsItem = NSMenuItem(title: "偏好设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func formatFetchedAt(_ iso: String) -> String {
        // iso 形如 "2026-10-12T09:51:13+00:00"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        if let date = formatter.date(from: iso) {
            let out = DateFormatter()
            out.dateFormat = "MM-dd HH:mm"
            return out.string(from: date)
        }
        return iso
    }

    @objc private func updateNow() {
        store.runUpdateNow()
        setupMenu()
    }

    @objc private func preferencesChanged() {
        setupMenu()
    }

    @objc private func dataChanged() { setupMenu() }

    @objc private func openConference(_ sender: NSMenuItem) {
        if let link = sender.representedObject as? String, let url = URL(string: link) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(store: store))
            let window = NSWindow(contentViewController: hosting)
            window.title = "CCF 会议 DDL 提醒 · 偏好设置"
            window.setContentSize(NSSize(width: 820, height: 700))
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.minSize = NSSize(width: 760, height: 620)
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - 通知前台显示

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

// MARK: - Software updates
extension AppDelegate {
    @objc private func manuallyCheckSoftwareUpdates() { checkForSoftwareUpdates(manual: true) }

    private func checkForSoftwareUpdates(manual: Bool) {
        guard !SoftwareUpdateStatus.shared.isChecking else { return }
        let defaults = UserDefaults.standard
        if !manual {
            guard defaults.object(forKey: "automaticallyCheckForUpdates") as? Bool ?? true else { return }
            if let last = defaults.object(forKey: "lastSoftwareUpdateCheck") as? Date,
               Date().timeIntervalSince(last) < 86400 { return }
        }
        guard let repo = Bundle.main.object(forInfoDictionaryKey: "GitHubRepository") as? String,
              repo.split(separator: "/").count == 2,
              let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest"),
              let downloadPage = URL(string: "https://github.com/\(repo)/releases/latest") else {
            if manual { showSoftwareUpdateMessage("尚未配置更新地址", detail: "请从项目的 GitHub Releases 页面获取新版。") }
            return
        }
        SoftwareUpdateStatus.shared.isChecking = true
        SoftwareUpdateStatus.shared.message = "正在连接 GitHub，检查最新稳定版本…"
        setupMenu()
        var request = URLRequest(url: api, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CCFDDLReminder", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                SoftwareUpdateStatus.shared.isChecking = false
                self.setupMenu()
                guard error == nil, let http = response as? HTTPURLResponse,
                      http.statusCode == 200, let data = data,
                      let release = try? JSONDecoder().decode(SoftwareRelease.self, from: data),
                      !release.draft, !release.prerelease,
                      SoftwareRelease.versionParts(release.tag_name) != nil else {
                    SoftwareUpdateStatus.shared.message = "检查失败，请确认网络连接后重试。"
                    if manual {
                        self.showSoftwareUpdateMessage("暂时无法检查更新", detail: "请检查网络后重试。也可以访问 GitHub 发布页下载。", page: downloadPage)
                    }
                    return
                }
                defaults.set(Date(), forKey: "lastSoftwareUpdateCheck")
                SoftwareUpdateStatus.shared.lastChecked = Date()
                SoftwareUpdateStatus.shared.latestVersion = release.tag_name
                SoftwareUpdateStatus.shared.notes = release.body ?? ""
                defaults.set(release.tag_name, forKey: "lastKnownLatestVersion")
                let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
                if SoftwareRelease.isNewer(release.tag_name, than: current) {
                    SoftwareUpdateStatus.shared.message = "新版本 \(release.tag_name) 已发布，可以下载安装。"
                    let notes = String((release.body ?? "新版本已发布。").prefix(1600))
                    self.showSoftwareUpdateMessage("发现新版本 \(release.tag_name)", detail: "当前版本：\(current)\n\n\(notes)\n\n下载后退出应用，将新版替换到原安装位置。你的偏好和会议数据会保留。", page: downloadPage)
                } else {
                    SoftwareUpdateStatus.shared.message = "当前已是最新稳定版本。"
                    if manual { self.showSoftwareUpdateMessage("当前已是最新版本", detail: "当前版本：\(current)") }
                }
                self.setupMenu()
            }
        }.resume()
    }

    private func showSoftwareUpdateMessage(_ title: String, detail: String, page: URL? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.alertStyle = .informational
        if page != nil { alert.addButton(withTitle: "打开下载页") }
        alert.addButton(withTitle: "关闭")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn, let page = page { NSWorkspace.shared.open(page) }
    }
}


/// Shared presentation state for the menu and settings window.
final class SoftwareUpdateStatus: ObservableObject {
    static let shared = SoftwareUpdateStatus()
    @Published var isChecking = false
    @Published var latestVersion: String? = UserDefaults.standard.string(forKey: "lastKnownLatestVersion")
    @Published var lastChecked: Date? = UserDefaults.standard.object(forKey: "lastSoftwareUpdateCheck") as? Date
    @Published var notes = ""
    @Published var message = "可以立即检查是否有新版本。"
    var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0" }
    var hasUpdate: Bool { latestVersion.map { SoftwareRelease.isNewer($0, than: currentVersion) } ?? false }
    var downloadPage: URL? {
        guard let repo = Bundle.main.object(forInfoDictionaryKey: "GitHubRepository") as? String else { return nil }
        return URL(string: "https://github.com/\(repo)/releases/latest")
    }
}
