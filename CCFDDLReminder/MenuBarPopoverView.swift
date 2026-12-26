import AppKit
import SwiftUI
import ImageIO

private enum PopoverTab: String, CaseIterable, Identifiable {
    case upcoming = "临近"
    case all = "全部"
    case starred = "收藏"
    var id: String { rawValue }
}

private enum DeadlineBucket: String, CaseIterable, Identifiable {
    case urgent = "7 天内"
    case month = "30 天内"
    case later = "30 天后"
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
    fileprivate static let panelInk = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.91, green: 0.95, blue: 0.94, alpha: 1)
            : NSColor(srgbRed: 0.065, green: 0.18, blue: 0.165, alpha: 1)
    })
    fileprivate static let copper = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 0.76, blue: 0.52, alpha: 1)
            : NSColor(srgbRed: 0.65, green: 0.28, blue: 0.075, alpha: 1)
    })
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
    private static let landscape: NSImage? = {
        guard let url = Bundle.main.url(forResource: "Summit", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 960]
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: bitmap, size: .zero)
    }()

    var body: some View {
        if let landscape = Self.landscape {
            Image(nsImage: landscape).resizable().scaledToFill().accessibilityHidden(true)
        }
    }
}

private struct PanelToolStyle: ButtonStyle {
    var tint = Color.pine
    var filled = false
    var radius: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(tint)
            .contentShape(RoundedRectangle(cornerRadius: radius))
            .background(tint.opacity(configuration.isPressed ? 0.20 : over ? 0.135 : filled ? 0.072 : 0),
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { over = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: over)
    }
}

struct MenuBarPopoverView: View {
    @ObservedObject var store: DataStore
    @ObservedObject private var updater = SoftwareUpdateStatus.shared

    let onOpenSettings: () -> Void
    let onOpenCatalog: () -> Void
    let onOpenJournals: () -> Void
    var onOpenIssues: (() -> Void)? = nil
    var onOpenCalendar: (() -> Void)? = nil
    let onClosePopover: () -> Void
    let onQuit: () -> Void

    @State private var selectedTab: PopoverTab = .upcoming
    @State private var searchText = ""
    @State private var showSearch = false
    @FocusState private var searchFocused: Bool
    @State private var quickLevel: String? = nil
    @State private var searchAllCached = false
    @State private var expandedItemID: String? = nil
    @State private var addingDeadline = false
    @Namespace private var tabIndicator

    // The cache includes past years. Compute each tab once per render, then reuse it for counts and rows.
    private struct TabLists {
        let all: [ConferenceItem]
        let upcoming: [ConferenceItem]
        let starred: [ConferenceItem]
    }

