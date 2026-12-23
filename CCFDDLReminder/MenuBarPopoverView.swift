import AppKit
import SwiftUI

private enum PopoverTab: String, CaseIterable, Identifiable {
    case upcoming = "临近"
    case all = "全部"
    case starred = "收藏"
    var id: String { rawValue }
}

private enum DeadlineBucket: String, CaseIterable, Identifiable {
    case urgent = "7 天内紧急"
    case month = "30 天内"
    case later = "更远期"
    var id: String { rawValue }

    var tint: Color {
        switch self {
        case .urgent: return .ember
        case .month: return .pine
        case .later: return .secondary
        }
    }
}

// 与系统深浅色同步。印刷感的标题与等宽数字分别承担名称和读数。
extension Color {
    static let paper = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.078, green: 0.113, blue: 0.119, alpha: 1)
            : NSColor(srgbRed: 0.979, green: 0.977, blue: 0.96, alpha: 1)
    })
    static let pine = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.52, green: 0.83, blue: 0.75, alpha: 1)
            : NSColor(srgbRed: 0.03, green: 0.36, blue: 0.33, alpha: 1)
    })
    static let ember = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 0.67, blue: 0.55, alpha: 1)
            : NSColor(srgbRed: 0.72, green: 0.22, blue: 0.13, alpha: 1)
    })
    static let accentInk = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.045, green: 0.16, blue: 0.15, alpha: 1) : .white
    })
    static let moon = Color(red: 1, green: 0.88, blue: 0.65)
}

struct SummitArt: View {
    private static let landscape = Bundle.main.url(forResource: "Summit", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        if let landscape = Self.landscape {
            Image(nsImage: landscape).resizable().scaledToFill().accessibilityHidden(true)
        }
    }
}

struct SummitMark: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(systemName: "mountain.2.fill")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.pine)
            Circle().fill(Color(red: 0.94, green: 0.59, blue: 0.27))
                .frame(width: 6, height: 6).offset(x: 2, y: -1)
        }.accessibilityHidden(true)
    }
}

struct MenuBarPopoverView: View {
    @ObservedObject var store: DataStore
    @ObservedObject private var updater = SoftwareUpdateStatus.shared

    let onOpenSettings: () -> Void
    let onOpenCatalog: () -> Void
    let onClosePopover: () -> Void
    let onQuit: () -> Void

    @State private var selectedTab: PopoverTab = .upcoming
    @State private var searchText = ""
    @State private var showSearch = false
    @FocusState private var searchFocused: Bool
    @State private var quickLevel: String? = nil
    @State private var searchAllCached = false
    @State private var expandedItemID: String? = nil

    private var upcomingItems: [ConferenceItem] { store.upcomingItems() }
    private var filteredItems: [ConferenceItem] { store.filteredItems() }
    private var starredItems: [ConferenceItem] { store.starredItems() }

