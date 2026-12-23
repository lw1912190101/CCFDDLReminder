'use strict';

const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const parser = require('../src/parser');
const { DataStore } = require('../src/store');

// 1. 多时区解析（AoE / UTC±H:MM / PT 夏冬令时 / 无效时区）
{
  const cases = [
    ['Deadline (UTC): 2026-10-12 23:59:59', 0],
    ['Deadline (AoE): 2026-10-12 23:59:59', -12 * 3600],
    ['Deadline (UTC-12): 2026-10-12 23:59:59', -12 * 3600],
    ['Deadline (UTC+5:30): 2026-10-12 23:59:59', 19800],
    ['Deadline (UTC+8): 2026-10-12 23:59:59', 8 * 3600],
    ['Deadline (PST): 2026-12-01 23:59:59', -8 * 3600],
    ['Deadline (PDT): 2026-06-01 23:59:59', -7 * 3600],
  ];
  for (const [line, expectedOffsetSec] of cases) {
    const dt = parser.parseDeadlineDate(line);
    assert(dt instanceof Date && !Number.isNaN(dt.getTime()), `Failed to parse: ${line}`);
    const wallPart = line.split('): ')[1].trim();
    const asUtc = Date.parse(wallPart.replace(' ', 'T') + 'Z');
    const actualOffsetSec = Math.round((asUtc - dt.getTime()) / 1000);
    assert.strictEqual(actualOffsetSec, expectedOffsetSec, `Offset mismatch for ${line}`);
  }
  const ptSummer = parser.parseDeadlineDate('Deadline (PT): 2027-05-15 23:59:59');
  const ptWinter = parser.parseDeadlineDate('Deadline (PT): 2026-12-15 23:59:59');
  assert(ptSummer && ptWinter, 'PT timezone must parse cleanly');
  assert.strictEqual(parser.parseDeadlineDate('Deadline (unknown_tz): 2026-10-12 23:59:59'), null);
}

// 2. RSS 解析、主截稿归类、备注提取、385 会议库聚合与词边界匹配
{
  const xml = `<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel>
    <item>
      <title>ICML 2027 Deadline</title>
      <link>https://icml.cc</link>
      <guid>ICML-2027-deadline-2099-01-22 23:59:59@ccfddl.com</guid>
      <description>International Conference on Machine Learning
Category: 人工智能 (AI)
Rank: CCF A, CORE A*, THCPL A
Deadline (AoE): 2099-01-22 23:59:59
Conference Website: https://icml.cc</description>
    </item>
    <item>
      <title>ICDE 2027 Deadline [first round; notification date is approximate]</title>
      <link>https://icde2027.org</link>
      <guid>ICDE-2027-deadline-2099-06-11 17:00:00@ccfddl.com</guid>
      <description>IEEE International Conference on Data Engineering
Category: 数据库/数据挖掘/内容检索 (DB)
Rank: CCF A
Deadline (PT): 2099-06-11 17:00:00</description>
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
  </channel></rss>`;

  const parsed = parser.parseRSS(xml);
  assert.strictEqual(parsed.length, 4);
  const icml = parsed.find((x) => x.conference === 'ICML 2027');
  assert(icml && icml.type === 'Paper Submission');
  const icde = parsed.find((x) => x.conference === 'ICDE 2027');
  assert(icde && icde.type === 'Paper Submission' && icde.note === 'first round; notification date is approximate' && icde.deadline_ts > 0);
  const aaai = parsed.find((x) => x.guid.includes('AAAI-2027-decision'));
  assert(aaai && aaai.conference === 'AAAI 2027' && aaai.type === 'Notification');

  const catalog = parser.buildCatalog(parsed);
  assert.strictEqual(catalog.length, 4);
  assert(catalog.some((c) => c.name === 'ICML' && c.ccf.ccf === 'A'));

  assert(parser.matchesConferenceName('CVPR 2027', 'CVPR', 'cvpr'));
  assert(parser.matchesConferenceName('ACM SIGGRAPH 2027', 'ACM SIGGRAPH', 'siggraph'));
  assert(!parser.matchesConferenceName('CSCWD 2027', 'CSCWD', 'sc'));
  assert(!parser.matchesConferenceName('ASPLOS 2027', 'ASPLOS', 'sp'));

  const prefs = parser.mergePreferences({});
  assert.strictEqual(parser.filterConferences(parsed, prefs).length, 3);
  assert.strictEqual(parser.filterConferences(parsed, { ...prefs, categories: ['SC'] }).length, 1);

  const ics = parser.buildICS(icml);
  assert(ics && ics.includes('BEGIN:VCALENDAR') && ics.includes('ICML 2027') && ics.includes('BEGIN:VALARM'));
}

