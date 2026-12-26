'use strict';

// Optional Chromium regression test for the actual renderer files. No Electron, network or user data.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { chromium } = require('playwright');
const parser = require('../src/parser');
const { DataStore } = require('../src/store');

const now = Date.UTC(2030, 0, 1, 12);
const day = 86400;
const calls = [];
const issues = [];

function fixture(id, name, days, type = 'Paper Submission', abbr = 'AI') {
  return {
    id, guid: id, conference: name + ' 2030', base_name: name, catalog_name: name, type,
    deadline_ts: now / 1000 + day * days,
    raw_deadline: new Date(now + (days - .5) * day * 1000).toISOString().slice(0, 19).replace('T', ' '),
    raw_timezone: 'AoE', category: { abbr, name: abbr === 'AI' ? '人工智能' : '' },
    ccf: { ccf:'A', core:'A*' }, website:'https://example.com', date:'June 2030',
  };
}

function initialize(dir) {
  const store = new DataStore(dir);
  store.items = [
    fixture('past', 'ACL', -1, 'Abstract Deadline'),
    fixture('paper', 'ACL', 1),
    fixture('decision', 'ACL', 8, 'Notification'),
    fixture('other', 'ACL', 7, 'Rebuttal', 'SE'),
    fixture('neurips', 'NeurIPS', 2),
    fixture('oakland', 'S&P', 3),
    fixture('webconf', 'WWW', 4),
    ...Array.from({length:60}, (_,i) => fixture('id-' + i, 'CCF-' + i, i + 5)),
  ];
  store.items[3].catalog_name = 'ACL (SE)';
  for (const item of store.items.slice(0, 3)) item.catalog_name = 'ACL (AI)';
  store.catalog = parser.buildCatalog(store.items);
  store.usingBaseline = false;
  store.lastFetchedAt = new Date(now).toISOString();
  store.savePreferences({max_menu_items:2, remind_days_ahead:30});
  store.meta.latestVersion = 'v9.0.0';
  return store;
}

// Freeze the production store's clock only while it creates its synchronous snapshot.
function snapshot(store) {
  const saved = Date.now;
  try {
    Date.now = () => now;
    return store.getSnapshot('1.0.0');
  } finally {
    Date.now = saved;
  }
}

async function openRenderer(browser, store, file, width, height) {
  const page = await browser.newPage({viewport:{width, height}, timezoneId:'Asia/Shanghai'});
  page.on('pageerror', error => issues.push(error.message));
  page.on('console', message => { if (message.type() === 'error') issues.push(message.text()); });
  page.on('dialog', dialog => dialog.accept());
  await page.exposeFunction('invoke', (method, ...args) => {
    calls.push([method, ...args]);
    switch (method) {
      case 'getState':
      case 'refreshIssues': return snapshot(store);
      case 'exportCalendar': return {ok:true,count:args[0].length};
      case 'toggleConference': store.toggleConferenceInList(...args); break;
      case 'addConferences': store.addConferencesToList(...args); break;
      case 'savePreferences': store.savePreferences(...args); break;
      case 'toggleStar': store.toggleStar(...args); break;
      case 'hideItem': store.hideItem(...args); break;
      case 'copySummary':
      case 'exportICS': return true;
      case 'exportBatchICS':
      case 'importPreferences':
      case 'exportPreferences': return {ok:true};
      default: return undefined;
    }
    return snapshot(store);
  });
  await page.addInitScript(fixedNow => {
    Date.now = () => fixedNow;
    window.completed = new Set();
    window.ccfApi = new Proxy({
      onStateUpdated(cb) { window.pushState = cb; },
      onSwitchPane(cb) { window.showPane = cb; },
      getState() { return window.invoke('getState'); },
    }, {
      get: (target, method) => target[method] || (async (...args) => {
        const result = await window.invoke(method, ...args);
        window.completed.add(method);
        if (result?.preferences) window.pushState(result);
        return result;
      }),
    });
  }, now);
  const renderer = path.join(__dirname, '..', 'src', 'renderer', file + '.html');
  await page.goto(pathToFileURL(renderer).href);
  return page;
}

