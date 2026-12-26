'use strict';

// 在普通 Node 中执行实际 main.js 和 preload.js。只模拟 Electron 与网络边界。
const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const { createRequire } = require('node:module');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const { DataStore } = require('../src/store');
const { version } = require('../package.json');

require('./features');

const src = path.resolve(__dirname, '../src');
const load = createRequire(path.join(src, 'main.js'));
const idle = () => new Promise(resolve => setImmediate(resolve));

function sampleRSS() {
  const date = hours => new Date(Date.now() + hours * 3600000).toISOString().slice(0, 19).replace('T', ' ');
  const entry = (id, type, hours) => `<item>
    <title>CONF 2099 ${type}</title><guid>${id}</guid>
    <description>Test Conference
Category: 人工智能 (AI)
CCF A, CORE A*
Deadline (UTC): ${date(hours)}</description>
  </item>`;
  return '<rss><channel>' + entry('abstract', 'Abstract Deadline', -24)
    + entry('paper', 'Deadline', 90) + entry('notice', 'Notification', 240) + '</channel></rss>';
}

function startApp(dir, displays) {
  const state = {
    windows: {}, online: false, secondary: true, requests: [], notifications: [],
    badgeDraws: 0, openError: '', confirm: false, timers: new Map(), warnings: [],
  };
  const ipcMain = new EventEmitter();
  const handlers = new Map();
  ipcMain.handle = (channel, callback) => handlers.set(channel, callback);

  class LocalStore extends DataStore {
    constructor(baseDir) {
      assert.equal(baseDir, dir);
      super(baseDir);
    }
    async refreshIssues() {
      state.issueChecks = (state.issueChecks || 0) + 1;
      this.meta.lastIssueCheck = new Date().toISOString();
      return {ok:true};
    }
    async _httpGet(url, headers) {
      state.requests.push({ url, headers });
      if (headers['If-None-Match'] === '"fixture"') return { statusCode: 304, headers: {} };
      return { statusCode: 200, headers: { etag: '"fixture"' }, body: sampleRSS() };
    }
  }

  class BrowserWindow extends EventEmitter {
    constructor(options) {
      super();
      this.rect = options;
      this.visible = options.show !== false;
      this.inactiveShows = 0;
      this.webContents = new EventEmitter();
      this.webContents.owner = this;
      this.webContents.isLoadingMainFrame = () => false;
      this.webContents.executeJavaScript = async () => {
        state.badgeDraws++;
        return 'mock-image';
      };
    }
    static fromWebContents(sender) { return sender.owner; }
    getBounds() { return this.rect; }
    getPosition() { return [this.rect.x, this.rect.y]; }
    setBounds(rect) { Object.assign(this.rect, rect); }
    getSize() { return [this.rect.width, this.rect.height]; }
    setPosition(x, y) { this.setBounds({ x, y }); }
    isDestroyed() { return !!this.destroyed; }
    isVisible() { return this.visible; }
    hide() { this.visible = false; }
    show() { this.visible = true; }
    showInactive() { this.visible = true; this.inactiveShows++; }
    close() { this.visible = false; this.destroyed = true; this.emit('closed'); }
    destroy() { this.close(); }
    focus() {}
    setAlwaysOnTop(flag, level) { this.top = flag && level; }
    setVisibleOnAllWorkspaces() {}
    async loadFile(file) {
      state.windows[path.basename(file, '.html')] = this;
      const ipcRenderer = new EventEmitter();
      const event = { sender: this.webContents };
      ipcRenderer.invoke = async (channel, ...args) => {
        assert(handlers.has(channel), '未注册的 IPC 通道 ' + channel);
        return structuredClone(await handlers.get(channel)(event, ...structuredClone(args)));
      };
      ipcRenderer.send = (channel, ...args) => ipcMain.emit(channel, event, ...args);
      this.webContents.send = (channel, data) => ipcRenderer.emit(channel, {}, structuredClone(data));
      const contextBridge = { exposeInMainWorld: (name, value) => { this[name] = value; } };
      execute('preload.js', { contextBridge, ipcRenderer }, { addEventListener: this.on.bind(this) });
      queueMicrotask(() => this.webContents.emit('did-finish-load'));
    }
  }

  class Tray extends EventEmitter {
    constructor() { super(); state.tray = this; }
    popUpContextMenu(menu) { state.menu = menu; }
    isDestroyed() { return false; }
    setImage() {}
    setToolTip() {}
    getBounds() { return { x: 1750, y: 1050, width: 16, height: 16 }; }
  }

  class Notification extends EventEmitter {
    static isSupported() { return true; }
    constructor(options) { super(); this.options = options; }
    show() { state.notifications.push(this.options); }
  }

  const screen = new EventEmitter();
  const display = x => ({
    bounds: { x, y: 0, width: 1920, height: 1080 },
    workArea: { x, y: 0, width: 1920, height: 1040 },
  });
  screen.getPrimaryDisplay = screen.getDisplayNearestPoint = () => displays?.[0] || display(0);
  screen.getAllDisplays = () => displays || (state.secondary ? [display(0), display(-1920)] : [display(0)]);
  const app = Object.assign(new EventEmitter(), {
    whenReady: () => Promise.resolve(), requestSingleInstanceLock: () => true,
    getPath: () => dir, getVersion: () => version, setAppUserModelId() {},
  });
  const icon = {
    resize: () => icon, isEmpty: () => false, getSize: () => ({width:900,height:600}),
    toJPEG: () => fs.readFileSync(path.join(src,'../assets/Landscapes/karst.jpg')),
  };
  const electron = {
    app, screen, BrowserWindow, Tray, Notification, ipcMain,
    Menu: { buildFromTemplate: entries => entries },
    nativeImage: { createFromDataURL: () => icon, createFromPath: () => icon, createEmpty: () => icon },
    nativeTheme: new EventEmitter(), powerMonitor: new EventEmitter(),
    net: { isOnline: () => state.online },
    clipboard: { writeText: text => { state.copied = text; } },
    shell: { openPath: async file => {
      state.opened = fs.readFileSync(file, 'utf8');
      return state.openError;
    } },
    dialog: {
      showSaveDialog: async (_, options) => ({ filePath: path.join(dir, 'out-' + options.defaultPath) }),
      showOpenDialog: async (_, options) => ({ filePaths:[options.title === '选择本机背景图片'
        ? path.join(src,'../assets/Landscapes/karst.jpg') : path.join(dir, 'out-preferences.json')] }),
      showMessageBox: async () => ({ response: state.confirm ? 1 : 0 }),
    },
  };

  function execute(file, bindings, window) {
    const filename = path.join(src, file);
    vm.runInNewContext(fs.readFileSync(filename, 'utf8'), {
      __dirname: src, window,
      require(name) {
        if (name === 'electron') return bindings;
        if (name === './store') return { DataStore: LocalStore };
        return load(name);
      },
      console: { ...console, warn: (...args) => state.warnings.push(args.join(' ')) },
      setInterval: (fn, ms) => state.timers.set(ms, fn),
      setTimeout() {}, // 不自动触发延迟的软件更新检查。
    }, { filename });
  }
  execute('main.js', electron);
  return { state, electron };
}