    private var isSearchingOrSlicing: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || quickLevel != nil || searchAllCached
    }

    private func baseItems(_ lists: TabLists) -> [ConferenceItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty && searchAllCached {
            let nowTs = store.now.timeIntervalSince1970
            return store.items
                .filter { ($0.deadline_ts ?? 0) > nowTs }
                .sorted { ($0.deadline_ts ?? 0) < ($1.deadline_ts ?? 0) }
        }
        switch selectedTab {
        case .upcoming: return lists.upcoming
        case .all: return lists.all
        case .starred: return lists.starred
        }
    }

    private func matches(_ item: ConferenceItem, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let terms = [
            item.displayConference,
            ConferenceDiscovery.aliases(for: item.baseConferenceName),
            item.full_name ?? "",
            item.category.abbr ?? "",
            item.category.name ?? "",
            item.displayType,
            item.type,
            item.note ?? "",
            item.location ?? "",
        ]
        return terms.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    private func displayedItems(_ lists: TabLists) -> [ConferenceItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let result = baseItems(lists).filter { item in
            if let level = quickLevel, item.ccf.ccf?.uppercased() != level {
                return false
            }
            return matches(item, query: query)
        }
        if selectedTab == .upcoming && query.isEmpty && quickLevel == nil {
            return Array(result.prefix(max(1, store.preferences.max_menu_items)))
        }
        return result
    }

    private var globalSearchCount: Int {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty, !searchAllCached else { return 0 }
        let nowTs = store.now.timeIntervalSince1970
        return store.items.filter { item in
            guard let ts = item.deadline_ts, ts > nowTs else { return false }
            return matches(item, query: query)
        }.count
    }

    private func bucket(for item: ConferenceItem) -> DeadlineBucket {
        switch item.urgency(now: store.now) {
        case .expired, .critical, .soon: return .urgent
        case .upcoming: return .month
        case .later: return .later
        }
    }

    private func groups(for items: [ConferenceItem]) -> [(DeadlineBucket, [ConferenceItem])] {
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
            if addingDeadline {
                Divider()
                LocalDeadlineEditor(store: store, item: nil) {
                    addingDeadline = false
                }
                .padding(18)
                Spacer()
            } else {
                if updater.hasUpdate && store.preferences.skipped_release_version != updater.latestVersion {
                    updateBanner
                }
                let lists = TabLists(all: store.filteredItems(), upcoming: store.upcomingItems(), starred: store.starredItems())
                searchAndTabs(lists)
                contentList(lists)
                Divider()
                footerBar
            }
        }
        .frame(width: 430, height: 580)
        .background(Color.paper.opacity(0.88))
        .background(.regularMaterial)
        .environment(\.landscapeStyle, LandscapeStyle(store.preferences, at: store.now))
        .tint(Color.pine)
        .onChange(of: store.items.filter(\.isIssue).count) { oldCount, newCount in
            if newCount > oldCount && !isSearchingOrSlicing && selectedTab == .upcoming { selectedTab = .all }
        }
        .onChange(of: store.preferences.custom_deadlines.count) { oldCount, newCount in
            if oldCount < newCount {
                selectedTab = .all
                quickLevel = nil
                searchText = ""
                searchAllCached = false
                showSearch = false
                expandedItemID = nil
            }
        }
        .onChange(of: store.preferences.included_conferences, initial: true) { _, _ in
            // 勾选后直接显示所有已关注的未来截止，不受“临近”天数或旧搜索条件影响。
            showSearch = false
            selectedTab = store.preferences.hasSelection || !store.preferences.custom_deadlines.isEmpty ||
                store.items.contains(where: \.isIssue) ? .all : .upcoming
            searchText = ""
            quickLevel = nil
            searchAllCached = false
            expandedItemID = nil
        }
    }

    // MARK: - 顶部标题栏

    private var headerBar: some View {
        HStack(spacing: 8) {
            SummitMark(tint: .pine)
            Text("CCF DDL")
                .font(.system(size: 19, weight: .bold, design: .serif))
                .tracking(0.25).fixedSize().foregroundStyle(Color.panelInk)
            Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 12)
            Text(store.now.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month().day().weekday()))
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.90)
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                Button(action: onOpenCatalog) {
                    HStack(spacing: 4) { Image(systemName: "checklist"); Text("会议") }
                        .padding(.horizontal, 7).frame(height: 27)
                }
                .help("选择关注或排除的会议").accessibilityLabel("会议库")
                Button(action: onOpenJournals) {
                    HStack(spacing: 4) { Image(systemName: "books.vertical"); Text("期刊") }
                        .padding(.horizontal, 7).frame(height: 27)
                }
                .help("浏览期刊库、添加特刊截止").accessibilityLabel("期刊库")
            }
            .buttonStyle(PanelToolStyle(filled: true))
            .font(.system(size: 11.5, weight: .medium)).fixedSize()
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape").font(.system(size: 14, weight: .medium))
                    .frame(width: 26, height: 27)
            }.buttonStyle(PanelToolStyle(tint: .primary.opacity(0.72)))
             .help("偏好设置").accessibilityLabel("偏好设置")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14).padding(.bottom, 10)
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
                    .foregroundStyle(Color.ember)
                Text("发现新版本 \(updater.latestVersion ?? "")")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("前往下载")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.pine)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.ember.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    // MARK: - 搜索框、标签页与快速级别筛选

    private func searchAndTabs(_ lists: TabLists) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 1) {
                    tabButton(.all, count: lists.all.count)
                    tabButton(.upcoming, count: lists.upcoming.count)
                        .help("未来 \(store.preferences.remind_days_ahead) 天")
                    tabButton(.starred, count: lists.starred.count)
                }
                .padding(2.5)
                .background(Color.pine.opacity(0.065), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer(minLength: 0)
                Menu {
                    Button("全部级别") { quickLevel = nil }
                    ForEach(DataStore.allCCFLevels, id: \.self) { level in
                        Button("CCF \(level)") { quickLevel = level }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "line.3.horizontal.decrease")
                        Text(quickLevel.map { "CCF \($0)" } ?? "全部级别")
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(quickLevel == nil ? Color.primary.opacity(0.68) : Color.pine)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Rectangle().fill(Color.primary.opacity(0.13)).frame(width: 1, height: 12)
                Button {
                    showSearch.toggle()
                    searchFocused = showSearch
                    if !showSearch { searchText = ""; searchAllCached = false }
                } label: {
                    Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                        .font(.system(size: 13, weight: .medium)).frame(width: 26, height: 26)
                }
                .buttonStyle(PanelToolStyle(tint: showSearch ? .pine : .primary.opacity(0.72), filled: showSearch))
                .keyboardShortcut("f", modifiers: .command)
                .accessibilityLabel(showSearch ? "关闭搜索" : "搜索日程")
                .help("搜索日程 (⌘F)")
            }
            if showSearch {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索会议、特刊、领域或备注", text: $searchText)
                        .textFieldStyle(.plain).focused($searchFocused)
                        .onExitCommand {
                            showSearch = false
                            searchText = ""
                            searchAllCached = false
                        }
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
                        Text("正在搜索全部日程，已忽略个人筛选").foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复筛选") { searchAllCached = false }.buttonStyle(.plain).foregroundStyle(Color.pine)
                    }.font(.caption).padding(.bottom, 9)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func tabButton(_ tab: PopoverTab, count: Int) -> some View {
        let selected = selectedTab == tab && !searchAllCached
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                searchAllCached = false
                selectedTab = tab
                expandedItemID = nil
            }
        } label: {
            HStack(spacing: 5) {
                Text(tab.rawValue).font(.system(size: 12, weight: selected ? .semibold : .medium))
                Text(String(count)).font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .monospacedDigit().foregroundStyle(selected ? Color.accentInk.opacity(0.90) : .secondary)
            }
            .foregroundStyle(selected ? Color.accentInk : Color.primary.opacity(0.72))
            .padding(.horizontal, 12).frame(height: 25).fixedSize()
            .contentShape(Rectangle())
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.pine)
                        .matchedGeometryEffect(id: "tab", in: tabIndicator)
                        .shadow(color: Color.pine.opacity(0.18), radius: 2, y: 1)
                }
            }
        }.buttonStyle(.plain)
    }

    // MARK: - 列表内容区

    private func contentList(_ lists: TabLists) -> some View {
        let displayed = displayedItems(lists)
        let showHeroCard = !isSearchingOrSlicing && selectedTab != .starred
        let rows = showHeroCard ? Array(displayed.dropFirst()) : displayed
        let grouped = groups(for: rows)
        return Group {
            if store.items.isEmpty {
                emptyState(
                    symbol: store.isUpdating ? "arrow.triangle.2.circlepath" : "tray",
                    title: store.isUpdating ? "正在获取会议数据…" : "暂无本地会议数据",
                    detail: store.isUpdating ? "首次抓取约需数秒，请稍候" : "从 ccfddl.com 同步会议库和最新截止日期",
                    primaryTitle: store.isUpdating ? nil : "立即获取数据",
                    primaryAction: { store.runUpdateNow(userInitiated: true) },
                    secondaryTitle: store.catalog.isEmpty ? nil : "浏览会议库",
                    secondaryAction: onOpenCatalog
                )
            } else if displayed.isEmpty {
                emptyFilteredState(lists.all)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if showHeroCard, let hero = displayed.first {
                            HeroDeadlineCard(
                                item: hero,
                                now: store.now,
                                isStarred: store.isStarred(hero),
                                isExpanded: expandedItemID == hero.id,
                                onToggleExpand: { toggleDetail(for: hero) },
                                onOpen: { openURL(hero.preferredURL) },
                                onOpenDBLP: { openURL(hero.dblpURL) },
                                onToggleStar: { store.toggleStar(hero) },
                                onExportCalendar: { store.exportToCalendar(hero) },
                                onCopy: { store.copyDeadlineSummary(hero) }
                            )
                            .padding(.bottom, 9)
                            if expandedItemID == hero.id {
                                DeadlineDetail(store: store, item: hero, onOpen: openURL)
                                    .id(hero.id).padding(.bottom, 6)
                            }
                        }

                        if grouped.count > 1 && !isSearchingOrSlicing {
                            ForEach(grouped, id: \.0) { groupBucket, items in
                                sectionTitle(groupBucket.rawValue, count: items.count, tint: groupBucket.tint)
                                rowGroup(items)
                            }
                        } else {
                            if showHeroCard && !rows.isEmpty {
                                sectionTitle("接下来", count: rows.count, tint: .pine)
                            }
                            if !rows.isEmpty { rowGroup(rows) }
                        }

                        if selectedTab == .all && !isSearchingOrSlicing && store.preferences.hasSelection {
                            let missing = SharedDataStore.missingConferences(store.preferences.included_conferences, in: lists.all)
                            if !missing.isEmpty {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "calendar.badge.clock")
                                        .font(.system(size: 13)).foregroundStyle(Color.pine).padding(.top, 1)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("暂未匹配到截止日期").font(.system(size: 11.5, weight: .medium))
                                        Text(missing.joined(separator: "、")).lineSpacing(2)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .font(.system(size: 11)).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(11).background(Color.pine.opacity(0.046), in: RoundedRectangle(cornerRadius: 11))
                                .padding(.top, 8)
                            }
                        }

                        if selectedTab == .upcoming && !isSearchingOrSlicing && lists.upcoming.count > store.preferences.max_menu_items {
                            Button {
                                selectedTab = .all
                            } label: {
                                Text("还有 \(lists.upcoming.count - store.preferences.max_menu_items) 条临近截止 · 查看全部")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Color.pine)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                }
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .white, location: 0.015),
                    .init(color: .white, location: 0.97), .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .id(store.preferences.included_conferences)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sectionTitle(_ title: String, count: Int, tint: Color) -> some View {
        HStack(spacing: 7) {
            Circle().fill(tint).frame(width: 6, height: 6)
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(tint)
            Text(String(count)).font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(tint)
                .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 16)
                .background(tint.opacity(0.09), in: Capsule())
            Rectangle().fill(tint.opacity(0.16)).frame(height: 0.7)
        }
        .padding(.horizontal, 3).padding(.top, 6).padding(.bottom, 2)
        .accessibilityElement(children: .combine)
    }

    private func toggleDetail(for item: ConferenceItem) {
        withAnimation(.easeInOut(duration: 0.16)) {
            expandedItemID = expandedItemID == item.id ? nil : item.id
        }
    }

    @Environment(\.colorScheme) private var scheme

    private func rowGroup(_ entries: [ConferenceItem]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(entries) { item in
                rowView(for: item, isLast: item.id == entries.last?.id)
            }
        }
        .background(Color.white.opacity(scheme == .dark ? 0.038 : 0.68), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.pine.opacity(0.09), lineWidth: 0.7).allowsHitTesting(false))
        .padding(.top, 4).padding(.bottom, 3)
    }

    private func rowView(for item: ConferenceItem, isLast: Bool) -> some View {
        VStack(spacing: 0) {
            ConferenceRowView(
                item: item,
                now: store.now,
                isStarred: store.isStarred(item),
                isExpanded: expandedItemID == item.id,
                isLast: isLast,
                plainDate: store.preferences.art_mode == "minimal" || store.preferences.list_style == "plain",
                onToggleExpand: { toggleDetail(for: item) },
                onToggleStar: { store.toggleStar(item) },
                onExportCalendar: { store.exportToCalendar(item) }
            )
            if expandedItemID == item.id {
                DeadlineDetail(store: store, item: item, onOpen: openURL)
                    .padding(.bottom, 6)
            }
        }
    }

    private func openURL(_ url: URL?) {
        guard let url = url else { return }
        NSWorkspace.shared.open(url)
        onClosePopover()
    }

    private func emptyFilteredState(_ filteredItems: [ConferenceItem]) -> some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let count = globalSearchCount
            if count > 0 {
                return AnyView(emptyState(
                    symbol: "magnifyingglass",
                    title: "当前筛选下无“\(query)”",
                    detail: "在全部缓存日程中找到 \(count) 条匹配结果",
                    primaryTitle: "在全库中查看 (\(count))",
                    primaryAction: { quickLevel = nil; searchAllCached = true },
                    secondaryTitle: "去会议库勾选",
                    secondaryAction: onOpenCatalog
                ))
            }
            return AnyView(emptyState(
                symbol: "magnifyingglass",
                title: "未找到匹配日程",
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
                detail = "\(other.displayConference) · \(other.displayType) 还剩 \(other.remaining(now: store.now))。可在筛选规则中开启此类型。"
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
                    detail: "你的筛选条件下共有 \(filteredItems.count) 条更远期的日程",
                    primaryTitle: "查看全部 \(filteredItems.count) 条日程",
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
                title: quickLevel != nil ? "当前筛选下无 CCF \(quickLevel!) 会议" : "暂无符合条件的未来日程",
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
                title: "还没有收藏的日程",
                detail: "在日程或特刊上点亮星标，即可在这里查看",
                primaryTitle: "浏览全部日程",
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
            if store.preferences.art_mode != "minimal",
               symbol == "calendar.badge.clock" || symbol == "tray" || symbol == "calendar.badge.checkmark" {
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
                    if singleSelection == nil && store.preferences.art_mode == "scenery" && store.preferences.art_scene == "auto" {
                        SummitArt()
                    } else {
                        ConferenceLandscape(conference: singleSelection ?? "ICML")
                    }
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
        HStack(spacing: 5) {
            Circle().fill(statusDotColor)
                .frame(width: 6, height: 6)
                .background(Circle().fill(statusDotColor.opacity(0.13)).padding(-3))
                .padding(.horizontal, 4)
            Text(footerStatusText)
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.91)
            Spacer(minLength: 0)
            if let onOpenIssues {
                Button(action: onOpenIssues) {
                    Image(systemName: "newspaper").frame(width: 26, height: 26)
                }.help("特刊发现").accessibilityLabel("特刊发现")
            }
            if let onOpenCalendar {
                Button(action: onOpenCalendar) {
                    Image(systemName: "calendar").frame(width: 26, height: 26)
                }.help("截止日历").accessibilityLabel("截止日历")
            }
            Button { addingDeadline = true } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 26, height: 26)
            }.buttonStyle(PanelToolStyle(filled: true))
                .help("新增自定义截止").accessibilityLabel("新增自定义截止")
            Button { store.runUpdateNow(userInitiated: true) } label: {
                Group {
                    if store.isUpdating { ProgressView().controlSize(.small) }
                    else { Image(systemName: "arrow.clockwise") }
                }.frame(width: 26, height: 26)
            }.disabled(store.isUpdating).help("刷新会议数据").accessibilityLabel("刷新会议数据")
            Rectangle().fill(Color.primary.opacity(0.14)).frame(width: 1, height: 12)
            Button(action: onQuit) {
                Image(systemName: "power").frame(width: 26, height: 26)
            }.help("退出 CCF DDL").accessibilityLabel("退出 CCF DDL")
        }
        .font(.system(size: 13, weight: .medium))
        .buttonStyle(PanelToolStyle(tint: .primary.opacity(0.66)))
        .padding(.horizontal, 16).padding(.vertical, 7)
        .background(Color.pine.opacity(0.025))
    }

    private var statusDotColor: Color {
        if store.isUpdating { return .pine }
        if store.lastUpdateFailed { return .red }
        if store.isDataStale { return .orange }
        return .pine
    }

    private var footerStatusText: String {
        if store.isUpdating { return "正在同步最新数据…" }
        if store.lastUpdateFailed {
            return store.lastFetchedDate == nil ? "更新失败 · 离线会议库" : "上次更新失败（使用缓存）"
        }
        if let date = store.lastFetchedDate {
            let fmt = DateFormatter()
            fmt.dateFormat = Calendar.current.isDate(date, inSameDayAs: store.now) ? "HH:mm" : "MM-dd HH:mm"
            return "\(fmt.string(from: date)) 更新 · \(store.catalog.count) 个会议"
        }
        return store.catalog.isEmpty ? "未同步数据" : "内置会议库 · 待同步截止日期"
    }
}

