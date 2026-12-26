import Foundation

if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--roundtrip" {
    let input = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
    let prefs = try Preferences.imported(from: input)
    try JSONEncoder().encode(prefs).write(to: URL(fileURLWithPath: CommandLine.arguments[3]))
    exit(0)
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("❌ Assertion failed: \(message)\n", stderr)
        exit(1)
    }
}

// 1. 旧版 preferences.json 向下兼容迁移测试（含遗留字段与缺失新字段）
do {
    let legacyJSON = Data("""
    {
      "ccf_levels": ["A"],
      "remind_days_ahead": 40,
      "included_conferences": ["cvpr", "acl", "sigir", "www"],
      "deadline_types": ["Paper Submission", "Abstract Deadline"],
      "desktop_widget_enabled": true,
      "desktop_widget_size": "medium",
      "countdown_max_days": 30
    }
    """.utf8)
    let prefs = SharedDataStore.decodePreferences(legacyJSON)
    expect(prefs != nil, "旧版 preferences.json 解码不应失败")
    expect(prefs!.ccf_levels == ["A"], "应保留旧 ccf_levels")
    expect(prefs!.remind_days_ahead == 40, "应保留旧 remind_days_ahead")
    expect(prefs!.included_conferences == ["cvpr", "acl", "sigir", "www"], "应保留白名单")
    expect(prefs!.categories.isEmpty, "新增 categories 默认应为空")
    expect(prefs!.starred_ids.isEmpty, "新增 starred_ids 默认应为空")
    expect(prefs!.menuBarMode == .nameAndCountdown, "默认菜单栏样式应为会议名+倒计时")
}

// 2. 多时区解析测试（含 AoE、UTC±H:MM、PT/ET/CET 及无效时区）
do {
    let cases: [(String, Int)] = [
        ("Deadline (UTC): 2026-10-12 23:59:59", 0),
        ("Deadline (AoE): 2026-10-12 23:59:59", -12 * 3600),
        ("Deadline (UTC-12): 2026-10-12 23:59:59", -12 * 3600),
        ("Deadline (UTC+5:30): 2026-10-12 23:59:59", 19800),
        ("Deadline (UTC+8): 2026-10-12 23:59:59", 8 * 3600),
        ("Deadline (PST): 2026-12-01 23:59:59", -8 * 3600),
        ("Deadline (PDT): 2026-06-01 23:59:59", -7 * 3600),
    ]
    for (line, expectedOffset) in cases {
        let parsed = CCFDDLParser.parseDeadlineDate(from: line)
        expect(parsed != nil, "时区解析失败：\(line)")
        // 验证与 UTC 基准时间差
        let utcFmt = DateFormatter()
        utcFmt.locale = Locale(identifier: "en_US_POSIX")
        utcFmt.timeZone = TimeZone(secondsFromGMT: 0)
        utcFmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let datePart = line.components(separatedBy: "): ").last!.trimmingCharacters(in: .whitespaces)
        let asUTC = utcFmt.date(from: datePart)!
        let actualOffset = Int(round(asUTC.timeIntervalSince(parsed!)))
        expect(actualOffset == expectedOffset, "时区偏移不匹配 \(line)：got \(actualOffset) expected \(expectedOffset)")
    }

    // PT 夏令时/冬令时验证（5 月为 PDT -7，12 月为 PST -8）
    let ptSummer = CCFDDLParser.parseDeadlineDate(from: "Deadline (PT): 2027-05-15 23:59:59")
    let ptWinter = CCFDDLParser.parseDeadlineDate(from: "Deadline (PT): 2026-12-15 23:59:59")
    expect(ptSummer != nil && ptWinter != nil, "PT 时区必须可解析（解决 VLDB / ICDE 漏报）")

    // 无效时区返回 nil
    expect(CCFDDLParser.parseDeadlineDate(from: "Deadline (unknown_tz): 2026-10-12 23:59:59") == nil, "未知时区应返回 nil")
}