function assertInside(bar, workArea) {
  const { x, y, width, height } = bar.getBounds();
  const message = JSON.stringify({ x, y, width, height, workArea });
  assert(x >= workArea.x && x + width <= workArea.x + workArea.width, message);
  assert(y >= workArea.y && y + height <= workArea.y + workArea.height, message);
}

function bottomDisplay(scaleFactor = 1, inset = 48) {
  const bounds = { x: 0, y: 0, width: Math.round(1920 / scaleFactor), height: Math.round(1080 / scaleFactor) };
  return { bounds, workArea: { ...bounds, height: bounds.height - inset }, scaleFactor };
}

async function startBarTest(t, displays, preferences = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-bar-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  new DataStore(dir).savePreferences({ notify_daily: false, ...preferences });
  const { state, electron } = startApp(dir, displays);
  await idle();
  return { state, electron, api: state.windows.popover.ccfApi };
}

test('Win11 胶囊首次出现及变宽后均在任务栏上方，兼容缩放、自动隐藏与侧边任务栏', async t => {
  const displays = [bottomDisplay()];
  const { state, electron, api } = await startBarTest(t, displays);
  const bar = state.windows.taskbar;
  assertInside(bar, displays[0].workArea);
  assert(bar.isVisible() && bar.inactiveShows > 0);
  assert.equal(bar.rect.focusable, false);
  assert.equal(bar.top, 'floating');
  const side = bottomDisplay(1, 0);
  side.workArea.x += 64;
  side.workArea.width -= 64;
  const top = bottomDisplay(1, 48);
  top.workArea.y += 48;
  for (const display of [bottomDisplay(1.25), bottomDisplay(1.5), bottomDisplay(2),
    bottomDisplay(1, 40), bottomDisplay(1, 0), side, top]) {
    displays[0] = display;
    electron.screen.emit('display-metrics-changed');
    const right = bar.rect.x + bar.rect.width;
    for (const width of [58, 340, 123]) {
      await bar.ccfApi.resizeTaskbar(width);
      assertInside(bar, display.workArea);
      assert.equal(bar.rect.x + width, right);
    }
  }
  assert.equal((await api.getState()).preferences.taskbar_bar_x, null);
});

