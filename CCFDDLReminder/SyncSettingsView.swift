import SwiftUI

extension DataStore {
    var canUseCalendarLink: Bool {
        guard !calendarStatus.hasPrefix("正在启动"), let url = URL(string: calendarURL),
              let port = url.port, port > 0 else { return false }
        return true
    }
}

struct SyncSettingsView: View {
    @ObservedObject var store: DataStore
    @State private var showAll = false

    var body: some View {
        Form {
            Section {
                if store.syncFolder.isEmpty {
                    HStack {
                        Label("尚未启用", systemImage: "icloud.slash").foregroundStyle(.secondary)
                        Spacer()
                        Button("选择同步文件夹…") { store.chooseSyncFolder() }.buttonStyle(.borderedProminent)
                    }
                    Text("在每台设备上选择同一个本地同步文件夹，例如 iCloud 云盘、OneDrive 或已挂载的 WebDAV。")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Label(store.syncFolder, systemImage: "folder").lineLimit(2).truncationMode(.middle)
                        .textSelection(.enabled).help(store.syncFolder)
                    if store.syncConflict {
                        Label("两端偏好均有变动，自动同步已暂停。", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.ember)
                        HStack {
                            Button("保留此 Mac 的偏好") { store.resolveSync(useLocal: true) }
                            Button("使用文件夹中的偏好") { store.resolveSync(useLocal: false) }
                        }
                    }
                    HStack {
                        Button("立即同步") { store.syncNow() }.disabled(store.syncConflict)
                        Spacer()
                        Button("断开同步") { store.disconnectSync() }
                    }
                }
                if !store.syncStatus.isEmpty {
                    Text(store.syncStatus).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
            } header: {
                Label("跨设备同步", systemImage: "icloud")
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.pine)
            }

            Section {
                Toggle("提供本机日历地址", isOn: Binding(get: { !store.calendarURL.isEmpty },
                                                    set: { store.setCalendarSharing($0) }))
                Text("订阅地址仅在此 Mac 运行 CCF DDL 时可用。日历客户端按自己的刷新频率更新，请勿分享此地址。")
                    .font(.callout).foregroundStyle(.secondary)
                if !store.calendarURL.isEmpty {
                    HStack {
                        Button("在系统日历订阅") { store.subscribeCalendar() }.buttonStyle(.borderedProminent)
                        Button("复制订阅地址") { store.copyCalendarURL() }
                    }.disabled(!store.canUseCalendarLink)
                }
                if !store.calendarStatus.isEmpty {
                    Text(store.calendarStatus).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Label("本机日历订阅", systemImage: "calendar.badge.clock")
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.pine)
            }
            Section {
                HStack {
                    Button("立即备份") { store.createBackup() }
                    Button("在访达中显示") { store.showBackups() }
                    Spacer()
                    Text("\(store.backups.count) 份").monospacedDigit().foregroundStyle(.secondary)
                }
                if !store.backupStatus.isEmpty {
                    Text(store.backupStatus).font(.callout).foregroundStyle(.secondary)
                }
                ForEach(store.backups.prefix(showAll ? store.backups.count : 4)) { backup in
                    HStack {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.pine)
                        Text(backup.date, format: .dateTime.year().month().day().hour().minute().second()).monospacedDigit()
                        Text(ByteCountFormatter.string(fromByteCount: Int64(backup.size), countStyle: .file))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复…") { store.restoreBackup(backup) }
                    }.help(backup.url.lastPathComponent)
                }
                if store.backups.count > 4 {
                    Button(showAll ? "仅显示最近 4 份" : "查看全部备份") { showAll.toggle() }.buttonStyle(.link)
                }
            } header: {
                Label("本地备份", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.pine)
            }

            Section {
                HStack {
                    Button("导出偏好…") { store.exportPreferences() }
                    Button("导入偏好…") { store.importPreferences() }
                }
                Text("偏好文件包含关注、收藏、个人日程和提醒设置。导入会替换现有偏好，请妥善保管。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Label("手动迁移", systemImage: "arrow.left.arrow.right")
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.pine)
            }
        }
        .formStyle(.grouped).foregroundStyle(SettingsPalette.ink)
        .scrollContentBackground(.hidden)
    }
}
