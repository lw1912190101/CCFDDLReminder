import SwiftUI
import UserNotifications

// Neutral surfaces and semantic colors are shared by the library, discovery and calendar pages.
enum SettingsPalette {
    private static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }

    static let ink = color(0x183831, 0xe3f1ed)
    static let secondary = color(0x596963, 0xacbdb7)
    static let surface = color(0xfffefa, 0x203233)
    static let rail = color(0xeaf0eb, 0x142729)
    static let muted = color(0xe7eeea, 0x223a39)
    static let bronze = color(0x995222, 0xf4bf87)
    static let indigo = color(0x4a6089, 0xa9c4ed)
    static let sun = color(0xdb854a, 0xecc88d)
    static let line = ink.opacity(0.115)

    static func rank(_ level: String?) -> Color {
        switch level {
        case "A", "T1": return .pine
        case "B", "T2": return indigo
        case "C", "T3": return bronze
        default: return secondary
        }
    }
}

extension View {
    func settingsSurface(_ radius: CGFloat = 12, focused: Bool = false) -> some View {
        background(SettingsPalette.surface, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius)
                .strokeBorder(focused ? Color.pine.opacity(0.75) : SettingsPalette.line, lineWidth: focused ? 1.4 : 0.8))
    }

    func settingsChip(_ tint: Color) -> some View {
        font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(tint).fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tint.opacity(0.095), in: RoundedRectangle(cornerRadius: 5))
    }
}

struct SettingsFilterStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? Color.pine : SettingsPalette.secondary.opacity(0.75))
                    .font(.system(size: 13, weight: .medium))
                configuration.label.font(.system(size: 12, weight: configuration.isOn ? .semibold : .regular))
                    .foregroundStyle(configuration.isOn ? Color.pine : SettingsPalette.secondary)
            }.frame(height: 25).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