// MARK: - 首屏焦点倒计时大卡片

private struct HeroDeadlineCard: View {
    @Environment(\.landscapeStyle) private var style
    private var ink: Color { style.minimal ? .primary : .white }
    private var accent: Color { style.minimal ? .pine : .moon }
    private var urgent: Color { style.minimal ? .ember : Color(red: 1, green: 0.69, blue: 0.53) }
    private var shadowInk: Color { style.minimal ? .clear : .black }
    let item: ConferenceItem
    let now: Date
    let isStarred: Bool
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onOpen: () -> Void
    let onOpenDBLP: () -> Void
    let onToggleStar: () -> Void
    let onExportCalendar: () -> Void
    let onCopy: () -> Bool

    private var issueParts: [String] {
        item.isIssue ? item.displayConference.components(separatedBy: " · ") : []
    }

    private var metadata: String {
        [issueParts.count > 1 ? issueParts.first : nil, item.category.abbr, item.displayType]
            .compactMap { $0 }.joined(separator: "  ·  ")
    }

    private var titleText: String {
        issueParts.count > 1 ? issueParts.dropFirst().joined(separator: " · ") : item.displayConference
    }

    private var longTitle: Bool { item.isIssue || titleText.count > 20 }

    private var categoryBar: some View {
        HStack(spacing: 8) {
            if let level = item.ccf.ccf {
                Text("CCF " + level)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded)).tracking(0.35)
                    .foregroundStyle(style.minimal ? Color.accentInk : Color(red: 0.14, green: 0.17, blue: 0.145))
                    .padding(.horizontal, 7).frame(height: 19)
                    .background(accent, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            Text(metadata).font(.system(size: 11, weight: .semibold)).tracking(0.6)
                .lineLimit(1).shadow(color: shadowInk.opacity(0.45), radius: 2)
            Spacer(minLength: 0)
            Button(action: onToggleStar) {
                Image(systemName: isStarred ? "star.fill" : "star")
                    .symbolEffect(.bounce, value: isStarred)
                    .foregroundStyle(isStarred ? (style.minimal ? Color.orange : Color.moon) : ink)
                    .font(.system(size: 13, weight: .medium)).frame(width: 27, height: 27)
                    .background(style.minimal ? Color.pine.opacity(0.09) : .black.opacity(0.36), in: Circle())
                    .overlay(Circle().strokeBorder(ink.opacity(style.minimal ? 0.08 : 0.25), lineWidth: 0.7))
            }
            .help(isStarred ? "取消收藏" : "收藏此日程")
            .accessibilityLabel(isStarred ? "取消收藏" : "收藏此日程")
        }
    }

