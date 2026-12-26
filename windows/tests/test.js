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

// 2. RSS 解析、主截稿归类、备注提取、会议库聚合与词边界匹配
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
  assert.strictEqual(icml.ccf.core, 'A*');
  assert.strictEqual(icml.raw_deadline, '2099-01-22 23:59:59');
  assert.strictEqual(icml.raw_timezone, 'AoE');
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
  assert.deepStrictEqual(conferenceScenery('OSDI'), {scene: 'sakura', hue: 9, zoom: 1.15, anchor: 0.6});
}

// 5. 同名异会分别预览与筛选，旧简称可同时命中两个方向。
function testFeed() {
  const records = [
    ['FSE', 'SE', 'A', 'Deadline', '2099-03-01'],
    ['FSE', 'SC', 'B', 'Deadline', '2099-03-02'],
    ['SEC', 'SC', 'C', 'Deadline', '2099-03-03'],
    ['SEC', 'DS', 'C', 'Deadline', '2099-03-04'],
    ['FSE', 'SE', 'A', 'Abstract Deadline', '2010-02-01'],
    ['FSE', 'SE', 'A', 'Notification', '2099-08-01'],
  ];
  return '<rss><channel>' + records.map(([name, domain, rank, type, date], i) =>
    `<item><title>${name} 2099 ${type}</title><guid>guid-${i}</guid>
     <description>${name} ${domain}
Category: 方向 (${domain})
CCF ${rank}, CORE A*
Deadline (AoE): ${date} 23:59:59</description></item>`).join('') + '</channel></rss>';
}

{
  const items = parser.parseRSS(testFeed());
  const catalog = parser.buildCatalog(items);
  assert.deepStrictEqual(catalog.map(x => x.id).sort(), ['fse (sc)', 'fse (se)', 'sec (ds)', 'sec (sc)']);
  assert.strictEqual(parser.catalogDeadlines(items, parser.DEFAULT_PREFERENCES).size, 4);
  const prefs = parser.mergePreferences({ included_conferences: ['fse'], excluded_conferences: ['SEC'] });
  assert.strictEqual(parser.filterConferences(items, prefs).length, 2);
  assert.strictEqual(parser.filterConferences(items, { ...prefs, included_conferences: ['FSE (SC)'] })[0].id, 'guid-1');
  const expanded = parser.expandLegacySelections(prefs, catalog);
  assert.deepStrictEqual(expanded.included_conferences.sort(), ['FSE (SC)', 'FSE (SE)']);
  assert.deepStrictEqual(expanded.excluded_conferences.sort(), ['SEC (DS)', 'SEC (SC)']);
  assert.deepStrictEqual(parser.filterConferences(items, {
    ...prefs, included_conferences: [], excluded_conferences: ['FSE (SE)'],
  }).map(x => x.id), ['guid-1']);
  assert.strictEqual(parser.parseCCFLevels('CORE A*, THCPL A').core, 'A*');
  assert.strictEqual(parser.parseCCFLevels('CORE A*').core, 'A*');
  assert.strictEqual(parser.parseCCFLevels('CORE AA').core, null);
  assert.strictEqual(parser.parseDeadlineDate('Deadline (UTC): 2027-02-29 23:59:59'), null);
}

// 6. 本地修改与导入校验，批量日历中的字节折行、原时区与日历注入防护。
{
  const items = parser.parseRSS(testFeed());
  const ts = 4070908800;
  const custom = {
    id: 'custom:abc-123', title: '期刊特刊，截止提醒', deadline_ts: ts, note: '盲审'.repeat(30) + '\rEND:VEVENT',
  };
  const params = {
    deadline_overrides: { 'guid-0': { deadline_ts: ts + 60, note: '临时延期' } },
    custom_deadlines: [custom], included_conferences: ['FSE (SE)'], theme: 'dark', notify_starred: true,
  };
  const portable = parser.portablePreferences({ ...params, taskbar_bar_x: 80, launch_at_login: true });
  assert.deepStrictEqual(portable, params);
  for (const bad of [
    null, [], { other_setting: true }, { notify_hour: -1 }, { notify_minute: 60 }, { theme: 'blue' },
    { included_conferences: [0] }, { custom_deadlines: [custom, custom] },
    { custom_deadlines: [{ ...custom, id: 'guid-0' }] }, { deadline_overrides: { 'guid-0': { deadline_ts: NaN } } },
  ]) assert.throws(() => parser.portablePreferences(bad));

  const prefs = parser.mergePreferences(portable);
  const effective = parser.effectiveItems(items, prefs);
  const filtered = parser.filterConferences(effective, prefs);
  assert.deepStrictEqual(filtered.map(x => x.id), [custom.id, 'guid-0']);
  assert.strictEqual(filtered[1].deadline_ts, ts + 60);
  assert.strictEqual(filtered[1].note, '临时延期');
  assert.notStrictEqual(items[0].deadline_ts, ts + 60);
  assert.strictEqual(filtered[1].raw_timezone, 'AoE');
  const ics = parser.buildICS([...filtered, filtered[1]]);
  assert(ics.split('\r\n').every(line => Buffer.byteLength(line) <= 75));
  assert.strictEqual((ics.match(/BEGIN:VCALENDAR/g) || []).length, 1);
  assert.strictEqual((ics.match(/BEGIN:VEVENT/g) || []).length, 2);
  assert.strictEqual((ics.match(/\r\nEND:VEVENT/g) || []).length, 2);
  assert(ics.replace(/\r\n /g, '').includes('AoE 2099-03-01 23:59:59'));
  assert(ics.includes('TRIGGER;RELATED=END:-P3D'));
  assert.strictEqual(parser.buildICS([]), null);
}

