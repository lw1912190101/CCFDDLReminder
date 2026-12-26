import SwiftUI
import WidgetKit

// MARK: - Timeline Provider

struct Provider: TimelineProvider {
    var issuesOnly = false

    private var sample: [ConferenceItem] {
        guard issuesOnly else { return Self.sampleItems }
        let deadline = Date().addingTimeInterval(12 * 86400)
        var example = ConferenceItem(title: "特刊征稿示例", conference: "期刊特刊 · 征稿示例",
                                     type: "Special Issue", link: "", guid: "issue:sample", deadline: nil,
                                     deadline_ts: deadline.timeIntervalSince1970, full_name: nil, date: nil,
                                     location: nil, website: nil, dblp: nil, note: nil, journal_id: "sample",
                                     category: .init(abbr: nil, name: nil), ccf: .init(ccf: nil))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        example.issue_day = formatter.string(from: deadline)
        return [example]
    }

    private func appearance(_ prefs: Preferences, at date: Date) -> LandscapeStyle {
        var style = LandscapeStyle(prefs, at: date)
        if issuesOnly { style.layout = "issues" }
        return style
    }
    func placeholder(in context: Context) -> CCFEntry {
        CCFEntry(date: Date(), items: sample, style: appearance(Preferences(), at: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (CCFEntry) -> Void) {
        let items = context.isPreview ? sample : SharedDataStore.shared.widgetItems(issuesOnly: issuesOnly)
        let now = Date()
        let style = appearance(context.isPreview ? Preferences() : SharedDataStore.shared.loadPreferences(), at: now)
        completion(CCFEntry(date: now, items: items, style: style))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CCFEntry>) -> Void) {
        let now = Date()
        let items = SharedDataStore.shared.widgetItems(now: now, issuesOnly: issuesOnly)

        // 若 24 小时内有截止，每 10 分钟刷新一次；否则每 30 分钟推进时间线
        let nearestDelta = items.first?.deadlineDate?.timeIntervalSince(now) ?? 86400 * 10
        let stepSeconds: TimeInterval = nearestDelta < 86400 ? 600 : 1800
        let steps = nearestDelta < 86400 ? 12 : 6

        var entryDates: [Date] = (0..<steps).map { now.addingTimeInterval(Double($0) * stepSeconds) }

        // 把未来 3 小时内会过期的精确截止点加进时间线，保证过期瞬间自动切换下一场会议
        let horizon = now.addingTimeInterval(3 * 3600)
        for item in items.prefix(5) {
            if let dl = item.deadlineDate, dl > now && dl < horizon {
                entryDates.append(dl.addingTimeInterval(2))
            }
        }

        let prefs = SharedDataStore.shared.loadPreferences()
        if prefs.art_mode == "daylight" {
            let calendar = Calendar.current
            for hour in [5, 9, 17, 20] {
                if let date = calendar.nextDate(after: now, matching: DateComponents(hour: hour), matchingPolicy: .nextTime),
                   date < horizon { entryDates.append(date) }
            }
        }
        let entries = Array(Set(entryDates)).sorted().map { date in
            CCFEntry(
                date: date,
                items: items.filter { ($0.deadline_ts ?? 0) > date.timeIntervalSince1970 },
                style: appearance(prefs, at: date)
            )
        }

        let nextRefresh = Calendar.current.date(byAdding: .hour, value: 1, to: now) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }

    static let sampleItems: [ConferenceItem] = [
        ConferenceItem(
            title: "ICML 2027 Deadline",
            conference: "ICML 2027",
            type: "Paper Submission",
            link: "https://icml.cc",
            guid: "sample-1",
            deadline: "2027-01-22T23:59:59-12:00",
            deadline_ts: Date().timeIntervalSince1970 + 2.5 * 86400,
            full_name: "International Conference on Machine Learning",
            date: "July 2027",
            location: "Vienna, Austria",
            website: "https://icml.cc",
            dblp: nil,
            note: "Full Paper",
            category: .init(abbr: "AI", name: "人工智能"),
            ccf: .init(ccf: "A", core: "A*", thcpl: "A")
        ),
        ConferenceItem(
            title: "ACL 2027 Deadline [ARR Submission]",
            conference: "ACL 2027",
            type: "Paper Submission",
            link: "https://2027.aclweb.org",
            guid: "sample-2",
            deadline: "2027-02-15T23:59:59-12:00",
            deadline_ts: Date().timeIntervalSince1970 + 12 * 86400,
            full_name: "Annual Meeting of the Association for Computational Linguistics",
            date: "July 2027",
            location: nil,
            website: "https://2027.aclweb.org",
            dblp: nil,
            note: "ARR Submission",
            category: .init(abbr: "AI", name: "人工智能"),
            ccf: .init(ccf: "A", core: "A*", thcpl: "A")
        ),
    ]
}

struct CCFEntry: TimelineEntry {
    let date: Date
    let items: [ConferenceItem]
    var style = LandscapeStyle()
}

// MARK: - Appearance-Aware Layout

struct CCFWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    var entry: CCFEntry

