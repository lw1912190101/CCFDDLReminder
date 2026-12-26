import SwiftUI

// 期刊关注按目录记录 ID 保存。同一刊物在两个领域可有不同的 CCF 级别。
struct JournalFilter: Equatable {
    enum Scope: String, CaseIterable {
        case all = "全部", international = "国际", domestic = "国内", followed = "已关注", custom = "自定义"
    }
    var scope: Scope = .all {
        didSet {
            guard oldValue != scope else { return }
            if scope == .custom {
                onlyIssues = false
                onlyMetrics = false
            }
            level = ""
            domain = ""
            language = ""
        }
    }
    var language = ""
    var query = ""
    var domain = ""
    var level = "" {
        didSet { if level.hasPrefix("T") { domain = "" } }
    }
    var onlyIssues = false
    var onlyMetrics = false

    func matches(_ journal: Journal, followed: Set<String>, extra: String = "") -> Bool {
        guard scope != .international || (!journal.isCustom && !journal.isDomestic),
              scope != .domestic || journal.isDomestic,
              language.isEmpty || language == journal.language,
              scope != .followed || followed.contains(journal.id),
              scope != .custom || journal.isCustom,
              domain.isEmpty || domain == journal.category,
              level.isEmpty || level == journal.level else { return false }
        let terms = query.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return true }
        let fields = [journal.abbr, journal.title, journal.category, journal.publisher, journal.level,
                      journal.cn ?? "", journal.language ?? "", extra,
                      CCFDomain.byAbbr[journal.category]?.name ?? "",
                      CCFDomain.byAbbr[journal.category]?.shortName ?? ""].joined(separator: " ")
        return terms.allSatisfy { fields.localizedStandardContains(String($0)) }
    }
}

struct JournalCatalogView: View {
    @ObservedObject var store: DataStore
    @State private var filter = JournalFilter()
    @State private var editor: Editor?
    private struct Removal {
        let journal: Journal
        let profile: [String: String]?
        func matches(_ prefs: Preferences) -> Bool {
            prefs.containsJournalVersion(journal) && prefs.journal_profiles[journal.id] == profile
        }
    }
    @State private var toDelete: Removal?
    @State private var profile: Journal?
    @FocusState private var searchFocused: Bool

    private enum Editor: Identifiable {
        case personal(Journal?), special(Journal)
        var id: String {
            switch self {
            case let .personal(journal): return journal?.id ?? "add"
            case let .special(journal): return "issue-" + journal.id
            }
        }
    }

