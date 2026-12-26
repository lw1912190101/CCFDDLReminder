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
      case 'getState': return snapshot(store);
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

async function testWidgetAndBar(browser, store) {
  store.savePreferences({included_conferences:[]});
  for (const [size, width, height] of [['small',220,215], ['medium',375,205], ['large',375,390]]) {
    store.savePreferences({desktop_widget_size:size});
    const page = await openRenderer(browser, store, 'widget', width, height);
    await page.waitForSelector('.w-main-conf');
    assert(await page.evaluate(() => Array.from(document.querySelectorAll('#widget, .w-agenda'))
      .every(el => el.scrollHeight <= el.clientHeight + 1)), size + ' widget clipped');
    await page.close();
  }
  const page = await openRenderer(browser, store, 'taskbar', 168, 32);
  await page.waitForSelector('#remain:not(:empty)');
  await page.waitForFunction(() => window.completed.has('resizeTaskbar'));
  assert(calls.some(([key, width]) => key === 'resizeTaskbar' && width > 0));
  await page.close();
}

(async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-ui-'));
  let browser;
  try {
    const store = initialize(dir);
    browser = await chromium.launch();
    await testPopover(browser, store);
    await testSettings(browser, store);
    await testWidgetAndBar(browser, store);
    assert.deepEqual(issues, []);
    console.log('Windows renderer UI tests passed');
  } finally {
    await browser?.close();
    fs.rmSync(dir, {recursive:true, force:true});
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