    private let openPanel = URL(string: "ccfddl://open")!
    private var fullColor: Bool { renderingMode == .fullColor }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    private var illustrated: Bool { fullColor && showsBackground && !entry.style.minimal && !entry.items.isEmpty }
    private var scale: CGFloat { entry.style.scale }
    private var issuesOnly: Bool { entry.style.layout == "issues" }
    private var compact: Bool { entry.style.layout == "compact" }
    private var detailColor: Color { illustrated ? .white.opacity(0.91) : .primary }

    private func urgencyColor(for item: ConferenceItem) -> Color {
        guard illustrated else {
            guard fullColor && entry.style.minimal && showsBackground else { return .primary }
            if item.urgency(now: entry.date) <= .soon {
                return colorScheme == .dark ? Color(red: 1, green: 0.67, blue: 0.55) : Color(red: 0.72, green: 0.22, blue: 0.13)
            }
            return colorScheme == .dark ? Color(red: 0.52, green: 0.83, blue: 0.75) : Color(red: 0.03, green: 0.36, blue: 0.33)
        }
        switch item.urgency(now: entry.date) {
        case .critical, .expired: return Color(red: 1, green: 0.60, blue: 0.51)
        case .soon: return Color(red: 1, green: 0.76, blue: 0.52)
        case .upcoming, .later: return Color(red: 1, green: 0.88, blue: 0.65)
        }
    }

    private var ccfBadgeColor: Color { illustrated ? .white : .primary }

    var body: some View {
        Group {
            if let first = entry.items.first {
                if compact || issuesOnly {
                    list
                        .widgetURL(family == .systemSmall ? first.preferredURL ?? openPanel : openPanel)
                } else {
                    switch family {
                case .systemSmall:
                    small(first)
                        .widgetURL(first.preferredURL ?? openPanel)
                case .systemMedium:
                    medium(first)
                default:
                    large(first)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: scale > 1.08 ? 5 : 10) {
                    header
                    Spacer(minLength: 0)
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.title2)
                        .foregroundStyle(detailColor)
                    Text(issuesOnly ? "暂无特刊截止" : "暂无匹配截止")
                        .font(.system(size: 15 * scale, weight: .semibold))
                    Text(issuesOnly ? "关注期刊或收藏特刊后在这里查看" : "点按打开面板，更新数据或调整筛选")
                        .font(.system(size: 11.5 * scale, weight: .medium))
                        .foregroundStyle(detailColor)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .widgetURL(openPanel)
            }
        }
        .shadow(color: .black.opacity(illustrated ? 0.45 : 0), radius: 2, y: 1)
        .padding(scale > 1.09 ? 12 : 16)
        .environment(\.colorScheme, illustrated ? .dark : colorScheme)
        .containerBackground(for: .widget) {
            if illustrated, let first = entry.items.first {
                ConferenceLandscape(conference: first.conference)
                    .environment(\.landscapeStyle, entry.style)
                    .overlay(Color.black.opacity(issuesOnly || compact ? 0.22 : 0.045))
                    .opacity(entry.style.opacity)
                    .background(.black.opacity(0.45 * (1 - entry.style.opacity)))
            } else {
                Color(nsColor: .windowBackgroundColor).opacity(entry.style.opacity)
            }
        }
    }

    @ViewBuilder
    private var listBackground: some View {
        if illustrated {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(.black.opacity(0.32))
                .strokeBorder(.white.opacity(0.17), lineWidth: 0.7)
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: issuesOnly ? "books.vertical.fill" : "mountain.2.fill").foregroundStyle(ccfBadgeColor).widgetAccentable()
            Text(issuesOnly ? "期刊特刊" : "CCF DDL").font(.system(size: 14 * scale, weight: .bold, design: .serif))
            Spacer(minLength: 2)
            if family != .systemSmall {
                Text("\(entry.items.count) 项截止")
                    .foregroundStyle(detailColor)
                    .monospacedDigit()
                    .padding(.horizontal, 5)
                    .background(.black.opacity(illustrated ? 0.22 : 0), in: Capsule())
            }
        }
        .font(.system(size: 12 * scale, weight: .medium))
        .foregroundStyle(.primary)
    }