async function testPopover(browser, store) {
  const page = await openRenderer(browser, store, 'popover', 450, 610);
  await page.waitForSelector('#showRest');
  assert.equal(await page.getAttribute('#tabUpcoming','aria-pressed'),'true');
  assert.equal(await page.locator('.header-actions #btnJournals svg').count(), 1);
  assert(await page.evaluate(() => ['.header', '.tabs-row', '.footer', '.hero-actions'].every(selector => {
    const region = document.querySelector(selector);
    return region.scrollWidth <= region.clientWidth + 1;
  })));
  await page.click('.hero [data-action="star"] svg');
  await page.waitForSelector('.hero [data-action="star"][aria-pressed="true"]');
  await page.click('.hero [data-action="star"]');
  await page.waitForSelector('.hero [data-action="star"][aria-pressed="false"]');
  assert.match(await page.textContent('.hero-date'), /AoE/);
  await page.waitForFunction(() => document.querySelector('.calendar-day img')?.naturalWidth > 0);
  await page.click('.hero-title');
  await page.waitForSelector('.timeline');
  assert.equal(await page.locator('.timeline li').count(), 4); // Includes a past event, excludes other domain.
  await page.click('.timeline');
  assert(!calls.some(([key]) => key === 'openExternal'));
  await page.click('.row-expand [data-action="copy"]');
  await page.waitForSelector('text=✓ 已复制');
  await page.click('.row-expand [data-action="edit"]');
  await page.waitForFunction(() => window.completed.has('openSettings'));
  assert(calls.some(([key, request]) => key === 'openSettings' && request.pane === 'deadlines' && request.id === 'paper'));
  await page.click('#showRest');
  await page.waitForSelector('#tabAll.active');
  await page.click('.row-card .row-name');
  await page.waitForSelector('.row-expand');
  await page.keyboard.press('Control+f');
  await page.fill('#searchInput', 'NIPS');
  assert.match(await page.textContent('.row-name'), /NeurIPS/);
  await page.keyboard.press('Escape');
  assert(await page.isHidden('#searchInput'));
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => window.completed.has('hidePopover'));
  await page.close();
}

async function testSettings(browser, store) {
  const page = await openRenderer(browser, store, 'settings', 820, 640);
  await page.waitForSelector('.cat-row');
  const ime = await page.evaluate(() => {
    const input = document.querySelector('#catSearchInput');
    const list = document.querySelector('#catList');
    const first = list.firstElementChild;
    const select = document.querySelector('#domainChoice');
    list.scrollTop = 900;
    input.focus();
    input.dispatchEvent(new CompositionEvent('compositionstart'));
    input.value = 'ren';
    input.dispatchEvent(new InputEvent('input', {isComposing:true}));
    window.pushState({...state, nowMs:state.nowMs + 60000});
    const stable = input === document.activeElement && first === list.firstElementChild &&
      list.scrollTop === 900 && select === document.querySelector('#domainChoice');
    input.value = '人工智能';
    input.dispatchEvent(new CompositionEvent('compositionend'));
    return stable && first !== list.firstElementChild && input === document.activeElement && list.scrollTop === 0;
  });
  assert(ime, 'IME focus, list identity and scroll must survive clock ticks');
  for (const [q, name] of [['Oakland','S&P'], ['WebConf','WWW'], ['NIPS','NeurIPS']]) {
    await page.fill('#catSearchInput', q);
    assert((await page.locator('.cat-name').allTextContents()).includes(name));
  }
  await page.selectOption('#preset', 'Security');
  await page.waitForSelector('.chip');
  assert(store.preferences.included_conferences.includes('S&P'));
  await page.fill('#catSearchInput', '');
  await page.selectOption('#catSort', 'time');
  assert.equal(await page.locator('.cat-name').first().textContent(), 'ACL (AI)');

  await page.click('[data-pane="filters"]');
  await page.fill('#chipKeywords input', '自然语言');
  await page.keyboard.press('Enter');
  await page.waitForSelector('#chipKeywords .chip');
  assert(await page.locator('#chipKeywords input').evaluate(el => el === document.activeElement));
  await page.click('#chipKeywords [data-rm]');
  await page.waitForSelector('#chipKeywords .chip', {state:'detached'});
  await page.check('[data-dom="AI"]');
  await page.click('#btnClearDomains');
  await page.waitForSelector('#btnClearDomains', {state:'hidden'});
  assert(!(await page.isChecked('[data-dom="AI"]')));

  await page.click('[data-pane="deadlines"]');
  await page.fill('#localTitle', '论文 <script>alert("test")</script>');
  await page.fill('#localDate', '2030-12-10T15:19:00');
  await page.fill('#localNote', '周五\n截止');
  await page.evaluate(() => window.pushState({...state, nowMs:state.nowMs + 60000}));
  assert((await page.inputValue('#localNote')).includes('周五'));
  await page.click('#saveDeadline');
  await page.waitForSelector('[data-edit]');
  assert.equal(await page.locator('.local-entry script').count(), 0);
  assert.equal(store.preferences.custom_deadlines.length, 1);
  await page.click('[data-edit]');
  await page.waitForSelector('#cancelDeadline');
  await page.fill('#localTitle', '修改标题');
  await page.click('#saveDeadline');
  await page.waitForSelector('text=修改标题');
  await page.click('[data-remove]');
  await page.waitForSelector('[data-edit]', {state:'detached'});
  assert.equal(store.preferences.custom_deadlines.length, 0);

  await page.evaluate(() => window.showPane({pane:'deadlines', id:'paper'}));
  await page.fill('#localDate', '2030-10-12T23:00:00');
  await page.fill('#localNote', '延期');
  await page.click('#saveDeadline');
  await page.waitForSelector('[data-edit]');
  assert.deepEqual(store.preferences.deadline_overrides.paper, {deadline_ts:Date.UTC(2030,9,12,15)/1000, note:'延期'});
  await page.click('[data-pane="transfer"]');
  await page.click('#exportFiltered');
  await page.waitForSelector('#transferStatus:not(:empty)');
  assert(calls.some(([key, scope]) => key === 'exportBatchICS' && scope === 'filtered'));
  await page.click('[data-pane="reminders"]');
  await page.selectOption('#selTheme', 'dark');
  await page.check('#chkStarNotify');
  await page.waitForFunction(() => state.preferences.notify_starred && state.preferences.theme === 'dark');
  await page.click('[data-pane="updates"]');
  await page.click('#btnSkip');
  await page.waitForSelector('text=恢复此版本提醒');
  await page.close();
}