test('Win11 旧坐标、手动拖入任务栏、外屏拔插及唤醒后能找回胶囊', async t => {
  const primary = bottomDisplay();
  const external = bottomDisplay(1.5);
  for (const area of [external.bounds, external.workArea]) Object.assign(area, { x: -1280, y: -100 });
  const displays = [primary, external];
  const { state, electron, api } = await startBarTest(t, displays, {
    taskbar_bar_x: 1450, taskbar_bar_y: 1040, // 3.0.2 位于任务栏内
  });
  const bar = state.windows.taskbar;
  assertInside(bar, primary.workArea);
  bar.emit('will-move');
  bar.setPosition(-215, 580);
  bar.emit('moved');
  assertInside(bar, external.workArea);
  const saved = (await api.getState()).preferences;
  assert.equal(saved.taskbar_bar_y, bar.rect.y);
  assert.equal(saved.taskbar_bar_x, bar.rect.x);
  await bar.ccfApi.resizeTaskbar(340);
  assertInside(bar, external.workArea);
  displays.pop();
  electron.screen.emit('display-removed');
  assertInside(bar, primary.workArea);
  displays.push(external);
  electron.screen.emit('display-added');
  assertInside(bar, external.workArea);
  for (const event of ['resume', 'unlock-screen']) {
    bar.hide();
    bar.setPosition(50000, -100);
    electron.powerMonitor.emit(event);
    assert(bar.isVisible());
    assertInside(bar, external.workArea);
  }
  bar.hide();
  await api.resetTaskbarBarPosition();
  assert(bar.isVisible());
  assertInside(bar, primary.workArea);
});

test('Win11 自动隐藏任务栏弹出时，主屏旧位置和副屏拖动均保留底部空间', async t => {
  const primary = bottomDisplay(1, 2);
  const external = bottomDisplay(1.25, 0);
  external.bounds.x = external.workArea.x = 1920;
  const { state } = await startBarTest(t, [primary, external], { taskbar_bar_x: 1350, taskbar_bar_y: 1040 });
  const bar = state.windows.taskbar;
  assertInside(bar, { ...primary.workArea, height: primary.bounds.height - 48 });
  bar.emit('will-move');
  bar.setPosition(2000, external.bounds.height - 33);
  bar.emit('moved');
  assertInside(bar, { ...external.workArea, height: external.bounds.height - 48 });
});

