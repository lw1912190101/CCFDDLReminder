#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
python3 scripts/version.py --check
node windows/tests/test.js
node windows/tests/ipc.js
node windows/tests/issue-checks.js
node - <<'JS' > "$temp/scenery.json"
const {conferenceScenery} = require('./windows/src/renderer/scenery');
const names = require('./windows/assets/baseline.json').catalog.map(c => c.name);
names.push('KDD 2099', 'ACM SIGGRAPH', '会议 · 初稿', '中文𠮷', 'École 2029');
process.stdout.write(JSON.stringify(names.map(name => ({name, ...conferenceScenery(name)}))));
JS
swiftc -sdk "${SDKROOT:-$(xcrun --show-sdk-path)}" Shared/*.swift tests/main.swift -o "$temp/tests"
SCENERY_FIXTURE="$temp/scenery.json" "$temp/tests"
# Exercise both importers with actual portable settings, including Unicode and absent optional values.
node - <<'JS' > "$temp/windows.json"
const parser = require('./windows/src/parser');
const prefs = parser.mergePreferences({
  notify_starred:true, theme:'dark', list_style:'plain', included_conferences:['FSE (SC)'],
  widget_scale:110, widget_opacity:77, widget_layout:'issues', ignored_issues:['issue:jos:abc'],
  journal_profiles:{'AI-pami': {year:'2026', website:'https://example.org', source:'https://example.org/info', scope:'示例'}},
  art_mode:'ink', art_scene:'moonlake', followed_journals:['AI-pami','CN-11-1826-TP','journal:abc'],
  custom_journals:[{ id:'journal:abc', abbr:'JL', title:'个人期刊', category:'AI', level:'EI',
                     publisher:'测试', url:'https://example.org/jl', source:'' }],
  custom_deadlines:[{ id:'custom:example', title:'研究计划', deadline_ts:4102444800, note:'附件' },
                    { id:'custom:issue', title:'JL · 特刊', deadline_ts:4102444800, note:'', journal_id:'journal:abc' }],
  deadline_overrides:{ 'old-id':{ deadline_ts:4102448400, note:'延期' } },
});
process.stdout.write(JSON.stringify(parser.portablePreferences(prefs)));
JS
"$temp/tests" --roundtrip "$temp/windows.json" "$temp/mac.json"
node - "$temp" <<'JS'
const parser = require('./windows/src/parser');
const assert = require('node:assert/strict');
function read(source) {
  const raw = require(process.argv[2] + '/' + source + '.json');
  return parser.mergePreferences(parser.portablePreferences(raw), true);
}
assert.equal(read('mac').custom_journals.length, 1);
assert.equal(read('mac').custom_deadlines[1].journal_id, 'journal:abc');
assert.deepEqual(read('mac'), read('windows'));
console.log('✅ Windows → macOS → Windows 偏好往返一致');
JS
swiftc Shared/IssueFeed.swift tests/IssueFeedTests.swift -o "$temp/feed-tests"
"$temp/feed-tests"
swiftc Shared/{SharedModels,IssueFeed,IssueSchedule,PreferenceStorage}.swift CCFDDLReminder/CalendarServer.swift tests/ServiceTests.swift -o "$temp/services"
"$temp/services"

mkdir "$temp/sync"
"$temp/services" --exchange "$temp/sync"
node - "$temp" <<'JS'
const assert = require('node:assert/strict');
const {DataStore} = require('./windows/src/store');
const dir = process.argv[2], folder = dir + '/sync';
const db = new DataStore(dir + '/device');
assert.ok(db.continuity.reconcile(folder).conflict);
assert.ok(db.continuity.reconcile(folder, 'remote').ok);
assert.equal(db.preferences.journal_profiles['NW-jsac'].scope, '通信');
assert.equal(db.preferences.issue_sync, true);
db.savePreferences({widget_layout:'issues'});
assert.ok(db.continuity.reconcile(folder).ok);
JS
"$temp/services" --exchange "$temp/sync"
node - "$temp" <<'JS'
const assert = require('node:assert/strict');
const {DataStore} = require('./windows/src/store');
const db = new DataStore(process.argv[2] + '/device');
assert.ok(db.continuity.reconcile().ok);
assert.equal(db.preferences.widget_opacity, 73);
assert.equal(db.preferences.widget_layout, 'issues');
console.log('✅ macOS ↔ Windows 实际文件夹同步往返、首次冲突和设备私有设置');
JS
