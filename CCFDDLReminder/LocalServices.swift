import AppKit
import Foundation
import ImageIO
import UserNotifications
import UniformTypeIdentifiers

@MainActor
extension DataStore {
    func startLocalServices() {
        backups = (try? storage.list()) ?? []
        let stored = try? JSONDecoder().decode(FolderState.self, from: Data(contentsOf: syncSettings))
        if let stored, !FolderSync.canReadLocal(preferencesFile, state: stored) {
            recoveringPreferences = true
        }
        if recoveringPreferences {
            updateMessage = "本机偏好读取失败，请从“备份与同步”恢复。"
            backupStatus = updateMessage
        }
        backupIfNeeded()
        if let state = stored {
            syncState = state
            syncFolder = state.path
            syncNow()
        }
        if let config = try? JSONDecoder().decode(LocalCalendarServer.Config.self, from: Data(contentsOf: calendarSettings)) {
            beginServing(config)
        }
    }

    func maintainServices() {
        guard !previewOnly else { return }
        if !syncConflict && !syncFolder.isEmpty { syncNow() }
        refreshIssuesIfStale()
        backupIfNeeded()
    }

    func issueItem(_ issue: Issue) -> ConferenceItem? { IssueSchedule.item(issue, in: journals) }

    func toggleIssueIgnored(_ issue: Issue) {
        if preferences.ignored_issues.contains(issue.id) {
            preferences.ignored_issues.removeAll { $0 == issue.id }
        } else {
            preferences.ignored_issues.append(issue.id)
        }
        savePreferences()
    }

    func saveJournalProfile(id: String, fields: [String:String]) {
        guard Journal.validID(id), Preferences.validProfile(fields) else { return }
        preferences.journal_profiles[id] = fields.isEmpty ? nil : fields
        savePreferences()
    }

    func refreshIssuesIfStale() {
        guard !previewOnly, preferences.issue_sync else { return }
        let retry: TimeInterval = issueFeed.sources.contains { $0.automatic && !$0.ok } ? 3600 : 6 * 3600
        guard lastIssueCheck.map({ Date().timeIntervalSince($0) >= retry }) ?? true else { return }
        refreshIssues()
    }