test('Win11 显式关闭后不自动复活，托盘找回可重新开启，旧窗口事件不影响新窗口', async t => {
  const displays = [bottomDisplay()];
  const { state, electron, api } = await startBarTest(t, displays);
  const old = state.windows.taskbar;
  await api.savePreferences({ taskbar_bar_enabled: false });
  electron.screen.emit('display-metrics-changed');
  electron.powerMonitor.emit('resume');
  electron.powerMonitor.emit('unlock-screen');
  assert.equal(state.windows.taskbar, old);
  assert(!old.isVisible());
  state.tray.emit('right-click');
  const recover = state.menu.find(item => item.id === 'recover-taskbar-bar');
  assert(recover && recover.enabled !== false);
  recover.click();
  await idle();
  const current = state.windows.taskbar;
  assert.notEqual(current, old);
  assert(current.isVisible());
  assertInside(current, displays[0].workArea);
  assert.equal((await api.getState()).preferences.taskbar_bar_enabled, true);
  old.emit('closed');
  old.webContents.emit('did-finish-load');
  await current.ccfApi.resizeTaskbar(201);
  assert.equal(current.rect.width, 201);
  assert(!old.isVisible());
  const shown = current.inactiveShows;
  state.timers.get(60000)();
  assert.equal(current.inactiveShows, shown, '每分钟刷新不能重复弹出窗口');
});

test('胶囊渲染进程退出可自动重建一次，连续异常时允许手动找回', async t => {
  const { state, api } = await startBarTest(t, [bottomDisplay()]);
  const crash = win => win.webContents.emit('render-process-gone', {}, { reason: 'crashed' });
  const first = state.windows.taskbar;
  crash(first);
  await idle();
  const second = state.windows.taskbar;
  assert(first.isDestroyed() && second.isVisible());
  crash(second);
  await idle();
  assert.equal(state.windows.taskbar, second);
  assert(second.isDestroyed());
  await api.resetTaskbarBarPosition();
  await idle();
  assert(state.windows.taskbar.isVisible());
});

