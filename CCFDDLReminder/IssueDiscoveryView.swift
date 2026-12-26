import SwiftUI

struct IssueDiscoveryView: View {
    @ObservedObject var store: DataStore
    enum Scope: String, CaseIterable {
        case all = "全部", followed = "关注期刊", recent = "最近发现", soon = "30 天内", changed = "改期", hidden = "已忽略"
    }
    @State private var scope: Scope = .all
    @State private var query = ""
    @State private var sources = false
    @State private var selectedJournal: Journal?
    @FocusState private var searching: Bool
    @State private var hovering: String?

    private func filtered(_ journals: [String: Journal], _ followed: Set<String>, _ ignored: Set<String>) -> [Issue] {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: store.now)
        let tomorrow30 = calendar.date(byAdding: .day, value: 30, to: today)!
        let last30 = calendar.date(byAdding: .day, value: -29, to: today)!
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.calendar = calendar
        fmt.dateFormat = "yyyy-MM-dd"
        let start = fmt.string(from: today), stop = fmt.string(from: tomorrow30), recent = fmt.string(from: last30)
        let words = query.split(whereSeparator: \.isWhitespace)
        return store.issueFeed.issues.filter { issue in
            guard ignored.contains(issue.id) == (scope == .hidden) else { return false }
            if scope != .hidden && (issue.status == "closed" || (!issue.deadline.isEmpty && issue.deadline < start)) {
                return false
            }
            switch scope {
            case .followed where !followed.contains(issue.journal_id): return false
            case .recent where issue.discovered_at < recent || issue.discovered_at > start: return false
            case .soon where issue.deadline < start || issue.deadline >= stop: return false
            case .changed where issue.previous.isEmpty: return false
            default: break
            }
            let journal = journals[issue.journal_id]
            let haystack = [journal?.title ?? "", journal?.abbr ?? "", journal?.publisher ?? "", issue.title, issue.journal_id, issue.deadline]
                .joined(separator: " ")
            return words.allSatisfy { haystack.localizedStandardContains(String($0)) }
        }.sorted { a, b in
            if scope == .recent && a.discovered_at != b.discovered_at { return a.discovered_at > b.discovered_at }
            if a.deadline.isEmpty != b.deadline.isEmpty { return b.deadline.isEmpty }
            return (a.deadline, a.title) < (b.deadline, b.title)
        }
    }

    var body: some View {
        let journals = Dictionary(store.journals.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let followed = Set(store.preferences.followed_journals), ignored = Set(store.preferences.ignored_issues)
        let issues = filtered(journals, followed, ignored)
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack(spacing: 14) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索特刊、刊名、出版方或日期", text: $query).textFieldStyle(.plain).focused($searching)
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain).accessibilityLabel("清空搜索")
                        }
                    }
                    .font(.system(size: 12.5)).padding(.horizontal, 10).frame(height: 32)
                    .settingsSurface(10, focused: searching)
                    Toggle("自动同步", isOn: $store.preferences.issue_sync)
                        .toggleStyle(.switch).controlSize(.small).help("关闭后保留已有特刊和关注")
                    Button { store.refreshIssues() } label: {
                        HStack(spacing: 6) {
                            if store.isRefreshingIssues { ProgressView().controlSize(.small) }
                            else { Image(systemName: "arrow.clockwise") }
                            Text(store.isRefreshingIssues ? "正在刷新" : "刷新")
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.accentInk)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(Color.pine, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain).disabled(store.isRefreshingIssues)
                }
                HStack {
                    SettingsTabs(choices: Scope.allCases, selected: $scope) { $0.rawValue }
                        .accessibilityLabel("特刊范围")
                    Spacer(minLength: 5)
                    Text("\(issues.count) 条").monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
            }.padding(.horizontal, 24).padding(.bottom, 13)
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(issues) { issue in
                        issueRow(issue, journal: journals[issue.journal_id],
                                 followed: followed.contains(issue.journal_id), ignored: ignored.contains(issue.id))
                    }
                }.padding(.horizontal, 6).padding(.vertical, 6)
            }
            .id([scope.rawValue, query])
            .overlay {
                if issues.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "newspaper").font(.system(size: 30, weight: .light)).foregroundStyle(Color.pine)
                        Text(scope == .hidden ? "没有已忽略的特刊" : "暂无匹配的特刊").font(.headline)
                        if scope != .all || !query.isEmpty {
                            Button("查看全部") { scope = .all; query = "" }
                        } else {
                            Button("查看来源状态") { sources = true }
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14)).settingsSurface(14)
            .padding(.horizontal, 18)
            sourceBar
        }
        .sheet(isPresented: $sources) { IssueSourcesView(store: store) }
        .sheet(item: $selectedJournal) { JournalProfileView(store: store, journal: $0) }
    }

    private var sourceBar: some View {
        let automatic = store.issueFeed.sources.filter(\.automatic)
        let failures = automatic.filter { !$0.ok }.count
        return HStack(spacing: 7) {
            Circle().fill(failures == 0 ? Color.pine : Color.ember).frame(width: 7, height: 7)
            Button {
                sources = true
            } label: {
                HStack(spacing: 3) {
                    Text("来源状态 · \(store.issueFeed.sources.count) 个")
                    Image(systemName: "chevron.right").font(.caption2)
                }
            }.buttonStyle(.plain).foregroundStyle(Color.pine)
            if failures > 0 { Text("\(failures) 个未更新").foregroundStyle(Color.ember) }
            Spacer()
            Text(scope == .recent ? "按近 30 天首次发现时间排序" : "日期与时区请以征稿原文为准")
                .foregroundStyle(.secondary)
        }.padding(.horizontal, 24).frame(height: 40).font(.system(size: 11.5))
    }

    private func issueDate(_ issue: Issue, item: ConferenceItem?, ready: Bool, changed: Bool) -> some View {
        let urgent = (item?.issueDays(store.now) ?? 100) <= 7
        let tint = (urgent || changed || !ready) ? SettingsPalette.bronze : Color.pine
        let date = issue.deadline.split(separator: "-")
        return VStack(spacing: 1) {
            if date.count == 3 {
                Text("\(String(date[0])) · \(String(date[1]))月")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                Text(String(date[2])).font(.system(size: 23, weight: .semibold, design: .serif)).monospacedDigit()
            }
            Text(ready ? (item?.remaining(now: store.now) ?? "截稿") : issue.status == "closed" ? "已结束" : "待核实")
                .font(.system(size: 10.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(tint).frame(width: 70, height: 65)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .top) {
            Capsule().fill(tint.opacity(0.50)).frame(width: 21, height: 2)
        }
        .help("截稿日 " + issue.deadline)
        .accessibilityElement(children: .combine)
    }

    private func issueRow(_ issue: Issue, journal: Journal?, followed: Bool, ignored: Bool) -> some View {
        let item = store.issueItem(issue)
        let starred = store.preferences.starred_ids.contains(issue.id)
        let source = store.issueFeed.sources.first(where: { $0.id == issue.source })
        let automatic = source?.automatic == true
        let changed = !issue.previous.isEmpty
        let ready = issue.status == "open" && item != nil
        return HStack(spacing: 13) {
            issueDate(issue, item: item, ready: ready, changed: changed)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if let journal {
                        Button { selectedJournal = journal } label: {
                            Text(journal.displayName).fontWeight(.semibold).foregroundStyle(Color.pine).lineLimit(1)
                        }.help(journal.title + " · 查看期刊资料")
                    }
                    Text(automatic ? "自动" : "内置")
                        .font(.system(size: 10.5, weight: .medium)).fixedSize()
                        .foregroundStyle(automatic ? Color.pine : .secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background((automatic ? Color.pine : .secondary).opacity(0.09), in: RoundedRectangle(cornerRadius: 4))
                        .help(automatic ? "支持自动刷新" : "随应用提供，请以征稿原文为准")
                    if automatic && source?.ok == false {
                        Text("上次记录").foregroundStyle(Color.ember).fixedSize()
                    }
                    if changed { Text("改期").foregroundStyle(Color.ember).fixedSize() }
                    if followed { Text("已关注").foregroundStyle(.secondary).fixedSize() }
                }.font(.system(size: 11.5))
                Text(issue.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(4)
                    .foregroundStyle(SettingsPalette.ink).lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).help(issue.title)
                HStack(spacing: 10) {
                    if let url = JournalProfileView.webURL(issue.url) {
                        Link("征稿原文 ↗", destination: url).foregroundStyle(Color.pine).help(issue.url)
                    }
                    if changed {
                        Text("原 " + issue.previous).strikethrough().foregroundStyle(SettingsPalette.bronze)
                    } else if !issue.discovered_at.isEmpty {
                        Text("发现于 " + issue.discovered_at).foregroundStyle(.secondary).monospacedDigit()
                    }
                }.font(.system(size: 11))
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if !ignored {
                    if let journal {
                        Button { store.toggleJournal(journal) } label: {
                            Image(systemName: followed ? "bookmark.fill" : "bookmark")
                                .foregroundStyle(followed ? Color.pine : .secondary)
                        }.help(followed ? "取消关注期刊" : "关注期刊")
                    }
                    Button {
                        if store.preferences.starred_ids.contains(issue.id) {
                            store.preferences.starred_ids.removeAll { $0 == issue.id }
                            store.savePreferences()
                        } else if ready, let item {
                            store.toggleStar(item)
                        }
                    } label: {
                        Image(systemName: starred ? "star.fill" : "star")
                            .foregroundStyle(starred ? Color.orange : .secondary)
                    }.disabled(!ready && !starred)
                        .help(starred ? "取消收藏特刊" : ready ? "收藏特刊并加入日程" : "请先核实截稿日期")
                }
                Button { store.toggleIssueIgnored(issue) } label: {
                    if ignored { Label("恢复", systemImage: "arrow.uturn.backward") }
                    else { Image(systemName: "eye.slash") }
                }.help(ignored ? "恢复特刊" : "忽略特刊，可在已忽略中恢复")
            }.foregroundStyle(.secondary).fixedSize()
        }
        .buttonStyle(.plain).padding(.horizontal, 11).padding(.vertical, 10)
        .background(Color.pine.opacity(hovering == issue.id ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .bottom) {
            Rectangle().fill(SettingsPalette.line).frame(height: 0.6).padding(.leading, 95)
        }
        .contentShape(Rectangle()).onHover { over in hovering = over ? issue.id : nil }
    }
}

private struct IssueSourcesView: View {
    @ObservedObject var store: DataStore
    @Environment(\.dismiss) private var dismiss
    @State private var failedOnly = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("特刊来源", systemImage: "network").font(.title3.bold())
                Spacer()
                Toggle("仅看未更新", isOn: $failedOnly)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 13) {
                    if failedOnly && !store.issueFeed.sources.contains(where: { $0.automatic && !$0.ok }) {
                        Label("当前没有更新失败的来源", systemImage: "checkmark.circle").foregroundStyle(Color.pine)
                    }
                    ForEach(store.issueFeed.sources.filter { !failedOnly || $0.automatic && !$0.ok }) { source in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(source.name).fontWeight(.semibold)
                                Spacer()
                                Text(!source.automatic ? "内置 · 手动查阅" : source.ok ? "自动 · 已更新" : "自动 · 未更新")
                                    .foregroundStyle(!source.automatic ? Color.secondary : source.ok ? .pine : .ember)
                                if let url = JournalProfileView.webURL(source.url) {
                                    Link("查看 ↗", destination: url).fixedSize()
                                }
                            }
                            if !source.message.isEmpty { Text(source.message).textSelection(.enabled) }
                            if !source.checked_at.isEmpty {
                                if let date = try? Date(source.checked_at, strategy: .iso8601) {
                                    Text("检查时间  " + date.formatted(date: .numeric, time: .shortened)).monospacedDigit()
                                } else {
                                    Text("检查时间  " + source.checked_at).monospacedDigit()
                                }
                            }
                        }.font(.callout)
                        Divider()
                    }
                }
            }
            HStack {
                Button("刷新自动来源") { store.refreshIssues() }.disabled(store.isRefreshingIssues)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 545, height: 460).background(Color.paper)
    }
}