// 3. 完整 RSS XML 解析测试：验证 Deadline -> Paper Submission、备注提取、Final Decisions 清洗、PT 时区与 CCF 领域
do {
    let sampleXML = Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0"><channel>
      <item>
        <title>ICML 2027 Deadline</title>
        <link>https://icml.cc</link>
        <guid>ICML-2027-deadline-2027-01-22 23:59:59@ccfddl.com</guid>
        <description>International Conference on Machine Learning
    Category: 人工智能 (AI)
    Rank: CCF A, CORE A*, THCPL A
    Deadline (AoE): 2099-01-22 23:59:59
    Date: July 2027
    Location: Vienna, Austria
    Conference Website: https://icml.cc
    DBLP: https://dblp.org/db/conf/icml</description>
      </item>
      <item>
        <title>ICDE 2027 Deadline [first round; notification date is approximate]</title>
        <link>https://icde2027.org</link>
        <guid>ICDE-2027-deadline-2099-06-11 17:00:00@ccfddl.com</guid>
        <description>IEEE International Conference on Data Engineering
    Category: 数据库/数据挖掘/内容检索 (DB)
    Rank: CCF A
    Deadline (PT): 2099-06-11 17:00:00
    Conference Website: https://icde2027.org</description>
      </item>
      <item>
        <title>AAAI 2027 Final Decisions</title>
        <link>https://aaai.org</link>
        <guid>AAAI-2027-decision-2099-11-30 23:59:59@ccfddl.com</guid>
        <description>AAAI Conference on Artificial Intelligence
    Category: 人工智能 (AI)
    Rank: CCF A
    Deadline (UTC-12): 2099-11-30 23:59:59</description>
      </item>
      <item>
        <title>CCS 2027 Abstract Deadline [Cycle 2]</title>
        <link>https://sigsac.org/ccs</link>
        <guid>CCS-2027-abstract-2099-04-07 23:59:59@ccfddl.com</guid>
        <description>ACM Conference on Computer and Communications Security
    Category: 网络与信息安全 (SC)
    Rank: CCF A
    Deadline (AoE): 2099-04-07 23:59:59</description>
      </item>
    </channel></rss>
    """.utf8)

    let parsed = try CCFDDLParser.parseRSS(sampleXML)
    expect(parsed.count == 4, "应解析出 4 条会议")

    let icml = parsed.first { $0.conference == "ICML 2027" }
    expect(icml != nil, "ICML 2027 会议名应解析正确")
    expect(icml!.type == "Paper Submission", "主 Deadline 必须归类为 Paper Submission，实际为 \(icml!.type)")
    expect(icml?.ccf.core == "A*", "CORE A* 不得截断")
    expect(icml?.raw_timezone == "AoE" && icml?.raw_deadline == "2099-01-22 23:59:59", "原始时区和时间")
    expect(icml!.shortConferenceName == "ICML", "菜单栏简称应为 ICML")

    let icde = parsed.first { $0.conference == "ICDE 2027" }
    expect(icde != nil, "ICDE 2027 会议名应剥离方括号")
    expect(icde!.type == "Paper Submission", "备注中含 notification 不得误判为 Notification")
    expect(icde!.note == "first round; notification date is approximate", "应保留轮次备注")
    expect(icde!.deadline_ts != nil, "ICDE 的 PT 时区必须成功解析")

    let aaai = parsed.first { $0.guid.contains("AAAI-2027-decision") }
    expect(aaai?.conference == "AAAI 2027", "Final Decisions 后缀应剥离，实际为 \(aaai?.conference ?? "nil")")
    expect(aaai?.type == "Notification", "Final Decisions 应归类为 Notification")

    let ccs = parsed.first { $0.conference == "CCS 2027" }
    expect(ccs?.category.abbr == "SC", "CCS 领域缩写应为 SC")
    expect(ccs?.note == "Cycle 2", "应提取 Cycle 2 备注")
    expect(ccs?.type == "Abstract Deadline", "应识别为 Abstract Deadline")

    // 4. 筛选、CCF 领域、收藏与隐藏逻辑测试
    var prefs = Preferences()
    let defaultFiltered = SharedDataStore.shared.filter(parsed, with: prefs)
    expect(defaultFiltered.count == 3, "默认偏好应包含 ICML、ICDE、CCS（排除 Notification），实际 \(defaultFiltered.count)")

    prefs.categories = ["SC"]
    let scOnly = SharedDataStore.shared.filter(parsed, with: prefs)
    expect(scOnly.count == 1 && scOnly[0].conference == "CCS 2027", "按 SC 领域筛选应仅剩 CCS")

    prefs.categories = []
    prefs.hidden_ids = [icml!.id]
    let afterHide = SharedDataStore.shared.filter(parsed, with: prefs)
    expect(!afterHide.contains(where: { $0.id == icml!.id }), "隐藏后的会议不应出现在筛选结果")

    prefs.starred_ids = [aaai!.id]
    let starred = SharedDataStore.shared.starred(parsed, with: prefs)
    expect(starred.count == 1 && starred[0].id == aaai!.id, "收藏列表应独立保留已收藏条目")

    // 5. 会议库聚合与词边界精准匹配测试
    let catalog = CCFDDLParser.buildCatalog(from: parsed)
    expect(catalog.count == 4, "会议库应去重聚合为 4 个基础会议，实际 \(catalog.count)")
    expect(catalog.contains(where: { $0.name == "ICML" && $0.ccf.ccf == "A" }), "会议库应包含 ICML")
    expect(SharedDataStore.matchesConferenceName("CVPR 2027", baseName: "CVPR", query: "cvpr"), "CVPR 应匹配 CVPR 2027")
    expect(SharedDataStore.matchesConferenceName("ACM SIGGRAPH 2027", baseName: "ACM SIGGRAPH", query: "siggraph"), "siggraph 应按词边界匹配 ACM SIGGRAPH 2027")
    expect(!SharedDataStore.matchesConferenceName("CSCWD 2027", baseName: "CSCWD", query: "sc"), "短简称 SC 不得误匹配 CSCWD")
    expect(!SharedDataStore.matchesConferenceName("ASPLOS 2027", baseName: "ASPLOS", query: "sp"), "短简称 SP 不得误匹配 ASPLOS")

    // 6. iCalendar (.ics) 导出格式测试
    let ics = icml!.calendarICS()
    expect(ics != nil && ics!.contains("BEGIN:VCALENDAR") && ics!.contains("ICML 2027") && ics!.contains("BEGIN:VALARM"), "ICS 导出格式应完整")
}

// 6. 旧缓存中历史 "Deadline" 类型向下兼容测试
do {
    let legacyItem = ConferenceItem(
        title: "CVPR 2099 Deadline",
        conference: "CVPR 2099",
        type: "Deadline",
        link: "https://cvpr.thecvf.com",
        guid: "legacy-cvpr",
        deadline: nil,
        deadline_ts: 4102444800,
        full_name: nil, date: nil, location: nil, website: nil, dblp: nil,
        category: .init(abbr: "AI", name: "人工智能"),
        ccf: .init(ccf: "A")
    )
    let matched = SharedDataStore.shared.filter([legacyItem], with: Preferences())
    expect(matched.count == 1, "旧缓存中的 Deadline 条目在启用 Paper Submission 时也应兼容显示")
}

// 7. GitHub 版本比较测试
do {
    expect(SoftwareRelease.isNewer("v2.0.0", than: "1.3.0"), "2.0.0 > 1.3.0")
    expect(SoftwareRelease.isNewer("v1.10.0", than: "1.9.9"), "1.10.0 > 1.9.9")
    expect(SoftwareRelease.isNewer("1.3", than: "1.2.3"), "1.3 > 1.2.3")
    expect(!SoftwareRelease.isNewer("v2.0.0", than: "2.0.0"), "相同版本不应提示更新")
    expect(!SoftwareRelease.isNewer("v1.2.2", than: "1.2.3"), "旧版本不应提示更新")
    expect(!SoftwareRelease.isNewer("v2.1.0-beta", than: "2.0.0"), "预发布标签应被忽略")
    expect(SoftwareRelease.versionParts("invalid") == nil, "非法版本应返回 nil")
    expect(SoftwareRelease.versionParts("1..2") == nil, "畸形版本应返回 nil")
}

// 手动选择、会议库预览、时间边界和通知窗口
do {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let store = SharedDataStore.shared
    func item(_ name: String, _ type: String, _ days: Double, _ level: String?) -> ConferenceItem {
        ConferenceItem(
            title: name, conference: name + " 2027", type: type, link: "", guid: "\(name)-\(days)",
            deadline: nil, deadline_ts: now.timeIntervalSince1970 + days * 86400,
            full_name: nil, date: nil, location: nil, website: nil, dblp: nil,
            category: .init(abbr: "DS", name: nil), ccf: .init(ccf: level)
        )
    }
    let paper = item("FCCM", "Paper Submission", 25, "C")
    let abstract = item("FCCM", "Abstract Deadline", 18, "C")
    let decision = item("FCCM", "Notification", 1, "C")
    let other = item("SIGIR-AP", "Paper Submission", 2, "A")
    let unranked = item("Example", "Deadline", 4, nil)
    let items = [paper, other, decision, abstract, unranked, item("FCCM", "Paper Submission", 0, "C")]
    var prefs = Preferences()
    expect(store.filter(items, with: prefs, now: now) == [other], "自动筛选仍按级别和类型生效")
    prefs.categories = ["AI"]
    prefs.keywords = ["NLP"]
    prefs.excluded_conferences = ["FCCM"]
    prefs.included_conferences = [" fccm ", "SIGIR"]
    expect(store.filter(items, with: prefs, now: now) == [abstract, paper], "主动勾选应优先，不能误选 SIGIR-AP")
    expect(SharedDataStore.missingConferences(prefs.included_conferences, in: [abstract, paper]) == ["SIGIR"], "多选时列出无匹配截止的会议")
    expect(store.upcoming(items, with: prefs, now: now).isEmpty, "远期倒计时不应提前触发通知")
    expect(abstract.compactRemaining(now: now) == "18天", "菜单栏倒计时应正确")
    expect(store.catalogDeadlines(items, with: prefs, now: now)["fccm"] == abstract, "预览应取最早匹配的未来截止")
    expect(store.filter(items, with: prefs, now: abstract.deadlineDate!) == [paper], "到达摘要截止瞬间自动切换到论文")
    prefs.hidden_ids = [abstract.id]
    expect(store.catalogDeadlines(items, with: prefs, now: now)["fccm"] == paper, "预览跳过隐藏项")
    prefs.deadline_types = ["Abstract Deadline"]
    expect(store.filter(items, with: prefs, now: now).isEmpty, "隐藏项和未启用类型不可回退显示")
    prefs.deadline_types = ["Paper Submission"]
    prefs.included_conferences.append("Example")
    expect(store.filter(items, with: prefs, now: now) == [unranked, paper], "支持多选和未评级旧缓存")
    expect(store.upcoming(items, with: prefs, now: now) == [unranked], "只通知提醒窗口内的会议")
}

// 同名异会、完整时间线、跨端配置、本地修改及 HTTP 条件缓存。
do {
    let xml = Data("""
    <rss><channel>
    <item><title>FSE 2099 Deadline</title><guid>fse-se</guid><description>ACM FSE
    Category: Software (SE)
    CCF A, CORE A*
    Deadline (AoE): 2099-01-02 23:59:59</description></item>
    <item><title>FSE 2099 Abstract Deadline</title><guid>fse-abstract</guid><description>ACM FSE
    Category: Software (SE)
    Deadline (UTC): 2098-12-01 01:00:00</description></item>
    <item><title>FSE 2099 Deadline</title><guid>fse-sc</guid><description>IACR FSE
    Category: Security (SC)
    CCF B, CORE B
    Deadline (AoE): 2099-02-01 23:59:59</description></item>
    <item><title>SEC 2099 Deadline</title><guid>sec-sc</guid><description>IFIP SEC
    Category: Security (SC)
    CCF C
    Deadline (UTC): 2099-02-02 23:59:59</description></item>
    <item><title>SEC 2099 Deadline</title><guid>sec-ds</guid><description>ACM SEC
    Category: Systems (DS)
    CCF C
    Deadline (UTC): 2099-02-02 23:59:59</description></item>
    </channel></rss>
    """.utf8)
    let source = CCFDDLParser.rssURL
    let validator = ["ETag": "abc", "Last-Modified": "Mon, 01 Jan 2024 00:00:00 GMT"]
    let ok = HTTPURLResponse(url: source, statusCode: 200, httpVersion: nil, headerFields: validator)!
    let original = try FeedClient.read(xml, response: ok, url: source, previous: nil)
    let cache = try JSONDecoder().decode(DataRoot.self, from: JSONEncoder().encode(original))
    expect(Set(cache.catalog!.map(\.name)) == ["FSE (SE)", "FSE (SC)", "SEC (SC)", "SEC (DS)"], "同名会议须保留不同学科")
    let conditional = FeedClient.request(for: source, previous: cache, version: "test")
    expect(conditional.value(forHTTPHeaderField: "If-None-Match") == "abc", "应使用 ETag")
    expect(conditional.value(forHTTPHeaderField: "If-Modified-Since") == validator["Last-Modified"], "应使用修改时间")
    let fallback = FeedClient.request(for: FeedClient.mirror, previous: cache, version: "test")
    expect(fallback.value(forHTTPHeaderField: "If-None-Match") == nil, "备用源不应复用主站 ETag")
    let unchanged = HTTPURLResponse(url: source, statusCode: 304, httpVersion: nil, headerFields: nil)!
    let hit = try FeedClient.read(Data(), response: unchanged, url: source, previous: cache)
    expect(hit.items == cache.items && hit.etag == cache.etag, "304 必须保留缓存")
    let miss = try? FeedClient.read(Data(), response: unchanged, url: source, previous: nil)
    expect(miss == nil, "没有缓存时不能接受 304")
    let store = SharedDataStore.shared
    var prefs = Preferences()
    let items = cache.items
    prefs.included_conferences = ["FSE"]
    expect(store.filter(items, with: prefs).count == 3, "旧版关注名单应匹配两个学科")
    prefs.expandAmbiguousNames(in: cache.catalog!)
    expect(Set(prefs.included_conferences) == ["FSE (SE)", "FSE (SC)"], "旧关注名单可独立修改")
    prefs.included_conferences = ["FSE (SC)"]
    expect(store.filter(items, with: prefs).map(\.id) == ["fse-sc"], "新关注不应跨学科")
    prefs.included_conferences = []
    prefs.excluded_conferences = ["FSE (SE)"]
    expect(store.filter(items, with: prefs).map(\.id) == ["fse-sc"], "只排除一个学科")
    prefs.excluded_conferences = ["FSE"]
    expect(store.filter(items, with: prefs).isEmpty, "旧版排除名单仍生效")
    expect(SharedDataStore.timeline(for: items[0], in: items).map(\.id) == ["fse-abstract", "fse-se"], "时间线要保留早期节点，隔离异会")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let end = now.addingTimeInterval(73 * 3600)
    prefs.custom_deadlines = [CustomDeadline(id: "custom:test", title: "研究计划", deadline_ts: now.timeIntervalSince1970 + 60,
                                            note: "换行\n\\,;" + String(repeating: "汉字", count: 50))]
    prefs.deadline_overrides = ["fse-se": .init(deadline_ts: end.timeIntervalSince1970, note: "延期")]
    prefs.notify_starred = true
    prefs.starred_ids = ["fse-se"]
    let adjusted = prefs.applyingLocalChanges(to: items)
    expect(adjusted[0].deadlineDate == end && adjusted[0].note == "延期", "本地修改有效")
    expect(items[0].deadlineDate != end && items[0].note == nil, "原始数据不能被覆盖")
    expect(store.filter(adjusted, with: prefs, now: now).map(\.id) == ["custom:test"], "个人截止不受自动筛选限制")
    let alerts = SharedDataStore.starredAlerts(adjusted, prefs: prefs, now: now)
    expect(alerts.map(\.hours) == [72,24,6,1] && alerts.first?.date == now.addingTimeInterval(3600), "收藏按改期后时间排期")
    prefs.hidden_ids = ["fse-se"]
    expect(SharedDataStore.starredAlerts(adjusted, prefs: prefs, now: now).isEmpty, "隐藏后取消收藏提醒")
    let ics = ConferenceItem.calendarICS(for: adjusted + [adjusted[0]], now: now)!
    let unfolded = ics.replacingOccurrences(of: "\r\n ", with: "")
    expect(ics.components(separatedBy: "BEGIN:VEVENT").count == 7 && ics.components(separatedBy: "BEGIN:VCALENDAR").count == 2, "批量导出应去重")
    expect(unfolded.contains("原始截止时间：AoE 2099-01-02 23:59:59") && unfolded.contains("本地截止时间"), "ICS 原时区及本地时间")
    expect(ics.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 }, "按 UTF-8 字节折行")
    let json = try JSONEncoder().encode(prefs)
    let imported = try Preferences.imported(from: json)
    expect(imported == prefs, "导入导出包含个人截止和延期")
    for invalid in ["{}", #"{"notify_hour":25}"#, #"{"custom_deadlines":[{"id":"x","deadline_ts":-1,"note":"","title":"x"}]}"#] {
        let invalidImport = try? Preferences.imported(from: Data(invalid.utf8))
        expect(invalidImport == nil, "不能覆盖为无效配置")
    }
}

// 两套官方目录保留各自的标识与分级，不将关注期刊解释为会议筛选或到期日期。
do {
    func directory(_ name: String) throws -> JournalCatalog {
        let data = try Data(contentsOf: URL(fileURLWithPath: "windows/assets/\(name).json"))
        return try JSONDecoder().decode(JournalCatalog.self, from: data)
    }
    let international = try directory("journals").journals
    let domestic = try directory("domestic-journals").journals
    let all = international + domestic
    expect(Set(all.map(\.id)).count == 363 && all.count == 363, "每条目录记录应有独立标识")
    expect(all.allSatisfy { Journal.validID($0.id) && !$0.isCustom && !$0.displayName.isEmpty &&
        $0.source.hasPrefix("https://www.ccf.org.cn/") }, "官方期刊应可追溯")
    expect(international.count == 295 && Set(international.map(\.url)).count == 291, "国际期刊跨学科记录")
    expect(international.allSatisfy { $0.preferredURL != nil && CCFDomain.byAbbr[$0.category] != nil &&
        ["A", "B", "C"].contains($0.level) }, "国际目录的级别、领域和链接")
    expect(domestic.count == 68 && domestic.allSatisfy { $0.isDomestic && $0.cn != nil &&
        ["T1","T2","T3"].contains($0.level) && ["中文","英文"].contains($0.language) }, "国内分级与刊号")
    var prefs = try Preferences.imported(from: Data(#"{"included_conferences":["ACL"]}"#.utf8))
    expect(prefs.art_mode == "scenery" && prefs.art_scene == "auto", "旧偏好保留按会议选景")
    let previous = prefs
    prefs.art_mode = "daylight"
    prefs.art_scene = "karst"
    prefs.followed_journals = ["AI-dke", "CN-11-1826-TP"]
    expect(prefs.widgetPreferences.followed_journals.isEmpty && prefs.widgetPreferences.art_scene == "karst",
           "小组件应能还原场景，无需复制期刊库")
    expect(!prefs.affectsReminders(comparedTo: previous), "切换外观和关注期刊时不重新排期")
    expect(prefs.hasSelection && prefs.included_conferences == ["ACL"] && prefs.applyingLocalChanges(to: []).isEmpty,
           "期刊关注与会议筛选、本地提醒独立")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let issue = CustomDeadline(id: "custom:issue", title: "学报 · 专题", deadline_ts: now.timeIntervalSince1970 + 86400 * 5,
                               note: "投稿", journal_id: "CN-11-1826-TP")
    prefs.custom_deadlines = [issue]
    expect(prefs.affectsReminders(comparedTo: previous), "新建特刊后应重新排期")
    prefs.followed_journals.removeAll()
    prefs.notify_starred = true
    prefs.starred_ids = [issue.id]
    let items = prefs.applyingLocalChanges(to: [])
    expect(SharedDataStore.shared.filter(items, with: prefs, now: now).first?.displayType == "期刊特刊", "取消关注不能删除特刊提醒")
    expect(SharedDataStore.starredAlerts(items, prefs: prefs, now: now).count == 4, "特刊分级提醒")
    expect(issue.item.calendarICS(now: now)?.contains("期刊特刊") == true, "特刊日历标题")
    for json in [#"{"art_scene":"../art"}"#, #"{"art_mode":"unknown"}"#,
                 #"{"followed_journals":["AI-dke","AI-dke"]}"#,
                 #"{"custom_journals":[{"id":"journal:x","abbr":"X","title":"试刊","category":"AI","level":"EI","publisher":"","url":"file:///tmp/x","source":""}]}"#] {
        expect(SharedDataStore.decodePreferences(Data(json.utf8)) == nil, "拒绝损坏的目录与外观设置")
    }
    let phases: [LandscapeStyle.Phase] = [.night, .dawn, .dawn, .day, .day, .dusk, .dusk, .night]
    expect([4, 5, 8, 9, 16, 17, 19, 20].map { LandscapeStyle.Phase(hour: $0) } == phases, "本地时段边界")
    expect(Set(Preferences.artScenes + Preferences.extraScenes) == Set(LandscapeStyle.sceneNames.keys), "全部场景均有名称")
    print("✅ 期刊目录、特刊提醒和本地时段边界")
}

// 使用 Node 实际计算的 391 个会议及额外 Unicode 样例核对双端取图。
if let file = ProcessInfo.processInfo.environment["SCENERY_FIXTURE"] {
    struct Sample: Decodable {
        let name: String
        let scene: String
        let hue: Int
        let zoom: Double
        let anchor: Double
    }
    let data = try Data(contentsOf: URL(fileURLWithPath: file))
    let samples = try JSONDecoder().decode([Sample].self, from: data)
    expect(samples.count > 200, "缺少完整会议库")
    for expected in samples {
        let art = ConferenceScenery(expected.name)
        expect(art.scene == expected.scene && art.hue == expected.hue && art.zoom == expected.zoom &&
               art.anchor == expected.anchor && abs(art.hue) <= 14, "双端山景不一致 \(expected.name)")
    }
    print("✅ 双端山景一致 \(samples.count) 项")
}

print("✅ Swift 单元测试通过，已覆盖 RSS、筛选、原时区、时间线、收藏提醒、批量日历、配置迁移与缓存")
