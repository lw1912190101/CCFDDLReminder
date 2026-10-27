import Foundation
let saved = Data("{\"ccf_levels\":[\"C\"],\"remind_days_ahead\":21}".utf8)
let prefs = SharedDataStore.decodePreferences(saved)!
assert(prefs.ccf_levels == ["C"] && prefs.remind_days_ahead == 21)
assert(!prefs.desktop_widget_enabled)
let fixture = Data("""
{"items":[{"title":"TEST 2027 Paper Submission","conference":"TEST 2027","type":"Paper Submission","link":"https://example.org","guid":"test","deadline_ts":4102444800,"category":{"abbr":"AI","name":"人工智能"},"ccf":{"ccf":"A"}}]}
""".utf8)
let root = try! JSONDecoder().decode(DataRoot.self, from: fixture)
assert(SharedDataStore.shared.filter(root.items, with: Preferences()).count == 1)
assert(SoftwareRelease.isNewer("v1.10.0", than: "1.9.9"))
assert(SoftwareRelease.isNewer("1.3", than: "1.2.3"))
assert(!SoftwareRelease.isNewer("v1.2.3", than: "1.2.3"))
assert(!SoftwareRelease.isNewer("v1.2.2", than: "1.2.3"))
assert(!SoftwareRelease.isNewer("v2.0.0-beta", than: "1.2.3"))
assert(SoftwareRelease.versionParts("invalid") == nil)
assert(SoftwareRelease.versionParts("1..2") == nil)
print("偏好迁移、数据读取、会议筛选与更新版本比较通过")