    private var title: some View {
        Button(action: item.preferredURL == nil ? onToggleExpand : onOpen) {
            Text(titleText)
                .font(.system(size: longTitle ? 18.5 : 28, weight: .bold, design: .serif))
                .lineLimit(longTitle ? 4 : 1).minimumScaleFactor(longTitle ? 0.86 : 0.68)
                .multilineTextAlignment(.leading).lineSpacing(longTitle ? 0.75 : 0)
                .shadow(color: shadowInk.opacity(0.56), radius: 3, y: 1)
                .frame(maxWidth: longTitle || item.isCustom ? .infinity : 258, alignment: .leading)
                .contentShape(Rectangle())
        }
        .help(item.preferredURL == nil ? item.displayConference + " · 展开详情" :
            item.isIssue ? item.displayConference + " · 打开征稿页" : "打开会议官网")
    }

    private var deadlineLine: some View {
        HStack(spacing: 6) {
            Image(systemName: item.isIssue ? "calendar" : "clock").font(.system(size: 11))
            if let day = item.issue_day {
                Text(day).fontWeight(.semibold)
                Text("·").opacity(0.8)
                Text("时区以征稿页为准").opacity(0.84)
            } else if let date = item.deadlineDate {
                Text("本地 " + Self.dateFormatter.string(from: date)).fontWeight(.semibold)
                    .help("本地时间 " + date.formatted(date: .numeric, time: .shortened))
                if let original = item.originalDeadlineText {
                    Rectangle().fill(ink.opacity(0.43)).frame(width: 1, height: 10).padding(.horizontal, 2)
                    Text(original).opacity(0.91).help("原始截止时间 " + original)
                }
            }
        }
        .font(.system(size: 11, weight: .medium)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.82)
        .shadow(color: shadowInk.opacity(0.65), radius: 2)
        .accessibilityElement(children: .combine)
    }

