import SwiftUI

/// A local civil day can have 23 or 25 hours. All grid and month boundaries use Calendar.
struct DeadlineCalendarView: View {
    @ObservedObject var store: DataStore
    @State private var anchor: Date
    @State private var selectedDay: Date?
    @State private var yearly = false
    @State private var scope: Kind?
    @State private var onlyStars = false
    @State private var editing: ConferenceItem?
    @State private var hoveredDay: Date?
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }
    private var month: Int { calendar.component(.month, from: anchor) }
    private var year: Int { calendar.component(.year, from: anchor) }

    init(store: DataStore) {
        self.store = store
        // Open the first month with an upcoming deadline. “今天” always goes back to the current month.
        _anchor = State(initialValue: store.filteredItems().first?.deadlineDate ?? store.now)
    }

    enum Kind: String, CaseIterable {
        case conference = "会议", issue = "特刊", personal = "个人"
        init(_ item: ConferenceItem) {
            if item.journal_id != nil { self = .issue }
            else { self = item.isCustom ? .personal : .conference }
        }

        var tint: Color {
            switch self {
            case .conference: return .pine
            case .issue: return SettingsPalette.bronze
            case .personal: return SettingsPalette.indigo
            }
        }
    }

    var body: some View {
        let interval = calendar.dateInterval(of: .year, for: anchor)!
        let entries = (onlyStars ? store.starredItems(at: interval.start.addingTimeInterval(-1))
                       : store.filteredItems(at: interval.start.addingTimeInterval(-1)))
            .filter { ($0.deadlineDate ?? .distantFuture) < interval.end && (scope == nil || scope == Kind($0)) }
        let months = Dictionary(grouping: entries) { calendar.component(.month, from: $0.deadlineDate!) }
        VStack(alignment: .leading, spacing: 12) {
            toolbar(yearly ? entries : months[month] ?? [])
            filters
            if yearly {
                annualTimeline(months)
            } else {
                monthPage(months[month] ?? [])
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 12)
        .sheet(item: $editing) { item in
            LocalDeadlineEditor(store: store, item: item) { editing = nil }
                .padding(24).frame(width: 445).background(Color.paper)
        }
        .onChange(of: yearly) { _, _ in selectedDay = nil }
    }

    private func shift(_ step: Int) {
        if let date = calendar.date(byAdding: yearly ? .year : .month, value: step, to: anchor) {
            anchor = date
            selectedDay = nil
        }
    }

    private func toolbar(_ events: [ConferenceItem]) -> some View {
        HStack(spacing: 9) {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 26, height: 27).settingsSurface(8)
            }.buttonStyle(.plain).foregroundStyle(Color.pine)
                .disabled(year <= 1970 && (yearly || month == 1)).accessibilityLabel(yearly ? "上一年" : "上一个月")
            Text(yearly ? "\(String(year)) 年" : "\(String(year)) 年 \(month) 月")
                .font(.system(size: 18, weight: .semibold, design: .serif)).monospacedDigit().foregroundStyle(SettingsPalette.ink)
                .frame(width: 116)
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").frame(width: 26, height: 27).settingsSurface(8)
            }.buttonStyle(.plain).foregroundStyle(Color.pine)
                .disabled(year >= 9999 && (yearly || month == 12)).accessibilityLabel(yearly ? "下一年" : "下一个月")
            Button { anchor = store.now; yearly = false; selectedDay = nil } label: {
                Text("今天").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.pine)
                    .padding(.horizontal, 10).frame(height: 27)
                    .background(Color.pine.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain)
            Spacer(minLength: 0)
            SettingsTabs(choices: [false, true], selected: $yearly) { $0 ? "年度时间轴" : "月历" }
                .frame(width: 166).accessibilityLabel("查看范围")
            Menu {
                Button(yearly ? "导出当前年度…" : "导出当前月份…") {
                    store.exportCalendar(events)
                }.disabled(events.isEmpty)
                Button("导出所有待截止日程…") { store.exportCalendar(starredOnly: false) }
                Button("导出已收藏日程…") { store.exportCalendar(starredOnly: true) }
                Divider()
                if store.calendarURL.isEmpty {
                    Button("启用本机日历订阅") { store.setCalendarSharing(true) }
                } else {
                    Button("在系统日历订阅") { store.subscribeCalendar() }.disabled(!store.canUseCalendarLink)
                    Button("复制订阅地址") { store.copyCalendarURL() }.disabled(!store.canUseCalendarLink)
                }
            } label: {
                Label("日历", systemImage: "square.and.arrow.up")
            }.menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 10).frame(height: 28)
                .settingsSurface(8)
        }
        .controlSize(.small)
    }

    private var filters: some View {
        HStack(spacing: 7) {
            filterButton(nil)
            ForEach(Kind.allCases, id: \.self) { kind in filterButton(kind) }
            Spacer()
            Button { onlyStars.toggle() } label: {
                Label("仅收藏", systemImage: onlyStars ? "star.fill" : "star")
                    .foregroundStyle(onlyStars ? Color.ember : .secondary)
            }.accessibilityAddTraits(onlyStars ? .isSelected : [])
        }
        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
    }

    private func filterButton(_ kind: Kind?) -> some View {
        let tint = kind?.tint ?? Color.pine
        return Button { scope = kind } label: {
            HStack(spacing: 5) {
                if kind != nil { Circle().fill(tint).frame(width: 7, height: 7) }
                Text(kind?.rawValue ?? "全部")
            }
            .foregroundStyle(scope == kind ? tint : SettingsPalette.secondary)
            .padding(.horizontal, 10).frame(height: 24)
            .background(scope == kind ? tint.opacity(0.1) : .clear, in: Capsule()).contentShape(Rectangle())
        }.accessibilityAddTraits(scope == kind ? .isSelected : [])
    }

    private func monthPage(_ events: [ConferenceItem]) -> some View {
        let byDay = Dictionary(grouping: events) { calendar.startOfDay(for: $0.deadlineDate!) }
        let start = calendar.dateInterval(of: .month, for: anchor)!.start
        let offset = (calendar.component(.weekday, from: start) + 5) % 7
        let days = calendar.range(of: .day, in: .month, for: start)!.count
        let selected = selectedDay.map { byDay[$0] ?? [] } ?? events
        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 4) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) {
                    Text("周" + $0).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(["六","日"].contains($0) ? SettingsPalette.bronze : SettingsPalette.secondary)
                        .padding(.bottom, 3)
                }
                ForEach(0..<(days + offset), id: \.self) { index in
                    if index < offset { Color.clear }
                    else if let date = calendar.date(byAdding: .day, value: index - offset, to: start) {
                        // 首日若在夏令时切换时从 01:00 开始，后续日期仍须与当天起点对齐。
                        let day = calendar.startOfDay(for: date)
                        dayButton(day, events: byDay[day] ?? [])
                    }
                }
            }
            .padding(10).settingsSurface(14)
            HStack(spacing: 9) {
                Text(selectedDay.map { "\(month) 月 \(calendar.component(.day, from: $0)) 日" } ?? "本月日程")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(SettingsPalette.ink)
                Text("\(selected.count) 项").settingsChip(.pine)
                Spacer()
                if selectedDay != nil { Button("查看整月") { selectedDay = nil }.buttonStyle(.link) }
                Text("本地时间").foregroundStyle(SettingsPalette.secondary).font(.caption)
            }.font(.callout)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(selected) { item in eventRow(item) }
                }
                .padding(.horizontal, 12).padding(.vertical, 2)
            }.id(selectedDay ?? anchor)
            .overlay { if selected.isEmpty { noEntries } }
            .clipShape(RoundedRectangle(cornerRadius: 13)).settingsSurface(13)
        }
    }

    private func dayButton(_ date: Date, events: [ConferenceItem]) -> some View {
        let active = selectedDay == date
        let today = calendar.isDate(date, inSameDayAs: store.now)
        let kinds = Kind.allCases.filter { kind in events.contains { Kind($0) == kind } }
        let tint = kinds.count == 1 ? kinds[0].tint : Color.pine
        return Button { selectedDay = active ? nil : date } label: {
            ZStack {
                Text(String(calendar.component(.day, from: date)))
                    .font(.system(size: 14, weight: today || active || !events.isEmpty ? .semibold : .medium,
                                  design: .rounded))
                    .foregroundStyle(active ? Color.accentInk : today ? Color.pine : SettingsPalette.ink)
                    .offset(y: kinds.isEmpty ? 0 : -3)
                HStack(spacing: 3) {
                    ForEach(kinds, id: \.self) { kind in
                        Capsule().fill(active ? Color.accentInk : kind.tint).frame(width: 9, height: 3)
                    }
                }.frame(height: 3).offset(y: 9)
            }
            .frame(maxWidth: .infinity).frame(height: 35)
            .background {
                RoundedRectangle(cornerRadius: 8).fill(active ? Color.pine :
                    tint.opacity(hoveredDay == date ? 0.15 : events.isEmpty ? 0.025 : 0.095))
            }
            .overlay(alignment: .topTrailing) {
                if events.count > 1 {
                    Text(String(events.count)).font(.system(size: 9.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(active ? Color.accentInk : tint).padding(.horizontal, 6).padding(.top, 4)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                today ? Color.pine : tint.opacity(hoveredDay == date ? 0.25 : 0), lineWidth: today ? 1.4 : 0.7))
            .contentShape(Rectangle())
        }
        .onHover { over in hoveredDay = over ? date : nil }
        .buttonStyle(.plain)
        .help(events.isEmpty ? "暂无日程" : events.prefix(8).map(\.displayConference).joined(separator: "、"))
        .accessibilityLabel("\(month) 月 \(calendar.component(.day, from: date)) 日，\(events.count) 项")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func annualTimeline(_ months: [Int: [ConferenceItem]]) -> some View {
        let peak = max(months.values.map(\.count).max() ?? 1, 1)
        return ScrollViewReader { proxy in
            VStack(spacing: 12) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(1...12, id: \.self) { index in
                        let entries = months[index] ?? []
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(index, anchor: .top) }
                        } label: {
                            VStack(spacing: 4) {
                                Text("\(entries.count)").monospacedDigit().foregroundStyle(Color.pine)
                                VStack(spacing: 0) {
                                    ForEach(Kind.allCases, id: \.self) { kind in
                                        let count = entries.filter { Kind($0) == kind }.count
                                        Rectangle().fill(kind.tint).frame(height: 49 * CGFloat(count) / CGFloat(peak))
                                    }
                                }
                                .frame(maxWidth: .infinity).frame(height: 49, alignment: .bottom)
                                .background(Color.primary.opacity(0.045)).clipShape(RoundedRectangle(cornerRadius: 4))
                                Text("\(index)月").foregroundStyle(.secondary)
                            }
                            .font(.system(size: 11, weight: .medium)).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(entries.isEmpty)
                    }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                        ForEach(months.keys.sorted(), id: \.self) { index in
                            Section {
                                ForEach(months[index] ?? []) { item in eventRow(item) }
                            } header: {
                                Button {
                                    anchor = calendar.date(from: DateComponents(year: year, month: index, day: 1)) ?? anchor
                                    yearly = false
                                } label: {
                                    HStack {
                                        Text("\(index) 月").font(.headline)
                                        Text("\(months[index]?.count ?? 0) 项").font(.caption).foregroundStyle(.secondary)
                                        Spacer()
                                        Label("查看月历", systemImage: "calendar").font(.caption)
                                    }.foregroundStyle(Color.pine).padding(.vertical, 9).background(SettingsPalette.surface)
                                }.buttonStyle(.plain).id(index)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }.overlay { if months.isEmpty { noEntries } }
                .clipShape(RoundedRectangle(cornerRadius: 14)).settingsSurface(14)
            }
        }
    }

    private var noEntries: some View {
        Label("这段时间没有匹配的日程", systemImage: "calendar.badge.checkmark")
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func eventRow(_ item: ConferenceItem) -> some View {
        if let date = item.deadlineDate {
            let kind = Kind(item)
            HStack(spacing: 11) {
                VStack(spacing: 2) {
                    Text(date, format: .dateTime.month(.twoDigits).day(.twoDigits))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    if item.isIssue {
                        Text("截稿日").font(.system(size: 10))
                    } else {
                        Text(date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                            .font(.system(size: 10.5, weight: .medium))
                    }
                }.foregroundStyle(kind.tint).monospacedDigit().frame(width: 58, height: 39)
                    .background(kind.tint.opacity(0.085), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayConference).fontWeight(.semibold).lineLimit(item.isIssue ? 2 : 1)
                        .foregroundStyle(SettingsPalette.ink).truncationMode(.middle)
                    Text([item.displayType, item.note].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11)).lineLimit(1).foregroundStyle(SettingsPalette.secondary)
                }.help(item.displayConference)
                Spacer(minLength: 4)
                if date <= store.now {
                    Text("已截止").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(item.remaining(now: store.now)).font(.callout).monospacedDigit().foregroundStyle(kind.tint)
                }
                if let url = item.preferredURL {
                    Link(destination: url) { Image(systemName: "arrow.up.right.square") }.help("打开来源")
                }
                if !item.isIssue {
                    Button { editing = item } label: { Image(systemName: "pencil") }.help("编辑日程")
                }
                Button { store.toggleStar(item) } label: {
                    Image(systemName: store.isStarred(item) ? "star.fill" : "star")
                        .foregroundStyle(store.isStarred(item) ? Color.orange : .secondary)
                }.help(store.isStarred(item) ? "取消收藏" : "收藏日程")
                Button { store.exportToCalendar(item) } label: { Image(systemName: "calendar.badge.plus") }.help("加入系统日历")
            }
            .buttonStyle(.plain).padding(.vertical, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(SettingsPalette.line).frame(height: 0.6).padding(.leading, 69) }
            .opacity(date > store.now ? 1 : 0.70)
        }
    }
}
