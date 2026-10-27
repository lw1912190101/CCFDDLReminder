import WidgetKit
import SwiftUI

// MARK: - Timeline Provider

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> CCFEntry {
        CCFEntry(date: Date(), items: Self.sampleItems)
    }

    func getSnapshot(in context: Context, completion: @escaping (CCFEntry) -> Void) {
        completion(CCFEntry(date: Date(), items: context.isPreview ? Self.sampleItems : SharedDataStore.shared.upcoming()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CCFEntry>) -> Void) {
        let items = SharedDataStore.shared.upcoming()
        let now = Date()
        let entries = (0..<12).map { step in
            let date = now.addingTimeInterval(Double(step) * 300)
            return CCFEntry(date: date, items: items.filter { ($0.deadline_ts ?? 0) > date.timeIntervalSince1970 })
        }
        // 每小时刷新一次（会议数据每天更新，但倒计时需动态）
        let nextRefresh = Calendar.current.date(byAdding: .hour, value: 1, to: Date())!
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }

    static let sampleItems: [ConferenceItem] = [
        ConferenceItem(
            title: "SIGKDD 2027 Paper Submission",
            conference: "SIGKDD 2027",
            type: "Paper Submission",
            link: "https://kdd2027.kdd.org",
            guid: "sample-1",
            deadline: "2026-10-13T23:59:59-12:00",
            deadline_ts: Date().timeIntervalSince1970 + 3 * 86400,
            full_name: "ACM Knowledge Discovery and Data Mining",
            date: "August 1-5, 2027",
            location: "San Jose, USA",
            website: nil,
            dblp: nil,
            category: .init(abbr: "DB", name: "数据库/数据挖掘"),
            ccf: .init(ccf: "A", core: "A*", thcpl: "A")
        ),
    ]
}

struct CCFEntry: TimelineEntry {
    let date: Date
    let items: [ConferenceItem]
}

// MARK: - Appearance-aware layout

struct CCFWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    var entry: CCFEntry
    private var fullColor: Bool { renderingMode == .fullColor }
    private var detailColor: Color { fullColor ? .secondary : .primary }
    private var emphasis: Color { fullColor ? .blue : .primary }

    var body: some View {
        Group {
            if let first = entry.items.first {
                switch family {
                case .systemSmall: small(first)
                case .systemMedium: medium(first)
                default: large(first)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    Spacer(minLength: 0)
                    Image(systemName: "calendar.badge.checkmark").font(.title2)
                    Text("暂无匹配截止").font(.system(size: 15, weight: .semibold))
                    Text("打开应用更新数据或调整筛选").font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .containerBackground(for: .widget) {
            // The system replaces this background for clear/tinted appearance.
            Color(nsColor: .windowBackgroundColor)
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar.badge.clock").widgetAccentable()
            Text("会议截止").fontWeight(.semibold)
            Spacer(minLength: 2)
            if family != .systemSmall {
                Text("\(entry.items.count) 项待投").foregroundStyle(detailColor)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.primary)
    }

    private func badge(_ item: ConferenceItem) -> some View {
        Text(item.ccf.ccf.map { "CCF " + $0 } ?? "未评级")
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .foregroundStyle(.primary)
            .overlay(Capsule().strokeBorder(.primary.opacity(fullColor ? 0.2 : 0.65), lineWidth: 0.8))
            .fixedSize()
    }

    private func countdown(_ item: ConferenceItem, size: CGFloat) -> some View {
        let seconds = max(0, Int((item.deadline_ts ?? entry.date.timeIntervalSince1970) - entry.date.timeIntervalSince1970))
        let value = seconds >= 86400 ? seconds / 86400 : (seconds >= 3600 ? seconds / 3600 : max(1, seconds / 60))
        let unit = seconds >= 86400 ? "天" : (seconds >= 3600 ? "小时" : "分钟")
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(value)")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit().widgetAccentable()
            Text(unit + "后截止").font(.system(size: 12, weight: .semibold))
        }.foregroundStyle(emphasis)
    }

    private func dateLabel(_ item: ConferenceItem) -> some View {
        Group {
            if let ts = item.deadline_ts {
                Text(Date(timeIntervalSince1970: ts), format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
            }
        }
        .font(.system(size: 11, weight: .medium)).monospacedDigit()
        .foregroundStyle(detailColor).lineLimit(1).minimumScaleFactor(0.9)
    }

    private func small(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Image(systemName: "calendar.badge.clock").widgetAccentable(); Spacer(); badge(item) }
                .font(.system(size: 12, weight: .semibold))
            Text(item.conference).font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
            Text(item.widgetType).font(.system(size: 11, weight: .medium)).foregroundStyle(detailColor).lineLimit(1)
            Spacer(minLength: 0)
            countdown(item, size: 36)
            dateLabel(item)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func medium(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(item.conference).font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 0)
                    }
                    Text(item.widgetType).font(.system(size: 11, weight: .medium)).foregroundStyle(detailColor)
                    Spacer(minLength: 0)
                    countdown(item, size: 34)
                    dateLabel(item)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(.primary.opacity(fullColor ? 0.12 : 0.35)).frame(width: 1)
                VStack(alignment: .leading, spacing: 12) {
                    if entry.items.count > 1 {
                        ForEach(Array(entry.items.dropFirst().prefix(2))) { next in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(next.conference).font(.system(size: 12, weight: .bold)).lineLimit(1)
                                Text(next.remaining(now: entry.date)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                                Text(next.widgetType).font(.system(size: 10, weight: .medium)).foregroundStyle(detailColor).lineLimit(1)
                            }
                        }
                    } else {
                        badge(item)
                        Text("专注下一次投稿").font(.system(size: 12, weight: .medium)).foregroundStyle(detailColor)
                    }
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func large(_ item: ConferenceItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(item.conference).font(.system(size: 20, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 2)
                    badge(item)
                }
                HStack(alignment: .firstTextBaseline) {
                    countdown(item, size: 40)
                    Spacer()
                    Text(item.widgetType).font(.system(size: 12, weight: .medium)).foregroundStyle(detailColor)
                }
                dateLabel(item)
            }
            ForEach(Array(entry.items.dropFirst().prefix(4))) { next in
                Rectangle().fill(.primary.opacity(fullColor ? 0.12 : 0.35)).frame(height: 0.6)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(next.conference).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(next.widgetType).font(.system(size: 11, weight: .medium)).foregroundStyle(detailColor)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(next.remaining(now: entry.date)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        dateLabel(next)
                    }
                }
            }
            Spacer(minLength: 0)
            Text("截止时间按本地时区显示").font(.system(size: 10, weight: .medium)).foregroundStyle(detailColor)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension ConferenceItem {
    var widgetType: String {
        ["Paper Submission": "论文投稿", "Abstract Deadline": "摘要提交", "Rebuttal": "作者答辩",
         "Notification": "录用通知", "Conference Opening": "会议开幕", "Camera Ready": "终稿提交",
         "Workshop": "研讨会", "Deadline": "投稿截止", "Other": "其他"][type] ?? type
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
        .description("在桌面查看即将截止的 CCF 会议投稿日期")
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
