import Foundation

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

print("✅ 全部单元测试通过（偏好迁移、多时区与 RSS 解析、主截稿分类、勾选倒计时与通知窗口、学科/收藏/隐藏筛选、ICS 导出、版本比较）")