    func refreshIssues() {
        guard !isRefreshingIssues, !previewOnly else { return }
        let previous = issueFeed
        isRefreshingIssues = true
        issueRefreshTask = Task {
            let next = await IssueFeed.refresh(previous)
            guard !Task.isCancelled else { return }
            defer { isRefreshingIssues = false }
            lastIssueCheck = Date()
            do {
                let cache = appSupportDir.appendingPathComponent("issues.json")
                try JSONEncoder().encode(next).write(to: cache, options: .atomic)
            } catch {
                updateMessage = "特刊缓存未能保存，沿用上次记录。"
                return
            }
            let old = items.filter(\.isIssue)
            issueFeed = next
            rebuildItems()
            let current = items.filter(\.isIssue)
            guard old != current else { return }
            tickNow()
            syncWidgetSnapshotAsync()
            scheduleDailyNotifications()
            NotificationCenter.default.post(name: .ccfDataChanged, object: nil)
            guard canUseUserNotifications else { return }
            let prefs = preferences
            let changed = current.filter { entry in
                guard !prefs.hidden_ids.contains(entry.id), let deadline = entry.deadlineDate, deadline > Date(),
                      let issue = next.issues.first(where: { $0.id == entry.id }),
                      next.sources.contains(where: { $0.id == issue.source && $0.automatic && $0.ok }) else { return false }
                if let prev = previous.issues.first(where: { $0.id == issue.id }) {
                    return prev.deadline != issue.deadline && (prefs.notify_daily ||
                        (prefs.notify_starred && prefs.starred_ids.contains(entry.id)))
                }
                return prefs.notify_daily
            }
            guard let first = changed.first else { return }
            let message = UNMutableNotificationContent()
            message.title = "期刊征稿更新 · \(changed.count) 项"
            message.body = changed.prefix(3).map { "\($0.displayConference) · \($0.issue_day ?? "")" + ($0.note.map { "（\($0)）" } ?? "") }.joined(separator: "\n")
            message.sound = .default
            if let url = first.preferredURL { message.userInfo = ["url": url.absoluteString] }
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "ccfddl-updates-" + UUID().uuidString, content: message, trigger: nil))
        }
    }

    // MARK: - Photos
    func pickBackground() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1800]
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let img = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary),
                  let bytes = NSBitmapImageRep(cgImage: img).representation(using: .jpeg, properties: [.compressionFactor: 0.88])
            else { throw CocoaError(.fileReadCorruptFile) }
            try bytes.write(to: SharedDataStore.shared.backgroundFile, options: .atomic)
            hasBackground = true
            preferences.art_mode = "photo"
            savePreferences()
            syncWidgetSnapshotAsync()
            tickNow()
        } catch { NSAlert(error: error).runModal() }
    }

    func removeBackground() {
        let file = SharedDataStore.shared.backgroundFile
        do {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            hasBackground = false
            if preferences.art_mode == "photo" { preferences.art_mode = "scenery" }
            savePreferences()
            syncWidgetSnapshotAsync()
        } catch { NSAlert(error: error).runModal() }
    }

    // MARK: - Preference history
    var storage: BackupStorage { BackupStorage(directory: appSupportDir.appendingPathComponent("Backups")) }

    func backupIfNeeded() {
        guard !recoveringPreferences, let saved = lastSavedPreferences,
              !backups.contains(where: { Calendar.current.isDateInToday($0.date) && $0.id.hasPrefix("CCF-Auto-") }) else { return }
        do {
            if let data = try? Data(contentsOf: preferencesFile), SharedDataStore.decodePreferences(data) == nil {
                backupStatus = "原偏好文件无法读取，未写入自动备份。"
                return
            }
            backups = try storage.save(saved, automatic: true)
        } catch { backupStatus = "自动备份失败，" + error.localizedDescription }
    }

    func backupBeforeReplacement() throws {
        backups = try storage.save(lastSavedPreferences ?? preferences, automatic: true)
    }

    func createBackup() {
        do {
            backups = try storage.save(preferences, automatic: false)
            backupStatus = "已备份本机偏好、关注、资料和个人日程"
        } catch { backupStatus = "备份失败，" + error.localizedDescription }
    }

    func showBackups() {
        if let list = try? storage.list() { backups = list }
        NSWorkspace.shared.open(storage.directory)
    }

    func confirmChange(_ title: String, _ detail: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "继续")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func restoreBackup(_ backup: BackupRecord) {
        do {
            var value = try Preferences.imported(from: Data(contentsOf: backup.url))
            guard confirmChange("恢复选中的备份？", "会先备份现有偏好，然后恢复关注、收藏和个人设置。若已启用文件夹同步，恢复的内容也会同步。") else { return }
            try backupBeforeReplacement()
            if value.art_mode == "photo" && !hasBackground { value.art_mode = "scenery" }
            preferences = value
            savePreferences()
            backupStatus = lastSavedPreferences == value ? "已恢复备份" : "恢复未完成，请检查存储权限"
        } catch { backupStatus = "无法恢复，" + error.localizedDescription }
    }

    // MARK: - Optional shared folder
    var syncSettings: URL { appSupportDir.appendingPathComponent("folder-state.json") }
    func chooseSyncFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "选择"
        guard !syncBusy, panel.runModal() == .OK, let url = panel.url,
              confirmChange("在所选文件夹中同步偏好？", "文件包含关注、收藏和个人备注，拥有该文件夹访问权的人可读取这些内容。不会复制背景图片、会议缓存和本机订阅地址。") else { return }
        syncState = FolderState(path: url.path)
        syncFolder = url.path
        syncConflict = false
        do {
            try JSONEncoder().encode(syncState).write(to: syncSettings, options: .atomic)
            syncNow()
        } catch { syncStatus = error.localizedDescription }
    }

    func disconnectSync() {
        do {
            if FileManager.default.fileExists(atPath: syncSettings.path) { try FileManager.default.removeItem(at: syncSettings) }
            syncState = FolderState()
            pendingConflict = nil
            syncFolder = ""
            syncConflict = false
            syncStatus = "已停止同步，文件夹中的偏好已保留。"
        } catch { syncStatus = error.localizedDescription }
    }

    func syncNow() { performSync(force: nil) }
    func resolveSync(useLocal: Bool) {
        let title = useLocal ? "用本机偏好替换共享文件？" : "用共享文件替换本机偏好？"
        guard syncConflict, confirmChange(title, "将备份本机偏好后继续。请确认要保留的版本。") else { return }
        performSync(force: useLocal ? .publish : .receive)
    }

    func performSync(force: FolderSync.Action?) {
        guard !syncFolder.isEmpty, !syncBusy, !previewOnly else { return }
        guard !recoveringPreferences, FolderSync.canReadLocal(preferencesFile, state: syncState) else {
            recoveringPreferences = true
            syncStatus = "本机偏好读取失败，已暂停同步。请先恢复备份或导入有效偏好。"
            return
        }
        if force != nil {
            do {
                try backupBeforeReplacement()
                if force == .publish, let snapshot = pendingConflict {
                    backups = try storage.save(snapshot.prefs, automatic: true)
                }
            }
            catch { syncStatus = "未能备份，已停止同步"; return }
        }
        syncBusy = true
        let state = syncState
        let expected = pendingConflict
        let local = preferences
        let disk = preferencesFile
        Task {
            defer { syncBusy = false }
            do {
                let result = try await Task.detached(priority: .utility) {
                    try FolderSync.transfer(state, local: local, force: force, expected: expected, localFile: disk)
                }.value
                guard syncFolder == state.path else { return }
                if result.action == .conflict || (result.action == .receive && local != preferences) {
                    pendingConflict = result
                    syncConflict = true
                    syncStatus = "共享文件和本机偏好不同，请选择要保留的版本。"
                    return
                }
                if result.action == .receive {
                    if force == nil { try backupBeforeReplacement() }
                    let updated = FolderSync.merging(result.prefs, device: preferences)
                    preferences = updated
                    savePreferences()
                    guard lastSavedPreferences == updated else { throw CocoaError(.fileWriteUnknown) }
                }
                let newState = FolderState(path: syncFolder, revision: result.revision, last: result.prefs,
                                           hadLocalFile: FileManager.default.fileExists(atPath: disk.path))
                if state.revision != newState.revision || state.last != newState.last || state.hadLocalFile != newState.hadLocalFile {
                    try JSONEncoder().encode(newState).write(to: syncSettings, options: .atomic)
                }
                syncState = newState
                pendingConflict = nil
                syncConflict = false
                syncStatus = "同步正常 · " + Date().formatted(date: .abbreviated, time: .shortened)
            } catch {
                if syncFolder == state.path { syncStatus = "同步暂停，未清空本机数据。" + error.localizedDescription }
            }
        }
    }

    // MARK: - Optional calendar feed
    var calendarSettings: URL { appSupportDir.appendingPathComponent("local-calendar.json") }
    func updateCalendarFeed() {
        guard !calendarURL.isEmpty else { return }
        let entries = filteredItems()
        let text = ConferenceItem.calendarICS(for: entries) ?? "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//CCFDDLReminder//ZH\r\nEND:VCALENDAR\r\n"
        calendarServer.update(text)
    }

    func beginServing(_ config: LocalCalendarServer.Config) {
        guard !previewOnly else { return }
        do {
            calendarURL = config.address
            calendarStatus = "正在启动本机订阅…"
            updateCalendarFeed()
            try calendarServer.start(config) { [weak self] result in
                Task { @MainActor in
                    guard let self, self.calendarURL == config.address else { return }
                    do {
                        let bound = try result.get()
                        try JSONEncoder().encode(bound).write(to: self.calendarSettings, options: .atomic)
                        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: self.calendarSettings.path)
                        self.calendarURL = bound.address
                        self.updateCalendarFeed()
                        self.calendarStatus = "本机日历可用，订阅内容为当前筛选的未来日程。"
                    } catch {
                        self.calendarServer.stop()
                        self.calendarURL = ""
                        try? FileManager.default.removeItem(at: self.calendarSettings)
                        self.calendarStatus = "本机订阅未启动，请重试。 " + error.localizedDescription
                    }
                }
            }
        } catch {
            calendarURL = ""
            calendarStatus = error.localizedDescription
        }
    }

    func setCalendarSharing(_ enabled: Bool) {
        let fm = FileManager.default
        do {
            if enabled {
                guard calendarURL.isEmpty else { return }
                beginServing(LocalCalendarServer.Config(port: 0, token: UUID().uuidString))
            } else {
                calendarServer.stop()
                calendarURL = ""
                calendarStatus = "已关闭订阅，原地址已失效。"
                if fm.fileExists(atPath: calendarSettings.path) { try fm.removeItem(at: calendarSettings) }
            }
        } catch { calendarStatus = error.localizedDescription }
    }

    func subscribeCalendar() {
        guard !calendarURL.contains(":0/"), let url = URL(string: calendarURL.replacingOccurrences(of: "http://", with: "webcal://")),
              url.scheme == "webcal" else { return }
        NSWorkspace.shared.open(url)
    }

    func copyCalendarURL() {
        guard !calendarURL.isEmpty, !calendarURL.contains(":0/") else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(calendarURL, forType: .string)
        calendarStatus = "本机订阅地址已复制"
    }
}