// 3. DataStore 本地持久化、收藏、白名单勾选与版本比较
{
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-win-test-'));
  try {
    const store = new DataStore(tmpDir);
    assert.strictEqual(store.preferences.taskbar_bar_enabled, true);
    store.toggleConferenceInList('CVPR', false);
    store.toggleConferenceInList('ICML', false);
    assert.deepStrictEqual(store.preferences.included_conferences, ['CVPR', 'ICML']);
    store.toggleConferenceInList('CVPR', false);
    assert.deepStrictEqual(store.preferences.included_conferences, ['ICML']);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
  assert(parser.isNewerVersion('v2.1.0', '2.0.0'));
  assert(!parser.isNewerVersion('v2.1.0', '2.1.0'));
  assert(!parser.isNewerVersion('v2.2.0-beta', '2.1.0'));
}

// 4. 勾选后预览、面板、任务栏和小组件跟踪相同日期，通知仍受提醒窗口约束。
{
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-selection-'));
  try {
    const store = new DataStore(tmpDir);
    const now = Date.now();
    const item = (base, type, days, level) => ({
      id: base + days, conference: base + ' 2027', base_name: base, type,
      deadline_ts: now / 1000 + 86400 * days, category: { abbr: 'DS' }, ccf: { ccf: level },
    });
    const abstract = item('FCCM', 'Abstract Deadline', 18, 'C');
    const paper = item('FCCM', 'Paper Submission', 25, 'C');
    const other = item('SIGIR-AP', 'Paper Submission', 2, 'A');
    const legacy = item('Example', 'Deadline', 4, null);
    const decision = item('FCCM', 'Notification', 1, 'C');
    store.items = [paper, other, decision, abstract, legacy, item('FCCM', 'Paper Submission', 0, 'C')];
    assert.deepStrictEqual(store.getFilteredItems(now), [other]);
    store.savePreferences({ categories: ['AI'], keywords: ['NLP'], starred_ids: [other.id], excluded_conferences: ['FCCM'] });
    store.addConferencesToList(['fccm', 'SIGIR']);
    const snap = store.getSnapshot('2.1.0');
    assert.deepStrictEqual(snap.filtered, [abstract, paper]);
    assert.deepStrictEqual(snap.upcoming, []);
    assert.strictEqual(snap.primary, abstract);
    assert.strictEqual(new Map(snap.catalogDeadlines).get('fccm'), abstract);
    assert.deepStrictEqual(snap.widgetItems, snap.filtered);
    assert.strictEqual(store.getPrimaryStatusItem(abstract.deadline_ts * 1000), paper);
    store.hideItem(abstract.id);
    assert.strictEqual(store.getPrimaryStatusItem(now), paper);
    store.savePreferences({ deadline_types: ['Abstract Deadline'] });
    assert.strictEqual(store.getPrimaryStatusItem(now), null, '不能回退到无关收藏');
    assert.strictEqual(store.getSnapshot('2.1.0').selectionHint.other, null);
    store.restoreHidden();
    store.savePreferences({ deadline_types: ['Workshop'] });
    assert.strictEqual(store.getSnapshot('2.1.0').selectionHint.other, decision);
    store.savePreferences({ deadline_types: ['Paper Submission'] });
    store.toggleConferenceInList('Example');
    assert.deepStrictEqual(store.getFilteredItems(now), [legacy, paper]);
    assert.deepStrictEqual(store.getUpcomingItems(now), [legacy]);
    assert.deepStrictEqual(new DataStore(tmpDir).preferences.included_conferences, ['fccm', 'SIGIR', 'Example']);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

console.log('✅ Windows 版核心单元测试全部通过');

// Landscape identity belongs to the series, independent of year and letter case.
{
  const { conferenceScenery } = require('../src/renderer/scenery');
  const names = ["NeurIPS","ICML","CVPR","SIGKDD","ACL","ICLR","AAAI","EMNLP","ACM SIGGRAPH","SIGIR","ICCV","ECCV"];
  const backgrounds = names.map(name => conferenceScenery(name).scene);
  assert.strictEqual(new Set(backgrounds).size, 12);
  for (const name of names.concat(['OSDI', 'IEEE VIS'])) {
    const art = conferenceScenery(name);
    assert.deepStrictEqual(conferenceScenery(' ' + name.toLowerCase() + ' 2030 '), art);
    assert(fs.existsSync(path.join(__dirname, '../assets/Landscapes', art.scene + '.jpg')));
  }
  assert.deepStrictEqual(conferenceScenery('SIGGRAPH'), conferenceScenery('ACM SIGGRAPH'));
  assert.deepStrictEqual(conferenceScenery('KDD'), conferenceScenery('SIGKDD'));
  assert.deepStrictEqual(conferenceScenery('OSDI'), {scene: 'sakura', hue: -17, zoom: 1.06, anchor: 0.6 + 0.3});
}
