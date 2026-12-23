import SwiftUI
import UserNotifications

enum SettingsPane: String, CaseIterable, Identifiable {
    case catalog = "会议库"
    case filters = "筛选规则"
    case reminders = "提醒与显示"
    case updates = "软件更新"
    case about = "关于"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .catalog: return "checklist"
        case .filters: return "line.3.horizontal.decrease.circle"
        case .reminders: return "bell.badge"
        case .updates: return "arrow.triangle.2.circlepath"
        case .about: return "info.circle"
        }
    }

    var subtitle: String {
        switch self {
        case .catalog: return "不用背会议缩写——按 CCF 级别与 10 大学科可视化勾选你想追踪的会议。"
        case .filters: return "按 CCF 级别、学科领域、截止类型与关键词做精细规则组合。"
        case .reminders: return "管理开机自启、菜单栏样式、系统通知与桌面小组件。"
        case .updates: return "获取新功能和修复，保留现有会议偏好与收藏。"
        case .about: return "纯原生 macOS 会议截止提醒，让每一次投稿都从容一点。"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: DataStore
    @ObservedObject private var updater = SoftwareUpdateStatus.shared
    @State private var selection: SettingsPane?

    init(store: DataStore, initialPane: SettingsPane = .catalog) {
        self.store = store
        _selection = State(initialValue: initialPane)
    }

    private func catalogCount(_ count: Int, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(String(count)).font(.system(size: 21, weight: .medium, design: .serif))
                .monospacedDigit().foregroundStyle(Color.pine)
            Text(label).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func sidebarArtwork(_ next: ConferenceItem?) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let next {
                ConferenceLandscape(conference: next.conference)
            } else {
                SummitArt()
            }
            LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 7) {
                if let next {
                    Label("下一项截止", systemImage: "clock").font(.system(size: 11, weight: .medium))
                    Text(next.conference).font(.system(size: 20, weight: .bold, design: .serif))
                        .lineLimit(1).minimumScaleFactor(0.62)
                    Text(next.displayType + "  ·  " + next.remaining(now: store.now))
                        .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(Color.moon).lineLimit(1).minimumScaleFactor(0.85)
                } else {
                    Text("会议截止提醒").font(.system(size: 12, weight: .medium))
                    Text("v" + updater.currentVersion).font(.system(size: 10, design: .monospaced))
                }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 3)
            .padding(20)
        }
        .frame(width: 194, height: 238)
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                     .init(color: .black, location: 0.35)], startPoint: .top, endPoint: .bottom))
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        let deadlines = store.filteredItems()
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    SummitMark()
                    Text("CCF DDL").font(.system(size: 19, weight: .bold, design: .serif))
                }.padding(.leading, 15).padding(.top, 26).padding(.bottom, 24)
                ForEach(SettingsPane.allCases) { pane in
                    let active = selection == pane
                    Button { selection = pane } label: {
                        HStack(spacing: 10) {
                            Image(systemName: pane.symbol).frame(width: 18)
                            Text(pane.rawValue)
                            Spacer(minLength: 0)
                            if pane == .catalog && store.preferences.hasSelection {
                                Text("\(store.preferences.included_conferences.count)")
                                    .font(.system(size: 11, design: .monospaced))
                            }
                            if pane == .updates && updater.hasUpdate {
                                Circle().fill(.orange).frame(width: 7, height: 7).accessibilityLabel("有新版本")
                            }
                        }
                        .font(.system(size: 13, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? Color.accentInk : .primary)
                        .padding(.horizontal, 13).frame(height: 38)
                        .background(active ? Color.pine : .clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                sidebarArtwork(deadlines.first).padding(.horizontal, -12)
            }
            .padding(.horizontal, 12)
            .frame(width: 194)
            .background(Color.pine.opacity(0.045))
            Divider()
            let pane = selection ?? .catalog
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(pane.rawValue).font(.system(size: 24, weight: .bold))
                        if pane != .catalog {
                            Text(pane.subtitle).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if pane == .catalog {
                        Spacer()
                        catalogCount(store.catalog.count, "会议")
                        Divider().frame(height: 22)
                        catalogCount(store.preferences.included_conferences.count, "已关注")
                        Divider().frame(height: 22)
                        catalogCount(deadlines.count, "待截止")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 23)
                .padding(.bottom, 17)

                if updater.hasUpdate && pane != .updates {
                    Button { selection = .updates } label: {
                        HStack {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("新版本 " + (updater.latestVersion ?? "") + " 可用")
                            Spacer()
                            Text("查看更新").fontWeight(.semibold)
                            Image(systemName: "chevron.right")
                        }
                        .font(.callout)
                        .padding(12)
                        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
                }

                switch pane {
                case .catalog: ConferenceCatalogView(store: store)
                case .filters: FilterSettingsView(store: store, onOpenCatalog: { selection = .catalog })
                case .reminders: ReminderSettingsView(store: store)
                case .updates: SoftwareUpdateSettingsView(store: store, updater: updater)
                case .about: AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 820, idealWidth: 900, minHeight: 640, idealHeight: 720)
        .background(Color.paper)
        .tint(Color.pine)
        .onChange(of: store.preferences) { _, _ in
            store.savePreferences()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ccfShowFilters)) { _ in
            selection = .filters
        }
        .onReceive(NotificationCenter.default.publisher(for: .ccfOpenCatalog)) { _ in
            selection = .catalog
        }
    }
}

private var appIcon: some View {
    Group {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().scaledToFit()
        } else {
            Image(systemName: "calendar.badge.clock").resizable().scaledToFit()
        }
    }
}

// MARK: - 筛选规则页

struct FilterSettingsView: View {
    @ObservedObject var store: DataStore
    var onOpenCatalog: () -> Void

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    statistic("会议库总数", value: store.catalog.count, symbol: "books.vertical", tint: .purple)
                    statistic("未来待投", value: store.filteredItems().count, symbol: "calendar", tint: .blue)
                    statistic("临近截止", value: store.upcomingItems().count, symbol: "flame.fill", tint: .orange)
                    statistic("已收藏", value: store.starredItems().count, symbol: "star.fill", tint: .yellow)
                }
                .padding(.vertical, 4)
            }

            Section("会议级别") {
                HStack(spacing: 20) {
                    ForEach(DataStore.allCCFLevels, id: \.self) { level in
                        Toggle("CCF " + level, isOn: listBinding(level, path: \.ccf_levels))
                    }
                }
                Toggle("包含未评级会议", isOn: $store.preferences.include_no_ccf)
                Text("级别全部取消时表示不限制 A/B/C。未评级会议由上方开关单独控制。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LazyVGrid(
                    columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(CCFDomain.all) { domain in
                        Toggle(isOn: listBinding(domain.abbr, path: \.categories)) {
                            HStack(spacing: 5) {
                                Text(domain.abbr)
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(domain.shortName)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)

                if !store.preferences.categories.isEmpty {
                    Button("清空学科限制（关注全部 10 大领域）") {
                        store.preferences.categories.removeAll()
                    }
                    .font(.caption)
                }
            } header: {
                Text("CCF 学科领域")
            } footer: {
                Text("全部不勾选表示不限学科领域；勾选一个或多个后仅保留对应领域的会议。")
            }

            Section {
                LazyVGrid(
                    columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(DataStore.allDeadlineTypes, id: \.self) { type in
                        Toggle(ConferenceItem.localizedDeadlineType(type), isOn: listBinding(type, path: \.deadline_types))
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("截止类型")
            } footer: {
                Text("各会议的主论文截稿（如 ICML / CVPR / ACL Deadline）均归入“论文投稿”。")
            }

            Section {
                TagChipEditor(tags: $store.preferences.keywords, placeholder: "输入关键词后按回车，如：NLP、Vision、LLM")
            } header: {
                Text("研究方向 / 关键词")
            } footer: {
                Text("匹配会议名、全称、研究领域或轮次备注，命中任意一项即可。留空表示不限。")
            }

            Section {
                HStack {
                    Text("不知道会议缩写？可直接按领域和级别勾选。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        onOpenCatalog()
                    } label: {
                        Label("打开会议库勾选…", systemImage: "checklist")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                TagChipEditor(tags: $store.preferences.included_conferences, placeholder: "也可手动输入会议简称后按回车，如：CVPR、ACL")
            } header: {
                Text("只关注这些会议（白名单）")
            } footer: {
                Text("关注后仅显示所选会议，忽略级别、学科、关键词和排除名单。截止类型和隐藏设置仍生效。")
            }

            Section("排除这些会议（黑名单）") {
                TagChipEditor(tags: $store.preferences.excluded_conferences, placeholder: "输入不希望提醒的会议简称，或在会议库切换到“排除”勾选")
            }

            if !store.preferences.hidden_ids.isEmpty {
                Section("已隐藏条目") {
                    HStack {
                        Text("已手动隐藏 \(store.preferences.hidden_ids.count) 条截止日期")
                        Spacer()
                        Button("恢复全部") {
                            store.restoreAllHiddenItems()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func listBinding(_ value: String, path: WritableKeyPath<Preferences, [String]>) -> Binding<Bool> {
        Binding(
            get: { store.preferences[keyPath: path].contains(value) },
            set: { enabled in
                store.preferences[keyPath: path].removeAll { $0 == value }
                if enabled { store.preferences[keyPath: path].append(value) }
            }
        )
    }

    private func statistic(_ title: String, value: Int, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
            }
            Text("\(value)")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - 提醒与显示页

struct ReminderSettingsView: View {
    @ObservedObject var store: DataStore

    var body: some View {
        Form {
            Section("启动与常驻") {
                Toggle("登录 macOS 时自动启动", isOn: launchAtLoginBinding)
                if !store.launchAtLoginMessage.isEmpty {
                    HStack {
                        Text(store.launchAtLoginMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("打开登录项设置") { store.openLoginItemsSettings() }
                            .font(.caption)
                            .buttonStyle(.link)
                    }
                }
            }

            Section("顶部菜单栏") {
                Picker("状态栏展示样式", selection: menuBarModeBinding) {
                    ForEach(MenuBarDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Stepper(value: $store.preferences.max_menu_items, in: 1...50) {
                    LabeledContent("临近列表最多展示", value: "\(store.preferences.max_menu_items) 条")
                }
                Text("左键点击菜单栏图标打开现代倒计时面板，右键打开快捷菜单。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("系统通知提醒") {
                Stepper(value: $store.preferences.remind_days_ahead, in: 1...180) {
                    LabeledContent("提前提醒窗口", value: "\(store.preferences.remind_days_ahead) 天")
                }
                Toggle("每日推送临近截止提醒", isOn: $store.preferences.notify_daily)
                DatePicker("每日提醒时间", selection: timeBinding, displayedComponents: .hourAndMinute)
                    .disabled(!store.preferences.notify_daily)

                HStack(spacing: 12) {
                    Button("发送测试通知") {
                        store.sendTestNotification()
                    }
                    if store.notificationStatus == .denied {
                        Label("系统通知权限已关闭", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("前往系统设置开启") {
                            store.openSystemNotificationSettings()
                        }
                        .font(.caption)
                    } else {
                        Text("使用原生系统通知中心排期，点击通知可直达会议官网。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("原生桌面小组件") {
                Toggle("小组件仅展示已收藏会议", isOn: $store.preferences.widget_starred_only)
                Label("小 / 中 / 大三种尺寸 · 点击会议直达官网", systemImage: "rectangle.3.group")
                    .font(.callout)
                Text("桌面右键 → 编辑小组件 → 搜索 CCF。开启“仅展示已收藏”后若暂无收藏，会自动回退到符合筛选条件的未来会议。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("会议数据同步") {
                LabeledContent("最近更新", value: formattedDate(store.lastFetchedDate))
                HStack(spacing: 10) {
                    Button(store.isUpdating ? "正在更新…" : "立即更新会议数据") {
                        store.runUpdateNow(userInitiated: true)
                    }
                    .disabled(store.isUpdating)
                    if store.isUpdating { ProgressView().controlSize(.small) }
                }
                if !store.updateMessage.isEmpty {
                    Text(store.updateMessage)
                        .font(.caption)
                        .foregroundStyle(store.lastUpdateFailed ? .red : .secondary)
                }
                Text("纯原生网络引擎会在启动、系统唤醒、网络恢复及每 6 小时自动刷新，无需 Python 环境。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { store.launchAtLoginEnabled },
            set: { store.setLaunchAtLogin($0) }
        )
    }

    private var menuBarModeBinding: Binding<MenuBarDisplayMode> {
        Binding(
            get: { store.preferences.menuBarMode },
            set: { store.preferences.menuBarMode = $0 }
        )
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(
                    hour: store.preferences.notify_hour,
                    minute: store.preferences.notify_minute
                )) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                store.preferences.notify_hour = parts.hour ?? 9
                store.preferences.notify_minute = parts.minute ?? 0
            }
        )
    }
}

// MARK: - 软件更新页

struct SoftwareUpdateSettingsView: View {
    @ObservedObject var store: DataStore
    @ObservedObject var updater: SoftwareUpdateStatus
    @AppStorage("automaticallyCheckForUpdates") private var automatic = true

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    appIcon.frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("CCF 会议截止提醒").font(.headline)
                        Text("当前版本 v" + updater.currentVersion).foregroundStyle(.secondary)
                        Label(
                            updater.hasUpdate ? "有新版本 \(updater.latestVersion ?? "") 可用" : "稳定版更新",
                            systemImage: updater.hasUpdate ? "arrow.down.circle.fill" : "checkmark.shield"
                        )
                        .font(.caption)
                        .foregroundStyle(updater.hasUpdate ? Color.orange : Color.secondary)
                    }
                }
                .padding(.vertical, 8)

                Text(updater.message).font(.callout)

                HStack(spacing: 12) {
                    Button(updater.isChecking ? "正在检查…" : "检查更新") {
                        NotificationCenter.default.post(name: .ccfCheckSoftwareUpdate, object: nil)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(updater.isChecking)

                    if updater.isChecking { ProgressView().controlSize(.small) }
                    if let url = updater.downloadPage {
                        Link(updater.hasUpdate ? "下载新版本" : "查看发布记录", destination: url)
                    }
                }

                if let checked = updater.lastChecked {
                    LabeledContent("上次检查") {
                        Text(checked, format: .dateTime.month().day().hour().minute())
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("自动检查并提醒新版本", isOn: $automatic)
                if let skipped = store.preferences.skipped_release_version, !skipped.isEmpty {
                    HStack {
                        Text("已跳过自动弹窗版本：\(skipped)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复提醒") {
                            store.preferences.skipped_release_version = nil
                        }
                        .font(.caption)
                    }
                }
                Text("应用运行时每天检查一次。发现新稳定版会主动提示，并在设置侧栏与菜单栏面板中标记。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("主动提醒")
            }

            if updater.hasUpdate && !updater.notes.isEmpty {
                Section("新版本内容") {
                    Text(String(updater.notes.prefix(2400)))
                        .font(.callout)
                        .textSelection(.enabled)
                }
            }

            Section("如何更新") {
                Text("打开下载页 → 下载 ZIP → 退出应用 → 将新版替换到原安装位置 → 重新启动。")
                Text("你的筛选设置、收藏和会议缓存均完整保留；旧版小组件外观未刷新时，可移除后重新添加。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 关于页

struct AboutView: View {
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    appIcon.frame(width: 80, height: 80)
                    Text("CCF 会议截止提醒").font(.title2.bold())
                    Text("在菜单栏和桌面查看会议倒计时。每场会议都有固定的山景，可收藏重要日期、加入日历或设置提醒。")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }

            Section("项目") {
                Link("GitHub 项目与使用说明", destination: URL(string: "https://github.com/lw1912190101/CCFDDLReminder")!)
                Link("反馈问题或建议", destination: URL(string: "https://github.com/lw1912190101/CCFDDLReminder/issues")!)
                Link("会议数据来源：ccfddl.com", destination: URL(string: "https://ccfddl.com")!)
            }

            Section("数据与隐私") {
                Text("会议偏好、收藏与缓存全部保存在本机，无需任何外部脚本或第三方依赖。投稿前请务必以会议官网公布的最终截止时间为准。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 标签芯片编辑器

struct TagChipEditor: View {
    @Binding var tags: [String]
    var placeholder: String

    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !tags.isEmpty {
                TagFlowLayout(spacing: 6) {
                    ForEach(tags, id: \.self) { tag in
                        HStack(spacing: 4) {
                            Text(tag)
                                .font(.system(size: 12, weight: .medium))
                            Button {
                                tags.removeAll { $0 == tag }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                        .foregroundStyle(.primary)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(placeholder, text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(commitDraft)
                    .onChange(of: draft) { _, value in
                        if value.contains(",") || value.contains("，") || value.contains("\n") {
                            commitDraft()
                        }
                    }

                Button("添加", action: commitDraft)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if !tags.isEmpty {
                    Button("清空") {
                        tags.removeAll()
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func commitDraft() {
        let pieces = draft
            .components(separatedBy: CharacterSet(charactersIn: ",，\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !pieces.isEmpty else {
            draft = ""
            return
        }
        var updated = tags
        for piece in pieces {
            if !updated.contains(where: { $0.caseInsensitiveCompare(piece) == .orderedSame }) {
                updated.append(piece)
            }
        }
        tags = updated
        draft = ""
    }
}

/// 原生 SwiftUI 流式换行布局（macOS 14+）
private struct TagFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 480
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private func formattedDate(_ date: Date?) -> String {
    guard let date = date else { return "尚未获取数据" }
    return date.formatted(.dateTime.month().day().hour().minute())
}