    private var isSearchingOrSlicing: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || quickLevel != nil || searchAllCached
    }

    private var baseItems: [ConferenceItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty && searchAllCached {
            let nowTs = store.now.timeIntervalSince1970
            return store.items
                .filter { ($0.deadline_ts ?? 0) > nowTs }
                .sorted { ($0.deadline_ts ?? 0) < ($1.deadline_ts ?? 0) }
        }
        switch selectedTab {
        case .upcoming: return upcomingItems
        case .all: return filteredItems
        case .starred: return starredItems
        }
    }

    private var displayedItems: [ConferenceItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let result = baseItems.filter { item in
            if let level = quickLevel, item.ccf.ccf?.uppercased() != level {
                return false
            }
            if !query.isEmpty {
                let haystack = [
                    item.conference,
                    item.full_name ?? "",
                    item.category.abbr ?? "",
                    item.category.name ?? "",
                    item.displayType,
                    item.type,
                    item.note ?? "",
                    item.location ?? "",
                ].joined(separator: " ").lowercased()
                return haystack.contains(query)
            }
            return true
        }
        if selectedTab == .upcoming && query.isEmpty && quickLevel == nil {
            return Array(result.prefix(max(1, store.preferences.max_menu_items)))
        }
        return result
    }

    private var showHeroCard: Bool {
        !isSearchingOrSlicing && !displayedItems.isEmpty && selectedTab != .starred
    }

    private var listItemsAfterHero: [ConferenceItem] {
        showHeroCard ? Array(displayedItems.dropFirst()) : displayedItems
    }

    private var globalSearchCount: Int {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty, !searchAllCached else { return 0 }
        let nowTs = store.now.timeIntervalSince1970
        return store.items.filter { item in
            guard let ts = item.deadline_ts, ts > nowTs else { return false }
            let haystack = [
                item.conference,
                item.full_name ?? "",
                item.category.abbr ?? "",
                item.category.name ?? "",
                item.displayType,
                item.note ?? "",
            ].joined(separator: " ").lowercased()
            return haystack.contains(query)
        }.count
    }

    private func bucket(for item: ConferenceItem) -> DeadlineBucket {
        switch item.urgency(now: store.now) {
        case .expired, .critical, .soon: return .urgent
        case .upcoming: return .month
        case .later: return .later
        }
    }

    private var groupedListItems: [(DeadlineBucket, [ConferenceItem])] {
        let items = listItemsAfterHero
        var map: [DeadlineBucket: [ConferenceItem]] = [:]
        for item in items {
            map[bucket(for: item), default: []].append(item)
        }
        return DeadlineBucket.allCases.compactMap { b in
            guard let group = map[b], !group.isEmpty else { return nil }
            return (b, group)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            if updater.hasUpdate {
                updateBanner
            }
            searchAndTabs
            Divider()
            contentList
            Divider()
            footerBar
        }
        .frame(width: 430, height: 580)
        .background(Color.paper)
        .tint(Color.pine)
        .onChange(of: store.preferences.included_conferences, initial: true) { _, _ in
            // 勾选后直接显示所有已关注的未来截止，不受“临近”天数或旧搜索条件影响。
            showSearch = false
            selectedTab = store.preferences.hasSelection ? .all : .upcoming
            searchText = ""
            quickLevel = nil
            searchAllCached = false
            expandedItemID = nil
        }
    }

    // MARK: - 顶部标题栏

    private var headerBar: some View {
        HStack(spacing: 10) {
            SummitMark()
            Text("CCF DDL")
                .font(.system(size: 19, weight: .bold, design: .serif))
                .tracking(0.4)
            Divider().frame(height: 13)
            Text(store.now.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month().day().weekday()))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Button(action: onOpenCatalog) {
                Label("选会议", systemImage: "plus")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentInk)
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(Color.pine, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .help("选择关注或排除的会议")
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape").font(.system(size: 15)).frame(width: 22, height: 26)
            }.help("偏好设置")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .padding(.top, 15).padding(.bottom, 7)
    }

    private var updateBanner: some View {
        Button {
            if let url = updater.downloadPage {
                NSWorkspace.shared.open(url)
                onClosePopover()
            } else {
                onOpenSettings()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.orange)
                Text("发现新版本 \(updater.latestVersion ?? "")")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("前往下载")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    // MARK: - 搜索框、标签页与快速级别筛选

    private var searchAndTabs: some View {
        VStack(spacing: 0) {
            HStack(spacing: 19) {
                tabButton(.all, count: filteredItems.count)
                tabButton(.upcoming, count: upcomingItems.count)
                    .help("未来 \(store.preferences.remind_days_ahead) 天")
                tabButton(.starred, count: starredItems.count)
                Spacer(minLength: 2)
                Menu {
                    Button("全部级别") { quickLevel = nil }
                    ForEach(DataStore.allCCFLevels, id: \.self) { level in
                        Button("CCF \(level)") { quickLevel = level }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(quickLevel.map { "CCF \($0)" } ?? "全部级别")
                        Image(systemName: "chevron.down").font(.system(size: 9))
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(quickLevel == nil ? Color.secondary : Color.pine)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Button {
                    showSearch.toggle()
                    searchFocused = showSearch
                    if !showSearch { searchText = ""; searchAllCached = false }
                } label: {
                    Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                        .font(.system(size: 13, weight: .medium)).frame(width: 22, height: 30)
                }
                .buttonStyle(.plain).keyboardShortcut("f", modifiers: .command)
                .help("搜索会议 (⌘F)")
            }
            if showSearch {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索会议、领域或备注", text: $searchText)
                        .textFieldStyle(.plain).focused($searchFocused)
                        .onAppear { searchFocused = true }
                        .onChange(of: searchText) { _, text in
                            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { searchAllCached = false }
                        }
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).help("清空搜索")
                    }
                }
                .font(.system(size: 12))
                .padding(9).background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                .padding(.vertical, 9)
                if searchAllCached {
                    HStack {
                        Text("正在搜索全部会议，已忽略个人筛选").foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复筛选") { searchAllCached = false }.buttonStyle(.plain).foregroundStyle(Color.pine)
                    }.font(.caption).padding(.bottom, 9)
                }
            }
        }
        .padding(.horizontal, 18)
    }

    private func tabButton(_ tab: PopoverTab, count: Int) -> some View {
        let selected = selectedTab == tab && !searchAllCached
        return Button {
            searchAllCached = false
            selectedTab = tab
        } label: {
            HStack(spacing: 4) {
                Text(tab.rawValue).font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                Text("\(count)").font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                    .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 16)
                    .background(selected ? Color.pine.opacity(0.11) : Color.clear, in: Capsule())
            }
            .foregroundStyle(selected ? Color.pine : Color.secondary)
            .frame(height: 37).contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if selected { Capsule().fill(Color.pine).frame(height: 2) }
            }
        }.buttonStyle(.plain)
    }

    // MARK: - 列表内容区

    private var contentList: some View {
        Group {
            if store.items.isEmpty {
                emptyState(
                    symbol: store.isUpdating ? "arrow.triangle.2.circlepath" : "tray",
                    title: store.isUpdating ? "正在获取会议数据…" : "暂无本地会议数据",
                    detail: store.isUpdating ? "首次抓取约需数秒，请稍候" : "从 ccfddl.com 同步会议库和最新截止日期",
                    primaryTitle: store.isUpdating ? nil : "立即获取数据",
                    primaryAction: { store.runUpdateNow(userInitiated: true) },
                    secondaryTitle: nil,
                    secondaryAction: nil
                )
            } else if displayedItems.isEmpty {
                emptyFilteredState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if showHeroCard, let hero = displayedItems.first {
                            HeroDeadlineCard(
                                item: hero,
                                now: store.now,
                                isStarred: store.isStarred(hero),
                                onOpen: { openURL(hero.preferredURL) },
                                onOpenDBLP: { openURL(hero.dblpURL) },
                                onToggleStar: { store.toggleStar(hero) },
                                onExportCalendar: { store.exportToCalendar(hero) },
                                onCopy: { store.copyDeadlineSummary(hero) }
                            )
                            .padding(.bottom, 9)
                        }

                        if groupedListItems.count > 1 && !isSearchingOrSlicing {
                            ForEach(groupedListItems, id: \.0) { groupBucket, items in
                                sectionTitle(groupBucket.rawValue, count: items.count, tint: groupBucket.tint)
                                ForEach(items) { item in
                                    rowView(for: item)
                                }
                            }
                        } else {
                            if showHeroCard && !listItemsAfterHero.isEmpty {
                                sectionTitle("接下来", count: listItemsAfterHero.count, tint: .pine)
                            }
                            ForEach(listItemsAfterHero) { item in
                                rowView(for: item)
                            }
                        }

                        if selectedTab == .all && !isSearchingOrSlicing && store.preferences.hasSelection {
                            let missing = SharedDataStore.missingConferences(store.preferences.included_conferences, in: filteredItems)
                            if !missing.isEmpty {
                                Text("暂无匹配截止：\(missing.joined(separator: "、"))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                            }
                        }

                        if selectedTab == .upcoming && !isSearchingOrSlicing && upcomingItems.count > store.preferences.max_menu_items {
                            Button {
                                selectedTab = .all
                            } label: {
                                Text("还有 \(upcomingItems.count - store.preferences.max_menu_items) 条临近截止 · 查看全部")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                }
                .id(store.preferences.included_conferences)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sectionTitle(_ title: String, count: Int, tint: Color) -> some View {
        HStack(spacing: 7) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(tint)
            Text(String(count)).monospacedDigit().font(.system(size: 10.5)).foregroundStyle(.secondary)
            Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 0.7)
        }
        .padding(.horizontal, 3).padding(.top, 8).padding(.bottom, 3)
    }

    private func rowView(for item: ConferenceItem) -> some View {
        ConferenceRowView(
            item: item,
            now: store.now,
            isStarred: store.isStarred(item),
            isExpanded: expandedItemID == item.id,
            onToggleExpand: {
                withAnimation(.easeInOut(duration: 0.16)) {
                    expandedItemID = (expandedItemID == item.id) ? nil : item.id
                }
            },
            onOpen: { openURL(item.preferredURL) },
            onOpenDBLP: { openURL(item.dblpURL) },
            onToggleStar: { store.toggleStar(item) },
            onExportCalendar: { store.exportToCalendar(item) },
            onCopy: { store.copyDeadlineSummary(item) },
            onHide: { store.hideItem(item) }
        )
    }

    private func openURL(_ url: URL?) {
        guard let url = url else { return }
        NSWorkspace.shared.open(url)
        onClosePopover()
    }

    private var emptyFilteredState: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            if globalSearchCount > 0 {
                return AnyView(emptyState(
                    symbol: "magnifyingglass",
                    title: "当前筛选下无“\(query)”",
                    detail: "但在全部缓存会议中找到 \(globalSearchCount) 条匹配结果",
                    primaryTitle: "在全库中查看 (\(globalSearchCount))",
                    primaryAction: { searchAllCached = true },
                    secondaryTitle: "去会议库勾选",
                    secondaryAction: onOpenCatalog
                ))
            }
            return AnyView(emptyState(
                symbol: "magnifyingglass",
                title: "未找到匹配会议",
                detail: "尝试更换关键词，或清除搜索条件",
                primaryTitle: "清除搜索",
                primaryAction: {
                    searchText = ""
                    quickLevel = nil
                    searchAllCached = false
                },
                secondaryTitle: nil,
                secondaryAction: nil
            ))
        }

        if store.preferences.hasSelection && selectedTab != .starred && quickLevel == nil && filteredItems.isEmpty {
            var allTypes = store.preferences
            allTypes.deadline_types = []
            let dates = SharedDataStore.shared.filter(store.items, with: allTypes, now: store.now, respectHidden: false)
            let hasDates = !dates.isEmpty
            let hasHiddenMatch = dates.contains { store.preferences.acceptsDeadlineType($0.type) }
            let other = dates.first { !store.preferences.hidden_ids.contains($0.id) }
            let detail: String
            if !hasHiddenMatch, let other {
                detail = "\(other.conference) · \(other.displayType) 还剩 \(other.remaining(now: store.now))。可在筛选规则中开启此类型。"
            } else if hasDates {
                detail = "相关日期已隐藏，可在筛选规则中恢复。"
            } else {
                detail = "同步到新的截止日期后，会自动显示倒计时。"
            }
            return AnyView(emptyState(
                symbol: "calendar.badge.clock",
                title: hasDates ? "已关注会议暂无匹配截止" : "暂无可显示的截止日期",
                detail: detail,
                primaryTitle: hasDates ? "调整筛选规则" : "刷新数据",
                primaryAction: {
                    if hasDates { onOpenSettings() } else { store.runUpdateNow() }
                },
                secondaryTitle: "查看会议库",
                secondaryAction: onOpenCatalog
            ))
        }

        switch selectedTab {
        case .upcoming:
            if !filteredItems.isEmpty {
                return AnyView(emptyState(
                    symbol: "calendar.badge.checkmark",
                    title: "未来 \(store.preferences.remind_days_ahead) 天内暂无截稿",
                    detail: "你的筛选条件下共有 \(filteredItems.count) 条更远期的会议截止日期",
                    primaryTitle: "查看全部 \(filteredItems.count) 条会议",
                    primaryAction: { selectedTab = .all },
                    secondaryTitle: "去会议库勾选更多会议",
                    secondaryAction: onOpenCatalog
                ))
            }
            return AnyView(emptyState(
                symbol: "checklist",
                title: "暂无符合筛选条件的会议",
                detail: "可以直接在可视化会议库中按 CCF 级别和学科勾选感兴趣的会议",
                primaryTitle: "浏览会议库",
                primaryAction: onOpenCatalog,
                secondaryTitle: "打开偏好设置",
                secondaryAction: onOpenSettings
            ))
        case .all:
            return AnyView(emptyState(
                symbol: "line.3.horizontal.decrease.circle",
                title: quickLevel != nil ? "当前筛选下无 CCF \(quickLevel!) 会议" : "暂无符合条件的未来会议",
                detail: quickLevel != nil ? "切换回全部级别或调整会议选择" : "打开可视化会议库挑选你想追踪的会议",
                primaryTitle: quickLevel != nil ? "显示全部级别" : "浏览会议库勾选",
                primaryAction: {
                    if quickLevel != nil { quickLevel = nil } else { onOpenCatalog() }
                },
                secondaryTitle: nil,
                secondaryAction: nil
            ))
        case .starred:
            return AnyView(emptyState(
                symbol: "star",
                title: "还没有收藏的会议",
                detail: "点击任意会议卡片上的星标，即可快速置顶关注并同步到桌面小组件",
                primaryTitle: "浏览全部会议",
                primaryAction: { selectedTab = .all },
                secondaryTitle: nil,
                secondaryAction: nil
            ))
        }
    }

    private var singleSelection: String? {
        let selected = store.preferences.included_conferences
        return selected.count == 1 && selectedTab != .starred ? selected.first : nil
    }

    private func emptyState(
        symbol: String,
        title: String,
        detail: String,
        primaryTitle: String?,
        primaryAction: @escaping () -> Void,
        secondaryTitle: String?,
        secondaryAction: (() -> Void)?
    ) -> some View {
        VStack(spacing: 10) {
            Spacer()
            if symbol == "calendar.badge.clock" || symbol == "tray" || symbol == "calendar.badge.checkmark" {
                ZStack(alignment: .bottomLeading) {
                    Color.clear
                    if let name = singleSelection {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("已关注", systemImage: "checkmark.circle").font(.system(size: 11, weight: .medium))
                            Text(name).font(.system(size: 23, weight: .bold, design: .serif))
                                .lineLimit(1).minimumScaleFactor(0.65)
                        }.foregroundStyle(.white).padding(16)
                    } else {
                        Image(systemName: symbol).font(.system(size: 22, weight: .light))
                            .foregroundStyle(.white).padding(14)
                    }
                }
                .frame(width: 300, height: 144)
                .background {
                    if let name = singleSelection { ConferenceLandscape(conference: name) }
                    else { SummitArt() }
                }
                .background(Color.pine)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.bottom, 10)
            } else {
                Image(systemName: symbol).font(.system(size: 30, weight: .light)).foregroundStyle(Color.pine)
            }
            Text(title)
                .font(.system(size: 16, weight: .semibold))
            Text(detail)
                .font(.system(size: 12)).lineSpacing(3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            HStack(spacing: 8) {
                if let primaryTitle = primaryTitle {
                    Button(action: primaryAction) {
                        Text(primaryTitle).foregroundStyle(Color.accentInk)
                            .padding(.horizontal, 13).frame(height: 29)
                            .background(Color.pine, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain)
                }
                if let secondaryTitle = secondaryTitle, let secondaryAction = secondaryAction {
                    Button(action: secondaryAction) {
                        Text(secondaryTitle).foregroundStyle(Color.pine)
                            .padding(.horizontal, 13).frame(height: 29)
                            .background(Color.pine.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain)
                }
            }
            .font(.system(size: 12, weight: .medium)).padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 底部状态栏

    private var footerBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 7, height: 7)
            Text(footerStatusText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button {
                store.runUpdateNow(userInitiated: true)
            } label: {
                if store.isUpdating { ProgressView().controlSize(.small) }
                else { Image(systemName: "arrow.clockwise").frame(width: 22, height: 22) }
            }.disabled(store.isUpdating).help("刷新会议数据")
            Divider().frame(height: 12)
            Button(action: onQuit) {
                Image(systemName: "power").frame(width: 22, height: 22)
            }.help("退出 CCF DDL")
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }

    private var statusDotColor: Color {
        if store.isUpdating { return .pine }
        if store.lastUpdateFailed { return .red }
        if store.isDataStale { return .orange }
        return .pine
    }

    private var footerStatusText: String {
        if store.isUpdating { return "正在同步最新数据…" }
        if store.lastUpdateFailed { return "上次更新失败（使用缓存）" }
        if let date = store.lastFetchedDate {
            let fmt = DateFormatter()
            fmt.dateFormat = "MM-dd HH:mm"
            return "更新于 \(fmt.string(from: date)) · 会议库 \(store.catalog.count)"
        }
        return "未同步数据"
    }
}

// MARK: - 首屏焦点倒计时大卡片

private struct HeroDeadlineCard: View {
    let item: ConferenceItem
    let now: Date
    let isStarred: Bool
    let onOpen: () -> Void
    let onOpenDBLP: () -> Void
    let onToggleStar: () -> Void
    let onExportCalendar: () -> Void
    let onCopy: () -> Void

    private var metadata: String {
        [item.category.abbr, item.displayType]
            .compactMap { $0 }.joined(separator: "  ·  ")
    }

    private var countdown: some View {
        let seconds = max(0, Int(item.deadlineDate?.timeIntervalSince(now) ?? 0))
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            if seconds >= 86400 {
                unit(String(seconds / 86400), "天")
                unit(String(seconds / 3600 % 24), "时")
            } else if seconds >= 3600 {
                unit(String(seconds / 3600), "时")
                unit(String(seconds / 60 % 60), "分")
            } else {
                unit(seconds < 60 ? "<1" : String(seconds / 60), "分")
            }
        }
        .foregroundStyle(item.urgency(now: now) <= .soon ? Color(red: 1, green: 0.69, blue: 0.53) : Color.moon)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("剩余 " + item.remaining(now: now))
    }

    private func unit(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value).font(.system(size: 39, weight: .medium, design: .serif)).monospacedDigit()
            Text(label).font(.system(size: 13, weight: .medium)).padding(.trailing, 4)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let level = item.ccf.ccf {
                    Text("CCF " + level)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                }
                Text(metadata).font(.system(size: 11, weight: .medium)).tracking(0.5)
                    .lineLimit(1).shadow(color: .black.opacity(0.45), radius: 2)
                Spacer()
                Button(action: onToggleStar) {
                    Image(systemName: isStarred ? "star.fill" : "star")
                        .foregroundStyle(isStarred ? Color.moon : .white)
                        .font(.system(size: 14)).frame(width: 24, height: 24)
                        .background(.black.opacity(0.36), in: Circle())
                }.help(isStarred ? "取消收藏" : "收藏此会议")
            }
            Text(item.conference)
                .font(.system(size: 28, weight: .bold, design: .serif))
                .lineLimit(1).minimumScaleFactor(0.68)
                .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                .frame(maxWidth: 224, alignment: .leading)
                .help(item.full_name ?? item.conference)
            if let note = item.note, !note.isEmpty {
                Text(note).font(.system(size: 11)).lineLimit(1).frame(maxWidth: 212, alignment: .leading)
                    .foregroundStyle(.white.opacity(0.84)).help(note)
            }
            Spacer(minLength: 3)
            countdown
            if let date = item.deadlineDate {
                Label(Self.dateFormatter.string(from: date) + "  本地截止", systemImage: "clock")
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.94))
                    .padding(.top, 2)
                    .help("本地时间 " + date.formatted(date: .numeric, time: .shortened))
            }
            Spacer(minLength: 8)
            // 最后 30 天内以细线显示已过时间。
            GeometryReader { proxy in
                let left = item.deadlineDate?.timeIntervalSince(now) ?? 0
                let elapsed = min(1, max(0, 1 - left / (30 * 86400)))
                Capsule().fill(.white.opacity(0.28))
                    .overlay(alignment: .leading) {
                        if elapsed > 0 {
                            Capsule().fill(Color.moon)
                                .frame(width: proxy.size.width * elapsed)
                                .overlay(alignment: .trailing) {
                                    Circle().fill(Color.moon).frame(width: 5, height: 5).offset(x: 2)
                                }
                        }
                    }
            }.frame(height: 1.3).help("最后 30 天的倒计时进度")
            HStack(spacing: 18) {
                if item.preferredURL != nil {
                    Button(action: onOpen) {
                        HStack(spacing: 4) { Text("会议官网"); Image(systemName: "arrow.up.right") }
                    }.help(item.full_name ?? "打开会议官网")
                }
                Button(action: onExportCalendar) {
                    HStack(spacing: 5) { Image(systemName: "calendar.badge.plus"); Text("加入日历") }
                }
                Spacer()
                if item.dblpURL != nil { Button("DBLP", action: onOpenDBLP) }
                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc").frame(width: 24, height: 24)
                }.help("复制截止信息")
            }
            .font(.system(size: 11.5, weight: .medium)).frame(height: 39)
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(.horizontal, 17).padding(.top, 12)
        .frame(maxWidth: .infinity).frame(height: 206)
        .background {
            ConferenceLandscape(conference: item.conference)
        }
        .background(Color(red: 0.02, green: 0.14, blue: 0.16))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 5, y: 3)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd   HH:mm"
        return f
    }()
}