    private func badge(_ item: ConferenceItem) -> some View {
        Text(item.journal_id != nil ? "特刊" : item.isCustom ? "自定义" : item.ccf.ccf.map { "CCF " + $0 } ?? "未评级")
            .font(.system(size: 10 * scale, weight: .semibold, design: .monospaced))
            .foregroundStyle(ccfBadgeColor).fixedSize()
            .padding(.horizontal, 3)
            .background(.black.opacity(illustrated ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 4))
    }

    @ViewBuilder
    private func countdown(_ item: ConferenceItem, size: CGFloat) -> some View {
        if item.isIssue {
            Text(item.remaining(now: entry.date))
                .font(.system(size: size * scale * 0.82, weight: .medium, design: .serif))
                .foregroundStyle(urgencyColor(for: item)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .widgetAccentable()
        } else {
            exactCountdown(item, size: size)
        }
    }

    private func exactCountdown(_ item: ConferenceItem, size: CGFloat) -> some View {
        let seconds = max(0, Int((item.deadline_ts ?? entry.date.timeIntervalSince1970) - entry.date.timeIntervalSince1970))
        let value = seconds >= 86400 ? seconds / 86400 : (seconds >= 3600 ? seconds / 3600 : max(1, seconds / 60))
        let unit = seconds >= 86400 ? "天" : (seconds >= 3600 ? "小时" : "分钟")
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(seconds < 60 ? "<1" : "\(value)")
                .font(.system(size: size * scale, weight: .medium, design: .serif))
                .monospacedDigit()
                .widgetAccentable()
            Text(unit + "后截止")
                .font(.system(size: 12 * scale, weight: .semibold))
        }
        .foregroundStyle(urgencyColor(for: item)).lineLimit(1).minimumScaleFactor(0.65)
    }

    private func subtitleText(_ item: ConferenceItem) -> String {
        if let note = item.note, !note.isEmpty {
            return "\(item.displayType) · \(note)"
        }
        return item.displayType
    }

