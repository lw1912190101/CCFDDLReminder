import SwiftUI

private enum SettingsPane: String, CaseIterable, Identifiable {
    case filters = "会议筛选", reminders = "提醒与显示", updates = "软件更新", about = "关于"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .filters: return "line.3.horizontal.decrease.circle"
        case .reminders: return "bell.badge"
        case .updates: return "arrow.triangle.2.circlepath"
        case .about: return "info.circle"
        }
    }
    var subtitle: String {
        switch self {
        case .filters: return "只关注与你研究相关的会议和投稿节点。"
        case .reminders: return "设置提醒时间，随时掌握临近的截止日期。"
        case .updates: return "获取新功能和修复，保留现有会议偏好。"
        case .about: return "让每一次投稿，都从容一点。"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: DataStore
    @ObservedObject private var updater = SoftwareUpdateStatus.shared
    @State private var selection: SettingsPane? = .filters

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    appIcon.frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("CCF DDL").font(.headline)
                        Text("会议截止提醒").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 16).padding(.top, 20)
                List(selection: $selection) {
                    ForEach(SettingsPane.allCases) { pane in
                        HStack {
                            Label(pane.rawValue, systemImage: pane.symbol)
                            Spacer()
                            if pane == .updates && updater.hasUpdate {
                                Circle().fill(.orange).frame(width: 7, height: 7).accessibilityLabel("有新版本")
                            }
                        }.tag(pane)
                    }
                }.listStyle(.sidebar)
                Text("v" + updater.currentVersion).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 20).padding(.bottom, 16)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 230)
        } detail: {
            let pane = selection ?? .filters
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(pane.rawValue).font(.system(size: 26, weight: .bold))
                    Text(pane.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 16)
                if updater.hasUpdate && pane != .updates {
                    Button { selection = .updates } label: {
                        HStack {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("新版本 " + (updater.latestVersion ?? "") + " 可用")
                            Spacer()
                            Text("查看更新").fontWeight(.semibold)
                            Image(systemName: "chevron.right")
                        }.font(.callout).padding(12)
                            .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).padding(.horizontal, 24).padding(.bottom, 8)
                }
                switch pane {
                case .filters: FilterSettingsView(store: store)
                case .reminders: ReminderSettingsView(store: store)
                case .updates: SoftwareUpdateSettingsView(updater: updater)
                case .about: AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 760, idealWidth: 820, minHeight: 600, idealHeight: 700)
        .onChange(of: store.preferences) { old, new in
            store.savePreferences()
            if old.notify_hour != new.notify_hour || old.notify_minute != new.notify_minute {
                store.installLaunchAgent()
            }
        }
    }
}

private var appIcon: some View {
    Group {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().scaledToFit()
        } else { Image(systemName: "calendar.badge.clock").resizable().scaledToFit() }
    }
}