    var body: some View {
        let followed = Set(store.preferences.followed_journals)
        let today = Calendar(identifier: .gregorian).startOfDay(for: store.now)
        let issueIDs = Set(store.issueFeed.issues.filter {
            $0.status == "open" && (ConferenceItem.dayStart($0.deadline) ?? .distantPast) >= today
        }.map(\.journal_id))
        let matches = store.journals.filter { journal in
            let metrics = store.journalLinks[journal.id]?.metrics ?? []
            if filter.onlyMetrics && metrics.isEmpty { return false }
            if filter.onlyIssues && !issueIDs.contains(journal.id) { return false }
            var extra = ""
            if !filter.query.isEmpty {
                let personal = store.preferences.journal_profiles[journal.id] ?? [:]
                extra = (Array(personal.values) + metrics.map { $0.name + " " + $0.value + " " + $0.year })
                    .joined(separator: " ")
            }
            return filter.matches(journal, followed: followed, extra: extra)
        }
        let upcoming = Set(store.preferences.custom_deadlines.compactMap {
            $0.deadline_ts > store.now.timeIntervalSince1970 ? $0.journal_id : nil
        })
        VStack(alignment: .leading, spacing: 0) {
            controls
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(matches) { journal in
                            JournalRow(journal: journal, followed: followed.contains(journal.id),
                                       hasUpcoming: upcoming.contains(journal.id),
                                       hasIssues: issueIDs.contains(journal.id),
                                       onProfile: { profile = journal },
                                       onFollow: { store.toggleJournal(journal) },
                                       onAdd: { editor = .special(journal) },
                                       onEdit: { editor = .personal(journal) },
                                       onRemove: { toDelete = Removal(journal: journal, profile: store.preferences.journal_profiles[journal.id]) })
                                .id(journal.id)
                        }
                    }
                    .padding(.horizontal, 7).padding(.vertical, 5)
                }
                .overlay { if matches.isEmpty { emptyState } }
                .onChange(of: filter) { _, _ in
                    if let first = matches.first { proxy.scrollTo(first.id, anchor: .top) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14)).settingsSurface(14)
            .padding(.horizontal, 18)
            sourceFooter(count: matches.count)
        }
        .sheet(item: $profile) { JournalProfileView(store: store, journal: $0) }
        .sheet(item: $editor) { target in
            switch target {
            case let .personal(journal):
                JournalEditor(store: store, journal: journal) { saved in
                    store.saveJournal(saved)
                    if journal == nil { filter = JournalFilter(scope: .custom) }
                    editor = nil
                }
            case let .special(journal):
                LocalDeadlineEditor(store: store, item: nil, journal: journal) { editor = nil }
                    .padding(24).frame(width: 440).background(Color.paper)
            }
        }
        .alert("移除自定义期刊？", isPresented: Binding(
            get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }
        ), presenting: toDelete) { item in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) {
                guard item.matches(store.preferences) else { return }
                store.deleteJournal(id: item.journal.id)
            }.disabled(!item.matches(store.preferences))
        } message: { item in
            Text("将移除《\(item.journal.title)》及其个人资料、关注记录，保留已添加的特刊截止。")
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索刊名、简称、刊号、出版方或领域", text: $filter.query)
                        .textFieldStyle(.plain).focused($searchFocused)
                    if !filter.query.isEmpty {
                        Button { filter.query = ""; searchFocused = true } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }.buttonStyle(.plain).accessibilityLabel("清空搜索")
                    }
                }
                .padding(.horizontal, 10).frame(height: 33)
                .settingsSurface(10, focused: searchFocused)
                Toggle("有指标", isOn: $filter.onlyMetrics).toggleStyle(SettingsFilterStyle()).fixedSize()
                    .disabled(filter.scope == .custom)
                    .help("仅显示有公开指标及来源的期刊")
                Toggle("有特刊", isOn: $filter.onlyIssues).toggleStyle(SettingsFilterStyle()).fixedSize()
                    .disabled(filter.scope == .custom)
                    .help("只显示特刊发现中有开放征稿的期刊")
                Button { editor = .personal(nil) } label: {
                    Label("添加期刊", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold)).padding(.horizontal, 13).frame(height: 33)
                        .foregroundStyle(Color.accentInk).background(Color.pine, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain).help("手动添加 SCI、EI 等个人期刊")
            }
            HStack(spacing: 10) {
                SettingsTabs(choices: JournalFilter.Scope.allCases, selected: $filter.scope) { $0.rawValue }
                    .frame(width: 284).accessibilityLabel("期刊范围")
                Spacer(minLength: 0)
                Picker("级别或收录标签", selection: $filter.level) {
                    Text("全部级别").tag("")
                    if filter.scope != .custom && filter.scope != .domestic {
                        Section("国际期刊") {
                            ForEach(DataStore.allCCFLevels, id: \.self) { Text("CCF " + $0).tag($0) }
                        }
                    }
                    if filter.scope != .custom && filter.scope != .international {
                        Section("国内期刊") {
                            ForEach(["T1", "T2", "T3"], id: \.self) { Text($0).tag($0) }
                        }
                    }
                    if filter.scope != .domestic && filter.scope != .international {
                        Section("个人标签") {
                            ForEach(JournalEditor.levels, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }.frame(width: 103)
                if filter.scope == .domestic {
                    Picker("语种", selection: $filter.language) {
                        Text("全部语种").tag("")
                        Text("中文").tag("中文")
                        Text("英文").tag("英文")
                    }.frame(width: 150)
                } else {
                    Picker("领域", selection: $filter.domain) {
                        Text("全部领域").tag("")
                        ForEach(CCFDomain.all) { Text($0.shortName).tag($0.abbr) }
                    }.frame(width: 150)
                    .disabled(filter.level.hasPrefix("T"))
                    .help("按 CCF 国际期刊领域或个人期刊的领域筛选")
                }
            }
            .labelsHidden().controlSize(.regular)
        }
        .padding(.horizontal, 24).padding(.bottom, 13)
    }

    private var emptyState: some View {
        let unfiltered = !filter.onlyIssues && !filter.onlyMetrics && filter.query.isEmpty && filter.level.isEmpty && filter.domain.isEmpty && filter.language.isEmpty
        return VStack(spacing: 12) {
            Image(systemName: "books.vertical").font(.system(size: 30, weight: .light)).foregroundStyle(Color.pine)
            if unfiltered && filter.scope == .custom {
                Text("尚未添加个人期刊").font(.headline)
                Button("添加期刊") { editor = .personal(nil) }
            } else if unfiltered && filter.scope == .followed {
                Text("尚未关注期刊").font(.headline)
                Text("点击期刊右侧的书签，即可在这里查看。").foregroundStyle(.secondary)
                Button("浏览全部期刊") { filter = JournalFilter() }
            } else if unfiltered && (store.journalCatalog == nil || store.domesticCatalog == nil) {
                Text("未能载入内置期刊目录").font(.headline)
            } else {
                Text("没有匹配的期刊").font(.headline)
                Button("重置筛选") { filter = JournalFilter() }
            }
        }
    }

    @ViewBuilder
    private func sourceLink(_ name: String, catalog: JournalCatalog) -> some View {
        if let url = URL(string: catalog.source) {
            Link(destination: url) {
                HStack(spacing: 3) {
                    Text(name).lineLimit(1)
                    Image(systemName: "arrow.up.right").font(.caption)
                }
            }.foregroundStyle(Color.pine).help(catalog.edition + " · 采集于 " + catalog.fetched_at)
        }
    }

    private func sourceFooter(count: Int) -> some View {
        HStack(spacing: 9) {
            Text("\(count) 条").monospacedDigit()
            Divider().frame(height: 12)
            if filter.scope == .custom {
                Text("收录标签由你填写")
            } else {
                if filter.scope != .domestic, let catalog = store.journalCatalog {
                    sourceLink("CCF 国际 · " + catalog.edition, catalog: catalog)
                }
                if filter.scope != .international, let catalog = store.domesticCatalog {
                    sourceLink("CCF 国内 · " + catalog.edition, catalog: catalog)
                }
            }
            Spacer(minLength: 4)
            Text("点刊名查看资料与投稿入口").fixedSize()
        }
        .font(.system(size: 11)).foregroundStyle(.secondary)
        .padding(.horizontal, 24).frame(height: 39)
    }
}

