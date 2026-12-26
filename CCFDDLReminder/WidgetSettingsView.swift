import SwiftUI

struct WidgetSettingsView: View {
    @ObservedObject var store: DataStore
    @Environment(\.landscapeStyle) private var style

    var body: some View {
        let items = previewItems()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 22) {
                    preview(items)
                    VStack(alignment: .leading, spacing: 8) {
                        Label("布局预览", systemImage: "rectangle.3.group").font(.headline).foregroundStyle(Color.pine)
                        Text("支持小、中、大三种尺寸。桌面实际背景会跟随系统的小组件显示模式。")
                        if items.isEmpty {
                            Text("当前没有匹配日程，图中为示例。")
                        }
                    }
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.pine.opacity(0.055), in: RoundedRectangle(cornerRadius: 17))
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Label("显示布局", systemImage: "rectangle.grid.1x2")
                            .foregroundStyle(SettingsPalette.ink)
                        Spacer()
                        SettingsTabs(choices: ["standard", "compact", "issues"], selected: $store.preferences.widget_layout) {
                            $0 == "standard" ? "标准" : $0 == "compact" ? "紧凑" : "仅特刊"
                        }.frame(width: 262).accessibilityLabel("显示布局")
                    }
                    Divider()
                    setting("字号", value: $store.preferences.widget_scale, limits: 85...125, symbol: "textformat.size")
                    setting("背景不透明度", value: $store.preferences.widget_opacity, limits: 30...100, symbol: "circle.lefthalf.filled")
                    Divider()
                    HStack {
                        Label("优先显示已收藏日程", systemImage: "star")
                        Spacer()
                        Toggle("优先显示已收藏日程", isOn: $store.preferences.widget_starred_only)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    Text("没有可显示的收藏时，显示匹配筛选条件的日程。也可单独添加“CCF 期刊特刊”小组件。")
                        .font(.callout).foregroundStyle(SettingsPalette.secondary)
                }
                .padding(16).settingsSurface(14).foregroundStyle(SettingsPalette.ink)
                if !store.widgetSyncMessage.isEmpty {
                    Label(store.widgetSyncMessage, systemImage: "exclamationmark.triangle").foregroundStyle(Color.ember)
                }
                Button("恢复小组件默认设置") {
                    store.preferences.widget_scale = 100
                    store.preferences.widget_opacity = 100
                    store.preferences.widget_layout = "standard"
                    store.preferences.widget_starred_only = false
                }.controlSize(.small)
            }.padding(.horizontal, 24).padding(.bottom, 20)
        }
    }

    private func previewItems() -> [ConferenceItem] {
        let issue = style.layout == "issues"
        let selected = store.starredItems().filter { !issue || $0.journal_id != nil }
        if store.preferences.widget_starred_only && !selected.isEmpty { return selected }
        return store.filteredItems().filter { !issue || $0.journal_id != nil }
    }

    private func setting(_ title: String, value: Binding<Int>, limits: ClosedRange<Int>, symbol: String) -> some View {
        HStack(spacing: 10) {
            Label(title, systemImage: symbol)
            Spacer()
            Slider(value: Binding(
                get: { Double(value.wrappedValue) },
                set: { value.wrappedValue = Int($0.rounded()) }
            ), in: Double(limits.lowerBound)...Double(limits.upperBound), step: 5)
                .frame(width: 156).controlSize(.small).accessibilityLabel(title)
            Stepper(value: value, in: limits, step: 5) {
                Text("\(value.wrappedValue)%").monospacedDigit().frame(width: 48, alignment: .trailing)
            }
            Button("重置") { value.wrappedValue = 100 }.controlSize(.small).disabled(value.wrappedValue == 100)
        }
    }

    private func preview(_ items: [ConferenceItem]) -> some View {
        let issue = style.layout == "issues"
        let display = Array(items.prefix(style.scale > 1.1 ? 2 : 3))
        let name = display.first?.displayConference ?? (issue ? "期刊特刊 · 征稿示例" : "ICML")
        let tint: Color = style.minimal ? .pine : .moon
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                HStack(spacing: 6) {
                    if issue { Image(systemName: "books.vertical") }
                    else { SummitMark(tint: style.minimal ? .pine : .white, width: 20) }
                    Text(issue ? "期刊特刊" : "CCF DDL")
                }.font(.system(size: 14 * style.scale, weight: .bold, design: .serif))
                Spacer()
                Text("\(max(1, items.count)) 项").font(.system(size: 11 * style.scale))
            }
            if style.layout == "standard" {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(name).font(.system(size: 16 * style.scale, weight: .bold, design: .serif))
                            .lineLimit(style.scale > 1.1 ? 1 : 2).minimumScaleFactor(0.78)
                        Text(display.first?.displayType ?? "论文投稿").font(.system(size: 11 * style.scale))
                        Spacer(minLength: 0)
                        Text(display.first?.remaining(now: store.now) ?? "7 天")
                            .font(.system(size: 21 * style.scale, weight: .semibold, design: .serif))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(tint)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if display.count > 1 {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(Array(display.dropFirst())) { event in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(event.displayConference).fontWeight(.semibold).lineLimit(1)
                                    Text(event.remaining(now: store.now)).foregroundStyle(tint).lineLimit(1)
                                }.font(.system(size: 11 * style.scale))
                            }
                        }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.black.opacity(style.minimal ? 0.04 : 0.24), in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            } else {
                ForEach(0..<max(1, display.count), id: \.self) { index in
                    let item = display.isEmpty ? nil : display[index]
                    HStack(spacing: 9) {
                        Capsule().fill(tint).frame(width: 3, height: 23)
                        Text(item?.displayConference ?? name).lineLimit(1)
                        Spacer()
                        Text(item?.remaining(now: store.now) ?? "7 天").foregroundStyle(tint).fixedSize()
                    }.font(.system(size: 12 * style.scale, weight: .semibold))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(width: 344, height: 164)
        .foregroundStyle(style.minimal ? Color.primary : .white)
        .shadow(color: .black.opacity(style.minimal ? 0 : 0.38), radius: 2)
        .background {
            if style.minimal { Color.paper.opacity(style.opacity) }
            else {
                ConferenceLandscape(conference: display.first?.conference ?? name)
                    .opacity(style.opacity).background(.black.opacity(0.45 * (1 - style.opacity)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}
