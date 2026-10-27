import Foundation
import Combine
import WidgetKit

/// 主 App 数据层：ObservableObject，供菜单栏和设置界面响应式更新
/// 复用 Shared/SharedModels.swift 中的类型与过滤逻辑
final class DataStore: ObservableObject {
    static let shared = DataStore()

    @Published var preferences: Preferences
    @Published var items: [ConferenceItem] = []
    @Published var lastFetchedAt: String?
    @Published var isUpdating = false
    @Published var updateMessage = ""

    private let appSupportDir: URL
    private let dataFile: URL
    private let preferencesFile: URL

    // 所有可选的截止类型（用于偏好界面）
    static let allDeadlineTypes = [
        "Paper Submission", "Abstract Deadline", "Rebuttal",
        "Notification", "Conference Opening", "Camera Ready", "Workshop", "Deadline", "Other",
    ]

    static let allCCFLevels = ["A", "B", "C"]

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        appSupportDir = home.appendingPathComponent(
            "Library/Application Support/CCFDDLReminder")
        dataFile = appSupportDir.appendingPathComponent("conferences.json")
        preferencesFile = appSupportDir.appendingPathComponent("preferences.json")
        preferences = DataStore.loadPreferences(from: preferencesFile)

        try? FileManager.default.createDirectory(
            at: appSupportDir, withIntermediateDirectories: true)

        // 首次启动：把 bundle 内的 Python 脚本复制到 appSupportDir/scripts/
        setupScripts()
        loadData()
    }

    // MARK: - 脚本部署

    /// 确保 Python 脚本存在于稳定的本地目录，供 launchd 定时任务调用
    private func setupScripts() {
        let destDir = appSupportDir.appendingPathComponent("scripts")
        try? FileManager.default.createDirectory(
            at: destDir, withIntermediateDirectories: true)

        let bundleScriptsDir = Bundle.main.resourceURL?.appendingPathComponent("scripts")
        let scriptNames = ["fetcher.py", "storage.py", "daily_update.py"]

        for name in scriptNames {
            let dest = destDir.appendingPathComponent(name)

            if let src = bundleScriptsDir?.appendingPathComponent(name),
               FileManager.default.fileExists(atPath: src.path) {
                if let data = try? Data(contentsOf: src) { try? data.write(to: dest, options: .atomic) }
            }
        }
    }

    /// 定位 daily_update.py 脚本的稳定路径
    private var scriptPath: URL? {
        let dest = appSupportDir.appendingPathComponent("scripts/daily_update.py")
        if FileManager.default.fileExists(atPath: dest.path) { return dest }
        return Bundle.main.resourceURL?.appendingPathComponent("scripts/daily_update.py")
    }

    // MARK: - 数据加载

    func loadData() {
        guard let data = try? Data(contentsOf: dataFile) else { return }
        if let root = try? JSONDecoder().decode(DataRoot.self, from: data) {
            items = root.items
            lastFetchedAt = root.fetched_at
            syncWidgetSnapshot()
        }
    }

    // MARK: - 偏好读写

    private static func loadPreferences(from url: URL) -> Preferences {
        if let data = try? Data(contentsOf: url),
           let prefs = SharedDataStore.decodePreferences(data) {
            return prefs
        }
        return Preferences()
    }

    func savePreferences() {
        try? FileManager.default.createDirectory(
            at: appSupportDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(preferences) {
            try? data.write(to: preferencesFile, options: .atomic)
            syncWidgetSnapshot()
            NotificationCenter.default.post(name: .init("CCFPreferencesChanged"), object: nil)
        }
    }

    /// 本地安装使用扩展自己的沙盒缓存，Widget 不访问主应用数据目录。
    private func syncWidgetSnapshot() {
        var changed = false
        let widgetDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.ccfddl.reminder.widget/Data/Library/Application Support/CCFDDLReminder")
        do {
            try FileManager.default.createDirectory(at: widgetDir, withIntermediateDirectories: true)
            for file in [dataFile, preferencesFile] {
                if let data = try? Data(contentsOf: file) {
                    let destination = widgetDir.appendingPathComponent(file.lastPathComponent)
                    if (try? Data(contentsOf: destination)) != data {
                        try data.write(to: destination, options: .atomic)
                        changed = true
                    }
                }
            }
            if changed { WidgetCenter.shared.reloadTimelines(ofKind: "CCFDDLWidget") }
        } catch { NSLog("小组件缓存同步失败：\(error)") }
    }

    // MARK: - 过滤（复用共享层逻辑）

    func filteredItems() -> [ConferenceItem] {
        SharedDataStore.shared.filter(items, with: preferences)
    }

    func upcomingItems() -> [ConferenceItem] {
        let days = preferences.remind_days_ahead
        return filteredItems().filter { item in
            guard let ts = item.deadline_ts else { return false }
            let delta = Date(timeIntervalSince1970: ts).timeIntervalSinceNow
            return delta >= 0 && delta <= Double(days) * 86400
        }
    }

    // MARK: - 定时任务管理

    /// 安装/更新 launchd 定时任务，每天在指定时间运行 daily_update.py
    func installLaunchAgent() {
        guard let scriptURL = scriptPath else {
            NSLog("找不到 daily_update.py 脚本")
            return
        }

        let python = "/usr/bin/python3"
        let hour = preferences.notify_hour
        let minute = preferences.notify_minute

        let plist: [String: Any] = [
            "Label": "com.ccfddl.reminder",
            "ProgramArguments": [python, scriptURL.path],
            "StartCalendarInterval": [
                "Hour": hour,
                "Minute": minute,
            ],
            "RunAtLoad": false,
            "StandardOutPath": appSupportDir.appendingPathComponent("daily_update.log").path,
            "StandardErrorPath": appSupportDir.appendingPathComponent("daily_update.err").path,
        ]

        let launchAgentsDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents")
        try? FileManager.default.createDirectory(
            at: launchAgentsDir, withIntermediateDirectories: true)
        let plistURL = launchAgentsDir.appendingPathComponent("com.ccfddl.reminder.plist")

        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: plistURL, options: .atomic)
            _ = runShell("/bin/launchctl", ["unload", plistURL.path])
            _ = runShell("/bin/launchctl", ["load", plistURL.path])
            NSLog("launchd 定时任务已安装：每天 %02d:%02d 运行", hour, minute)
        } catch {
            NSLog("安装 launchd 任务失败：\(error)")
        }
    }

    /// 立即运行一次抓取
    func runUpdateNow() {
        guard !isUpdating, let scriptURL = scriptPath else { return }
        isUpdating = true
        updateMessage = "正在更新会议数据…"
        DispatchQueue.global(qos: .userInitiated).async {
            let output = self.runShell("/usr/bin/python3", [scriptURL.path, "--no-notify"])
            DispatchQueue.main.async {
                self.loadData()
                self.isUpdating = false
                self.updateMessage = output.contains("抓取成功") ? "更新成功" : "更新未完成，保留本地缓存。\(output.suffix(240))"
                NotificationCenter.default.post(name: .init("CCFDataChanged"), object: nil)
            }
        }
    }

    @discardableResult
    private func runShell(_ cmd: String, _ args: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cmd)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
