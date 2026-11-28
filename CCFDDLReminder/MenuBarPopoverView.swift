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

    var symbol: String {
        switch self {
        case .urgent: return "flame.fill"
        case .month: return "calendar.badge.clock"
        case .later: return "calendar"
        }
    }

    var tint: Color {
        switch self {
        case .urgent: return .red
        case .month: return .blue
        case .later: return .secondary
        }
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
        .background(.ultraThinMaterial)
    }

    // MARK: - 顶部标题栏

    private var headerBar: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.24), Color.accentColor.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 32, height: 32)
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text("CCF 会议截止")
                        .font(.system(size: 14, weight: .bold))
                    Text("未来 \(store.preferences.remind_days_ahead) 天")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.065), in: Capsule())
                }
                Text(headerSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: onOpenCatalog) {
                HStack(spacing: 4) {
                    Image(systemName: "checklist")
                        .font(.system(size: 11, weight: .semibold))
                    Text("选会议")
                        .font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.accentColor.opacity(0.13), in: Capsule())
                .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .help("打开 385 个 CCF 会议库可视化勾选")

            Button {
                store.runUpdateNow(userInitiated: true)
            } label: {
                if store.isUpdating {
                    ProgressView().controlSize(.small).frame(width: 16, height: 16)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                }
            }
            .buttonStyle(.borderless)
            .disabled(store.isUpdating)
            .help("立即更新会议数据")

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("偏好设置 (⌘,)")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var headerSubtitle: String {
        if store.isUpdating { return "正在同步 ccfddl.com 最新数据…" }
        if store.items.isEmpty { return "尚未获取会议数据" }
        let whitelistHint = store.preferences.included_conferences.isEmpty
            ? ""
            : " · 已关注 \(store.preferences.included_conferences.count) 场"
        return "\(upcomingItems.count) 项临近 · \(filteredItems.count) 项待投\(whitelistHint)"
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
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("搜索会议简称、全称、领域或备注…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        searchAllCached = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))

            HStack(spacing: 6) {
                tabButton(.upcoming, count: upcomingItems.count)
                tabButton(.all, count: filteredItems.count)
                tabButton(.starred, count: starredItems.count)

                Spacer(minLength: 4)

                HStack(spacing: 3) {
                    levelChip(nil, label: "全")
                    levelChip("A", label: "A")
                    levelChip("B", label: "B")
                    levelChip("C", label: "C")
                }
            }

            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && searchAllCached {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 10))
                    Text("当前正在全部 \(store.items.count) 条缓存会议中搜索（忽略个人筛选）")
                        .font(.system(size: 10.5))
                    Spacer()
                    Button("恢复筛选") { searchAllCached = false }
                        .font(.system(size: 10.5, weight: .semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private func tabButton(_ tab: PopoverTab, count: Int) -> some View {
        let isSelected = selectedTab == tab && !searchAllCached
        return Button {
            searchAllCached = false
            selectedTab = tab
        } label: {
            HStack(spacing: 4) {
                Text(tab.rawValue)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
            )
            .foregroundStyle(isSelected ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
    }

    private func levelChip(_ level: String?, label: String) -> some View {
        let active = quickLevel == level
        return Button {
            quickLevel = level
        } label: {
            Text(label)
                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                .frame(minWidth: 22)
                .padding(.horizontal, 4)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? levelAccentColor(level).opacity(0.18) : Color.primary.opacity(0.045))
                )
                .foregroundStyle(active ? levelAccentColor(level) : .secondary)
        }
        .buttonStyle(.plain)
        .help(level.map { "仅看 CCF \($0)" } ?? "显示全部已选级别")
    }

    private func levelAccentColor(_ level: String?) -> Color {
        switch level {
        case "A": return .red
        case "B": return .blue
        case "C": return .teal
        default: return .accentColor
        }
    }

    // MARK: - 列表内容区

    private var contentList: some View {
        Group {
            if store.items.isEmpty {
                emptyState(
                    symbol: store.isUpdating ? "arrow.triangle.2.circlepath" : "tray",
                    title: store.isUpdating ? "正在获取会议数据…" : "暂无本地会议数据",
                    detail: store.isUpdating ? "首次抓取约需数秒，请稍候" : "点击下方按钮从 ccfddl.com 同步最新截止日期与 385 个会议库",
                    primaryTitle: store.isUpdating ? nil : "立即获取数据",
                    primaryAction: { store.runUpdateNow(userInitiated: true) },
                    secondaryTitle: nil,
                    secondaryAction: nil
                )
            } else if displayedItems.isEmpty {
                emptyFilteredState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if showHeroCard, let hero = displayedItems.first {
                            HeroDeadlineCard(
                                item: hero,
                                now: store.now,
                                remindDaysAhead: store.preferences.remind_days_ahead,
                                isStarred: store.isStarred(hero),
                                onOpen: { openURL(hero.preferredURL) },
                                onOpenDBLP: { openURL(hero.dblpURL) },
                                onToggleStar: { store.toggleStar(hero) },
                                onExportCalendar: { store.exportToCalendar(hero) },
                                onCopy: { store.copyDeadlineSummary(hero) }
                            )
                            .padding(.bottom, 2)
                        }

                        if groupedListItems.count > 1 && !isSearchingOrSlicing {
                            ForEach(groupedListItems, id: \.0) { groupBucket, items in
                                HStack(spacing: 5) {
                                    Image(systemName: groupBucket.symbol)
                                        .font(.system(size: 10))
                                        .foregroundStyle(groupBucket.tint)
                                    Text(groupBucket.rawValue)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Text("(\(items.count))")
                                        .font(.system(size: 10, design: .rounded))
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                }
                                .padding(.top, 4)
                                .padding(.horizontal, 2)

                                ForEach(items) { item in
                                    rowView(for: item)
                                }
                            }
                        } else {
                            ForEach(listItemsAfterHero) { item in
                                rowView(for: item)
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
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                primaryTitle: "浏览 385 个 CCF 会议库",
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
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            HStack(spacing: 8) {
                if let primaryTitle = primaryTitle {
                    Button(primaryTitle, action: primaryAction)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                if let secondaryTitle = secondaryTitle, let secondaryAction = secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .padding(.top, 4)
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
            Button("会议库", action: onOpenCatalog)
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text("·").foregroundStyle(.quaternary)
            Button("设置", action: onOpenSettings)
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text("·").foregroundStyle(.quaternary)
            Button("退出", action: onQuit)
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var statusDotColor: Color {
        if store.isUpdating { return .blue }
        if store.lastUpdateFailed { return .red }
        if store.isDataStale { return .orange }
        return .green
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
    let remindDaysAhead: Int
    let isStarred: Bool
    let onOpen: () -> Void
    let onOpenDBLP: () -> Void
    let onToggleStar: () -> Void
    let onExportCalendar: () -> Void
    let onCopy: () -> Void

    private var accentColor: Color {
        switch item.urgency(now: now) {
        case .critical, .expired: return .red
        case .soon: return .orange
        case .upcoming: return .blue
        case .later: return .indigo
        }
    }

    /// 倒计时紧迫进度（窗口内越临近截稿进度条越满）
    private var urgencyProgress: Double {
        guard let dl = item.deadlineDate else { return 0.1 }
        let remaining = max(0, dl.timeIntervalSince(now))
        let window = Double(max(14, remindDaysAhead)) * 86400
        return min(1.0, max(0.08, 1.0 - (remaining / window)))
    }

    private var bigNumberAndUnit: (number: String, tail: String) {
        guard let dl = item.deadlineDate else { return ("—", "") }
        let delta = max(0, Int(dl.timeIntervalSince(now)))
        let days = delta / 86400
        let hours = (delta % 86400) / 3600
        if days > 0 {
            return ("\(days)", hours > 0 ? "天 \(hours) 时后截止" : "天后截止")
        }
        if hours > 0 {
            let mins = (delta % 3600) / 60
            return ("\(hours)", mins > 0 ? "时 \(mins) 分后截止" : "小时后截止")
        }
        let mins = max(1, delta / 60)
        return ("\(mins)", "分钟后截止")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("下一场截稿", systemImage: "sparkles")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(accentColor)

                if let ccf = item.ccf.ccf {
                    Text("CCF \(ccf)")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(accentColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(accentColor)
                }

                if let abbr = item.category.abbr {
                    Text(abbr)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(action: onToggleStar) {
                    Image(systemName: isStarred ? "star.fill" : "star")
                        .font(.system(size: 12.5))
                        .foregroundStyle(isStarred ? Color.orange : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(isStarred ? "取消收藏" : "收藏置顶")
            }

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.conference)
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1)
                    Text(item.displayType)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accentColor)
                }
                if let full = item.full_name, !full.isEmpty {
                    Text(full)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let note = item.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 5))
                        .lineLimit(1)
                }
            }

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                let parts = bigNumberAndUnit
                Text(parts.number)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accentColor)
                Text(parts.tail)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accentColor.opacity(0.9))
                Spacer()
                if let dl = item.deadlineDate {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Self.dateFormatter.string(from: dl))
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                        Text("本地截止时间")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // 紧迫度进度条
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.65), accentColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, geo.size.width * urgencyProgress))
                }
            }
            .frame(height: 4.5)

            // 快捷操作栏
            HStack(spacing: 6) {
                if item.preferredURL != nil {
                    Button(action: onOpen) {
                        Label("打开官网", systemImage: "safari")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(accentColor, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onExportCalendar) {
                    Label("加入日历", systemImage: "calendar.badge.plus")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.065), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.065), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("复制截止信息")

                if item.dblpURL != nil {
                    Button(action: onOpenDBLP) {
                        Text("DBLP")
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.065), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [accentColor.opacity(0.14), accentColor.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(accentColor.opacity(0.28), lineWidth: 1)
        )
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
}

// MARK: - 会议卡片行（含左侧紧迫度色条 + 可展开详情区）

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
        case .critical, .expired: return .red
        case .soon: return .orange
        case .upcoming: return .blue
        case .later: return .secondary
        }
    }

    private var ccfColor: Color {
        switch item.ccf.ccf?.uppercased() {
        case "A": return .red
        case "B": return .blue
        case "C": return .teal
        default: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            // 左侧 3px 紧迫度色条
            RoundedRectangle(cornerRadius: 2)
                .fill(urgencyColor.opacity(0.85))
                .frame(width: 3)
                .padding(.vertical, 8)
                .padding(.leading, 5)

            VStack(alignment: .leading, spacing: 5) {
                // 第一行：会议名 + CCF/领域标签 + 倒计时
                HStack(alignment: .center, spacing: 6) {
                    Text(item.conference)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let ccf = item.ccf.ccf, !ccf.isEmpty {
                        Text("CCF \(ccf)")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(ccfColor.opacity(0.13), in: Capsule())
                            .foregroundStyle(ccfColor)
                            .fixedSize()
                    }

                    if let abbr = item.category.abbr, !abbr.isEmpty {
                        Text(abbr)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }

                    Spacer(minLength: 4)

                    Text(item.remaining(now: now))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(urgencyColor)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(urgencyColor.opacity(0.11), in: Capsule())
                        .fixedSize()
                }

                // 第二行：截止类型 + 轮次/备注（或全称）
                HStack(spacing: 5) {
                    Text(item.displayType)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    if let note = item.note, !note.isEmpty {
                        Text("·").foregroundStyle(.quaternary)
                        Text(note)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if let fullName = item.full_name, !fullName.isEmpty {
                        Text("·").foregroundStyle(.quaternary)
                        Text(fullName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                // 第三行：精准本地截止时间 + 快捷操作
                HStack(spacing: 8) {
                    if let dl = item.deadlineDate {
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                                .font(.system(size: 9.5))
                            Text(Self.formatLocalDeadline(dl))
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.secondary)
                    }

                    if let loc = item.location, !loc.isEmpty {
                        Text(loc)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 7) {
                        Button(action: onToggleStar) {
                            Image(systemName: isStarred ? "star.fill" : "star")
                                .font(.system(size: 11.5))
                                .foregroundStyle(isStarred ? Color.orange : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .opacity(isStarred || isHovering || isExpanded ? 1 : 0.35)
                        .help(isStarred ? "取消收藏" : "收藏此会议")

                        Button(action: onExportCalendar) {
                            Image(systemName: "calendar.badge.plus")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .opacity(isHovering || isExpanded ? 1 : 0.35)
                        .help("添加到 Apple 日历 (.ics)")

                        Button(action: onToggleExpand) {
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 16, height: 16)
                        }
                        .buttonStyle(.plain)
                        .opacity(isHovering || isExpanded ? 1 : 0.45)
                        .help(isExpanded ? "收起详情" : "展开会议详情与更多操作")
                    }
                }

                // 展开后的详情与操作抽屉
                if isExpanded {
                    Divider().padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        if let full = item.full_name, !full.isEmpty {
                            Text(full)
                                .font(.system(size: 11))
                                .foregroundStyle(.primary.opacity(0.85))
                        }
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
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(isExpanded ? 0.075 : (isHovering ? 0.06 : 0.03)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(isExpanded || isHovering ? 0.14 : 0.06), lineWidth: 0.75)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
        .onTapGesture(perform: onOpen)
    }

    private static let deadlineFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static func formatLocalDeadline(_ date: Date) -> String {
        deadlineFormatter.string(from: date)
    }
}
