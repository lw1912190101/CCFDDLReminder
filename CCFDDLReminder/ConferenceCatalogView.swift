import AppKit
import SwiftUI

/// 可视化 CCF 会议库选择界面：按级别、学科、搜索浏览全量约 385 个会议并一键勾选关注或排除
struct ConferenceCatalogView: View {
    @ObservedObject var store: DataStore

    @State private var searchText = ""
    @State private var selectedLevel: String? = nil       // nil = 全部, "A"/"B"/"C"/"NONE"
    @State private var selectedDomain: String? = nil      // nil = 全部, "AI"/"SE"/...
    @State private var excludeMode = false                // false = 白名单(只关注), true = 黑名单(排除)
    @State private var onlySelected = false
    @State private var onlyWithUpcoming = false

    private var activeList: [String] {
        excludeMode ? store.preferences.excluded_conferences : store.preferences.included_conferences
    }

    private var catalogItems: [ConferenceCatalogEntry] {
        store.catalog
    }

    private var filteredCatalog: [ConferenceCatalogEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return catalogItems.filter { entry in
            if let level = selectedLevel {
                if level == "NONE" {
                    if entry.ccf.ccf != nil { return false }
                } else if entry.ccf.ccf?.uppercased() != level {
                    return false
                }
            }
            if let domain = selectedDomain, entry.category.abbr?.uppercased() != domain {
                return false
            }
            if onlySelected && !store.isConferenceInList(entry.name, excludeMode: excludeMode) {
                return false
            }
            if onlyWithUpcoming && store.nextDeadline(forBaseName: entry.name) == nil {
                return false
            }
            if !query.isEmpty {
                let haystack = [
                    entry.name,
                    entry.full_name ?? "",
                    entry.category.abbr ?? "",
                    entry.category.name ?? "",
                    entry.ccf.ccf.map { "ccf \($0)" } ?? "",
                ].joined(separator: " ").lowercased()
                return haystack.contains(query)
            }
            return true
        }
    }