struct SettingsTabs<Value: Hashable>: View {
    let choices: [Value]
    @Binding var selected: Value
    let label: (Value) -> String
    @State private var hovered: Value?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.self) { choice in
                let active = selected == choice
                Button { selected = choice } label: {
                    Text(label(choice))
                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? Color.accentInk : SettingsPalette.ink)
                        .lineLimit(1).minimumScaleFactor(0.83)
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .background(active ? Color.pine : Color.pine.opacity(hovered == choice ? 0.09 : 0),
                                    in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                    .onHover { over in hovered = over ? choice : nil }
            }
        }
        .padding(3)
        .background(SettingsPalette.muted, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Scale the hand-drawn ridges to their frame without stretching the sun or birds.
private struct HeaderRidges: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: w * x, y: h * y) }
            let sun = CGRect(x: w * 0.68 - 11, y: h * 0.31 - 11, width: 22, height: 22)
            context.fill(Path(ellipseIn: sun), with: .color(SettingsPalette.sun.opacity(0.70)))
            if scheme == .dark {
                context.fill(Path(ellipseIn: sun.offsetBy(dx: -6, dy: -4)), with: .color(Color.paper))
            }
            func ridge(_ coords: [(CGFloat, CGFloat)], opacity: Double) {
                var path = Path()
                path.move(to: point(0, 1))
                for (x, y) in coords { path.addLine(to: point(x, y)) }
                path.addLine(to: point(1, 1))
                path.closeSubpath()
                context.fill(path, with: .color(Color.pine.opacity(opacity)))
            }
            ridge([(0.06,0.91),(0.18,0.66),(0.23,0.67),(0.30,0.46),(0.34,0.52),(0.44,0.26),
                   (0.47,0.33),(0.50,0.29),(0.60,0.56),(0.65,0.46),(0.70,0.52),(0.78,0.35),
                   (0.82,0.41),(0.89,0.21),(0.96,0.35),(1,0.27)], opacity: 0.10)
            ridge([(0.12,0.9),(0.21,0.72),(0.26,0.79),(0.37,0.57),(0.42,0.64),(0.50,0.51),
                   (0.57,0.67),(0.61,0.63),(0.70,0.74),(0.78,0.56),(0.82,0.57),(0.88,0.45),
                   (0.91,0.49),(1,0.32)], opacity: 0.13)
            ridge([(0.28,0.95),(0.39,0.79),(0.41,0.79),(0.46,0.72),(0.59,0.86),(0.69,0.8),
                   (0.76,0.74),(0.81,0.78),(0.9,0.62),(0.96,0.57),(1,0.48)], opacity: 0.16)
            for (x, y, scale) in [(0.18,0.42,0.8),(0.23,0.31,1.0),(0.26,0.39,0.6)] {
                let center = point(x, y)
                var wings = Path()
                wings.move(to: CGPoint(x: center.x - 5 * scale, y: center.y - 2 * scale))
                wings.addQuadCurve(to: center, control: CGPoint(x: center.x - 2, y: center.y - 2 * scale))
                wings.addQuadCurve(to: CGPoint(x: center.x + 5 * scale, y: center.y - 3 * scale),
                                   control: CGPoint(x: center.x + 1, y: center.y - 2 * scale))
                context.stroke(wings, with: .color(Color.pine.opacity(0.56)), lineWidth: 1.05)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case catalog = "会议库"
    case journals = "期刊库"
    case issues = "特刊发现"
    case calendar = "截止日历"
    case personal = "个人日程"
    case filters = "筛选规则"
    case appearance = "外观"
    case widgets = "桌面小组件"
    case reminders = "提醒与显示"
    case sync = "备份与同步"
    case updates = "软件更新"
    case about = "关于"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .issues: return "newspaper"
        case .calendar: return "calendar"
        case .widgets: return "rectangle.3.group"
        case .sync: return "externaldrive.badge.icloud"
        case .catalog: return "checklist"
        case .journals: return "books.vertical"
        case .appearance: return "paintpalette"
        case .personal: return "calendar.badge.plus"
        case .filters: return "line.3.horizontal.decrease.circle"
        case .reminders: return "bell.badge"
        case .updates: return "arrow.triangle.2.circlepath"
        case .about: return "info.circle"
        }
    }

    var subtitle: String {
        switch self {
        case .issues: return "关注期刊或收藏单篇征稿，即可加入日程。"
        case .calendar: return "按本地日期查看会议、期刊和个人日程。"
        case .widgets: return "右键桌面，选择“编辑小组件”，搜索 CCF。"
        case .sync: return "管理偏好同步、备份、恢复与本机日历订阅。"
        case .catalog: return "按级别与领域筛选会议。"
        case .journals: return "按领域浏览期刊，关注常用刊物，手动添加特刊截止。"
        case .appearance: return "同步设置菜单栏、侧栏和小组件的封面。"
        case .personal: return "管理个人截止、手动添加的特刊及本地改期。"
        case .filters: return "按级别、学科、截止类型与关键词筛选。"
        case .reminders: return "管理开机自启、菜单栏和通知。"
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

    private var showUpdate: Bool {
        updater.hasUpdate && store.preferences.skipped_release_version != updater.latestVersion
    }

    @State private var hovering: SettingsPane?
    private func catalogCount(_ count: Int, _ label: String) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(String(count)).font(.system(size: 20, weight: .semibold, design: .serif))
                .monospacedDigit().foregroundStyle(Color.pine)
            Text(label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(SettingsPalette.secondary)
        }.fixedSize().accessibilityElement(children: .combine)
    }

    private func heading(_ pane: SettingsPane, _ deadlines: [ConferenceItem]) -> some View {
        let stats = pane == .catalog || pane == .journals
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(pane.rawValue)
                    .font(.custom("STSongti-SC-Bold", size: 26))
                    .foregroundStyle(SettingsPalette.ink).tracking(1)
                if !stats {
                    Text(pane.subtitle).font(.system(size: 11.5)).foregroundStyle(SettingsPalette.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if stats {
                HStack(spacing: 17) {
                    if pane == .catalog {
                        catalogCount(store.catalog.count, "会议")
                        Divider().frame(height: 25)
                        catalogCount(store.preferences.included_conferences.count, "已关注")
                        Divider().frame(height: 25)
                        catalogCount(deadlines.filter { !$0.isCustom && !$0.isIssue }.count, "待截止")
                    } else {
                        catalogCount(store.journals.count, "条记录")
                        Divider().frame(height: 25)
                        catalogCount(store.preferences.followed_journals.count, "已关注")
                        Divider().frame(height: 25)
                        catalogCount(deadlines.filter { $0.journal_id != nil }.count, "特刊待截止")
                    }
                }
            }
        }
        .padding(.horizontal, 24).frame(height: stats ? 75 : 82)
        .background(alignment: .bottomTrailing) {
            if !["minimal","solid"].contains(store.preferences.art_mode) {
                HeaderRidges()
                    .frame(width: stats ? 240 : 220, height: 64)
                    .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .leading, endPoint: .trailing))
                    .opacity(stats ? 0.83 : 0.88)
                    .padding(.trailing, stats ? 230 : 0)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                                 .init(color: .black, location: stats ? 0.30 : 0.82),
                                                 .init(color: .clear, location: stats ? 0.515 : 1)],
                                          startPoint: stats ? .leading : .top, endPoint: stats ? .trailing : .bottom))
            }
        }
        .padding(.bottom, 5)
    }

    private func sidebarArtwork(_ next: ConferenceItem?) -> some View {
        let minimal = store.preferences.art_mode == "minimal"
        let name = next?.displayConference ?? "CCF DDL"
        let parts = next?.journal_id == nil ? [name] : name.components(separatedBy: " · ")
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "clock")
                Text(next == nil ? "学术截止提醒" : "下一项截止")
                Spacer(minLength: 0)
                if let date = next?.deadlineDate {
                    Text(date, format: .dateTime.month(.twoDigits).day(.twoDigits))
                        .monospacedDigit().padding(.horizontal, 6).padding(.vertical, 3)
                        .background((minimal ? Color.pine : .black).opacity(minimal ? 0.10 : 0.34), in: Capsule())
                }
            }
            .font(.system(size: 10.5, weight: .semibold))
            Spacer(minLength: 0)
            Text(parts.first ?? name)
                .font(.system(size: 20, weight: .bold, design: .serif))
                .lineLimit(1).minimumScaleFactor(0.68)
            HStack(spacing: 6) {
                if let next {
                    Text(next.displayType).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    Text(next.remaining(now: store.now)).fontWeight(.semibold)
                        .monospacedDigit().foregroundStyle(minimal ? Color.pine : .moon).fixedSize()
                } else {
                    Text("v" + updater.currentVersion)
                }
            }.font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(minimal ? SettingsPalette.ink : .white)
        .shadow(color: .black.opacity(minimal ? 0 : 0.50), radius: 2, y: 1)
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background {
            if minimal { SettingsPalette.surface }
            else {
                ConferenceLandscape(conference: next?.conference ?? "ICML")
                LinearGradient(colors: [.black.opacity(0.26), .clear, .black.opacity(0.38)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(SettingsPalette.line))
        .help(name)
        .accessibilityElement(children: .combine)
    }

    private func navigationButton(_ pane: SettingsPane, height: CGFloat) -> some View {
        let active = selection == pane
        let count = pane == .catalog ? store.preferences.included_conferences.count
            : pane == .journals ? store.preferences.followed_journals.count : 0
        return Button { selection = pane } label: {
            HStack(spacing: 10) {
                Image(systemName: pane.symbol).frame(width: 19)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(active ? Color.accentInk : .pine)
                Text(pane.rawValue).font(.system(size: 13, weight: active ? .semibold : .regular))
                Spacer(minLength: 0)
                if count > 0 {
                    Text(String(count)).font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 7).frame(height: 18)
                        .background((active ? Color.accentInk : .pine).opacity(active ? 0.17 : 0.08), in: Capsule())
                }
                if pane == .updates && showUpdate {
                    Circle().fill(SettingsPalette.sun).frame(width: 7, height: 7).accessibilityLabel("有新版本")
                }
            }
            .foregroundStyle(active ? Color.accentInk : SettingsPalette.ink)
            .padding(.horizontal, 12).frame(height: height)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 9).fill(Color.pine)
                        .overlay(RoundedRectangle(cornerRadius: 9)
                            .fill(LinearGradient(colors: [.white.opacity(0.065), .black.opacity(0.055)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.12)))
                        .shadow(color: Color.black.opacity(0.11), radius: 3, y: 1.5)
                } else if hovering == pane {
                    RoundedRectangle(cornerRadius: 9).fill(Color.pine.opacity(0.075))
                }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        .onHover { over in hovering = over ? pane : nil }
    }

    private func sidebar(_ first: ConferenceItem?) -> some View {
        let headings: [SettingsPane: String] = [.catalog: "发现", .calendar: "日程", .appearance: "偏好", .updates: "应用"]
        return GeometryReader { geo in
            let row = min(35, max(27, (geo.size.height - 298) / 12))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 10) {
                    SummitMark(tint: .pine)
                    Text("CCF DDL").font(.system(size: 20, weight: .bold, design: .serif))
                        .foregroundStyle(SettingsPalette.ink).tracking(0.5)
                }.padding(.leading, 12).frame(height: 51)
                ForEach(SettingsPane.allCases) { pane in
                    if let group = headings[pane] {
                        HStack(spacing: 9) {
                            Text(group).tracking(1.5).font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(SettingsPalette.secondary)
                            Rectangle().fill(SettingsPalette.line).frame(height: 0.7)
                        }
                        .padding(.horizontal, 10).frame(height: 21)
                    }
                    navigationButton(pane, height: row)
                }
                Spacer(minLength: 6)
                sidebarArtwork(first)
                    .frame(height: max(98, min(194, geo.size.height - 12 * row - 178)))
            }
            .padding(.horizontal, 12).padding(.bottom, 12)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(width: 194)
        .background(SettingsPalette.rail)
    }

    var body: some View {
        let deadlines = store.filteredItems()
        HStack(spacing: 0) {
            sidebar(deadlines.first)
            Rectangle().fill(SettingsPalette.line).frame(width: 0.8)
            let pane = selection ?? .catalog
            VStack(alignment: .leading, spacing: 0) {
                heading(pane, deadlines)

                if showUpdate && pane != .updates {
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
                        .background(Color.pine.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
                }

                switch pane {
                case .issues: IssueDiscoveryView(store: store)
                case .sync: SyncSettingsView(store: store)
                case .widgets: WidgetSettingsView(store: store)
                case .calendar: DeadlineCalendarView(store: store)
                case .catalog: ConferenceCatalogView(store: store)
                case .journals: JournalCatalogView(store: store)
                case .appearance: AppearanceSettingsView(store: store)
                case .personal: PersonalScheduleView(store: store)
                case .filters: FilterSettingsView(store: store, onOpenCatalog: { selection = .catalog })
                case .reminders: ReminderSettingsView(store: store)
                case .updates: SoftwareUpdateSettingsView(store: store, updater: updater)
                case .about: AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 820, idealWidth: 900, minHeight: 604, idealHeight: 720)
        .background(Color.paper)
        .tint(Color.pine)
        .environment(\.landscapeStyle, LandscapeStyle(store.preferences, at: store.now))
        .onChange(of: store.preferences) { _, _ in
            store.savePreferences()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ccfShowFilters)) { _ in
            selection = .filters
        }
        .onReceive(NotificationCenter.default.publisher(for: .ccfOpenJournals)) { _ in
            selection = .journals
        }
        .onReceive(NotificationCenter.default.publisher(for: .ccfOpenIssues)) { _ in selection = .issues }
        .onReceive(NotificationCenter.default.publisher(for: .ccfOpenCalendar)) { _ in selection = .calendar }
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

// MARK: - 个人日程与跨平台配置

private struct PersonalScheduleView: View {
    @ObservedObject var store: DataStore
    @State private var editor: EditingTarget?
    private struct Removal {
        let id: String
        let change: DeadlineOverride
    }
    @State private var recordToRemove: Removal?

    private struct EditingTarget: Identifiable {
        let item: ConferenceItem?
        var id: String { item?.id ?? "new" }
    }

    var body: some View {
        Form {
            Section("自定义截止") {
                HStack {
                    Text("添加期刊、基金、答辩等个人日程。")
                    Spacer()
                    Button {
                        editor = EditingTarget(item: nil)
                    } label: {
                        Label("新增截止", systemImage: "plus")
                    }.buttonStyle(.borderedProminent)
                }
                ForEach(store.preferences.custom_deadlines.sorted { $0.deadline_ts < $1.deadline_ts }) { deadline in
                    scheduleRow(deadline.item)
                }
            }

            if !store.preferences.deadline_overrides.isEmpty {
                Section("本地改期与备注") {
                    ForEach(store.preferences.deadline_overrides.keys.sorted(), id: \.self) { id in
                        if let item = store.items.first(where: { $0.id == id }) {
                            scheduleRow(item)
                        } else {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("数据源中已找不到这条日程")
                                    Text(id).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                    if let change = store.preferences.deadline_overrides[id] {
                                        if let ts = change.deadline_ts {
                                            Text(Date(timeIntervalSince1970: ts), format: .dateTime)
                                        }
                                        if let note = change.note { Text(note) }
                                    }
                                }
                                Spacer()
                                Button("移除记录", role: .destructive) {
                                    if let change = store.preferences.deadline_overrides[id] {
                                        recordToRemove = Removal(id: id, change: change)
                                    }
                                }
                            }
                        }
                    }
                }
            } else {
                Text("在菜单栏面板展开会议详情，即可单独改期或添加备注。刷新数据会保留本地修改。")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section("导出到日历") {
                let filteredCount = store.filteredItems().count
                let starredCount = store.starredItems().count
                HStack {
                    Button("导出当前筛选结果（\(filteredCount) 项）") {
                        store.exportCalendar(starredOnly: false)
                    }.disabled(filteredCount == 0)
                    Button("导出收藏（\(starredCount) 项）") {
                        store.exportCalendar(starredOnly: true)
                    }.disabled(starredCount == 0)
                }
                Text("将未来截止合并到一个 .ics 文件，可在 Apple 日历、Outlook 等日历应用中导入。")
                    .font(.caption).foregroundStyle(.secondary)
            }

        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .alert("移除本地改期和备注？", isPresented: Binding(
            get: { recordToRemove != nil },
            set: { if !$0 { recordToRemove = nil } }
        ), presenting: recordToRemove) { record in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) {
                guard store.preferences.deadline_overrides[record.id] == record.change else { return }
                store.preferences.deadline_overrides.removeValue(forKey: record.id)
            }
        } message: { _ in
            Text("删除后将无法恢复。若数据尚未同步，请先更新会议数据。")
        }
        .sheet(item: $editor) { target in
            LocalDeadlineEditor(store: store, item: target.item) { editor = nil }
                .padding(24).frame(width: 440).background(Color.paper)
        }
    }

    private func scheduleRow(_ item: ConferenceItem) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                if item.journal_id != nil {
                    Label("期刊特刊", systemImage: "book.closed").font(.caption).foregroundStyle(Color.pine)
                }
                Text(item.isCustom ? item.displayConference : item.displayConference + " · " + item.displayType)
                    .font(.headline).lineLimit(1)
                if let date = item.deadlineDate {
                    HStack(spacing: 7) {
                        Text(date, format: .dateTime.year().month().day().hour().minute())
                        Text(item.remaining(now: store.now))
                            .foregroundStyle(date > store.now ? Color.pine : .secondary)
                        if store.preferences.hidden_ids.contains(item.id) {
                            Text("已隐藏").foregroundStyle(Color.ember)
                        }
                    }
                    .font(.callout).monospacedDigit()
                }
                if let note = item.note, !note.isEmpty {
                    Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            if store.preferences.hidden_ids.contains(item.id) {
                Button("取消隐藏") { store.preferences.hidden_ids.removeAll { $0 == item.id } }
            }
            Button("编辑") { editor = EditingTarget(item: item) }
        }
    }
}

// 只比较正在编辑的记录，其他设置的同步不应影响草稿。
extension Preferences {
    func containsJournalVersion(_ journal: Journal) -> Bool {
        !journal.isCustom || custom_journals.contains(journal)
    }

    func deadlineEditIsCurrent(_ item: ConferenceItem?, originalOverride: DeadlineOverride?,
                               journal: Journal?) -> Bool {
        if let journal, !containsJournalVersion(journal) { return false }
        guard let item else { return true }
        if item.isCustom {
            return custom_deadlines.first { $0.id == item.id }?.item == item
        }
        return deadline_overrides[item.id] == originalOverride
    }
}

/// 保存前只编辑本地副本，避免输入中途重排截止列表或重新调度通知。
struct LocalDeadlineEditor: View {
    @ObservedObject var store: DataStore
    @State private var item: ConferenceItem?
    @State private var journal: Journal?
    @State private var originalOverride: DeadlineOverride?
    let onFinish: () -> Void

    @State private var title: String
    @State private var date: Date
    @State private var note: String
    @State private var changeDate: Bool
    @State private var confirmDeletion = false

    init(store: DataStore, item: ConferenceItem?, journal: Journal? = nil, onFinish: @escaping () -> Void) {
        self.store = store
        _item = State(initialValue: item)
        _journal = State(initialValue: journal)
        self.onFinish = onFinish
        let change = item.flatMap { store.preferences.deadline_overrides[$0.id] }
        _originalOverride = State(initialValue: change)
        _title = State(initialValue: item?.displayConference ?? "")
        _note = State(initialValue: item?.isCustom == true ? item?.note ?? "" : change?.note ?? "")
        _changeDate = State(initialValue: change?.deadline_ts != nil)
        let nextWeek = Calendar.current.date(byAdding: .day, value: 7, to: store.now) ?? store.now
        let suggestedDate = Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: nextWeek)
        _date = State(initialValue: item?.deadlineDate ?? suggestedDate ?? nextWeek)
    }

    private var isCurrent: Bool {
        store.preferences.deadlineEditIsCurrent(item, originalOverride: originalOverride, journal: journal)
    }

    private var custom: Bool { item?.isCustom ?? true }
    private var invalid: Bool {
        custom && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if custom {
                if let journal {
                    Label("新增特刊截止", systemImage: "book.closed").font(.headline).foregroundStyle(Color.pine)
                    Text(journal.title).font(.system(size: 16, weight: .semibold, design: .serif))
                        .lineLimit(3).help(journal.title)
                    TextField("特刊名称", text: $title)
                } else {
                    Text(item?.journal_id != nil ? "编辑特刊截止" : item == nil ? "新增自定义截止" : "编辑自定义截止").font(.headline)
                    TextField("日程名称", text: $title)
                }
            } else if let item {
                Text(item.displayConference + " · " + item.displayType).font(.headline)
                if let original = item.originalDeadlineText {
                    Text("原截止  " + original).font(.caption).foregroundStyle(.secondary)
                }
                Toggle("自定义本地截止时间", isOn: $changeDate)
            }
            if custom || changeDate {
                DatePicker("本地时间", selection: $date,
                           in: Date(timeIntervalSince1970: 1)...Date(timeIntervalSince1970: 253402300799),
                           displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.field)
                if date <= store.now {
                    Label("该时间已过，保存后将从未来日程中移除。", systemImage: "clock")
                        .font(.caption).foregroundStyle(Color.ember)
                }
            }
            TextField("个人备注（选填）", text: $note, axis: .vertical)
                .lineLimit(2...4)
            if !isCurrent {
                Text("日程或期刊已在其他位置更改或删除。请复制需要保留的内容，取消后重新打开。")
                    .font(.callout).foregroundStyle(Color.ember).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if let item, isCurrent {
                    if custom {
                        Button("删除", role: .destructive) { confirmDeletion = true }
                            .alert("删除“\(item.displayConference)”？", isPresented: $confirmDeletion) {
                                Button("取消", role: .cancel) {}
                                Button("删除", role: .destructive) {
                                    guard isCurrent else { return }
                                    store.deleteCustomDeadline(id: item.id)
                                    onFinish()
                                }
                            }
                    } else if store.preferences.deadline_overrides[item.id] != nil {
                        Button("清除本地修改") {
                            guard isCurrent else { return }
                            store.setOverride(for: item, date: nil, note: "")
                            onFinish()
                        }
                    }
                }
                Spacer()
                Button("取消", action: onFinish).keyboardShortcut(.cancelAction)
                Button("保存") {
                    guard isCurrent else { return }
                    if custom {
                        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let fullTitle = journal.map { $0.displayName + " · " + name } ?? name
                        store.saveCustomDeadline(id: item?.id, title: fullTitle, date: date, note: note,
                                                 journalID: journal?.id ?? item?.journal_id)
                    } else if let item {
                        store.setOverride(for: item, date: changeDate ? date : nil, note: note)
                    }
                    onFinish()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(invalid || !isCurrent)
            }
        }
        .textFieldStyle(.roundedBorder)
        .tint(Color.pine)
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
                    statistic("会议库总数", value: store.catalog.count, symbol: "books.vertical", tint: .pine)
                    statistic("未来待投", value: store.filteredItems().count, symbol: "calendar", tint: .pine)
                    statistic("临近截止", value: store.upcomingItems().count, symbol: "flame.fill", tint: .ember)
                    statistic("已收藏", value: store.starredItems().count, symbol: "star.fill", tint: .pine)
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
        .scrollContentBackground(.hidden)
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
                .font(.system(size: 24, weight: .medium, design: .serif))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.12)))
    }
}