    private var countdown: some View {
        let seconds = max(0, Int(item.deadlineDate?.timeIntervalSince(now) ?? 0))
        return HStack(alignment: .firstTextBaseline, spacing: 9) {
            if let days = item.issueDays(now) {
                if days > 0 {
                    unit(String(days), "天后截稿")
                } else {
                    Text(days == 0 ? "今日截稿" : "已截止").font(.system(size: 23, weight: .semibold))
                }
            } else if seconds >= 86400 {
                unit(String(seconds / 86400), "天")
                unit(String(seconds / 3600 % 24), "时")
            } else if seconds >= 3600 {
                unit(String(seconds / 3600), "时")
                unit(String(seconds / 60 % 60), "分")
            } else {
                unit(seconds < 60 ? "<1" : String(seconds / 60), "分")
            }
        }
        .foregroundStyle(item.urgency(now: now) <= .soon ? urgent : accent)
        .shadow(color: shadowInk.opacity(0.26), radius: 2, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("剩余 " + item.remaining(now: now))
    }

    private func unit(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value).font(.system(size: 39, weight: .medium, design: .serif)).monospacedDigit()
            Text(label).font(.system(size: 13, weight: .medium))
        }
    }

    // Keep the last-month indicator at the edge of the artwork, separate from the dates.
    private var monthScale: some View {
        let left = item.issueDays(now).map { Double($0) * 86400 } ?? item.deadlineDate?.timeIntervalSince(now) ?? 0
        let elapsed = min(1, max(0, 1 - left / (30 * 86400)))
        return GeometryReader { bounds in
            Rectangle().fill(ink.opacity(style.minimal ? 0.10 : 0.20))
                .overlay(alignment: .leading) {
                    if elapsed > 0 {
                        let tint = item.urgency(now: now) <= .soon ? urgent : accent
                        Capsule().fill(LinearGradient(colors: [tint.opacity(0.58), tint], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(2, bounds.size.width * elapsed))
                            .overlay(alignment: .trailing) {
                                Circle().fill(tint).frame(width: 5, height: 5)
                                    .background(Circle().fill(tint.opacity(0.27)).padding(-2))
                                    .shadow(color: tint.opacity(0.5), radius: 2)
                            }
                    }
                }
        }.frame(height: elapsed > 0 ? 2 : 0.7)
        .help("最后 30 天的倒计时进度")
    }

    private var actions: some View {
        HStack(spacing: 5) {
            Button(action: onToggleExpand) {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold))
                    Text(isExpanded ? "收起" : "详情")
                }.padding(.horizontal, 7).frame(height: 25)
            }.buttonStyle(PanelToolStyle(tint: ink, filled: true, radius: 7))
            if item.preferredURL != nil {
                Button(action: onOpen) {
                    HStack(spacing: 4) {
                        Text(item.isIssue ? "征稿页" : "会议官网")
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                    }.padding(.horizontal, 6).frame(height: 26)
                }.help(item.full_name ?? (item.isIssue ? "打开征稿页" : "打开会议官网"))
            }
            Button(action: onExportCalendar) {
                HStack(spacing: 5) { Image(systemName: "calendar.badge.plus"); Text("加入日历") }
                    .padding(.horizontal, 6).frame(height: 26)
            }
            Spacer(minLength: 0)
            if item.dblpURL != nil {
                Button(action: onOpenDBLP) { Text("DBLP").padding(.horizontal, 5).frame(height: 26) }
            }
            CopyDeadlineButton(iconOnly: true, copy: onCopy)
        }
        .font(.system(size: 11.5, weight: .medium))
        .buttonStyle(PanelToolStyle(tint: ink))
        .padding(.horizontal, 11).frame(height: 38)
        .background(style.minimal ? Color.pine.opacity(0.045) : Color.black.opacity(0.26))
    }

    private var backdrop: some View {
        ZStack {
            if style.minimal {
                Color.paper.overlay(Color.pine.opacity(0.035))
            } else {
                ConferenceLandscape(conference: item.conference)
                LinearGradient(colors: [Color(red: 0.015, green: 0.065, blue: 0.09).opacity(0.42), .clear],
                               startPoint: .leading, endPoint: .trailing)
                if longTitle {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.48), location: 0),
                        .init(color: .black.opacity(0.34), location: 0.36),
                        .init(color: .clear, location: 0.65)
                    ], startPoint: .top, endPoint: .bottom)
                }
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.48),
                    .init(color: .black.opacity(0.42), location: 0.75),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .allowsHitTesting(false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                categoryBar
                title.padding(.top, 1)
                if let note = item.note, !note.isEmpty {
                    Text(note).font(.system(size: 11.5)).lineLimit(1)
                        .frame(maxWidth: 260, alignment: .leading)
                        .foregroundStyle(ink.opacity(0.85)).padding(.top, 2).help(note)
                }
                Spacer(minLength: 2)
                countdown
                deadlineLine.padding(.top, 1)
            }
            .padding(.horizontal, 17).padding(.top, 10).padding(.bottom, 12)
            monthScale
            actions
        }
        .buttonStyle(.plain).foregroundStyle(ink)
        .frame(maxWidth: .infinity)
        .frame(minHeight: style.minimal && !longTitle ? 194 : 209)
        .background { backdrop }
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
            .strokeBorder(style.mode == "glass" ? Color.white.opacity(0.32) : style.minimal ? Color.pine.opacity(0.16) : Color.white.opacity(0.10)))
        .shadow(color: shadowInk.opacity(0.13), radius: 5, y: 3)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd HH:mm"
        return f
    }()
}