    private func countForLevel(_ level: String?) -> Int {
        catalogItems.filter { entry in
            if let domain = selectedDomain, entry.category.abbr?.uppercased() != domain {
                return false
            }
            guard let level = level else { return true }
            if level == "NONE" { return entry.ccf.ccf == nil }
            return entry.ccf.ccf?.uppercased() == level
        }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            topControlArea
            Divider()
            catalogListArea
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 顶部模式、已选摘要与筛选栏

    private var topControlArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 模式切换 + 批量操作
            HStack(spacing: 10) {
                Picker("勾选目标", selection: $excludeMode) {
                    Text("只关注这些会议（白名单）").tag(false)
                    Text("排除这些会议（黑名单）").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 340)

                Spacer()

                if !filteredCatalog.isEmpty && filteredCatalog.count <= 80 {
                    Button {
                        store.addConferencesToList(filteredCatalog.map(\.name), excludeMode: excludeMode)
                    } label: {
                        Label("勾选当前 \(filteredCatalog.count) 项", systemImage: "checkmark.circle.badge.plus")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .controlSize(.small)
                }

                if !activeList.isEmpty {
                    Button("清空已选 (\(activeList.count))") {
                        store.clearConferenceList(excludeMode: excludeMode)
                    }
                    .controlSize(.small)
                    .foregroundStyle(.red)
                }
            }

            // 已选会议芯片条
            if !activeList.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text(excludeMode ? "已排除：" : "已关注：")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        ForEach(activeList, id: \.self) { name in
                            HStack(spacing: 4) {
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
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                (excludeMode ? Color.red : Color.accentColor).opacity(0.12),
                                in: Capsule()
                            )
                        }
                    }
                }
            } else {
                Text(excludeMode
                     ? "未设置排除名单：勾选任意会议即可将其从提醒与小组件中隐藏。"
                     : "未设置白名单（当前按 CCF 级别与学科自动展示全部符合条件会议）：勾选你常投的会议即可精准只看它们。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            // 搜索框 + 状态开关
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                    TextField("搜索 \(catalogItems.count) 个会议（缩写、全称、研究方向，如 CVPR / NLP / SIGMOD）…", text: $searchText)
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
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))

                Toggle("仅已选", isOn: $onlySelected)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                Toggle("近期可投", isOn: $onlyWithUpcoming)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
            }

            // CCF 级别筛选胶囊
            HStack(spacing: 6) {
                levelFilterPill(nil, title: "全部", count: countForLevel(nil), tint: .accentColor)
                levelFilterPill("A", title: "CCF A", count: countForLevel("A"), tint: .red)
                levelFilterPill("B", title: "CCF B", count: countForLevel("B"), tint: .blue)
                levelFilterPill("C", title: "CCF C", count: countForLevel("C"), tint: .teal)
                levelFilterPill("NONE", title: "未评级", count: countForLevel("NONE"), tint: .secondary)
                Spacer()
                Text("共显示 \(filteredCatalog.count) 个会议")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            // 10 大官方学科横向滚动胶囊
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    domainPill(nil, label: "全部领域")
                    ForEach(CCFDomain.all) { domain in
                        domainPill(domain.abbr, label: "\(domain.abbr) · \(domain.shortName)")
                    }
                }
                .padding(.vertical, 1)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
    }

    private func levelFilterPill(_ level: String?, title: String, count: Int, tint: Color) -> some View {
        let active = selectedLevel == level
        return Button {
            selectedLevel = level
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .opacity(0.8)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                active ? tint.opacity(0.16) : Color.primary.opacity(0.045),
                in: Capsule()
            )
            .foregroundStyle(active ? tint : .primary)
        }
        .buttonStyle(.plain)
    }

    private func domainPill(_ abbr: String?, label: String) -> some View {
        let active = selectedDomain == abbr
        return Button {
            selectedDomain = abbr
        } label: {
            Text(label)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    active ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.045),
                    in: Capsule()
                )
                .foregroundStyle(active ? Color.accentColor : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 会议列表区

    private var catalogListArea: some View {
        Group {
            if catalogItems.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "books.vertical")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(store.isUpdating ? "正在加载全量 CCF 会议库…" : "尚未同步全量会议库")
                        .font(.headline)
                    Text("同步一次数据即可浏览约 385 个 CCF A/B/C 会议并可视化勾选。")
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
                    LazyVStack(spacing: 6) {
                        ForEach(filteredCatalog) { entry in
                            CatalogConferenceRow(
                                entry: entry,
                                nextDeadline: store.nextDeadline(forBaseName: entry.name),
                                now: store.now,
                                isSelected: store.isConferenceInList(entry.name, excludeMode: excludeMode),
                                excludeMode: excludeMode,
                                onToggle: {
                                    store.toggleConferenceInList(entry.name, excludeMode: excludeMode)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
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

    private var ccfColor: Color {
        switch entry.ccf.ccf?.uppercased() {
        case "A": return .red
        case "B": return .blue
        case "C": return .teal
        default: return .secondary
        }
    }

    private var selectionTint: Color {
        excludeMode ? .red : .accentColor
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? (excludeMode ? "minus.circle.fill" : "checkmark.circle.fill") : "circle")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(isSelected ? selectionTint : .secondary.opacity(0.55))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    if let ccf = entry.ccf.ccf {
                        Text("CCF \(ccf)")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(ccfColor.opacity(0.13), in: Capsule())
                            .foregroundStyle(ccfColor)
                    } else {
                        Text("未评级")
                            .font(.system(size: 9.5, weight: .medium))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                            .foregroundStyle(.secondary)
                    }

                    if let core = entry.ccf.core {
                        Text("CORE \(core)")
                            .font(.system(size: 9.5, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.purple.opacity(0.10), in: Capsule())
                            .foregroundStyle(.purple)
                    }

                    if let abbr = entry.category.abbr {
                        Text(abbr)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }

                if let full = entry.full_name, !full.isEmpty {
                    Text(full)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                if let next = nextDeadline {
                    Text(next.remaining(now: now))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(next.urgency(now: now) <= .soon ? .orange : .blue)
                    Text(next.displayType)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    Text("暂未公布新截稿")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }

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
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? selectionTint.opacity(0.09) : Color.primary.opacity(isHovering ? 0.055 : 0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isSelected ? selectionTint.opacity(0.35) : Color.primary.opacity(isHovering ? 0.12 : 0.05),
                    lineWidth: isSelected ? 1 : 0.7
                )
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) { isHovering = hovering }
        }
        .onTapGesture(perform: onToggle)
    }
}