async function testJournals(browser, store) {
  const page = await openRenderer(browser, store, 'settings', 820, 600);
  await page.waitForSelector('.cat-row');
  await page.evaluate(() => window.showPane('journals'));
  await page.waitForSelector('.journal-row');
  const count = () => page.locator('.journal-row').count();
  const all = store.journals;
  assert.equal(await count(), all.length);
  assert(await page.evaluate(() => {
    const input = document.querySelector('#journalSearch');
    const list = document.querySelector('#journalList');
    const first = list.firstElementChild;
    list.scrollTop = 1400;
    input.focus();
    input.dispatchEvent(new CompositionEvent('compositionstart'));
    input.value = 'ren';
    input.dispatchEvent(new InputEvent('input', {isComposing:true}));
    window.pushState({...state,nowMs:state.nowMs + 60000});
    const stable = input === document.activeElement && list.scrollTop === 1400 && list.firstElementChild === first;
    input.value = '人工智能';
    input.dispatchEvent(new CompositionEvent('compositionend'));
    return stable && input === document.activeElement && list.scrollTop === 0 && list.firstElementChild !== first;
  }), 'Journal IME and scroll must survive a background refresh');
  await page.fill('#journalSearch', '');
  await page.click('[data-journal-scope="domestic"]');
  assert(await page.isHidden('#journalCategory'));
  await page.selectOption('#journalLevel', 'T1');
  await page.selectOption('#journalLanguage', '中文');
  const candidates = all.filter(j => j.level === 'T1' && j.language === '中文');
  assert(candidates.length > 0);
  assert.equal(await count(), candidates.length);
  await page.fill('#journalSearch', candidates[0].cn);
  assert.equal(await count(), 1);
  await page.click('[data-action="source"]');
  await page.waitForFunction(() => window.completed.has('openExternal'));
  assert(calls.some(([method,url]) => method === 'openExternal' && url === candidates[0].source));
  await page.fill('#journalSearch', '');
  await page.click('[data-journal-scope="international"]');
  await page.selectOption('#journalLevel', 'A');
  await page.selectOption('#journalCategory', 'AI');
  assert.equal(await count(), all.filter(j => j.level === 'A' && j.category === 'AI').length);
  await page.fill('#journalSearch', 'TPAMI');
  const journal = all.find(j => j.abbr === 'TPAMI' && j.category === 'AI');
  assert.equal(await count(), 1);
  await page.click('[data-action="open"]');
  await page.click('[data-action="follow"]');
  await page.waitForSelector('[data-action="follow"][aria-pressed=true]');
  assert.deepEqual(store.preferences.followed_journals, [journal.id]);
  assert(calls.some(([method,url]) => method === 'openExternal' && url === journal.url));
  await page.fill('#journalSearch', '');
  await page.check('#followedOnly');
  assert.equal(await count(), 1);
  await page.click('[data-action="follow"]');
  await page.waitForSelector('[data-action="reset"]');
  await page.click('[data-action="reset"]');
  assert.equal(await count(), all.length);

  await page.click('[data-journal-scope="personal"]');
  await page.click('#newJournal');
  await page.fill('#journalTitle', '期刊 <b>测试</b>');
  await page.fill('#journalAbbr', 'JNL');
  await page.fill('#journalPublisher', '示例出版社');
  await page.selectOption('#journalDomain', 'SE');
  await page.selectOption('#journalLabel', 'SCI');
  await page.fill('#journalURL', 'ftp://example.org');
  await page.click('#saveJournal');
  assert.match(await page.textContent('#journalError'), /https/);
  assert.equal(store.preferences.custom_journals.length, 0);
  await page.fill('#journalURL', 'https://example.org/journal');
  await page.click('#saveJournal');
  await page.waitForSelector('#journalDialog', {state:'hidden'});
  assert.equal(await count(), 1);
  assert.equal(await page.locator('.journal-title b').count(), 0);
  const [personal] = store.preferences.custom_journals;
  assert.match(personal.id, /^journal:/);
  assert.equal(personal.level, 'SCI');
  await page.click('[data-action="edit"]');
  await page.selectOption('#journalLabel', 'EI');
  await page.click('#saveJournal');
  await page.waitForSelector('#journalDialog', {state:'hidden'});
  assert.deepEqual(store.preferences.custom_journals, [{...personal, level:'EI'}]);
  await page.click('[data-action="special"]');
  await page.fill('#localTitle','特刊 <重构>');
  await page.fill('#localDate', '2030-01-01T21:00:00');
  await page.fill('#localNote', '按征稿通知确认日期');
  await page.evaluate(() => window.pushState({...state, nowMs:state.nowMs+60000}));
  await page.click('#saveDeadline');
  await page.waitForSelector('.linked-deadline');
  const [special] = store.preferences.custom_deadlines;
  assert.equal(special.title, 'JNL · 特刊 <重构>');
  assert.equal(special.note, '按征稿通知确认日期');
  assert.equal(special.journal_id, personal.id);
  assert.equal(special.deadline_ts, now / 1000 + 3600);
  assert.deepEqual(store.preferences.followed_journals, []);
  await page.click('.linked-deadline');
  assert.equal(await page.inputValue('#localTitle'), '特刊 <重构>');
  await page.fill('#localTitle', '修订');
  await page.click('#saveDeadline');
  await page.waitForSelector('.linked-deadline');
  assert.equal(store.preferences.custom_deadlines[0].title, 'JNL · 修订');
  assert.equal(store.preferences.custom_deadlines[0].journal_id, personal.id);
  await page.click('[data-action="follow"]');
  await page.waitForSelector('[data-action="follow"][aria-pressed=true]');
  await page.click('[data-action="remove"]');
  await page.waitForSelector('[data-action="reset"]');
  assert.deepEqual(store.preferences.followed_journals, []);
  assert.deepEqual(store.preferences.custom_journals, []);
  assert.equal(store.preferences.custom_deadlines[0].id, special.id);
  await page.click('[data-pane="deadlines"]');
  await page.click('[data-edit="' + special.id + '"]');
  assert.equal(await page.inputValue('#localTitle'), 'JNL · 修订');
  await page.fill('#localNote', '更新备注');
  await page.click('#saveDeadline');
  await page.waitForSelector('#deadlineStatus:not(:empty)');
  assert.equal(store.preferences.custom_deadlines[0].journal_id, personal.id);
  assert.equal(store.preferences.custom_deadlines[0].note, '更新备注');
  await page.close();
  const pop = await openRenderer(browser, store, 'popover', 450, 610);
  await pop.waitForSelector('.hero');
  assert.match(await pop.textContent('.hero-meta'), /期刊特刊/);
  await pop.click('#btnJournals');
  await pop.waitForFunction(() => window.completed.has('openSettings'));
  assert(calls.some(([method,pane]) => method === 'openSettings' && pane === 'journals'));
  await pop.close();
  store.savePreferences({custom_deadlines:[]});
}

