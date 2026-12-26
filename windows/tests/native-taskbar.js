'use strict';

// node tests/native-taskbar.js — Windows + 本项目的 Electron，无需 Playwright 浏览器。
// 使用独立进程、临时配置与离线样例；只读取倒计时条自身的合成画面。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { setTimeout: delay } = require('node:timers/promises');

function newProfile(parent) {
  const dir = fs.mkdtempSync(path.join(parent, 'ccfddl-native-'));
  fs.writeFileSync(path.join(dir, 'preferences.json'), JSON.stringify({
    auto_check_updates: false, issue_sync: false, notify_daily: false, notify_starred: false,
    included_conferences: ['CCFDDL_NATIVE_FIXTURE_ONLY'],
    custom_deadlines: [{ id: 'custom:test', title: 'CCF 测试', note: '', deadline_ts: Date.now() / 1000 + 7200 }],
  }));
  return dir;
}

function launch() {
  const dir = newProfile(os.tmpdir());
  try {
    const env = { ...process.env, CCFDDL_TEST_PROFILE: dir };
    delete env.ELECTRON_RUN_AS_NODE;
    const child = spawnSync(require('electron'), [
      '--user-data-dir=' + dir, '--disable-background-networking', '--host-resolver-rules=MAP * ~NOTFOUND', __filename,
    ], { env, timeout: 60000, stdio: 'inherit' });
    if (child.error) throw child.error;
    assert.equal(child.status, 0, 'Electron 原生倒计时条回归失败');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true, maxRetries: 6, retryDelay: 200 });
  }
}

async function waitFor(label, check) {
  const end = Date.now() + 10000;
  do {
    const result = await check();
    if (result) return result;
    await delay(75);
  } while (Date.now() < end);
  assert.fail('等待超时 ' + label);
}

async function run({ app, BrowserWindow, Tray, screen, session }, dir) {
  assert(dir && path.basename(dir).startsWith('ccfddl-native-'));
  app.setPath('userData', dir);
  app.setPath('sessionData', dir);
  app.commandLine.appendSwitch('disable-background-networking');
  await app.whenReady();
  session.defaultSession.webRequest.onBeforeRequest((details, done) => {
    done({ cancel: /^(https?|wss?):/i.test(details.url) });
  });
  const { DataStore } = require('../src/store');
  DataStore.prototype.isDataStale = () => false;
  DataStore.prototype.issuesDue = () => false;
  DataStore.prototype._httpGet = async () => { throw new Error('测试禁止联网'); };

  // 捕获本进程的原生托盘。触发真正的右键回调，但不弹出系统菜单或操作鼠标。
  let tray;
  const on = Tray.prototype.on;
  Tray.prototype.on = function (event, callback) {
    if (event === 'right-click') tray = this;
    return on.call(this, event, callback);
  };
  require('../src/main');
  const find = page => BrowserWindow.getAllWindows().find(win =>
    !win.isDestroyed() && win.webContents.getURL().endsWith('/' + page + '.html'));
  const panel = await waitFor('popover', () => find('popover'));
  const call = js => panel.webContents.executeJavaScript('window.ccfApi.' + js);
  const area = screen.getPrimaryDisplay().workArea;

  async function verifyBar() {
    const win = await waitFor('taskbar', () => find('taskbar'));
    await waitFor('倒计时条显示', () => win.isVisible() && win.webContents.executeJavaScript(`
      document.querySelector('#conf')?.textContent === 'CCF 测试' &&
      document.querySelector('#remain')?.getBoundingClientRect().width > 0 &&
      document.querySelector('#bar')?.getBoundingClientRect().right <= innerWidth + 1
    `));
    assert(win.isAlwaysOnTop() && !win.isMinimized(), '倒计时条必须置顶且未最小化');
    const bounds = win.getBounds();
    const { x, y, width, height } = bounds;
    const right = area.x + area.width - x - width;
    const bottom = area.y + area.height - y - height;
    assert(width > 0 && height > 0 && x >= area.x && y >= area.y &&
      right >= 0 && right < area.width / 2 && bottom >= 0 && bottom < area.height / 2,
      '倒计时条应完全位于主屏工作区右下角 ' + JSON.stringify({ area, bounds }));
    await waitFor('非空渲染', async () => {
      const pixels = (await win.webContents.capturePage()).toBitmap();
      let low = 255, high = 0;
      for (let i = 0; i < pixels.length; i += 4) {
        if (pixels[i + 3] < 128) continue;
        low = Math.min(low, pixels[i + 1]);
        high = Math.max(high, pixels[i + 1]);
      }
      return high - low > 30;
    });
    return win;
  }

  const first = await verifyBar();
  await call('savePreferences({ taskbar_bar_enabled:false })');
  await waitFor('关闭', () => first.isDestroyed());
  await call('savePreferences({ taskbar_bar_enabled:true })');
  const second = await verifyBar();
  await call('savePreferences({ taskbar_bar_enabled:false, taskbar_bar_x:12, taskbar_bar_y:12 })');
  await waitFor('再次关闭', () => second.isDestroyed());
  assert(tray, '尚未注册托盘右键菜单');
  let menu;
  Object.defineProperty(tray, 'popUpContextMenu', { value: value => { menu = value; } });
  tray.emit('right-click');
  const recover = menu?.getMenuItemById('recover-taskbar-bar');
  assert(recover?.enabled, '关闭后仍需支持从托盘找回');
  recover.click();
  const final = await verifyBar();
  const prefs = (await call('getState()')).preferences;
  assert(prefs.taskbar_bar_enabled && prefs.taskbar_bar_x === null && prefs.taskbar_bar_y === null);
  console.log('通过 Windows 原生倒计时条显示、置顶、工作区、开关与托盘找回测试');
  const { x, y, width, height } = final.getBounds();
  const scale = Math.round(screen.getPrimaryDisplay().scaleFactor * 100);
  return `工作区 ${area.width} × ${area.height}，缩放 ${scale}%\n胶囊 ${width} × ${height}，位置 (${x}, ${y})`;
}

async function startTest(electron) {
  const { app, dialog } = electron;
  const title = 'CCF 倒计时条自检 ' + app.getVersion();
  try {
    // 自检便携包只写到 NSIS 本次运行的临时解压目录，退出时整个目录由启动器回收。
    const dir = app.isPackaged ? newProfile(process.resourcesPath) : process.env.CCFDDL_TEST_PROFILE;
    if (!app.isPackaged) assert.equal(app.commandLine.getSwitchValue('user-data-dir'), dir);
    const summary = await run(electron, dir);
    if (app.isPackaged) await dialog.showMessageBox({
      type: 'info', title, message: '窗口位置、置顶、内容渲染和托盘找回通过',
      detail: '请查看主屏右下角是否能看到「CCF 测试」倒计时。\n\n' + summary +
        '\n\n本次使用独立测试数据，结束后测试胶囊会消失。',
      buttons: ['结束自检'],
    });
    app.exit(0);
  } catch (error) {
    console.error(error);
    if (app.isPackaged) dialog.showErrorBox(title, '自检未通过\n' + error.message);
    app.exit(1);
  }
}

if (process.platform !== 'win32') {
  console.log('跳过 Windows 原生倒计时条测试，当前平台 ' + process.platform);
} else if (!process.versions.electron) {
  launch();
} else {
  startTest(require('electron'));
}
