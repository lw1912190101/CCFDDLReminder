import AppKit
import SwiftUI

enum ConferenceDiscovery {
    static let presets: [(title: String, conferences: [String])] = [
        ("AI / ML", ["NeurIPS", "ICML", "ICLR", "AAAI", "IJCAI"]),
        ("NLP / LLM", ["ACL", "EMNLP", "NAACL", "COLING"]),
        ("CV", ["CVPR", "ICCV", "ECCV"]),
        ("Systems", ["SOSP", "OSDI", "NSDI", "EuroSys", "ASPLOS"]),
        ("Security", ["CCS", "S&P", "NDSS", "USENIX Security"])
    ]

    static func aliases(for name: String) -> String {
        switch name.lowercased() {
        case "neurips": return "nips"
        case "s&p", "ieee s&p": return "oakland ieee s&p ieee sp ieee s and p"
        case "www": return "webconf the web conference"
        case "usenix security": return "usenix security symposium uss"
        case "sigkdd", "kdd": return "sigkdd kdd"
        default: return ""
        }
    }
}

struct ConferenceCatalogView: View {
    @Environment(\.landscapeStyle) private var style
    @ObservedObject var store: DataStore

    @State private var searchText = ""
    @State private var selectedLevel: String? = nil       // nil = 全部, "A"/"B"/"C"/"NONE"
    @State private var selectedDomain: String? = nil      // nil = 全部, "AI"/"SE"/...
    @State private var excludeMode = false                // false = 白名单(只关注), true = 黑名单(排除)
    @State private var onlySelected = false
    @State private var onlyWithUpcoming = false
    @State private var earliestFirst = false
    @Namespace private var activeLevel

    private var activeList: [String] {
        excludeMode ? store.preferences.excluded_conferences : store.preferences.included_conferences
    }

    private var catalogItems: [ConferenceCatalogEntry] {
        store.catalog
    }

    private func matchingEntries(_ deadlines: [String: ConferenceItem]) -> [ConferenceCatalogEntry] {
        // Treat “CCF A” as a single grade even when other search terms are present.
        let terms = searchText.lowercased()
            .replacingOccurrences(of: #"\bccf\s+([abc])\b"#, with: "ccf$1", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
        let matches = catalogItems.filter { entry in
            if let domain = selectedDomain, entry.category.abbr?.uppercased() != domain {
                return false
            }
            if onlySelected && !store.isConferenceInList(entry.name, excludeMode: excludeMode) {
                return false
            }
            if onlyWithUpcoming && deadlines[entry.id] == nil {
                return false
            }
            if !terms.isEmpty {
                let domain = entry.category.abbr.flatMap { CCFDomain.byAbbr[$0.uppercased()] }
                let haystack = [
                    entry.name,
                    ConferenceDiscovery.aliases(for: entry.name),
                    entry.full_name ?? "",
                    entry.category.abbr ?? "",
                    entry.category.name ?? "",
                    domain?.shortName ?? "",
                    domain?.name ?? "",
                    entry.ccf.ccf.map { "ccf\($0)" } ?? "",
                ].joined(separator: " ").lowercased()
                return terms.allSatisfy { haystack.contains($0) }
            }
            return true
        }
        guard earliestFirst else { return matches }
        // Stable sorting keeps the original catalog order for ties and conferences with no date.
        return matches.sorted {
            (deadlines[$0.id]?.deadline_ts ?? .infinity) < (deadlines[$1.id]?.deadline_ts ?? .infinity)
        }
    }

    var body: some View {
        let deadlines = SharedDataStore.shared.catalogDeadlines(store.items, with: store.preferences, now: store.now)
        let matches = matchingEntries(deadlines)
        let byRank = Dictionary(grouping: matches) { $0.ccf.ccf?.uppercased() ?? "NONE" }
        let entries = selectedLevel.map { byRank[$0] ?? [] } ?? matches
        VStack(spacing: 0) {
            topControlArea(entries, total: matches.count, counts: byRank.mapValues(\.count))
            catalogListArea(entries, deadlines: deadlines)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 14)).settingsSurface(14)
                .padding(.horizontal, 18).padding(.bottom, 16).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 顶部模式、已选摘要与筛选栏

    private func modeButton(_ exclude: Bool, _ title: String, _ icon: String) -> some View {
        let active = excludeMode == exclude
        return Button { excludeMode = exclude } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 12, weight: active ? .semibold : .regular))
            .foregroundStyle(active ? Color.accentInk : SettingsPalette.secondary)
            .padding(.horizontal, 10).frame(height: 26)
            .background(active ? (exclude ? Color.ember : Color.pine) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }

    private func topControlArea(_ filteredCatalog: [ConferenceCatalogEntry], total: Int, counts: [String:Int]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // 模式切换 + 批量操作
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    modeButton(false, "关注会议", "checkmark.circle")
                    modeButton(true, "排除会议", "minus.circle")
                }
                .padding(3).background(SettingsPalette.muted, in: RoundedRectangle(cornerRadius: 10))

                Spacer()

                if !excludeMode {
                    Menu {
                        ForEach(ConferenceDiscovery.presets, id: \.title) { preset in
                            Button(preset.title + "  ·  " + preset.conferences.joined(separator: "、")) {
                                store.addConferencesToList(preset.conferences, excludeMode: false)
                            }
                        }
                    } label: {
                        Label("方向预设", systemImage: "sparkles")
                    }
                    .fixedSize()
                    .controlSize(.small)
                    .help("一键追加该方向的会议，保留已有关注")
                }

                if !filteredCatalog.isEmpty && filteredCatalog.count <= 80 {
                    Button {
                        store.addConferencesToList(filteredCatalog.map(\.name), excludeMode: excludeMode)
                    } label: {
                        Label("全选 \(filteredCatalog.count) 项", systemImage: "checkmark.circle.badge.plus")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .controlSize(.small)
                }

                if !activeList.isEmpty {
                    Button("清空已选") {
                        store.clearConferenceList(excludeMode: excludeMode)
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.ember)
                    .font(.system(size: 11.5))
                }
            }

            // 已选会议芯片条
            if !activeList.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 7) {
                        Text(excludeMode ? "已排除" : "已关注")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        ForEach(activeList, id: \.self) { name in
                            HStack(spacing: 6) {
                                if !style.minimal { ConferenceLandscape.swatch(name, style: style) }
                                Text(name)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Button {
                                    store.toggleConferenceInList(name, excludeMode: excludeMode)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("移除 " + name)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                (excludeMode ? Color.ember : Color.pine).opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                        }
                    }
                }.frame(height: 28)
            } else {
                Text(excludeMode
                     ? "关注名单为空时，排除的会议会从提醒和小组件中隐藏。"
                     : "选择后只显示关注会议的截止日期。清空后恢复自动筛选。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary).frame(height: 28)
            }

            // 搜索框 + 状态开关
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                    TextField("搜索简称、别名、全称或方向", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 33)
                .settingsSurface(10)

                Picker("排序", selection: $earliestFirst) {
                    Text("默认排序").tag(false)
                    Text("最近截止优先").tag(true)
                }
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .help("按当前截止类型排序，无日期的会议排在末尾")
                Toggle("仅已选", isOn: $onlySelected)
                    .toggleStyle(SettingsFilterStyle())
                    .font(.system(size: 11.5))
                Toggle("有倒计时", isOn: $onlyWithUpcoming)
                    .toggleStyle(SettingsFilterStyle())
                    .font(.system(size: 11.5))
            }

            HStack(spacing: 10) {
                levelFilter(nil, title: "全部", count: total)
                ForEach(DataStore.allCCFLevels, id: \.self) { level in
                    levelFilter(level, title: "CCF \(level)", count: counts[level] ?? 0)
                }
                levelFilter("NONE", title: "未评级", count: counts["NONE"] ?? 0)
                Spacer(minLength: 0)
                Menu {
                    Button("全部领域") { selectedDomain = nil }
                    ForEach(CCFDomain.all) { domain in
                        Button("\(domain.abbr) · \(domain.shortName)") { selectedDomain = domain.abbr }
                    }
                } label: {
                    Text(selectedDomain.flatMap { CCFDomain.byAbbr[$0]?.shortName } ?? "全部领域")
                        .lineLimit(1)
                }.menuStyle(.borderlessButton).frame(width: 125)
            }
            .font(.system(size: 12))
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 0)
    }

    private func levelFilter(_ level: String?, title: String, count: Int) -> some View {
        let active = selectedLevel == level
        return Button { withAnimation(.easeInOut(duration: 0.18)) { selectedLevel = level } } label: {
            HStack(spacing: 4) {
                Text(title).fontWeight(active ? .semibold : .regular)
                Text("\(count)").font(.system(size: 10, weight: .medium, design: .rounded))
                    .monospacedDigit().padding(.horizontal, 4).padding(.vertical, 1.5)
                    .background((active ? Color.pine : SettingsPalette.ink).opacity(active ? 0.11 : 0.055), in: Capsule())
            }
            .foregroundStyle(active ? Color.pine : .secondary)
            .frame(height: 29)
            .overlay(alignment: .bottom) {
                if active {
                    Capsule().fill(Color.pine).frame(height: 2)
                        .matchedGeometryEffect(id: "level", in: activeLevel)
                }
            }
        }.buttonStyle(.plain)
    }

    // MARK: - 会议列表区

    private func catalogListArea(_ filteredCatalog: [ConferenceCatalogEntry], deadlines: [String: ConferenceItem]) -> some View {
        Group {
            if catalogItems.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "books.vertical")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(store.isUpdating ? "正在加载全量 CCF 会议库…" : "尚未同步全量会议库")
                        .font(.headline)
                    Text("同步后即可按级别和学科浏览会议，选择关注或排除。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button(store.isUpdating ? "同步中…" : "立即同步会议库") {
                        store.runUpdateNow(userInitiated: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isUpdating)
                    Spacer()
                }
            } else if filteredCatalog.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("没有找到匹配的会议")
                        .font(.headline)
                    Button("重置筛选条件") {
                        searchText = ""
                        selectedLevel = nil
                        selectedDomain = nil
                        onlySelected = false
                        onlyWithUpcoming = false
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(filteredCatalog) { entry in
                            CatalogConferenceRow(
                                entry: entry,
                                nextDeadline: deadlines[entry.id],
                                now: store.now,
                                isSelected: store.isConferenceInList(entry.name, excludeMode: excludeMode),
                                excludeMode: excludeMode,
                                onToggle: {
                                    store.toggleConferenceInList(entry.name, excludeMode: excludeMode)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                }
                .id([searchText, selectedLevel ?? "", selectedDomain ?? "", String(excludeMode),
                     String(onlySelected), String(onlyWithUpcoming), String(earliestFirst)])
            }
        }
    }
}