async function testAppearance(browser, store) {
  const page = await openRenderer(browser, store, 'settings', 820, 600);
  await page.waitForSelector('.cat-row');
  await page.click('[data-pane="appearance"]');
  for (const mode of ['ink','glass','solid','season']) {
    await page.click('[data-art-mode="' + mode + '"]');
    await page.waitForSelector('html[data-art="'+mode+'"]');
    if (mode === 'solid') assert.equal(await page.locator('img').count(),0);
    if (mode === 'season') assert(await page.isVisible('#artPreview img[src$="frost.jpg"]'));
  }
  await page.click('[data-art-mode="daylight"]');
  await page.waitForSelector('html[data-light="night"]');
  await page.click('[data-phase="dawn"]');
  assert.equal(await page.getAttribute('#artPreview','data-light'), 'dawn');
  assert.equal(await page.getAttribute('html','data-light'), 'night');
  await page.click('[data-phase=""]');
  assert.deepEqual(await page.evaluate(() => [4,5,8,9,16,17,19,20].map(h => localPhase(new Date(2030,0,1,h).getTime()))),
    ['night','dawn','dawn','day','day','dusk','dusk','night']);
  await page.click('[data-scene-choice="winter"]');
  await page.waitForSelector('#artPreview img[src$="winter.jpg"]');
  assert(await page.isVisible('#verFoot img[src$="winter.jpg"]'));
  await page.waitForFunction(() => Array.from(document.images).every(image => image.naturalWidth > 0));
  assert.equal(await page.locator('.scene-tile').count(), 24);
  const pop = await openRenderer(browser, store, 'popover', 450, 610);
  await pop.waitForSelector('.hero img[src$="winter.jpg"]');
  assert(await pop.isVisible('.calendar-day img[src$="winter.jpg"]'));
  await page.click('[data-art-mode="minimal"]');
  await page.waitForSelector('html[data-art="minimal"]');
  assert.equal(await page.locator('img').count(),0);
  await pop.evaluate(() => window.ccfApi.getState().then(window.pushState));
  assert.equal(await pop.locator('img').count(),0);
  assert(await pop.isVisible('.calendar-day.plain'));
  const widget = await openRenderer(browser, store, 'widget', 375, 205);
  await widget.waitForSelector('.w-main-conf');
  assert.equal(await widget.locator('img').count(),0);
  await widget.close();
  await pop.close();
  await page.click('[data-art-mode="scenery"]');
  await page.waitForSelector('#artPreview img[src$="winter.jpg"]');
  await page.click('#autoScene');
  await page.waitForSelector('html[data-scene="auto"]');
  await page.close();
}


