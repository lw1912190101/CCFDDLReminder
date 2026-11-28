import SwiftUI
import WidgetKit

// MARK: - Timeline Provider

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> CCFEntry {
        CCFEntry(date: Date(), items: Self.sampleItems)
    }

    func getSnapshot(in context: Context, completion: @escaping (CCFEntry) -> Void) {
        let items = context.isPreview ? Self.sampleItems : SharedDataStore.shared.widgetItems()
        completion(CCFEntry(date: Date(), items: items))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CCFEntry>) -> Void) {
        let now = Date()
        let items = SharedDataStore.shared.widgetItems(now: now)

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
        entryDates = Array(Set(entryDates)).sorted()

        let entries = entryDates.map { date in
            CCFEntry(
                date: date,
                items: items.filter { ($0.deadline_ts ?? 0) > date.timeIntervalSince1970 }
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
}

// MARK: - Appearance-Aware Layout

struct CCFWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    var entry: CCFEntry

    private var fullColor: Bool { renderingMode == .fullColor }
    private var detailColor: Color { fullColor ? .secondary : .primary }

    private func urgencyColor(for item: ConferenceItem) -> Color {
        guard fullColor else { return .primary }
        switch item.urgency(now: entry.date) {
        case .critical, .expired: return .red
        case .soon: return .orange
        case .upcoming: return .blue
        case .later: return .blue
        }
    }

    private func ccfBadgeColor(for item: ConferenceItem) -> Color {
        guard fullColor else { return .primary }
        switch item.ccf.ccf?.uppercased() {
        case "A": return .red
        case "B": return .blue
        case "C": return .teal
        default: return .secondary
        }
    }

    var body: some View {
        Group {
            if let first = entry.items.first {
                switch family {
                case .systemSmall:
                    small(first)
                        .widgetURL(first.preferredURL)
                case .systemMedium:
                    medium(first)
                default:
                    large(first)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    Spacer(minLength: 0)
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.title2)
                        .foregroundStyle(detailColor)
                    Text("暂无匹配截止")
                        .font(.system(size: 15, weight: .semibold))
                    Text("打开菜单栏应用更新数据或调整筛选")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(detailColor)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .containerBackground(for: .widget) {
            if fullColor, let first = entry.items.first {
                ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    LinearGradient(
                        colors: [urgencyColor(for: first).opacity(0.11), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar.badge.clock").widgetAccentable()
            Text("CCF 会议截止").fontWeight(.semibold)
            Spacer(minLength: 2)
            if family != .systemSmall {
                Text("\(entry.items.count) 项待投")
                    .foregroundStyle(detailColor)
                    .monospacedDigit()
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.primary)
    }

    private func badge(_ item: ConferenceItem) -> some View {
        let color = ccfBadgeColor(for: item)
        return Text(item.ccf.ccf.map { "CCF " + $0 } ?? "未评级")
            .font(.system(size: 9.5, weight: .bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .foregroundStyle(color)
            .background(
                fullColor ? color.opacity(0.12) : Color.clear,
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    fullColor ? color.opacity(0.28) : .primary.opacity(0.6),
                    lineWidth: 0.75
                )
            )
            .fixedSize()
    }

    private func countdown(_ item: ConferenceItem, size: CGFloat) -> some View {
        let seconds = max(0, Int((item.deadline_ts ?? entry.date.timeIntervalSince1970) - entry.date.timeIntervalSince1970))
        let value = seconds >= 86400 ? seconds / 86400 : (seconds >= 3600 ? seconds / 3600 : max(1, seconds / 60))
        let unit = seconds >= 86400 ? "天" : (seconds >= 3600 ? "小时" : "分钟")
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(value)")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .widgetAccentable()
            Text(unit + "后截止")
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(urgencyColor(for: item))
    }

    private func subtitleText(_ item: ConferenceItem) -> String {
        if let note = item.note, !note.isEmpty {
            return "\(item.displayType) · \(note)"
        }
        return item.displayType
    }

    private func dateLabel(_ item: ConferenceItem) -> some View {
        Group {
            if let dl = item.deadlineDate {
                Text(dl, format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
            }
        }
        .font(.system(size: 11, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(detailColor)
        .lineLimit(1)
        .minimumScaleFactor(0.9)
    }

    @ViewBuilder
    private func optionalLink<Content: View>(to url: URL?, @ViewBuilder content: () -> Content) -> some View {
        if let url = url {
            Link(destination: url, label: content)
        } else {
            content()
        }
    }

    private func progressBar(_ item: ConferenceItem) -> some View {
        let remaining = max(0, (item.deadline_ts ?? entry.date.timeIntervalSince1970) - entry.date.timeIntervalSince1970)
        let ratio = min(1.0, max(0.08, 1.0 - remaining / (30.0 * 86400.0)))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(fullColor ? 0.09 : 0.25))
                Capsule()
                    .fill(urgencyColor(for: item))
                    .frame(width: max(6, geo.size.width * ratio))
                    .widgetAccentable()
            }
        }
        .frame(height: 4)
    }

    // MARK: - Small

    private func small(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: "calendar.badge.clock").widgetAccentable()
                Spacer()
                badge(item)
            }
            .font(.system(size: 12, weight: .semibold))

            Text(item.conference)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(subtitleText(item))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(detailColor)
                .lineLimit(1)

            Spacer(minLength: 0)
            countdown(item, size: 34)
            progressBar(item)
            dateLabel(item)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Medium

    private func medium(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            HStack(alignment: .top, spacing: 14) {
                optionalLink(to: item.preferredURL) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(item.conference)
                                .font(.system(size: 16, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Spacer(minLength: 0)
                            badge(item)
                        }
                        Text(subtitleText(item))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(detailColor)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        countdown(item, size: 34)
                        dateLabel(item)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Rectangle()
                    .fill(.primary.opacity(fullColor ? 0.12 : 0.35))
                    .frame(width: 1)

                VStack(alignment: .leading, spacing: 10) {
                    if entry.items.count > 1 {
                        ForEach(Array(entry.items.dropFirst().prefix(2))) { next in
                            optionalLink(to: next.preferredURL) {
                                VStack(alignment: .leading, spacing: 2.5) {
                                    HStack(spacing: 4) {
                                        Text(next.conference)
                                            .font(.system(size: 12, weight: .bold))
                                            .lineLimit(1)
                                        if let ccf = next.ccf.ccf {
                                            Text(ccf)
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(ccfBadgeColor(for: next))
                                        }
                                    }
                                    Text(next.remaining(now: entry.date))
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(urgencyColor(for: next))
                                    Text(subtitleText(next))
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(detailColor)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    } else {
                        Spacer(minLength: 0)
                        Text("专注下一次投稿")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(detailColor)
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Large

    private func large(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            header

            optionalLink(to: item.preferredURL) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(item.conference)
                            .font(.system(size: 20, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Spacer(minLength: 4)
                        badge(item)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        countdown(item, size: 38)
                        Spacer()
                        Text(item.displayType)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(detailColor)
                    }
                    HStack(spacing: 8) {
                        dateLabel(item)
                        if let note = item.note, !note.isEmpty {
                            Text("· " + note)
                                .font(.system(size: 10.5))
                                .foregroundStyle(detailColor)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            ForEach(Array(entry.items.dropFirst().prefix(4))) { next in
                Rectangle()
                    .fill(.primary.opacity(fullColor ? 0.12 : 0.35))
                    .frame(height: 0.6)

                optionalLink(to: next.preferredURL) {
                    HStack(alignment: .center, spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(urgencyColor(for: next))
                            .frame(width: 2.5, height: 26)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text(next.conference)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .lineLimit(1)
                                if let ccf = next.ccf.ccf {
                                    Text("CCF \(ccf)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(ccfBadgeColor(for: next))
                                }
                            }
                            Text(subtitleText(next))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(detailColor)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(next.remaining(now: entry.date))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(urgencyColor(for: next))
                            dateLabel(next)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Spacer(minLength: 0)
            Text("点击任意会议可直达官网 · 时间按本地时区显示")
                .font(.system(size: 10, weight: .medium))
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

@main
struct CCFDDLWidgetBundle: WidgetBundle {
    var body: some Widget {
        CCFDDLWidget()
    }
}