private struct CatalogConferenceRow: View {
    let entry: ConferenceCatalogEntry
    let nextDeadline: ConferenceItem?
    let now: Date
    let isSelected: Bool
    let excludeMode: Bool
    let onToggle: () -> Void

    @State private var isHovering = false

    private var selectionTint: Color {
        excludeMode ? .ember : .pine
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? (excludeMode ? "minus.circle.fill" : "checkmark.circle.fill") : "circle")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(isSelected ? selectionTint : SettingsPalette.secondary.opacity(0.45))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(entry.name)
                        .font(.system(size: 15, weight: .bold, design: .serif)).lineLimit(1).layoutPriority(1)
                        .foregroundStyle(SettingsPalette.ink)

                    Text(entry.ccf.ccf.map { "CCF " + $0 } ?? "未评级")
                        .settingsChip(SettingsPalette.rank(entry.ccf.ccf))
                    Text([entry.ccf.core.map { "CORE " + $0 }, entry.category.abbr]
                            .compactMap { $0 }.joined(separator: "  ·  "))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary).lineLimit(1)
                }

                if let full = entry.full_name, !full.isEmpty {
                    Text(full)
                        .font(.system(size: 11.5))
                        .foregroundStyle(SettingsPalette.secondary)
                        .lineLimit(2).help(full)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                if let next = nextDeadline {
                    Text(next.remaining(now: now))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(next.urgency(now: now) <= .soon ? Color.ember : Color.pine)
                    HStack(spacing: 4) {
                        if let date = next.deadlineDate {
                            Text(date, format: .dateTime.month(.twoDigits).day(.twoDigits))
                        }
                        Text(next.displayType)
                    }
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    Text("暂无日期")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            .fixedSize()

            if let url = entry.preferredURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .opacity(isHovering ? 1 : 0.35)
                .help("打开会议官网")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(selectionTint.opacity(isSelected ? (isHovering ? 0.115 : 0.072) : isHovering ? 0.045 : 0),
                    in: RoundedRectangle(cornerRadius: 9))
        .overlay(alignment: .bottom) {
            if !isSelected { Rectangle().fill(SettingsPalette.line).frame(height: 0.6).padding(.leading, 42) }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) { isHovering = hovering }
        }
        .onTapGesture(perform: onToggle)
    }
}