async function testDiscoveryCalendar(browser,store) {
  const previousFeed = store.issueFeed;
  const sample = {
    id:'issue:iotj:abc',journal_id:'NW-iotj',title:'校对 <专题>',deadline:'2030-01-01',
    url:'https://ieee-iotj.org/special-issues/',source:'iotj',discovered_at:'2030-01-01',
    previous:'2029-12-20',status:'open',
  };
  store.issueFeed = {sources:previousFeed.sources.map(s => ({...s,ok:true})),issues:[
    sample,{...sample,id:'issue:iotj:def',status:'check',title:'待复核',previous:''},
  ]};
  const page = await openRenderer(browser,store,'settings',804,600);
  await page.waitForSelector('.cat-row');
  await page.click('[data-pane="issues"]');
  assert.equal(await page.locator('.issue-row').count(),2);
  assert(await page.evaluate(() => ['.sidebar', '.nav', '.issue-row', '.issue-list', '.discovery-controls'].every(selector => {
    const region = document.querySelector(selector);
    return region.scrollWidth <= region.clientWidth + 1;
  })));
  assert(await page.isVisible('#verFoot .next-label'));
  await page.click('#showSources');
  assert(await page.isVisible('#sourceRows'));
  await page.click('#closeSources');
  await page.uncheck('#issueSync');
  await page.waitForFunction(() => !state.preferences.issue_sync);
  await page.click('#refreshIssues');
  await page.waitForFunction(() => window.completed.has('refreshIssues'));
  await page.click('[data-issue-scope="moved"]');
  assert.equal(await page.locator('.issue-row').count(),1);
  await page.click('[data-issue-action="follow"] svg');
  await page.waitForSelector('[data-issue-action="follow"][aria-pressed=true]');
  assert.equal(snapshot(store).filtered.filter(i => i.day).length,1);
  await page.click('[data-issue-action="star"]');
  await page.waitForSelector('[data-issue-action="star"][aria-pressed=true]');
  await page.click('[data-issue-action="ignore"]');
  await page.waitForSelector('.issue-row',{state:'detached'});
  assert.equal(snapshot(store).filtered.filter(i => i.day).length,0);
  await page.click('[data-issue-scope="muted"]');
  await page.click('[data-issue-action="ignore"]');
  await page.waitForSelector('.issue-row',{state:'detached'});
  assert.equal(snapshot(store).filtered.filter(i => i.day).length,1);
  await page.click('[data-pane="calendar"]');
  await page.click('[data-day="2030-01-01"]');
  assert.match(await page.textContent('#calDetails'), /仅日期/);
  assert.match(await page.textContent('#calDetails'), /校对 <专题>/);
  await page.emulateMedia({colorScheme:'dark'});
  await page.click('#calPrev'); // December 2029 spans six weeks.
  assert.equal(await page.locator('.month-day, .off-month').count(),42);
  assert(await page.evaluate(() => {
    const grid = document.querySelector('#calGrid');
    return grid.scrollHeight <= grid.clientHeight + 1 && grid.scrollWidth <= grid.clientWidth + 1;
  }));
  await page.click('#calToday');
  await page.click('[data-cal-view="year"]');
  assert.equal(await page.locator('.month-strip').count(),12);
  await page.click('[data-kind="issue"]');
  await page.click('#calExport');
  await page.waitForFunction(() => window.completed.has('exportCalendar'));
  assert(calls.some(([key,ids,period]) => key === 'exportCalendar' && ids.length === 1 && ids[0] === sample.id && period === '2030'));
  await page.click('[data-month="2030-01"]');
  await page.click('#calSubscribe');
  assert(await page.isVisible('#enableCalendar'));
  await page.click('[data-pane="journals"]');
  await page.fill('#journalSearch','IoTJ');
  await page.locator('[data-action="profile"]').first().click();
  await page.fill('[data-profile="source"]','ftp://example.org');
  await page.click('#saveProfile');
  assert.match(await page.textContent('#profileError'),/https/);
  await page.fill('[data-profile="source"]','https://example.org/source');
  await page.fill('[data-profile="submission"]','https://example.org/submit');
  await page.fill('[data-profile="scope"]','中文测试主题');
  await page.click('#saveProfile');
  await page.waitForSelector('#journalDialog',{state:'hidden'});
  assert.equal(store.preferences.journal_profiles['NW-iotj'].scope,'中文测试主题');
  await page.fill('#journalSearch','中文测试主题');
  await page.click('[data-action="submit"]');
  await page.click('[data-action="discover"]');
  assert.equal(await page.inputValue('#issueJournal'),'NW-iotj');
  assert(calls.some(([key,url]) => key==='openExternal' && url==='https://example.org/submit'));
  await page.click('[data-pane="reminders"]');
  await page.selectOption('#widgetLayout','issues');
  await page.focus('#widgetScale');
  await page.keyboard.press('End');
  await page.waitForFunction(() => state.preferences.widget_scale === 125 && state.preferences.widget_layout === 'issues');
  await page.close();
  const pop = await openRenderer(browser,store,'popover',450,610);
  await pop.waitForSelector('.hero-title');
  assert.match(await pop.textContent('.hero-date'),/2030-01-01 · 仅公布日期/);
  assert.doesNotMatch(await pop.textContent('.hero'),/NaN|undefined|未知/);
  await pop.click('.hero-title');
  assert.equal(await pop.locator('.timeline').count(),0);
  await pop.click('[data-action="journal"]');
  await pop.waitForFunction(() => window.completed.has('openSettings'));
  assert(calls.some(([key,pane]) => key === 'openSettings' && pane.pane === 'issues' && pane.journalId === sample.journal_id));
  await pop.close();
  const widget = await openRenderer(browser, store, 'widget',375,205);
  await widget.waitForSelector('.w-main-conf');
  assert.match(await widget.textContent('.w-big-num'), /今日/);
  assert.equal(await widget.textContent('.w-date'),'2030-01-01');
  await widget.close();
  store.issueFeed = previousFeed;
  store.savePreferences({issue_sync:true,ignored_issues:[],followed_journals:[],starred_ids:[],widget_layout:'standard',widget_scale:100});
}

