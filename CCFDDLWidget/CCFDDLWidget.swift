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
        let store = SharedDataStore.shared
        let prefs = store.loadPreferences()
        let schedule = store.widgetSchedule(store.loadData()?.items ?? [], prefs: prefs, now: now, issuesOnly: issuesOnly)
        let items = schedule.visible(at: now)

        // 若 24 小时内有截止，每 10 分钟刷新一次；否则每 30 分钟推进时间线
        let nearestDelta = items.first?.deadlineDate?.timeIntervalSince(now) ?? 86400 * 10
        let stepSeconds: TimeInterval = nearestDelta < 86400 ? 600 : 1800
        let steps = nearestDelta < 86400 ? 12 : 6

        var entryDates: [Date] = (0..<steps).map { now.addingTimeInterval(Double($0) * stepSeconds) }

        // 把未来 3 小时内会过期的精确截止点加进时间线，保证过期瞬间自动切换下一场会议
        let horizon = now.addingTimeInterval(3 * 3600)
        for item in schedule.favorites + schedule.ordinary {
            if let dl = item.deadlineDate, dl > now && dl < horizon {
                entryDates.append(dl.addingTimeInterval(2))
            }
        }

        // Day-only countdowns change at local midnight even when nothing expires that night.
        let midnight = Calendar.current.startOfDay(for: now)
        if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: midnight),
           tomorrow < horizon { entryDates.append(tomorrow) }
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
                items: schedule.visible(at: date),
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
    private var summit: Color { Color(red: 0.014, green: 0.105, blue: 0.12) }

    private var detailColor: Color { illustrated ? .white.opacity(0.88) : .primary.opacity(0.72) }
    private var textColor: Color { illustrated ? .white : .primary }
    private var pine: Color {
        guard fullColor && showsBackground else { return .primary }
        return colorScheme == .dark ? Color(red: 0.56, green: 0.86, blue: 0.79) : Color(red: 0.025, green: 0.35, blue: 0.31)
    }
    private var small: Bool { family == .systemSmall }
    private var large: Bool { family == .systemLarge }
    private var enlarged: Bool { scale > 1.08 }
    private var inset: CGFloat { small ? (enlarged ? 12 : 14) : (enlarged ? 14 : 16) }

    private func urgencyColor(for item: ConferenceItem) -> Color {
        guard illustrated else {
            guard fullColor && showsBackground else { return .primary }
            if item.urgency(now: entry.date) <= .soon {
                return colorScheme == .dark ? Color(red: 1, green: 0.67, blue: 0.55) : Color(red: 0.72, green: 0.22, blue: 0.13)
            }
            return pine
        }
        switch item.urgency(now: entry.date) {
        case .critical, .expired: return Color(red: 1, green: 0.64, blue: 0.54)
        case .soon: return Color(red: 1, green: 0.78, blue: 0.54)
        case .upcoming, .later: return Color(red: 1, green: 0.88, blue: 0.66)
        }
    }

    // A single journal call gets the whole canvas, even with the special-issue layout selected.
    private var rowsOnly: Bool { (compact || issuesOnly) && entry.items.count > 1 && !(small && issuesOnly) }

    var body: some View {
        Group {
            if let first = entry.items.first {
                if rowsOnly {
                    list
                        .widgetURL(small ? first.preferredURL ?? openPanel : openPanel)
                } else if small {
                    hero(first)
                        .widgetURL(first.preferredURL ?? openPanel)
                } else if large {
                    largeLayout(first)
                        .widgetURL(openPanel)
                } else {
                    mediumLayout(first)
                        .widgetURL(openPanel)
                }
            } else {
                empty.widgetURL(openPanel)
            }
        }
        .foregroundStyle(textColor)
        .shadow(color: .black.opacity(illustrated ? 0.22 : 0), radius: 1, y: 0.5)
        .padding(inset)
        .environment(\.colorScheme, illustrated ? .dark : colorScheme)
        .containerBackground(for: .widget) {
            if illustrated, let first = entry.items.first {
                ConferenceLandscape(conference: first.conference)
                    .environment(\.landscapeStyle, entry.style)
                    .opacity(entry.style.opacity)
                    .background(summit.opacity(0.65 * (1 - entry.style.opacity)))
                    .overlay {
                        let journal = first.journal_id != nil
                        let agenda = large && entry.items.count > 1
                        let titleShade = rowsOnly ? 0.5 : (journal || small || agenda ? 0.41 : 0.06)
                        // Preserve the upper-right skyline, shade only the text and lower rows.
                        LinearGradient(colors: [summit.opacity(0.44), summit.opacity(0.08), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                        LinearGradient(stops: [
                            .init(color: summit.opacity(0.28), location: 0),
                            .init(color: summit.opacity(titleShade), location: 0.32),
                            .init(color: summit.opacity(rowsOnly || agenda ? 0.75 : 0.14), location: 0.61),
                            .init(color: summit.opacity(0.87), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
            } else {
                Color(nsColor: .windowBackgroundColor).opacity(entry.style.opacity)
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 5) {
            brand
            Spacer(minLength: 5)
            Image(systemName: "calendar.badge.checkmark")
                .font(.system(size: small ? 18 : 24, weight: .medium))
                .foregroundStyle(pine)
            Text(issuesOnly ? "暂无特刊截止" : "暂无匹配截止")
                .font(.system(size: 15 * scale, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            Text(issuesOnly ? "关注期刊或收藏特刊后在这里查看" : "点按打开面板，更新数据或调整筛选")
                .font(.system(size: 11 * scale))
                .foregroundStyle(detailColor)
                .lineLimit(3).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var brand: some View {
        HStack(spacing: 5) {
            if issuesOnly {
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: 12 * scale, weight: .medium))
                    .widgetAccentable()
            } else {
                SummitMark(tint: illustrated ? .white : pine, width: 21 * scale)
                    .widgetAccentable()
            }
            if !small || issuesOnly || rowsOnly || entry.items.isEmpty {
                Text(issuesOnly ? "期刊特刊" : "CCF DDL")
                    .font(.system(size: 11 * scale, weight: .semibold, design: .serif))
                    .tracking(issuesOnly ? 0.5 : 0.35)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(illustrated ? .white : pine)
    }

    private func masthead(_ item: ConferenceItem? = nil) -> some View {
        HStack(spacing: 7) {
            brand
            if let item, !small, !issuesOnly {
                Capsule().fill(textColor.opacity(0.28)).frame(width: 0.8, height: 10)
                Text(classification(item)).foregroundStyle(detailColor).lineLimit(1)
            }
            Spacer(minLength: 2)
            if small, let item, !issuesOnly {
                Text(classification(item)).lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(textColor.opacity(0.12), in: Capsule())
            } else if small {
                Text("\(entry.items.count) 项").lineLimit(1).minimumScaleFactor(0.72)
                    .monospacedDigit().foregroundStyle(detailColor)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "calendar").font(.system(size: 9 * scale))
                    Text("\(entry.items.count) 项").monospacedDigit().lineLimit(1)
                }
                .padding(.vertical, 2.5).padding(.horizontal, 6)
                .background((illustrated ? summit : pine).opacity(illustrated ? 0.48 : 0.09), in: Capsule())
                .foregroundStyle(illustrated ? .white : pine)
                .minimumScaleFactor(0.72)
                .accessibilityLabel("\(entry.items.count) 项截止")
            }
        }
        .font(.system(size: 10 * scale, weight: .medium))
    }

    private func classification(_ item: ConferenceItem) -> String {
        item.journal_id != nil ? "特刊" : item.isCustom ? "自定义" : item.ccf.ccf.map { "CCF " + $0 } ?? "未评级"
    }

    private func labels(_ item: ConferenceItem) -> (name: String, detail: String) {
        if item.journal_id != nil, let split = item.displayConference.range(of: " · ") {
            let title = String(item.displayConference[split.upperBound...])
                .replacingOccurrences(of: #"(?i)^Special Issue (?:on|of)\s+"#, with: "", options: .regularExpression)
            return (String(item.displayConference[..<split.lowerBound]), title)
        }
        let note = item.note.flatMap { $0.isEmpty ? nil : $0 }
        return (item.displayConference, note.map { item.displayType + " · " + $0 } ?? item.displayType)
    }

    private func countdown(_ item: ConferenceItem) -> some View {
        let seconds = max(0, Int((item.deadline_ts ?? entry.date.timeIntervalSince1970) - entry.date.timeIntervalSince1970))
        let issueDays = item.issueDays(entry.date)
        let days = issueDays ?? (seconds / 86400)
        let value = days > 0 ? String(days) : issueDays != nil ? "今日" :
            seconds >= 3600 ? String(seconds / 3600) : seconds >= 60 ? String(seconds / 60) : "<1"
        let unit = days > 0 ? "天" : issueDays != nil ? "" : seconds >= 3600 ? "小时" : "分钟"
        let size: CGFloat = large ? (enlarged ? 39 : 42) : (enlarged ? 27 : 34) - (item.journal_id == nil ? 0 : 4)
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value)
                .font(.system(size: size * scale * (value == "今日" ? 0.67 : 1), weight: .medium, design: .serif))
                .monospacedDigit()
                .foregroundStyle(urgencyColor(for: item))
                .widgetAccentable()
            Text(unit.isEmpty ? "截止" : unit + "后截止")
                .font(.system(size: 11 * scale, weight: .medium))
                .foregroundStyle(textColor)
        }
        .lineLimit(1).minimumScaleFactor(0.65)
    }

    private func dateLabel(_ item: ConferenceItem) -> some View {
        Group {
            if let day = item.issue_day {
                Text(day)
            } else if let dl = item.deadlineDate {
                Text(dl, format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
            }
        }
        .font(.system(size: 10.5 * scale, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(detailColor)
        .lineLimit(1).minimumScaleFactor(0.85)
    }

    private func progressBar(_ item: ConferenceItem) -> some View {
        let remaining = item.issueDays(entry.date).map { Double($0) * 86400 }
            ?? max(0, (item.deadline_ts ?? entry.date.timeIntervalSince1970) - entry.date.timeIntervalSince1970)
        let ratio = min(1.0, max(0.08, 1.0 - remaining / (30.0 * 86400.0)))
        return GeometryReader { geo in
            let length = max(6, geo.size.width * ratio)
            ZStack(alignment: .leading) {
                Capsule().fill(textColor.opacity(0.23)).frame(height: 2)
                Capsule().fill(urgencyColor(for: item)).frame(width: length, height: 2)
                Circle().fill(urgencyColor(for: item)).frame(width: 5, height: 5)
                    .offset(x: length - 5)
            }
            .widgetAccentable()
        }.frame(height: 5)
    }

    private func hero(_ item: ConferenceItem) -> some View {
        let label = labels(item)
        let isJournal = item.journal_id != nil
        let titleSize: CGFloat = large ? 23 : small ? 17 : 18
        let solo = entry.items.count == 1
        let lines = isJournal ? (large && solo ? 4 : 2) : (large && solo ? 2 : 1)
        let content = small && enlarged && !isJournal ? item.displayType : label.detail
        let detailSize: CGFloat = large ? (isJournal && !solo && enlarged ? 10.5 : 12) : 10.5
        // In a two-column medium widget the date stays under the countdown.
        let alignDate = !small && (large != solo)
        return VStack(alignment: .leading, spacing: enlarged || isJournal ? 2 : 3) {
            if small { masthead(item).padding(.bottom, enlarged ? 0 : 2) }
            Text(label.name).font(.system(size: titleSize * scale, weight: .semibold, design: .serif))
                .lineLimit(1).minimumScaleFactor(0.69)
            Text(content).font(.system(size: detailSize * scale))
                .foregroundStyle(detailColor).lineLimit(lines).minimumScaleFactor(0.9)
                .accessibilityLabel(label.detail)
            Spacer(minLength: 0)
            if alignDate {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    countdown(item)
                    Spacer(minLength: 0)
                    timestamp(item)
                }
            } else {
                countdown(item)
                if small { progressBar(item) }
                timestamp(item)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func timestamp(_ item: ConferenceItem) -> some View {
        HStack(spacing: 5) {
            Image(systemName: item.isIssue ? "calendar" : "clock")
                .font(.system(size: 10 * scale)).foregroundStyle(detailColor)
            dateLabel(item)
        }
    }

    private var rule: some View {
        Rectangle().fill(textColor.opacity(illustrated ? 0.16 : 0.11)).frame(height: 0.5)
    }

    private func linked<Content: View>(_ item: ConferenceItem, @ViewBuilder content: () -> Content) -> some View {
        Link(destination: item.preferredURL ?? openPanel, label: content).buttonStyle(.plain)
    }

    private func mediumLayout(_ first: ConferenceItem) -> some View {
        let extras = Array(entry.items.dropFirst().prefix(enlarged ? 1 : 2))
        return VStack(alignment: .leading, spacing: enlarged ? 5 : 8) {
            masthead(first)
            HStack(alignment: .bottom, spacing: 16) {
                linked(first) { hero(first) }
                if !extras.isEmpty {
                    VStack(alignment: .leading, spacing: enlarged ? 6 : 5) {
                        ForEach(extras) { item in
                            if item.id != extras.first?.id { rule }
                            linked(item) { secondary(item) }
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background((illustrated ? summit : pine).opacity(illustrated ? 0.54 : 0.075),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
        }
    }

    private func secondary(_ item: ConferenceItem) -> some View {
        let label = labels(item)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(label.name).font(.system(size: 11.5 * scale, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.78)
                if let ccf = item.ccf.ccf, item.journal_id == nil {
                    Text(ccf).font(.system(size: 9 * scale, weight: .medium)).foregroundStyle(detailColor)
                }
            }
            Text(item.journal_id == nil ? item.displayType : label.detail)
                .font(.system(size: 9.5 * scale)).lineLimit(enlarged ? 2 : 1).foregroundStyle(detailColor)
            Text(item.remaining(now: entry.date))
                .font(.system(size: 11 * scale, weight: .medium, design: .rounded))
                .monospacedDigit().foregroundStyle(urgencyColor(for: item)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(label.name + "，" + label.detail + "，" + item.remaining(now: entry.date))
    }

    private func largeLayout(_ first: ConferenceItem) -> some View {
        let extras = Array(entry.items.dropFirst().prefix(enlarged ? 3 : 4))
        return VStack(alignment: .leading, spacing: enlarged ? 6 : 9) {
            masthead(first)
            linked(first) { hero(first) }
            ForEach(extras) { item in
                rule
                linked(item) { row(item) }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var list: some View {
        let count = small ? 2 : large ? (enlarged ? 5 : 6) : (enlarged ? 2 : 3)
        let shown = Array(entry.items.prefix(count))
        return VStack(alignment: .leading, spacing: 0) {
            masthead().padding(.bottom, 3)
            ForEach(shown) { item in
                if item.id != shown.first?.id { rule }
                if small {
                    row(item).frame(maxHeight: .infinity)
                } else {
                    linked(item) { row(item).frame(maxHeight: .infinity) }
                }
            }
        }
    }

    private func row(_ item: ConferenceItem) -> some View {
        let label = labels(item)
        let isJournal = item.journal_id != nil
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !small {
                    Circle().fill(urgencyColor(for: item)).frame(width: 5, height: 5)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
                }
                Text(label.name).font(.system(size: 12.5 * scale, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.78)
                if let ccf = item.ccf.ccf, !small && !isJournal {
                    Text("CCF " + ccf).font(.system(size: 9 * scale)).foregroundStyle(detailColor)
                }
                Spacer(minLength: 0)
                if !small && isJournal {
                    dateLabel(item).fixedSize()
                    Text("·").foregroundStyle(detailColor)
                }
                if !small {
                    Text(item.remaining(now: entry.date))
                        .font(.system(size: 12 * scale, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(urgencyColor(for: item)).fixedSize()
                }
            }
            HStack(spacing: 6) {
                if !small {
                    Text(label.detail).font(.system(size: 10.5 * scale)).foregroundStyle(detailColor)
                        .lineLimit(isJournal && rowsOnly && large ? 2 : 1)
                        .minimumScaleFactor(isJournal ? 0.9 : 0.96)
                    Spacer(minLength: 0)
                    if !isJournal { dateLabel(item).fixedSize() }
                } else {
                    Text(item.compactRemaining(now: entry.date))
                        .font(.system(size: 11 * scale, weight: .semibold)).foregroundStyle(urgencyColor(for: item))
                        .fixedSize()
                    dateLabel(item)
                }
            }
            .padding(.leading, small ? 0 : 11)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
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