// 7. 收藏临门推送去重，跨重启保留。休眠后只补推最近一档，修改时间重新计算。
{
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-milestones-'));
  try {
    const start = Date.now();
    const hour = 3600000;
    const entry = { id: 'custom:test', title: '学位申请', note: '', deadline_ts: start / 1000 + 73 * 3600 };
    const prefs = { custom_deadlines: [entry], starred_ids: [entry.id], notify_starred: true };
    const sent = [];
    const notify = (_, hours) => sent.push(hours);
    const store = new DataStore(dir);
    assert(store.usingBaseline && store.catalog.length >= 300 && store.isDataStale());
    assert(store.catalog.every(x => x.id === x.name.toLowerCase()));
    store.savePreferences(prefs);
    store.notifyStarred(notify, start);
    assert.strictEqual(sent.length, 0);
    store.notifyStarred(notify, start + hour);
    const restored = new DataStore(dir);
    restored.notifyStarred(notify, start + 2 * hour);
    restored.notifyStarred(notify, start + 67 * hour);
    restored.notifyStarred(notify, start + 72 * hour);
    restored.notifyStarred(notify, start + 73 * hour);
    assert.deepStrictEqual(sent, [72, 6, 1]);
    restored.savePreferences({ custom_deadlines: [{ ...entry, deadline_ts: entry.deadline_ts + 86400 }] });
    restored.notifyStarred(notify, start + 73 * hour);
    assert.deepStrictEqual(sent, [72, 6, 1, 24]);
    restored.hideItem(entry.id);
    restored.notifyStarred(notify, start + 96 * hour);
    assert.strictEqual(sent.length, 4);
    const rename = fs.renameSync;
    let attempts = 0;
    try {
      fs.renameSync = (...args) => {
        if (args[1] === restored.prefFile && ++attempts <= 2) throw Object.assign(new Error('temporary lock'), { code: attempts === 1 ? 'EBUSY' : 'EPERM' });
        return rename(...args);
      };
      restored.savePreferences({ theme: 'light' });
      assert.strictEqual(attempts, 3);
      fs.renameSync = () => { throw Object.assign(new Error('disk full'), { code: 'ENOSPC' }); };
      assert.throws(() => restored.savePreferences({ theme: 'dark' }));
      assert.strictEqual(restored.preferences.theme, 'light');
      assert(!fs.readdirSync(dir).some(name => name.endsWith('.tmp')));
    } finally {
      fs.renameSync = rename;
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

// 8. 以模拟 HTTP 流验证压缩传输、条件请求、镜像隔离及失败时保留完整缓存。
async function testNetworkCache() {
  const https = require('https');
  const { Readable } = require('stream');
  const { gzipSync } = require('zlib');
  const originalGet = https.get;
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-cache-'));
  try {
    const store = new DataStore(dir);
    const requests = [];
    const stamp = 'Tue, 01 Jan 2030 00:00:00 GMT';
    const responses = [
      [200, { etag: '"rss"', 'last-modified': stamp, 'content-encoding': 'gzip' }, gzipSync(testFeed())],
      [304], [503], [200, { etag: '"github"' }, Buffer.from(testFeed())],
      [200, {}, Buffer.from('<rss><item>')], [503],
    ];
    https.get = (url, { headers }, resolve) => {
      requests.push({ url, headers });
      const [statusCode, responseHeaders = {}, data] = responses.shift();
      const stream = Readable.from(data ? [data] : []);
      resolve(Object.assign(stream, { statusCode, headers: responseHeaders }));
      return stream;
    };
    assert((await store.refreshData()).ok);
    assert.strictEqual(requests[0].headers['Accept-Encoding'], 'gzip');
    assert.strictEqual(store.items.length, 6);
    assert.strictEqual(store.getSnapshot('2.5.0').items.length, 6, '保留本届历史节点');
    assert(!store.usingBaseline);
    store.savePreferences({ deadline_overrides: { 'guid-1': { note: '本地备注' } } });
    const restored = new DataStore(dir);
    assert((await restored.refreshData()).notModified);
    assert.strictEqual(requests[1].headers['If-None-Match'], '"rss"');
    assert.strictEqual(requests[1].headers['If-Modified-Since'], stamp);
    assert.strictEqual((await restored.refreshData()).source, parser.MIRROR_URL);
    assert.strictEqual(requests[3].headers['If-None-Match'], undefined);
    assert.strictEqual((await restored.refreshData()).ok, false);
    assert.strictEqual(requests[4].headers['If-None-Match'], undefined);
    assert.strictEqual(requests[5].headers['If-None-Match'], '"github"');
    assert.strictEqual(restored.getSnapshot('2.5.0').items.find(x => x.id === 'guid-1').note, '本地备注');
    assert.strictEqual(new DataStore(dir).items.length, 6);
    assert.strictEqual(restored.items[1].note, null);
    assert(!restored.isUpdating);
  } finally {
    https.get = originalGet;
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

// 9. 独立期刊目录、个人期刊和保留特刊提醒。所有读写限定于临时目录。
{
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-journal-'));
  try {
    const store = new DataStore(dir);
    const initial = store.getSnapshot('2.6.0');
    const all = initial.journals;
    const domestic = all.filter(j => j.id.startsWith('CN-'));
    const international = all.filter(j => !j.id.startsWith('CN-'));
    assert.strictEqual(initial.journalCatalog.edition, '第七版');
    assert.strictEqual(initial.domesticCatalog.edition, '2025 版');
    assert.strictEqual(all.length, 363);
    assert.strictEqual(new Set(all.map(j => j.id)).size, all.length);
    assert.strictEqual(new Set(international.map(j => j.url)).size, 291);
    assert.strictEqual(new Set(international.map(j => j.category)).size, 10);
    assert.deepStrictEqual(['A', 'B', 'C'].map(l => international.filter(j => j.level === l).length), [37, 113, 145]);
    assert.deepStrictEqual(['T1', 'T2', 'T3'].map(l => domestic.filter(j => j.level === l).length), [19, 22, 27]);
    assert.strictEqual(new Set(domestic.map(j => j.cn)).size, 68);
    assert(all.every(j => new URL(j.source).host === 'www.ccf.org.cn'));
    const dke = international.filter(j => j.abbr === 'DKE');
    assert.deepStrictEqual(dke.map(j => j.id).sort(), ['AI-dke', 'DB-dke']);
    const journal = { id: 'journal:test', title: '个人期刊', abbr: 'JL', category: '', level: 'EI',
      publisher: '', url: 'https://example.org', source: '' };
    store.savePreferences({ custom_journals: [journal], followed_journals: [journal.id, 'AI-dke'] });
    assert.strictEqual(store.getSnapshot('2.6.0').journals.length, 364);
    assert.deepStrictEqual(store.preferences.included_conferences, []);
    assert.strictEqual(store.getEffectiveItems().length, 0);
    const issue = { id: 'custom:j', journal_id: journal.id, title: 'JL · 专题', note: '', deadline_ts: Date.now() / 1000 + 3600 };
    store.savePreferences({ art_mode: 'daylight', art_scene: 'karst', custom_deadlines: [issue] });
    store.savePreferences({ custom_journals: [], followed_journals: ['AI-dke'] });
    const snapshot = new DataStore(dir).getSnapshot('2.6.0');
    assert.strictEqual(snapshot.filtered[0].journal_id, journal.id);
    assert.match(parser.buildICS(snapshot.filtered), /期刊特刊/);
    assert.strictEqual(snapshot.preferences.art_scene, 'karst');
    for (const bad of [{ art_mode: 'x' }, { art_scene: '../file' }, { followed_journals: ['a', 'a'] },
      { custom_journals: [journal, journal] }, { custom_journals: [{ ...journal, id: 'AI-ai' }] },
      { custom_journals: [{ ...journal, url: 'file:///tmp/journal' }] }]) {
      assert.throws(() => store.savePreferences(bad), /无效/);
    }
    const { localPhase } = require('../src/renderer/scenery');
    assert.deepStrictEqual([4, 5, 8, 9, 16, 17, 19, 20].map(hour => localPhase(new Date(2026, 0, 1, hour).getTime())),
      ['night', 'dawn', 'dawn', 'day', 'day', 'dusk', 'dusk', 'night']);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

testNetworkCache().then(() => {
  console.log('✅ Windows 版核心单元测试全部通过');
}).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