async function testRapidChanges(browser,store) {
  const original = store.preferences;
  store.savePreferences({followed_journals:[],categories:[]});
  const page = await openRenderer(browser,store,'settings',804,600);
  try {
    await page.waitForSelector('.cat-row');
    await page.click('[data-pane="journals"]');
    const ids = await page.evaluate(() => {
      const pair = [...document.querySelectorAll('.journal-row')].slice(0,2);
      pair.forEach(row => row.querySelector('[data-action="follow"]').click());
      return pair.map(row => row.dataset.journal);
    });
    await page.waitForFunction(id => state.preferences.followed_journals.includes(id),ids[1]);
    assert.deepEqual(store.preferences.followed_journals,ids,'back-to-back follows must both persist');
    await page.click('[data-pane="filters"]');
    const categories = await page.evaluate(() => {
      const pair = [...document.querySelectorAll('[data-dom]')].slice(0,2);
      pair.forEach(el => el.click());
      return pair.map(el => el.dataset.dom);
    });
    await page.waitForFunction(id => state.preferences.categories.includes(id),categories[1]);
    assert.deepEqual(store.preferences.categories,categories,'back-to-back filters must both persist');
  } finally {
    await page.close();
    store.savePreferences(original);
  }
}

// A folder sync can publish another device's settings while a form is open.
// Drive that same renderer event using only the test's isolated store.
async function testExternalUpdates(browser, store) {
  const original = store.preferences;
  const paper = {
    id:'custom:editing',title:'会议初稿',deadline_ts:Date.UTC(2030,1,14,2)/1000,note:'原始备注',
  };
  const journal = {
    id:'journal:editing',title:'My Journal',abbr:'MJ',publisher:'',category:'',url:'',level:'未标注',source:'',
  };
  store.savePreferences({custom_deadlines:[paper],custom_journals:[journal],journal_profiles:{[journal.id]:{scope:'初始范围'}}});
  const page = await openRenderer(browser,store,'settings',804,600);
  const sync = async delta => {
    store.savePreferences(delta);
    await page.evaluate(async () => window.pushState(await window.ccfApi.getState()));
  };
  const saves = () => calls.filter(([method]) => method === 'savePreferences').length;
  const initial = saves();
  try {
    await page.waitForSelector('.cat-row');
    await page.click('[data-pane="deadlines"]');
    await page.click('[data-edit="custom:editing"]');
    await page.fill('#localNote','本机正在输入的备注');
    await sync({custom_deadlines:[]});
    await page.click('#saveDeadline');
    assert.equal(saves(), initial, 'stale editor must not recreate a deleted deadline');
    assert.equal(await page.inputValue('#localNote'), '本机正在输入的备注');
    assert.match(await page.textContent('#deadlineStatus'), /已.*变更|已.*删除/);
    await page.click('#cancelDeadline');

    await page.evaluate(() => window.showPane({pane:'deadlines',id:'paper'}));
    await page.fill('#localNote','会议延期备注');
    await sync({deadline_overrides:{paper:{note:'另一台设备填写的备注'}}});
    await page.click('#saveDeadline');
    assert.equal(saves(),initial,'stale override must not overwrite newer notes');
    assert.equal(store.preferences.deadline_overrides.paper.note,'另一台设备填写的备注');

    await page.click('[data-pane="journals"]');
    await page.click('[data-journal-scope="personal"]');
    await page.click('[data-action="edit"]');
    await page.fill('#journalAbbr','本机修改');
    await sync({custom_journals:[{...journal,title:'Updated Journal'}]});
    await page.click('#saveJournal');
    assert.equal(saves(),initial,'stale editor must not overwrite a renamed journal');
    assert.equal(await page.inputValue('#journalAbbr'),'本机修改');
    await page.click('#cancelJournal');
    await page.click('[data-action="profile"]');
    await page.fill('[data-profile="scope"]','本机范围');
    await sync({journal_profiles:{[journal.id]:{scope:'同步的方向'}}});
    await page.click('#saveProfile');
    assert.equal(saves(),initial,'stale journal profile must not overwrite newer details');
    assert.equal(await page.inputValue('[data-profile="scope"]'),'本机范围');
    await page.click('#cancelProfile');

    await page.click('[data-pane="filters"]');
    await page.fill('#chipKeywords input','未提交');
    await sync({ccf_levels:['B'],deadline_types:['Abstract Deadline'],include_no_ccf:false});
    assert(await page.isChecked('[data-ccf="B"]'));
    assert(!await page.isChecked('[data-ccf="A"]'));
    assert(!await page.isChecked('#chkNoCCF'));
    assert(!await page.isChecked('[data-dtype="Paper Submission"]'));
    assert.equal(await page.inputValue('#chipKeywords input'),'未提交');
    await page.click('[data-pane="reminders"]');
    await sync({notify_daily:false,notify_starred:true,notify_hour:18,notify_minute:45,
      widget_starred_only:true,theme:'light',art_mode:'minimal',remind_days_ahead:15,max_menu_items:7});
    assert(!await page.isChecked('#chkDaily'));
    assert(await page.isChecked('#chkStarNotify'));
    assert.equal(await page.inputValue('#inpTime'),'18:45');
    assert(!await page.isDisabled('#inpTime'));
    assert(await page.isDisabled('#selListStyle'));
    assert(await page.isChecked('#chkWidgetStar'));
    assert.equal(await page.inputValue('#selTheme'),'light');
    assert.equal(await page.inputValue('#inpDays'),'15');
    assert.equal(await page.inputValue('#inpMaxItems'),'7');
    assert.equal(saves(),initial,'a background sync must not write settings back');
  } finally {
    await page.close();
    store.savePreferences(original);
  }
}