struct FilterSettingsView: View {
    @ObservedObject var store: DataStore
    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    statistic("已缓存", value: store.items.count)
                    statistic("符合筛选", value: store.filteredItems().count)
                    statistic("临近截止", value: store.upcomingItems().count)
                }.padding(.vertical, 6)
            }
            Section("会议级别") {
                HStack(spacing: 20) {
                    ForEach(DataStore.allCCFLevels, id: \.self) { level in
                        Toggle("CCF " + level, isOn: listBinding(level, path: \.ccf_levels))
                    }
                }
                Toggle("包含未评级会议", isOn: $store.preferences.include_no_ccf)
                Text("级别全部取消时表示不限制 A/B/C。未评级会议由上方开关控制。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("截止类型") {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 12) {
                    ForEach(DataStore.allDeadlineTypes, id: \.self) { type in
                        Toggle(deadlineTypeName(type), isOn: listBinding(type, path: \.deadline_types))
                    }
                }.padding(.vertical, 4)
            }
            Section {
                KeywordEditor(keywords: $store.preferences.keywords, placeholder: "如：AI, NLP, 机器学习")
            } header: { Text("研究方向 / 关键词") } footer: {
                Text("匹配会议名称或研究类别；任一关键词命中即可。留空表示不限。")
            }
            Section {
                KeywordEditor(keywords: $store.preferences.included_conferences, placeholder: "如：ACL, CVPR, SIGIR")
            } header: { Text("只关注这些会议") } footer: {
                Text("留空表示不限。设置后仅保留名单中的会议，并优先于排除名单。")
            }
            Section("排除这些会议") {
                KeywordEditor(keywords: $store.preferences.excluded_conferences, placeholder: "输入不希望提醒的会议名")
            }
        }.formStyle(.grouped)
    }
    private func listBinding(_ value: String, path: WritableKeyPath<Preferences, [String]>) -> Binding<Bool> {
        Binding(get: { store.preferences[keyPath: path].contains(value) }, set: { enabled in
            store.preferences[keyPath: path].removeAll { $0 == value }
            if enabled { store.preferences[keyPath: path].append(value) }
        })
    }
    private func statistic(_ title: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(value)").font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ReminderSettingsView: View {
    @ObservedObject var store: DataStore
    var body: some View {
        Form {
            Section("截止提醒") {
                Stepper(value: $store.preferences.remind_days_ahead, in: 1...90) {
                    LabeledContent("提前提醒", value: "\(store.preferences.remind_days_ahead) 天")
                }
                Toggle("每日推送截止提醒", isOn: $store.preferences.notify_daily)
                DatePicker("提醒时间", selection: timeBinding, displayedComponents: .hourAndMinute)
                    .disabled(!store.preferences.notify_daily)
                Text("按本机时间发送通知；请在系统设置中允许本应用的通知。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("菜单栏") {
                Stepper(value: $store.preferences.max_menu_items, in: 1...30) {
                    LabeledContent("最多显示", value: "\(store.preferences.max_menu_items) 条截止日期")
                }
            }
            Section("原生桌面小组件") {
                Label("小 / 中 / 大三种尺寸", systemImage: "rectangle.3.group")
                Text("桌面右键 → 编辑小组件 → 搜索 CCF。小组件跟随会议筛选，支持系统透明及深浅色外观。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("会议数据") {
                LabeledContent("最近更新", value: formattedDate(store.lastFetchedAt))
                HStack {
                    Button(store.isUpdating ? "正在更新…" : "立即更新会议数据") { store.runUpdateNow() }
                        .disabled(store.isUpdating)
                    if store.isUpdating { ProgressView().controlSize(.small) }
                }
                if !store.updateMessage.isEmpty { Text(store.updateMessage).font(.caption).foregroundStyle(.secondary) }
                Text("会议数据每天自动更新。此处更新截止日期；应用版本更新请前往“软件更新”。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
    private var timeBinding: Binding<Date> {
        Binding(get: {
            Calendar.current.date(from: DateComponents(hour: store.preferences.notify_hour, minute: store.preferences.notify_minute)) ?? Date()
        }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            store.preferences.notify_hour = parts.hour ?? 9
            store.preferences.notify_minute = parts.minute ?? 0
        })
    }
}

struct SoftwareUpdateSettingsView: View {
    @ObservedObject var updater: SoftwareUpdateStatus
    @AppStorage("automaticallyCheckForUpdates") private var automatic = true
    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    appIcon.frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("CCF 会议截止提醒").font(.headline)
                        Text("当前版本 " + updater.currentVersion).foregroundStyle(.secondary)
                        Label(updater.hasUpdate ? "有新版本可用" : "稳定版更新", systemImage: updater.hasUpdate ? "arrow.down.circle.fill" : "checkmark.shield")
                            .font(.caption).foregroundStyle(updater.hasUpdate ? Color.orange : Color.secondary)
                    }
                }.padding(.vertical, 8)
                Text(updater.message).font(.callout)
                HStack(spacing: 12) {
                    Button(updater.isChecking ? "正在检查…" : "检查更新") {
                        NotificationCenter.default.post(name: .init("CCFCheckSoftwareUpdate"), object: nil)
                    }.buttonStyle(.borderedProminent).disabled(updater.isChecking)
                    if updater.isChecking { ProgressView().controlSize(.small) }
                    if let url = updater.downloadPage {
                        Link(updater.hasUpdate ? "下载新版本" : "查看发布记录", destination: url)
                    }
                }
                if let checked = updater.lastChecked {
                    LabeledContent("上次检查") { Text(checked, format: .dateTime.month().day().hour().minute()) }
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("自动检查并提醒新版本", isOn: $automatic)
                Text("应用运行时每天检查一次。发现新稳定版会主动弹出提醒，并在设置侧栏标记更新；网络失败时静默重试。")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("主动提醒") }
            if updater.hasUpdate && !updater.notes.isEmpty {
                Section("新版本内容") { Text(String(updater.notes.prefix(2400))).font(.callout).textSelection(.enabled) }
            }
            Section("如何更新") {
                Text("打开下载页 → 下载 ZIP → 退出应用 → 将新版替换到原安装位置 → 重新启动。")
                Text("你的筛选设置和会议缓存会保留。更新检查不会自动下载或安装；旧版小组件外观未刷新时，可移除后重新添加。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

struct AboutView: View {
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    appIcon.frame(width: 80, height: 80)
                    Text("CCF 会议截止提醒").font(.title2.bold())
                    Text("把关注的会议放在眼前，不错过下一次投稿。原生桌面小组件、菜单栏倒计时与每日截止提醒，让研究安排更清楚。")
                        .foregroundStyle(.secondary)
                }.padding(.vertical, 8)
            }
            Section("项目") {
                Link("GitHub 项目与使用说明", destination: URL(string: "https://github.com/lw1912190101/CCFDDLReminder")!)
                Link("反馈问题或建议", destination: URL(string: "https://github.com/lw1912190101/CCFDDLReminder/issues")!)
                Link("会议数据来源：ccfddl.com", destination: URL(string: "https://ccfddl.com")!)
            }
            Section("数据与隐私") {
                Text("会议偏好与缓存保存在本机。软件更新检查只向 GitHub 请求公开版本信息。投稿前请以会议官网公布的截止时间为准。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

struct KeywordEditor: View {
    @Binding var keywords: [String]
    var placeholder: String
    @State private var text = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(2...3).textFieldStyle(.plain)
            Text("多个条目用逗号或换行分隔").font(.caption2).foregroundStyle(.secondary)
        }.onAppear { text = keywords.joined(separator: ", ") }
            .onChange(of: text) { _, value in
                keywords = value.components(separatedBy: CharacterSet(charactersIn: ",，\n"))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            }
    }
}

private func deadlineTypeName(_ type: String) -> String {
    ["Paper Submission": "论文投稿", "Abstract Deadline": "摘要提交", "Rebuttal": "作者答辩", "Notification": "录用通知", "Conference Opening": "会议开幕", "Camera Ready": "终稿提交", "Workshop": "研讨会", "Deadline": "其他截止", "Other": "其他"][type] ?? type
}

private func formattedDate(_ value: String?) -> String {
    guard let value = value else { return "尚未获取数据" }
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = parser.date(from: value) ?? ISO8601DateFormatter().date(from: value) else { return "尚未获取数据" }
    return date.formatted(.dateTime.month().day().hour().minute())
}