// MARK: - 按本地日期排列的会议日程

private struct ConferenceRowView: View {
    let item: ConferenceItem
    let now: Date
    let isStarred: Bool
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onOpen: () -> Void
    let onOpenDBLP: () -> Void
    let onToggleStar: () -> Void
    let onExportCalendar: () -> Void
    let onCopy: () -> Void
    let onHide: () -> Void

    @State private var isHovering = false

    private var urgencyColor: Color {
        switch item.urgency(now: now) {
        case .critical, .expired: return .ember
        case .soon: return .orange
        default: return .pine
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let date = item.deadlineDate {
                    VStack(alignment: .leading, spacing: -1) {
                        Text(date, format: .dateTime.month(.abbreviated).locale(Locale(identifier: "zh_CN")))
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(String(format: "%02d", Calendar.current.component(.day, from: date)))
                            .font(.system(size: 19, weight: .semibold, design: .serif)).monospacedDigit()
                    }
                    .foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 2)
                    .padding(.leading, 8).frame(width: 73, height: 44, alignment: .leading)
                    .background { ConferenceLandscape(conference: item.conference, thumbnail: true) }
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(item.conference).font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.85)
                        if let level = item.ccf.ccf {
                            Text("CCF " + level).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).fixedSize()
                        }
                    }
                    HStack(spacing: 6) {
                        if let date = item.deadlineDate {
                            Text(date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                                .monospacedDigit().fixedSize()
                        }
                        Text(item.displayType).fixedSize()
                        if let note = item.note, note.count < 22 {
                            Text("· " + note).lineLimit(1).help(note)
                        } else if let domain = item.category.abbr {
                            Text("· " + domain)
                        }
                    }.font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(item.remaining(now: now))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(urgencyColor).fixedSize()
                    HStack(spacing: 9) {
                        Button(action: onToggleStar) {
                            Image(systemName: isStarred ? "star.fill" : "star")
                                .foregroundStyle(isStarred ? Color.orange : Color.secondary)
                        }.help(isStarred ? "取消收藏" : "收藏")
                        .opacity(isHovering || isExpanded || isStarred ? 1 : 0)
                        Button(action: onExportCalendar) { Image(systemName: "calendar.badge.plus") }.help("加入日历")
                            .opacity(isHovering || isExpanded ? 1 : 0)
                        Button(action: onToggleExpand) { Image(systemName: isExpanded ? "chevron.up" : "chevron.down") }
                            .help(isExpanded ? "收起详情" : "展开详情")
                    }.font(.system(size: 11)).foregroundStyle(.secondary).buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 3).padding(.vertical, 9)
            .contentShape(Rectangle()).onTapGesture(perform: onOpen)
            .help(item.full_name ?? item.conference)

            // 展开后的详情与操作抽屉
            if isExpanded {
                Divider().padding(.vertical, 2)
                VStack(alignment: .leading, spacing: 4) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.conference).font(.system(size: 17, weight: .bold, design: .serif))
                        if let full = item.full_name, !full.isEmpty {
                            Text(full).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: 195, alignment: .leading)
                    .padding(12).frame(maxWidth: .infinity, minHeight: 125, alignment: .leading)
                    .background { ConferenceLandscape(conference: item.conference) }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.bottom, 4)
                    HStack(spacing: 10) {
                        if let date = item.date, !date.isEmpty {
                            Label(date, systemImage: "calendar")
                        }
                        if let loc = item.location, !loc.isEmpty {
                            Label(loc, systemImage: "mappin.and.ellipse")
                        }
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                    if let note = item.note, !note.isEmpty {
                        Text("备注：\(note)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 6) {
                        if item.preferredURL != nil {
                            Button("官网", action: onOpen)
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                        }
                        if item.dblpURL != nil {
                            Button("DBLP", action: onOpenDBLP)
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                        }
                        Button("复制", action: onCopy)
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        Spacer()
                        Button("隐藏此条", role: .destructive, action: onHide)
                            .buttonStyle(.borderless)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.red)
                    }
                    .padding(.top, 3)
                }.padding(10)
            }
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.7).padding(.leading, 88)
        }
        .background(Color.pine.opacity(isExpanded ? 0.07 : isHovering ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 10))
        .onHover { isHovering = $0 }
    }

}