async function testWidgetAndBar(browser, store) {
  for (const [size, width, height] of [['small',220,215], ['medium',375,205], ['large',375,390]]) {
    store.savePreferences({desktop_widget_size:size});
    const page = await openRenderer(browser, store, 'widget', width, height);
    await page.waitForSelector('.w-main-conf');
    assert(await page.evaluate(() => Array.from(document.querySelectorAll('#widget, .w-agenda'))
      .every(el => el.scrollHeight <= el.clientHeight + 1)), size + ' widget clipped');
    await page.emulateMedia({colorScheme:'dark'});
    for (const layout of ['standard','issues','compact']) {
      const clipped = await page.evaluate(async ({layout,size}) => {
        const state = await window.ccfApi.getState();
        const item = state.widgetItems[0];
        Object.assign(state.preferences, {desktop_widget_size:size, widget_layout:layout, widget_scale:125});
        state.widgetItems = Array.from({length:7},(_,i) => ({
          ...item,id:'issue:sample:' + i,day:'2030-01-01',journal_id:'NW-iotj',journal_name:'IEEE IoT-J',
          full_name:'Multi-Line Special Issue Title '.repeat(5),ccf:null,
        }));
        window.pushState(state);
        return [...document.querySelectorAll('#widget, .w-agenda, .w-col, .w-clock, .w-header')]
          .filter(el => el.scrollWidth > el.clientWidth + 1 || el.scrollHeight > el.clientHeight + 1)
          .map(el => ({name:el.className, box:[el.clientWidth,el.clientHeight], content:[el.scrollWidth,el.scrollHeight]}));
      }, {layout,size});
      assert.deepEqual(clipped, [], size + ' ' + layout + ' clipped at 125%');
    }
    await page.close();
  }
  const page = await openRenderer(browser, store, 'taskbar', 168, 32);
  await page.waitForSelector('#remain:not(:empty)');
  await page.waitForFunction(() => window.completed.has('resizeTaskbar'));
  assert(calls.some(([key, width]) => key === 'resizeTaskbar' && width > 0));
  await page.close();
}