// MARK: - 提醒与显示页

private struct AppearanceSettingsView: View {
    @ObservedObject var store: DataStore
    @Environment(\.landscapeStyle) private var style
    @State private var previewPhase: LandscapeStyle.Phase?
    @State private var previewSeason: String?
    @State private var confirmRemoval = false
    private var previewArt: LandscapeStyle {
        var preview = style
        if style.mode == "daylight" { preview.phase = previewPhase ?? style.phase }
        if style.mode == "season" { preview.scene = previewSeason ?? style.scene }
        return preview
    }

    var body: some View {
        ScrollView {
            let next = store.filteredItems().first
            VStack(alignment: .leading, spacing: 12) {
                preview(next)
                appearancePicker("主题", value: $store.preferences.theme,
                                 choices: [("system", "跟随系统", "circle.lefthalf.filled"),
                                           ("light", "暖纸浅色", "sun.max"),
                                           ("dark", "松墨深色", "moon")])
                VStack(spacing: 7) {
                    appearancePicker("封面", value: $store.preferences.art_mode,
                                     choices: [("scenery", "山景", "mountain.2"), ("daylight", "随时段", "sun.horizon"),
                                               ("season", "四季", "leaf"), ("ink", "水墨", "paintbrush")])
                    appearancePicker("", value: $store.preferences.art_mode,
                                     choices: [("solid", "纯色", "square.fill"), ("glass", "玻璃", "square.on.square"),
                                               ("minimal", "极简", "rectangle"), ("photo", "自选图片", "photo")])
                }
                if style.mode == "daylight" { phasePicker }
                datePicker(next)
                if style.minimal {
                    Divider()
                    Label("面板、侧栏和小组件均已隐藏山景。", systemImage: "rectangle.slash")
                        .font(.callout).foregroundStyle(.secondary)
                } else if style.mode == "season" {
                    seasonPicker
                } else if style.mode == "photo" {
                    photoPicker
                } else if style.mode != "solid" {
                    scenePicker
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 22)
        }
        .onChange(of: style.mode) { _, _ in previewPhase = nil; previewSeason = nil }
        .onChange(of: style.phase) { _, _ in previewPhase = nil }
    }

    private func appearancePicker(_ title: String, value: Binding<String>,
                                  choices: [(String, String, String)]) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(SettingsPalette.ink).frame(width: 72, alignment: .leading)
            ForEach(choices, id: \.0) { choice in
                let active = value.wrappedValue == choice.0
                Button {
                    if choice.0 == "photo" && !store.hasBackground { store.pickBackground() }
                    else { value.wrappedValue = choice.0 }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: choice.2)
                        Text(choice.1)
                    }
                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Color.accentInk : SettingsPalette.secondary)
                    .frame(maxWidth: .infinity).frame(height: 31)
                    .background(active ? Color.pine : SettingsPalette.surface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(active ? .clear : SettingsPalette.line))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private func datePicker(_ item: ConferenceItem?) -> some View {
        let example = Calendar.current.date(byAdding: .day, value: 7, to: store.now) ?? store.now
        return HStack(spacing: 8) {
            Text("列表日期").font(.system(size: 12, weight: .semibold)).foregroundStyle(SettingsPalette.ink).frame(width: 72, alignment: .leading)
            ForEach(style.minimal ? ["plain"] : ["scenery", "plain"], id: \.self) { key in
                let active = style.minimal || key == store.preferences.list_style
                Button {
                    if !style.minimal { store.preferences.list_style = key }
                } label: {
                    HStack(spacing: 10) {
                        ConferenceDateTile(date: item?.deadlineDate ?? example,
                                           conference: item?.conference ?? "ICML", plainDate: key == "plain")
                            .environment(\.landscapeStyle, previewArt)
                        Text(key == "plain" ? "极简日期块" : "跟随封面")
                        Spacer(minLength: 0)
                        if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.pine) }
                    }
                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(Color.pine.opacity(active ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(
                        active ? Color.pine.opacity(0.6) : Color.primary.opacity(0.09)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).allowsHitTesting(!style.minimal)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private func preview(_ item: ConferenceItem?) -> some View {
        let art = previewArt
        let ink: Color = art.minimal ? .primary : .white
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(item == nil ? "封面示例" : "下一项截止", systemImage: "clock")
                Spacer()
                if art.mode == "daylight" {
                    Label((previewPhase == nil ? "当前 · " : "预览 · ") + art.phase.rawValue,
                          systemImage: art.phase.symbol)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(.black.opacity(0.35), in: Capsule())
                }
            }.font(.system(size: 11.5, weight: .medium))
            Spacer(minLength: 0)
            Text(item?.displayConference ?? "ICML")
                .font(.system(size: item?.journal_id == nil ? 28 : 21, weight: .bold, design: .serif))
                .lineLimit(item?.journal_id == nil ? 1 : 2).minimumScaleFactor(0.78)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: item?.journal_id == nil ? .infinity : 430, alignment: .leading)
            HStack(spacing: 10) {
                Text(item?.displayType ?? "全文提交")
                Text(item?.remaining(now: store.now) ?? "7 天后截止")
                    .foregroundStyle(art.minimal ? Color.pine : Color.moon)
            }
            .font(.system(size: 13, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(ink)
        .shadow(color: .black.opacity(art.minimal ? 0 : 0.68), radius: 3, y: 1)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity).frame(height: 148)
        .background {
            if art.minimal {
                Color.pine.opacity(0.055)
            } else {
                ConferenceLandscape(conference: item?.conference ?? "ICML")
                    .environment(\.landscapeStyle, art)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.primary.opacity(0.08)))
    }

    private var phasePicker: some View {
        HStack(spacing: 6) {
            Text("时段预览").font(.system(size: 12, weight: .semibold)).foregroundStyle(SettingsPalette.ink).frame(width: 74, alignment: .leading)
            ForEach(LandscapeStyle.Phase.allCases, id: \.self) { phase in
                let active = phase == (previewPhase ?? style.phase)
                Button {
                    previewPhase = phase == style.phase ? nil : phase
                } label: {
                    Label(phase.rawValue, systemImage: phase.symbol)
                        .frame(maxWidth: .infinity).frame(height: 24)
                        .background(active ? Color.pine.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .foregroundStyle(active ? Color.pine : SettingsPalette.secondary)
                .accessibilityAddTraits(active ? .isSelected : [])
                .help("预览本地时间 " + phase.hours + " 的封面色调")
            }
            Button("回到当前") { previewPhase = nil }.disabled(previewPhase == nil)
        }
        .font(.system(size: 11.5, weight: .medium)).buttonStyle(.plain)
    }

    private var seasonPicker: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("自动切换 · 3 月入春，6 月入夏，9 月入秋，12 月入冬").font(.callout).foregroundStyle(.secondary)
            HStack {
                ForEach(Array(Preferences.extraScenes.prefix(4)), id: \.self) { season in
                    let current = season == style.scene
                    Button { previewSeason = current ? nil : season } label: {
                        ConferenceLandscape(conference: "", thumbnail: true)
                            .environment(\.landscapeStyle, LandscapeStyle(scene: season))
                            .frame(height: 75)
                            .overlay(alignment: .bottomLeading) {
                                Text((current ? "当前 · " : "预览 · ") + (LandscapeStyle.sceneNames[season] ?? ""))
                                    .font(.caption.bold()).foregroundStyle(.white).padding(8)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay {
                                if previewArt.scene == season {
                                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.pine, lineWidth: 2).padding(-3)
                                }
                            }
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var photoPicker: some View {
        HStack {
            Label(store.hasBackground ? "图片仅保存在本机" : "当前设备没有背景图，暂用内置山景", systemImage: "photo")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            Button(store.hasBackground ? "更换图片…" : "选择图片…") { store.pickBackground() }
            if store.hasBackground {
                Button("移除", role: .destructive) { confirmRemoval = true }
                    .alert("移除本机背景？", isPresented: $confirmRemoval) {
                        Button("取消", role: .cancel) {}
                        Button("移除", role: .destructive) { store.removeBackground() }
                    } message: { Text("只移除应用中的副本，原始图片将保留。") }
            }
        }
    }

    private var scenePicker: some View {
        VStack(spacing: 9) {
            HStack {
                Text("封面场景").fontWeight(.semibold).foregroundStyle(SettingsPalette.ink)
                Text(String(LandscapeStyle.allScenes.count)).settingsChip(.pine)
                if let sceneName = LandscapeStyle.sceneNames[style.scene] {
                    Text(sceneName).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.preferences.art_scene = "auto"
                } label: {
                    Label("随会议切换", systemImage: style.scene == "auto" ? "checkmark.circle.fill" : "shuffle")
                        .foregroundStyle(Color.pine)
                }
                .buttonStyle(.plain).accessibilityAddTraits(style.scene == "auto" ? .isSelected : [])
            }.font(.callout)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(LandscapeStyle.allScenes, id: \.self) { scene in
                    let selected = style.scene == scene
                    Button {
                        store.preferences.art_scene = scene
                    } label: {
                        ConferenceLandscape(conference: "", thumbnail: true)
                            .environment(\.landscapeStyle, LandscapeStyle(mode: style.mode, scene: scene, phase: previewPhase ?? style.phase))
                            .frame(height: 64)
                            .overlay(alignment: .bottomLeading) {
                                Text(LandscapeStyle.sceneNames[scene] ?? scene)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 2)
                                    .padding(7)
                            }
                            .overlay(alignment: .topTrailing) {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                                        .foregroundStyle(Color.accentInk, Color.pine)
                                        .background(Circle().fill(Color.paper).padding(-1)).padding(6)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay {
                                if selected { RoundedRectangle(cornerRadius: 11).strokeBorder(Color.pine, lineWidth: 2).padding(-3) }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(LandscapeStyle.sceneNames[scene] ?? scene)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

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
                Text("点按菜单栏图标打开倒计时面板，右键打开快捷菜单。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("系统通知提醒") {
                Stepper(value: $store.preferences.remind_days_ahead, in: 1...365) {
                    LabeledContent("提前提醒窗口", value: "\(store.preferences.remind_days_ahead) 天")
                }
                Toggle("每日推送临近截止提醒", isOn: $store.preferences.notify_daily)
                DatePicker("每日提醒时间", selection: timeBinding, displayedComponents: .hourAndMinute)
                    .disabled(!store.preferences.notify_daily)
                Toggle("收藏日程额外提醒", isOn: $store.preferences.notify_starred)
                Text("收藏日程在截止前 72、24、6、1 小时提醒。只公布日期的特刊在提前 3 天、1 天和当天按每日提醒时间通知。")
                    .font(.caption).foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button("发送测试通知") {
                        store.sendTestNotification()
                    }
                    if store.notificationStatus == .denied {
                        Label("系统通知权限已关闭", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.ember)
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
                Text("每 6 小时自动刷新，启动、唤醒和网络恢复时也会检查数据是否需要更新。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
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
                        .foregroundStyle(updater.hasUpdate ? Color.ember : Color.secondary)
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
                if updater.hasUpdate, let tag = updater.latestVersion, store.preferences.skipped_release_version != tag {
                    Button("跳过此版本") { store.preferences.skipped_release_version = tag }
                }
                if let skipped = store.preferences.skipped_release_version, !skipped.isEmpty {
                    HStack {
                        Text("已跳过版本 \(skipped)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复提醒") {
                            store.preferences.skipped_release_version = nil
                        }
                        .font(.caption)
                    }
                }
                Text("应用运行时每天检查一次，在设置侧栏与菜单栏面板中提示新版本。")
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
        .scrollContentBackground(.hidden)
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
                    Text("在菜单栏和桌面查看会议倒计时，追踪投稿进展、记录个人日程或导出到日历。")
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
                Text("会议偏好、收藏、个人日程和缓存保存在本机。导出的偏好文件包含个人备注，请妥善保管。投稿时间以会议官网为准。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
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
                        .background(Color.pine.opacity(0.12), in: Capsule())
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
