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

function startApp(dir) {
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
      this.webContents = new EventEmitter();
      this.webContents.owner = this;
      this.webContents.executeJavaScript = async () => {
        state.badgeDraws++;
        return 'mock-image';
      };
    }
    static fromWebContents(sender) { return sender.owner; }
    getBounds() { return this.rect; }
    setBounds(rect) { Object.assign(this.rect, rect); }
    getSize() { return [this.rect.width, this.rect.height]; }
    setPosition(x, y) { this.setBounds({ x, y }); }
    isDestroyed() { return false; }
    isVisible() { return this.visible; }
    hide() { this.visible = false; }
    show() { this.visible = true; }
    showInactive() { this.visible = true; }
    close() { this.emit('closed'); }
    focus() {}
    setAlwaysOnTop() {}
    setVisibleOnAllWorkspaces() {}
    loadFile(file) {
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
  screen.getPrimaryDisplay = screen.getDisplayNearestPoint = () => display(0);
  screen.getAllDisplays = () => state.secondary ? [display(0), display(-1920)] : [display(0)];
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