// MARK: - 按本地日期排列的会议日程

struct ConferenceDateTile: View {
    let date: Date
    let conference: String
    let plainDate: Bool
    var urgencyColor: Color = .pine
    var distant = false

    var body: some View {
        VStack(alignment: .leading, spacing: -1) {
            Text(date, format: .dateTime.month(.abbreviated).locale(Locale(identifier: "zh_CN")))
                .font(.system(size: 9.5, weight: .semibold))
            Text(String(format: "%02d", Calendar.current.component(.day, from: date)))
                .font(.system(size: 20, weight: .semibold, design: .serif)).monospacedDigit()
        }
        .foregroundStyle(plainDate ? urgencyColor : Color.white)
        .shadow(color: .black.opacity(plainDate ? 0 : 0.7), radius: 2)
        .padding(.leading, plainDate ? 0 : 8)
        .frame(width: plainDate ? 50 : 66, height: 44, alignment: plainDate ? .center : .leading)
        .background {
            if plainDate {
                urgencyColor.opacity(0.08)
            } else {
                ConferenceLandscape(conference: conference, thumbnail: true)
                    .saturation(distant ? 0.7 : 0.96)
                    .overlay(LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .leading, endPoint: .trailing))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct ConferenceRowView: View {
    let item: ConferenceItem
    let now: Date
    let isStarred: Bool
    let isExpanded: Bool
    let isLast: Bool
    let plainDate: Bool
    let onToggleExpand: () -> Void
    let onToggleStar: () -> Void
    let onExportCalendar: () -> Void

    @State private var isHovering = false

    private var urgencyColor: Color {
        switch item.urgency(now: now) {
        case .critical, .expired: return .ember
        case .soon: return .copper
        default: return .pine
        }
    }

    private var journalTitle: (abbreviation: String?, title: String) {
        let name = item.displayConference
        if item.journal_id != nil, let cut = name.range(of: " · ") {
            return (String(name[..<cut.lowerBound]), String(name[cut.upperBound...]))
        }
        return (nil, name)
    }

    private func badge(_ level: String) -> some View {
        Text("CCF " + level)
            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.pine)
            .padding(.horizontal, 5).frame(height: 15)
            .background(Color.pine.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
            .fixedSize()
    }

    private var summary: some View {
        let names = journalTitle
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(names.title)
                    .font(.system(size: item.isIssue ? 12.5 : 14, weight: item.isIssue ? .medium : .semibold))
                    .lineLimit(item.isIssue || item.journal_id != nil ? 3 : 1)
                    .truncationMode(.tail).foregroundStyle(Color.panelInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(item.displayConference)
                if let level = item.ccf.ccf, item.journal_id == nil { badge(level) }
            }
            HStack(spacing: 5) {
                if let abbr = names.abbreviation {
                    Text(abbr).fontWeight(.semibold).foregroundStyle(Color.pine).lineLimit(1)
                }
                if !item.isIssue, let date = item.deadlineDate {
                    Text(date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .monospacedDigit().fixedSize()
                }
                Text(item.displayType).lineLimit(1)
                if let level = item.ccf.ccf, item.journal_id != nil {
                    badge(level)
                }
                if let note = item.note, note.count < 22 {
                    Text("· " + note).lineLimit(1).help(note)
                } else if let domain = item.category.abbr {
                    Text("· " + domain).lineLimit(1)
                }
            }
            .font(.system(size: 10.5, weight: .regular))
            .foregroundStyle(Color.panelInk.opacity(0.66))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var controls: some View {
        HStack(spacing: 4) {
            if isHovering || isExpanded || isStarred {
                Button(action: onToggleStar) {
                    Image(systemName: isStarred ? "star.fill" : "star")
                        .symbolEffect(.bounce, value: isStarred)
                        .foregroundStyle(isStarred ? Color.orange : Color.secondary)
                        .frame(width: 18, height: 18)
                }.help(isStarred ? "取消收藏" : "收藏")
            }
            if isHovering || isExpanded {
                Button(action: onExportCalendar) {
                    Image(systemName: "calendar.badge.plus").frame(width: 18, height: 18)
                }.help("加入日历")
            }
            Button(action: onToggleExpand) {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .medium)).frame(width: 18, height: 18)
            }
            .help(isExpanded ? "收起详情" : "展开详情")
        }
        .frame(width: 62, height: 17, alignment: .trailing)
        .font(.system(size: 11)).buttonStyle(PanelToolStyle(tint: Color.panelInk.opacity(0.61), radius: 5))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 11) {
                    if let date = item.deadlineDate {
                        ConferenceDateTile(date: date, conference: item.conference, plainDate: plainDate,
                                           urgencyColor: urgencyColor, distant: item.urgency(now: now) == .later)
                    }
                    summary
                }
                .contentShape(Rectangle()).onTapGesture(perform: onToggleExpand)
                .help(item.isIssue ? item.displayConference : item.full_name ?? item.conference)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(item.remaining(now: now))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(urgencyColor).fixedSize()
                        .padding(.horizontal, 7).frame(minHeight: 20)
                        .background(urgencyColor.opacity(0.085), in: RoundedRectangle(cornerRadius: 6))
                        .onTapGesture(perform: onToggleExpand)
                    controls
                }
            }
            .padding(.horizontal, 7).padding(.vertical, 8)
            Rectangle().fill(Color.pine.opacity(isExpanded || isLast ? 0 : 0.09)).frame(height: 0.6)
                .padding(.leading, plainDate ? 68 : 84).padding(.trailing, 7)
        }
        .background(Color.pine.opacity(isExpanded ? 0.085 : isHovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 11))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: isStarred ? "取消收藏" : "收藏") { onToggleStar() }
        .accessibilityAction(named: "加入日历") { onExportCalendar() }
    }
}