// Exercise the actual file:// taskbar page using the small snapshot passed by
// stateFor(). Simulate the delay before Windows applies setBounds(), so the
// text must fit the old width while the requested width follows new content.
async function testTaskbarViewport(browser) {
  const url = pathToFileURL(path.join(__dirname, '..', 'src', 'renderer', 'taskbar.html')).href;
  const conference = {nowMs:now,preferences:{menubar_display_mode:'nameAndCountdown'},
    primary:fixture('taskbar','ACL',3)};
  const issue = {...conference,primary:{
    type:'Issue',day:'2030-01-01',conference:'IEEE IoT-J · Machine Learning for the Internet of Things and Digital Twins',
  }};
  for (const scale of [1,1.25,1.5,2]) {
    const page = await browser.newPage({viewport:{width:168,height:32},deviceScaleFactor:scale,
      timezoneId:'Asia/Shanghai',colorScheme:scale > 1.25 ? 'dark' : 'light'});
    page.on('pageerror', error => issues.push(error.message));
    page.on('console', msg => { if (msg.type() === 'error') issues.push(msg.text()); });
    await page.addInitScript(() => {
      window.widths = [];
      window.actions = [];
      window.ccfApi = {
        onStateUpdated(cb) { window.pushState = cb; },
        getState() { return new Promise(resolve => { window.finishInitial = resolve; }); },
        async resizeTaskbar(width) { window.widths.push(width); },
        async togglePopoverFromBar() { window.actions.push('toggle'); },
        async showBarContextMenu() { window.actions.push('menu'); },
      };
    });
    try {
      await page.goto(url);
      const push = data => page.evaluate(data => window.pushState(data),data);
      const visibleTime = async text => {
        const box = await page.locator('#remain').boundingBox();
        assert.equal(await page.textContent('#remain'),text);
        const {width,height} = page.viewportSize();
        assert(box && box.x >= 0 && box.width > 0 && box.x+box.width <= width && box.y >= 0 && box.y+box.height <= height,
          `countdown outside ${width}x${height} at ${scale}x: ${JSON.stringify(box)}`);
        assert(await page.locator('#remain').evaluate(el => {
          const rect = el.getBoundingClientRect();
          return document.elementFromPoint(rect.left + rect.width/2,rect.top + rect.height/2) === el;
        }), 'countdown covered or clipped');
      };
      await push(conference);
      await visibleTime('3天');
      assert.equal(await page.textContent('#conf'),'ACL');
      await push(issue);
      await visibleTime('今日截稿');
      assert.equal(await page.evaluate(() => window.widths.at(-1)),340);
      await page.evaluate(value => window.finishInitial(value),conference);
      await visibleTime('今日截稿');
      assert((await page.getAttribute('#bar','title')).includes(issue.primary.conference));

      await push({...conference,preferences:{menubar_display_mode:'iconOnly'}});
      assert.equal(await page.textContent('#conf'),'▲');
      assert(await page.isHidden('#remain'));
      assert.equal(await page.evaluate(() => window.widths.at(-1)),58);
      await page.setViewportSize({width:58,height:32});
      await push(issue);
      await visibleTime('今日截稿');
      assert.equal(await page.evaluate(() => window.widths.at(-1)),340,'same visible width must still request expansion');
      const priorRequests = await page.evaluate(() => window.widths.length);
      await page.setViewportSize({width:340,height:32});
      await page.waitForFunction(() => document.getElementById('conf').offsetWidth > 0);
      await push(issue);
      await page.evaluate(() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done))));
      assert.equal(await page.evaluate(() => window.widths.length),priorRequests,'a native resize must not trigger a feedback loop');
      await visibleTime('今日截稿');
      await page.click('#remain');
      await page.click('#bar',{button:'right'});
      await page.locator('.drag-grip').dispatchEvent('click');
      assert.deepEqual(await page.evaluate(() => window.actions),['toggle','menu']);

      await push({...conference,preferences:{menubar_display_mode:'countdownOnly'},
        primary:{...conference.primary,deadline_ts:now/1000+30}});
      await visibleTime('<1分');
      assert(await page.isHidden('#conf'));
      await push({...conference,primary:null,isUpdating:true});
      assert.equal(await page.textContent('#conf'),'同步中…');
      await push({...conference,primary:null});
      assert.equal(await page.textContent('#conf'),'CCF DDL');
      assert(await page.isHidden('#remain'));
      assert(await page.evaluate(() => window.widths.every(n => Number.isInteger(n) && n >= 58 && n <= 340)));
    } finally {
      await page.close();
    }
  }

  // A missing bridge or a temporary IPC failure must leave a readable fallback.
  const fallback = await browser.newPage({viewport:{width:168,height:32}});
  fallback.on('pageerror',error => issues.push(error.message));
  try {
    await fallback.goto(url);
    assert(await fallback.isVisible('#conf'));
    assert.match(await fallback.getAttribute('#bar','title'),/无法连接/);
    await fallback.addInitScript(() => {
      window.ccfApi = {
        onStateUpdated(cb) { window.pushState = cb; },
        async getState() { throw new Error('initial IPC unavailable'); },
        async resizeTaskbar() { throw new Error('native sizing unavailable'); },
      };
    });
    await fallback.reload();
    assert.equal(await fallback.textContent('#conf'),'CCF DDL');
    await fallback.evaluate(value => window.pushState(value),conference);
    assert.equal(await fallback.textContent('#remain'),'3天');
  } finally {
    await fallback.close();
  }
}

(async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-ui-'));
  let browser;
  try {
    const store = initialize(dir);
    browser = await chromium.launch();
    await testPopover(browser, store);
    await testSettings(browser, store);
    store.savePreferences({included_conferences:[]});
    await testJournals(browser, store);
    await testAppearance(browser, store);
    await testDiscoveryCalendar(browser,store);
    await testWidgetAndBar(browser, store);
    await testTaskbarViewport(browser);
    await testExternalUpdates(browser, store);
    await testRapidChanges(browser,store);
    assert.deepEqual(issues, []);
    console.log('Windows renderer UI tests passed');
  } finally {
    await browser?.close();
    fs.rmSync(dir, {recursive:true, force:true});
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