    private func dateLabel(_ item: ConferenceItem) -> some View {
        Group {
            if let day = item.issue_day {
                Text(day)
            } else if let dl = item.deadlineDate {
                Text(dl, format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
            }
        }
        .font(.system(size: 11 * scale, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(detailColor)
        .lineLimit(1)
        .minimumScaleFactor(0.9)
    }

    @ViewBuilder
    private func optionalLink<Content: View>(to url: URL?, @ViewBuilder content: () -> Content) -> some View {
        Link(destination: url ?? openPanel, label: content)
            .buttonStyle(.plain)
    }

    private func progressBar(_ item: ConferenceItem) -> some View {
        let remaining = item.issueDays(entry.date).map { Double($0) * 86400 }
            ?? max(0, (item.deadline_ts ?? entry.date.timeIntervalSince1970) - entry.date.timeIntervalSince1970)
        let ratio = min(1.0, max(0.08, 1.0 - remaining / (30.0 * 86400.0)))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.25))
                Capsule()
                    .fill(urgencyColor(for: item))
                    .frame(width: max(6, geo.size.width * ratio))
                    .widgetAccentable()
            }
        }
        .frame(height: 4)
    }

    private var list: some View {
        let small = family == .systemSmall
        let large = family == .systemLarge
        let rows = small ? (issuesOnly ? 1 : 2) : large ? (scale > 1.1 ? 5 : 6) : (scale > 1.1 ? 2 : 3)
        return VStack(alignment: .leading, spacing: 6) {
            header
            ForEach(Array(entry.items.prefix(rows))) { item in
                if small {
                    compactRow(item, small: true)
                } else {
                    optionalLink(to: item.preferredURL) { compactRow(item, small: false) }
                }
            }
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func compactRow(_ item: ConferenceItem, small: Bool) -> some View {
        let fullTitle = item.displayConference
        let components = fullTitle.components(separatedBy: " · ")
        let name = issuesOnly ? components.first ?? fullTitle : fullTitle
        let subtitle = issuesOnly && components.count > 1 ? components.dropFirst().joined(separator: " · ") : subtitleText(item)
        return HStack(spacing: 7) {
            if !small {
                Capsule().fill(urgencyColor(for: item)).frame(width: 2.5, height: 25)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13 * scale, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.83)
                if !small || issuesOnly {
                    Text(subtitle).lineLimit(small ? 2 : 1)
                        .font(.system(size: 10.5 * scale, weight: .medium)).foregroundStyle(detailColor)
                }
                if small {
                    Text(item.compactRemaining(now: entry.date))
                        .font(.system(size: 12 * scale, weight: .bold)).foregroundStyle(urgencyColor(for: item)).monospacedDigit()
                    if issuesOnly { dateLabel(item) }
                }
            }
            if !small {
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(item.remaining(now: entry.date))
                        .font(.system(size: 12 * scale, weight: .semibold)).monospacedDigit().foregroundStyle(urgencyColor(for: item))
                    dateLabel(item)
                }.fixedSize(horizontal: true, vertical: false)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Small

    private func small(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: scale > 1.08 ? 2 : 5) {
            HStack {
                Image(systemName: issuesOnly ? "books.vertical.fill" : "mountain.2.fill").foregroundStyle(ccfBadgeColor).widgetAccentable()
                Spacer()
                badge(item)
            }
            .font(.system(size: 12 * scale, weight: .semibold))

            Text(item.displayConference)
                .font(.system(size: 16 * scale, weight: .bold, design: .serif))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(subtitleText(item))
                .font(.system(size: 11 * scale, weight: .medium))
                .foregroundStyle(detailColor)
                .lineLimit(1).minimumScaleFactor(0.86)

            Spacer(minLength: 0)
            countdown(item, size: scale > 1.10 ? 28 : 34)
            progressBar(item)
            dateLabel(item)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Medium

    private func medium(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: scale > 1.08 ? 5 : 10) {
            header
            HStack(alignment: .top, spacing: 14) {
                optionalLink(to: item.preferredURL) {
                    VStack(alignment: .leading, spacing: scale > 1.08 ? 2 : 5) {
                        HStack(spacing: 6) {
                            Text(item.displayConference)
                                .font(.system(size: 16 * scale, weight: .bold, design: .serif))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Spacer(minLength: 0)
                            badge(item)
                        }
                        Text(subtitleText(item))
                            .font(.system(size: 11 * scale, weight: .medium))
                            .foregroundStyle(detailColor)
                            .lineLimit(1).minimumScaleFactor(0.86)
                        Spacer(minLength: 0)
                        countdown(item, size: scale > 1.10 ? 28 : 34)
                        dateLabel(item)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if entry.items.count > 1 {
                    VStack(alignment: .leading, spacing: scale > 1.08 ? 2 : 5) {
                        ForEach(Array(entry.items.dropFirst().prefix(scale > 1.05 ? 1 : 2))) { next in
                            optionalLink(to: next.preferredURL) {
                                VStack(alignment: .leading, spacing: 2.5) {
                                    HStack(spacing: 4) {
                                        Text(next.displayConference)
                                            .font(.system(size: 12 * scale, weight: .bold))
                                            .lineLimit(1).minimumScaleFactor(0.78)
                                        if let ccf = next.ccf.ccf {
                                            Text(ccf)
                                                .font(.system(size: 9 * scale, weight: .bold))
                                                .foregroundStyle(ccfBadgeColor)
                                        }
                                    }
                                    Text(next.remaining(now: entry.date))
                                        .font(.system(size: 12 * scale, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(urgencyColor(for: next))
                                    Text(subtitleText(next))
                                        .font(.system(size: 10 * scale, weight: .medium))
                                        .foregroundStyle(detailColor)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 9)
                    .background { listBackground }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Large

    private func large(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            header

            optionalLink(to: item.preferredURL) {
                VStack(alignment: .leading, spacing: scale > 1.08 ? 2 : 5) {
                    HStack {
                        Text(item.displayConference)
                            .font(.system(size: 20 * scale, weight: .bold, design: .serif))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Spacer(minLength: 4)
                        badge(item)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        countdown(item, size: 38)
                        Spacer()
                        Text(item.displayType)
                            .font(.system(size: 12 * scale, weight: .medium))
                            .foregroundStyle(detailColor)
                    }
                    HStack(spacing: 8) {
                        dateLabel(item)
                        if let note = item.note, !note.isEmpty {
                            Text("· " + note)
                                .font(.system(size: 10.5 * scale))
                                .foregroundStyle(detailColor)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if entry.items.count > 1 {
                VStack(spacing: 6) {
                    ForEach(Array(entry.items.dropFirst().prefix(scale > 1.03 ? 3 : 4))) { next in
                        optionalLink(to: next.preferredURL) {
                            HStack(alignment: .center, spacing: 8) {
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(urgencyColor(for: next))
                                    .frame(width: 2.5, height: 26)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Text(next.displayConference)
                                            .font(.system(size: 13.5 * scale, weight: .semibold))
                                            .lineLimit(1)
                                        if let ccf = next.ccf.ccf {
                                            Text("CCF \(ccf)")
                                                .font(.system(size: 9 * scale, weight: .bold))
                                                .foregroundStyle(ccfBadgeColor)
                                        }
                                    }
                                    Text(subtitleText(next))
                                        .font(.system(size: 10.5 * scale, weight: .medium))
                                        .foregroundStyle(detailColor)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(next.remaining(now: entry.date))
                                        .font(.system(size: 12 * scale, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(urgencyColor(for: next))
                                    dateLabel(next)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.vertical, 7)
                .padding(.horizontal, 9)
                .background { listBackground }
            }
            Spacer(minLength: 0)
            Text("点按查看来源或面板 · 特刊日期以征稿原文为准")
                .font(.system(size: 10 * scale, weight: .medium))
                .foregroundStyle(detailColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Widget 定义

struct CCFDDLWidget: Widget {
    let kind: String = "CCFDDLWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            CCFWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("CCF 会议截止提醒")
        .description("在桌面查看即将截止的 CCF 会议投稿日期，点击直达官网")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct IssueDeadlineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CCFDDLIssues", provider: Provider(issuesOnly: true)) { entry in
            CCFWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("CCF 期刊特刊")
        .description("单独查看关注、收藏和手动添加的期刊特刊截止。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

@main
struct CCFDDLWidgetBundle: WidgetBundle {
    var body: some Widget {
        CCFDDLWidget()
        IssueDeadlineWidget()
    }
}