// MARK: - 焦点卡和列表共用的日程详情

private struct DeadlineDetail: View {
    @ObservedObject var store: DataStore
    let item: ConferenceItem
    let onOpen: (URL?) -> Void
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if editing {
                LocalDeadlineEditor(store: store, item: item) { editing = false }
            } else {
                if let journalID = item.journal_id {
                    if let journal = store.journals.first(where: { $0.id == journalID }) {
                        HStack {
                            Label(journal.title, systemImage: "book.closed")
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if let url = journal.preferredURL {
                                Link(journal.linkLabel, destination: url).fixedSize()
                            }
                        }
                    }
                    Text(item.displayConference).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.panelInk).fixedSize(horizontal: false, vertical: true)
                } else if let full = item.full_name, !full.isEmpty {
                    Text(full).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.panelInk).fixedSize(horizontal: false, vertical: true)
                }
                if let day = item.issue_day {
                    Label("截稿 " + day + " · 时区以征稿页为准", systemImage: "calendar")
                        .foregroundStyle(Color.pine)
                } else if let date = item.deadlineDate {
                    let adjusted = store.preferences.deadline_overrides[item.id]?.deadline_ts != nil
                    Label((adjusted ? "本地改期  " : "本地截止  ") + Self.dateFormatter.string(from: date),
                          systemImage: "clock")
                        .foregroundStyle(adjusted ? Color.ember : Color.pine)
                }
                if let original = item.originalDeadlineText {
                    Label("原截止  " + original, systemImage: "globe")
                }
                if let note = item.note, !note.isEmpty {
                    Label(note, systemImage: "note.text").fixedSize(horizontal: false, vertical: true)
                }
                actions
                if !item.isCustom && !item.isIssue {
                    timeline
                    if let location = item.location, !location.isEmpty {
                        Label(location, systemImage: "mappin.and.ellipse").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .font(.system(size: 11.5))
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(Color.pine.opacity(0.043), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.pine.opacity(0.09)))
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if let url = item.preferredURL {
                Button(item.isIssue ? "征稿页" : "官网") { onOpen(url) }
            }
            if let url = item.dblpURL {
                Button("DBLP") { onOpen(url) }
            }
            CopyDeadlineButton { store.copyDeadlineSummary(item) }
            if !item.isIssue {
                Button(item.isCustom ? "编辑" : "改期与备注") { editing = true }
                    .buttonStyle(.borderedProminent)
            }
            Spacer(minLength: 0)
            Button("隐藏此条") { store.hideItem(item) }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.ember)
        }
        .controlSize(.small)
        .buttonStyle(.bordered)
    }

    private var timeline: some View {
        let nodes = store.timeline(for: item)
        // When all stages share one submission round, the note is already shown above.
        let distinctRounds = nodes.contains { $0.note != item.note }
        return VStack(alignment: .leading, spacing: 7) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .foregroundStyle(Color.pine)
                Text("投稿时间线").fontWeight(.semibold).foregroundStyle(Color.panelInk)
                Spacer()
                Text("本地时间").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }.padding(.bottom, 2)
            ForEach(nodes) { node in
                let selected = node.id == item.id
                let expired = (node.deadlineDate ?? .distantPast) <= store.now
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: selected ? "largecircle.fill.circle" : expired ? "circle.dashed" : "circle")
                        .font(.system(size: 9))
                        .accessibilityLabel(selected ? "当前节点" : expired ? "已过期" : "待截止")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(node.displayType)
                        if distinctRounds, let note = node.note, !note.isEmpty {
                            Text(note).font(.system(size: 10)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    if let date = node.deadlineDate {
                        Text(Self.dateFormatter.string(from: date)).fixedSize()
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular, design: .rounded))
                            .monospacedDigit()
                            .help(node.originalDeadlineText ?? "本地时间")
                    }
                }
                .foregroundStyle(selected ? Color.pine : expired ? Color.secondary : Color.primary)
                .fontWeight(selected ? .semibold : .regular)
                .padding(.vertical, 4).padding(.horizontal, 6)
                .background(Color.pine.opacity(selected ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 6))
            }
            if let date = item.date, !date.isEmpty, !nodes.contains(where: { $0.type == "Conference Opening" }) {
                Label("会议日期  " + date, systemImage: "calendar").foregroundStyle(.secondary)
            }
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
}

private struct CopyDeadlineButton: View {
    var iconOnly = false
    let copy: () -> Bool
    @State private var copied: Bool?
    @State private var attempt = 0
    private var label: String { copied == nil ? "复制截止信息" : copied == true ? "已复制" : "复制失败" }

    var body: some View {
        Button {
            copied = copy()
            attempt += 1
        } label: {
            if iconOnly {
                Image(systemName: copied == nil ? "doc.on.doc" : copied == true ? "checkmark" : "exclamationmark.circle")
                    .frame(width: 23, height: 24).accessibilityLabel(label)
            } else {
                Text(copied == nil ? "复制" : copied == true ? "✓ 已复制" : "复制失败")
            }
        }
        .help(label)
        .task(id: attempt) {
            guard copied != nil else { return }
            do {
                try await Task.sleep(for: .milliseconds(1500))
                copied = nil
            } catch { return }
        }
    }
}
