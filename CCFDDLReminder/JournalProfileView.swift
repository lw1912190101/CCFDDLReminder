import SwiftUI

struct JournalProfileView: View {
    @ObservedObject var store: DataStore
    let journal: Journal
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var originalFields: [String: String] = [:]
    @State private var fields: [String: String] = [:]

    static let keys: [(String, String)] = [
        ("website", "期刊官网"), ("submission", "投稿入口"), ("scope", "征稿领域"),
        ("indexing", "检索收录"), ("cas", "中科院分区"), ("jcr", "JCR 分区"),
        ("impact", "影响因子"), ("year", "指标年份"), ("oa", "开放获取"),
        ("fee", "出版费用"), ("review", "审稿周期"), ("source", "数据来源")
    ]

    static func webURL(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty, !raw.contains(where: { $0.isWhitespace }), !raw.contains("\\"),
              let url = URL(string: raw), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        return url
    }

    private var saved: [String: String] { store.preferences.journal_profiles[journal.id] ?? [:] }
    private var journalIsCurrent: Bool { store.preferences.containsJournalVersion(journal) }
    private var stale: Bool { !journalIsCurrent || (editing && originalFields != saved) }
    private var cleaned: [String: String] {
        fields.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.value.isEmpty }
    }
    private var error: String? {
        for (key, name) in Self.keys {
            guard let value = cleaned[key] else { continue }
            if ["website", "submission", "source"].contains(key), Self.webURL(value) == nil {
                return "请为“" + name + "”填写完整的 http 或 https 网址。"
            }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(editing ? "编辑个人资料" : "期刊资料", systemImage: "books.vertical")
                    .font(.custom("STSongti-SC-Bold", size: 19)).foregroundStyle(SettingsPalette.ink)
                Spacer()
                if !editing {
                    let followed = store.preferences.followed_journals.contains(journal.id)
                    Button { if journalIsCurrent { store.toggleJournal(journal) } } label: {
                        Label(followed ? "已关注" : "关注", systemImage: followed ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(followed ? Color.pine : .accentInk)
                            .padding(.horizontal, 12).frame(height: 28)
                            .background(Color.pine.opacity(followed ? 0.1 : 1), in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).disabled(!journalIsCurrent)
                }
            }
            Text(journal.title).font(.system(size: 20, weight: .semibold, design: .serif)).foregroundStyle(SettingsPalette.ink)
                .lineLimit(3).textSelection(.enabled).help(journal.title)
            Text([journal.abbr, journal.isCustom ? journal.level : "CCF " + journal.level,
                  CCFDomain.byAbbr[journal.category]?.shortName ?? "", journal.publisher]
                .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                .lineLimit(2).font(.callout).foregroundStyle(SettingsPalette.secondary)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if editing { form } else { profile }
                }.padding(3).frame(maxWidth: .infinity, alignment: .leading)
            }
            if stale {
                Text(editing ? "期刊或个人资料已更改或删除。请复制需要保留的内容，取消后重新编辑。" : "期刊已更改或删除，请关闭后重新打开。")
                    .font(.callout).foregroundStyle(Color.ember)
            } else if editing, let error {
                Text(error).font(.callout).foregroundStyle(Color.ember)
            }
            Divider()
            HStack {
                if editing {
                    Button("取消") { fields = saved; editing = false }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("保存个人资料") {
                        guard !stale else { return }
                        store.saveJournalProfile(id: journal.id, fields: cleaned)
                        editing = false
                    }.keyboardShortcut(.defaultAction).disabled(stale || error != nil)
                } else {
                    Button("编辑个人资料…") {
                        originalFields = saved
                        fields = saved
                        editing = true
                    }.disabled(!journalIsCurrent)
                    Spacer()
                    Button("完成") { dismiss() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24).frame(width: 560, height: 565)
        .background(Color.paper).tint(Color.pine)
    }

    @ViewBuilder
    private func link(_ label: String, _ raw: String?) -> some View {
        if let url = Self.webURL(raw) {
            Link(label + " ↗", destination: url).help(url.absoluteString).foregroundStyle(Color.pine)
                .multilineTextAlignment(.leading)
        }
    }

    @ViewBuilder
    private var profile: some View {
        let details = store.journalLinks[journal.id]
        HStack(spacing: 14) {
            link("官网", details?.website)
            link("投稿入口", details?.submission)
            link("征稿通知", details?.cfp)
            if journal.preferredURL != nil && journal.url != details?.website { link(journal.linkLabel, journal.url) }
            link("CCF 目录", journal.source)
        }.font(.callout)
        if let details {
            HStack {
                if !details.as_of.isEmpty { Text("核对日期  " + details.as_of) }
                link("来源", details.source)
            }.font(.caption).foregroundStyle(.secondary)
            if !details.metrics.isEmpty {
                Label("公开指标", systemImage: "chart.bar").font(.headline).foregroundStyle(SettingsPalette.ink)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 9)], spacing: 9) {
                    ForEach(Array(details.metrics.enumerated()), id: \.offset) { _, metric in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(metric.name).font(.callout).foregroundStyle(SettingsPalette.secondary)
                            Text(metric.value).font(.system(size: 22, weight: .semibold, design: .serif))
                                .foregroundStyle(Color.pine).monospacedDigit().textSelection(.enabled)
                            HStack {
                                Text(metric.year).foregroundStyle(.secondary)
                                Spacer(minLength: 2)
                                link("来源", metric.source)
                            }.font(.caption)
                        }.padding(12).settingsSurface(11)
                    }
                }
            }
        }
        let today = Calendar(identifier: .gregorian).startOfDay(for: store.now)
        let issues = store.issueFeed.issues.filter {
            $0.journal_id == journal.id && $0.status == "open" && (ConferenceItem.dayStart($0.deadline) ?? .distantPast) >= today
        }.sorted { $0.deadline < $1.deadline }
        if !issues.isEmpty {
            HStack {
                Label("特刊征稿", systemImage: "newspaper").font(.headline).foregroundStyle(SettingsPalette.ink)
                Text(String(issues.count)).settingsChip(.pine)
            }
            ForEach(issues) { issue in
                HStack(alignment: .top) {
                    Text(issue.deadline).monospacedDigit().settingsChip(SettingsPalette.bronze)
                    link(issue.title, issue.url)
                }.font(.callout)
            }
        }
        Label("个人补充", systemImage: "square.and.pencil").font(.headline).foregroundStyle(SettingsPalette.ink)
        if saved.isEmpty {
            Text("可自行记录官网、投稿入口、期刊分区、指标年份、费用和审稿周期。")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            ForEach(Self.keys, id: \.0) { key, name in
                if let value = saved[key], !value.isEmpty {
                    HStack(alignment: .top, spacing: 12) {
                        Text(name).foregroundStyle(.secondary).frame(width: 78, alignment: .leading)
                        if let url = Self.webURL(value) { Link(value, destination: url) }
                        else { Text(value).textSelection(.enabled) }
                    }.font(.callout)
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("以下均为个人记录，留空可清除。请注明指标年份和来源。").font(.callout).foregroundStyle(.secondary)
            ForEach(Self.keys, id: \.0) { key, name in
                HStack(alignment: .firstTextBaseline, spacing: 11) {
                    Text(name).frame(width: 78, alignment: .leading)
                    TextField(["website", "submission", "source"].contains(key) ? "https://…" : "选填",
                              text: Binding(get: { fields[key] ?? "" }, set: { fields[key] = $0 }), axis: .vertical)
                        .textFieldStyle(.roundedBorder).lineLimit(1...4)
                }
            }
        }
    }
}