test('Windows 主进程与预加载桥的离线启动、恢复、提醒和导出', async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ccfddl-ipc-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  new DataStore(dir).savePreferences({
    notify_daily: false, desktop_widget_enabled: true, desktop_widget_x: -1800, desktop_widget_y: 100,
    taskbar_bar_x: 50000, taskbar_bar_y: -100,
  });
  const { state, electron } = startApp(dir);
  await idle();
  const { taskbar, widget, popover } = state.windows;
  const initial = await popover.ccfApi.getState();
  assert.equal(state.requests.length, 0);
  assert(initial.usingBaseline && initial.catalog.length > 0);
  assert(taskbar.rect.x >= 0 && taskbar.rect.x + taskbar.rect.width <= 1920);
  assert.equal(widget.rect.x, -1800);
  state.secondary = false;
  electron.screen.emit('display-removed');
  assert(widget.rect.x >= 0 && widget.rect.x + widget.rect.width <= 1920);
  await taskbar.ccfApi.resizeTaskbar(142);
  await popover.ccfApi.resizeTaskbar(210); // 其他窗口不能改变任务栏宽度。
  assert.equal(taskbar.rect.width, 142);
  await taskbar.ccfApi.togglePopoverFromBar();
  assert(popover.isVisible());
  await popover.ccfApi.hidePopover();
  assert(!popover.isVisible());

  await popover.ccfApi.openSettings('catalog');
  const api = state.windows.settings.ccfApi;
  let pane;
  const unsubscribe = api.onSwitchPane(request => { pane = request; });
  await popover.ccfApi.openSettings('journals');
  assert.equal(pane, 'journals');
  assert.equal((await api.getState()).journals.length, 363);
  assert.equal((await widget.ccfApi.getState()).journals, undefined);
  await popover.ccfApi.openSettings({ pane: 'deadlines', id: 'paper' });
  unsubscribe();
  assert.deepEqual(pane, { pane: 'deadlines', id: 'paper' });
  await api.resetWidgetPosition();
  await api.resetTaskbarBarPosition();
  const { preferences } = await api.getState();
  assert.equal(preferences.desktop_widget_x, null);
  assert.equal(preferences.taskbar_bar_x, null);

  state.online = true;
  popover.emit('online');
  await idle();
  assert.equal(state.requests.length, 1);
  assert.equal(state.issueChecks,1);
  await api.refreshIssues();
  assert.equal(state.issueChecks,2);
  assert.equal((await popover.ccfApi.localService('chooseFolder')).ok,false);
  const snapshot = await api.getState();
  assert(!snapshot.usingBaseline);
  assert.deepEqual(snapshot.items.map(x => x.id), ['abstract', 'paper', 'notice']);
  assert.deepEqual(snapshot.filtered.map(x => x.id), ['paper']);
  const draws = state.badgeDraws;
  assert(draws > 0);
  state.timers.get(60000)();
  await idle();
  assert.equal(state.badgeDraws, draws, '相同倒计时应复用托盘图标');

  const entry = { id: 'custom:abc', journal_id: 'AI-pami', title: 'TPAMI · 申请', note: '测试', deadline_ts: Math.floor(Date.now() / 1000) + 3500 };
  await api.savePreferences({ theme: 'dark', custom_deadlines: [entry], notify_starred: true });
  await api.toggleStar(entry.id);
  assert.equal(state.notifications.length, 1);
  assert.match(state.notifications[0].body, /期刊特刊/);
  electron.powerMonitor.emit('resume');
  await idle();
  assert.equal(state.notifications.length, 1, '唤醒后不重复通知');
  assert.equal((await widget.ccfApi.getState()).widgetItems[0].id, entry.id);

  assert((await api.exportPreferences()).ok);
  await api.savePreferences({ theme: 'light' });
  assert((await api.importPreferences()).canceled);
  assert.equal(electron.nativeTheme.themeSource, 'light');
  state.confirm = true;
  assert((await api.importPreferences()).ok);
  assert.equal(electron.nativeTheme.themeSource, 'dark');
  assert.equal((await api.exportBatchICS('starred')).count, 1);
  assert.match(fs.readFileSync(path.join(dir, 'out-CCFDDL-Starred.ics'), 'utf8'), /申请/);
  assert.equal((await api.exportBatchICS('filtered')).count, 2);
  const paper = snapshot.filtered[0];
  assert(await api.exportICS(paper));
  assert.match(state.opened, /BEGIN:VEVENT/);
  state.openError = 'simulated shell error';
  assert.equal(await api.exportICS(paper), false);
  assert.match(state.warnings.at(-1), /simulated shell error/);
  const period = require('../src/renderer/format').eventDay(paper).slice(0,7);
  const exported = await api.exportCalendar([paper.id],period);
  assert.equal(exported.count,1);
  assert(!(await api.exportCalendar(['paper'],'../etc/passwd')).ok);
  await api.copySummary(paper);
  assert.match(state.copied, /UTC/);
  assert.equal((await api.localService('choosePhoto')).ok,true);
  assert.equal((await api.getState()).preferences.art_mode,'photo');
  assert.match(await api.photo(),/^data:image\/jpeg;base64,/);
  assert((await api.exportPreferences()).ok);
  const transfer = JSON.parse(fs.readFileSync(path.join(dir,'out-preferences.json'),'utf8'));
  assert.equal(transfer.art_mode,'scenery');
  assert(!JSON.stringify(transfer).includes('base64'));
  assert((await api.localService('clearPhoto')).ok);
  assert.equal(await api.photo(),'');
  assert((await api.localService('backupNow')).ok);
  assert((await api.getState()).transfer.backups.some(name => name.includes('-manual-')));
  assert((await api.localService('enableCalendar')).ok);
  assert((await api.localService('copyCalendar')).ok);
  assert.match(state.copied,/^http:\/\/127\.0\.0\.1:/);
  assert.match(await (await fetch(state.copied)).text(),/申请/);
  assert((await api.localService('disableCalendar')).ok);
});