private struct JournalRow: View {
    let journal: Journal
    let followed: Bool
    let hasUpcoming: Bool
    let hasIssues: Bool
    let onProfile: () -> Void
    let onFollow: () -> Void
    let onAdd: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void
    @State private var hovered = false

    private var levelColor: Color {
        if journal.isCustom { return .ember }
        if journal.isDomestic { return SettingsPalette.indigo }
        return SettingsPalette.rank(journal.level)
    }

    private var spine: some View {
        VStack(spacing: 2) {
            if !journal.isCustom {
                Text(journal.isDomestic ? "国内" : "CCF").font(.system(size: 9, weight: .semibold, design: .rounded)).tracking(1)
            }
            Text(journal.level).font(.system(size: journal.isCustom ? 11 : 19, weight: .semibold, design: .serif))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(levelColor)
        .padding(.leading, 4).frame(width: 43, height: 52)
        .background(levelColor.opacity(0.095))
        .overlay(alignment: .bottom) {
            Rectangle().fill(levelColor.opacity(0.17)).frame(height: 2).padding(.leading, 6)
        }
        .overlay(alignment: .leading) {
            HStack(spacing: 2) {
                Rectangle().fill(levelColor.opacity(0.72)).frame(width: 3)
                Rectangle().fill(levelColor.opacity(0.21)).frame(width: 0.75)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .help(journal.isCustom ? "自定义收录标签" : "CCF " + journal.level)
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        HStack(spacing: 12) {
            spine
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Button(action: onProfile) {
                        Text(journal.displayName)
                            .font(.system(size: journal.abbr.isEmpty ? 13.5 : 15.5, weight: .bold, design: .serif))
                            .lineLimit(journal.abbr.isEmpty ? 2 : 1).multilineTextAlignment(.leading)
                            .foregroundStyle(hovered ? Color.pine : SettingsPalette.ink)
                    }.buttonStyle(.plain).help("查看期刊资料与投稿链接")
                    if hasIssues {
                        Button("征稿中", action: onProfile)
                            .buttonStyle(.plain).font(.system(size: 10, weight: .medium)).fixedSize()
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .foregroundStyle(Color.ember).background(Color.ember.opacity(0.08), in: Capsule())
                    }
                    if hasUpcoming {
                        Image(systemName: "calendar.badge.clock").foregroundStyle(Color.pine)
                            .help("已添加特刊截止，请在个人日程中查看").accessibilityLabel("已添加特刊截止")
                    }
                }
                if journal.isDomestic {
                    Text(journal.publisher).font(.system(size: 11.5)).lineLimit(2).foregroundStyle(SettingsPalette.secondary)
                } else if !journal.abbr.isEmpty && journal.title != journal.abbr {
                    Text(journal.title).font(.system(size: 11.5)).lineLimit(2).foregroundStyle(SettingsPalette.secondary)
                }
                HStack(spacing: 7) {
                    if let domain = CCFDomain.byAbbr[journal.category] {
                        Text(domain.shortName).foregroundStyle(Color.pine).fixedSize()
                    }
                    if journal.isDomestic {
                        if let language = journal.language { Text(language).foregroundStyle(Color.pine).fixedSize() }
                        if let cn = journal.cn { Text("CN " + cn).monospacedDigit().textSelection(.enabled) }
                    } else if !journal.publisher.isEmpty {
                        Text(journal.publisher).lineLimit(1)
                    }
                    if let url = journal.preferredURL, !journal.isDomestic {
                        Link(journal.linkLabel + " ↗", destination: url)
                            .foregroundStyle(Color.pine).fixedSize().help(url.absoluteString)
                    }
                    if let source = URL(string: journal.source), !journal.isCustom {
                        Link(journal.isDomestic ? "CCF 目录 ↗" : "来源 ↗", destination: source)
                            .help("打开 CCF 目录").fixedSize()
                    }
                }.font(.system(size: 11)).foregroundStyle(SettingsPalette.secondary)
            }
            .help(journal.title)
            Spacer(minLength: 0)
            if journal.isCustom {
                Menu {
                    Button("编辑期刊", action: onEdit)
                    Button("移除期刊", role: .destructive, action: onRemove)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 21)
                .accessibilityLabel("管理个人期刊")
            }
            Button(action: onProfile) {
                Image(systemName: "info.circle").foregroundStyle(.secondary)
            }.buttonStyle(.plain).help("查看期刊资料与投稿链接")
            Button(action: onAdd) {
                Label("特刊", systemImage: "plus")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.pine).padding(.horizontal, 9).frame(height: 25)
                    .background(Color.pine.opacity(hovered ? 0.14 : 0.075), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain).help("为该期刊添加特刊截止").accessibilityLabel("新增特刊截止")
            Button(action: onFollow) {
                Image(systemName: followed ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(followed ? Color.pine : .secondary)
                    .frame(width: 27, height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel((followed ? "取消关注 " : "关注 ") + journal.displayName)
                .help(followed ? "取消关注期刊" : "关注期刊")
        }
        .padding(.horizontal, 11).padding(.vertical, 10)
        .background(Color.pine.opacity(hovered ? 0.075 : followed ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 9))
        .overlay(alignment: .bottom) {
            Rectangle().fill(SettingsPalette.line).frame(height: 0.6).padding(.leading, 68)
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}

private struct JournalEditor: View {
    static let levels = ["SCI", "SCIE", "EI", "CSSCI", "其他", "未标注"]
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: DataStore
    let journal: Journal?
    let onSave: (Journal) -> Void
    @State private var title: String
    @State private var abbr: String
    @State private var publisher: String
    @State private var url: String
    @State private var category: String
    @State private var level: String
    private let id: String

    init(store: DataStore, journal: Journal?, onSave: @escaping (Journal) -> Void) {
        self.store = store
        self.journal = journal
        self.onSave = onSave
        id = journal?.id ?? "journal:" + UUID().uuidString
        _title = State(initialValue: journal?.title ?? "")
        _abbr = State(initialValue: journal?.abbr ?? "")
        _publisher = State(initialValue: journal?.publisher ?? "")
        _url = State(initialValue: journal?.url ?? "")
        _level = State(initialValue: journal?.level ?? "未标注")
        _category = State(initialValue: journal?.category ?? "")
    }

    private var draft: Journal {
        let spaces = CharacterSet.whitespacesAndNewlines
        return Journal(id: id, abbr: abbr.trimmingCharacters(in: spaces), title: title.trimmingCharacters(in: spaces),
                       category: category, level: level, publisher: publisher.trimmingCharacters(in: spaces),
                       url: url.trimmingCharacters(in: spaces), source: "")
    }

    private var isCurrent: Bool {
        guard let journal else { return true }
        return store.preferences.containsJournalVersion(journal)
    }

    private func validationError(_ item: Journal) -> String? {
        if !isCurrent { return "期刊已更改或删除。请复制需要保留的内容，取消后重新打开。" }
        if item.title.count > 240 { return "刊名最多 240 个字符" }
        if item.abbr.count > 60 { return "简称最多 60 个字符" }
        if item.publisher.count > 160 { return "出版方最多 160 个字符" }
        if item.url.count > 2048 { return "网址最多 2048 个字符" }
        if !item.url.isEmpty && item.preferredURL == nil { return "请填写完整的 http 或 https 网址，去掉空格及登录信息。" }
        return nil
    }

    var body: some View {
        let entry = draft
        let error = validationError(entry)
        VStack(alignment: .leading, spacing: 16) {
            Label(journal == nil ? "添加个人期刊" : "编辑个人期刊", systemImage: "books.vertical")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.pine)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow { Text("刊名"); TextField("期刊全称（必填）", text: $title) }
                GridRow { Text("简称"); TextField("选填", text: $abbr) }
                GridRow { Text("出版方"); TextField("选填", text: $publisher) }
                GridRow { Text("网址"); TextField("https://…（选填）", text: $url) }
                GridRow {
                    Text("领域")
                    Picker("领域", selection: $category) {
                        Text("未指定").tag("")
                        ForEach(CCFDomain.all) { Text($0.shortName).tag($0.abbr) }
                    }.labelsHidden()
                }
                GridRow {
                    Text("收录标签")
                    Picker("收录标签", selection: $level) {
                        ForEach(Self.levels, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden()
                }
            }
            Text(error ?? "标签由你填写，仅用于个人筛选。")
                .font(.callout).foregroundStyle(error == nil ? Color.secondary : .ember)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { if isCurrent { onSave(entry) } }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(!entry.validPersonalEntry || error != nil)
            }
        }
        .textFieldStyle(.roundedBorder).padding(24).frame(width: 465)
        .tint(Color.pine).background(Color.paper)
    }
}
