'use strict';

const fs = require('fs');
const path = require('path');
const {
  app,
  BrowserWindow,
  Tray,
  Menu,
  ipcMain,
  nativeImage,
  nativeTheme,
  Notification,
  screen,
  shell,
  clipboard,
  dialog,
  net,
  powerMonitor,
} = require('electron');

const parser = require('./parser');
const { displayName, eventDay, eventRemaining, eventUrgency, dateKey, daysApart } = require('./renderer/format');
const { setupLocalServices } = require('./local-services');
const { DataStore } = require('./store');

const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
}

let store = null;
let tray = null;
let popoverWin = null;
let settingsWin = null;
let taskbarBarWin = null;
let widgetWin = null;
let isQuitting = false;

const WIDGET_SIZES = {
  small: { width: 220, height: 215 },
  medium: { width: 375, height: 205 },
  large: { width: 375, height: 390 },
};

function appVersion() {
  return app.getVersion() || require('../package.json').version;
}

// 桌面小组件与任务栏只需当前摘要，不重复传送完整会议库和历史时间线。
function stateFor(win, snap) {
  if (win === taskbarBarWin || win === widgetWin) {
    const { primary, nowMs, isUpdating, preferences, deadlineTypeLabels, widgetItems } = snap;
    const { art_mode, art_scene, desktop_widget_size, menubar_display_mode, theme, widget_scale, widget_opacity, widget_layout } = preferences;
    return {
      primary, nowMs, isUpdating, deadlineTypeLabels,
      photoVersion:snap.photoVersion,
      preferences: { art_mode, art_scene, desktop_widget_size, menubar_display_mode, theme, widget_scale, widget_opacity, widget_layout },
      widgetItems: win === widgetWin ? widgetItems : [],
    };
  }
  return snap;
}

function broadcastState() {
  if (!store) return;
  const snap = store.getSnapshot(appVersion());
  for (const win of [popoverWin, settingsWin, taskbarBarWin, widgetWin]) {
    if (win && !win.isDestroyed() && (win !== popoverWin || win.isVisible())) {
      win.webContents.send('ccf:stateUpdated', stateFor(win, snap));
    }
  }
  updateTrayPresentation(snap);
}

// MARK: - 动态托盘图标（含倒计时数字徽章）与悬停提示

let trayRevision = 0;
let trayBadgeKey = null;
let defaultTrayIcon = null;
async function updateTrayPresentation(snap) {
  const revision = ++trayRevision;
  if (!tray || tray.isDestroyed()) return;
  const primary = snap.primary;
  const topList = (snap.upcoming.length ? snap.upcoming : snap.filtered).slice(0, 3);
  if (topList.length) {
    const lines = topList.map((it) => {
      const tag = it.ccf && it.ccf.ccf ? `[${it.ccf.ccf}] ` : '';
      const tLabel = parser.deadlineTypeLabel(it);
      return `${tag}${displayName(it)} (${tLabel}) · ${eventRemaining(it,snap.nowMs)}`;
    });
    tray.setToolTip(`CCF 会议截止提醒\n${lines.join('\n')}`);
  } else {
    tray.setToolTip('CCF 会议截止提醒 · 左键打开面板');
  }

  // 通过现有渲染进程 Canvas 绘制高分动态数字徽章托盘图标（无需原生 C++ 依赖）
  const hostWin = (taskbarBarWin && !taskbarBarWin.isDestroyed())
    ? taskbarBarWin
    : (popoverWin && !popoverWin.isDestroyed() ? popoverWin : null);

  const mode = snap.preferences.menubar_display_mode || 'nameAndCountdown';
  if (!primary || !hostWin || mode === 'iconOnly') {
    if (trayBadgeKey !== null && defaultTrayIcon) {
      tray.setImage(defaultTrayIcon);
      trayBadgeKey = null;
    }
    return;
  }

  const sec = Math.max(0, Math.floor((primary.deadline_ts || 0) - snap.nowMs / 1000));
  const days = primary.day ? daysApart(dateKey(snap.nowMs),primary.day) : Math.floor(sec / 86400);
  const hours = Math.floor(sec / 3600);
  const badgeText = primary.day ? (days > 99 ? '99+' : String(days)) : hours < 1 ? (sec < 60 ? '<1m' : Math.floor(sec / 60) + 'm') : days >= 1 ? (days > 99 ? '99+' : `${days}`) : `${Math.max(1, hours)}h`;
  const urgency = eventUrgency(primary,snap.nowMs);
  const bg = urgency === 'critical' || urgency === 'expired'
    ? '#b83b24'
    : (urgency === 'soon' ? '#b55211' : '#095f55');
  const key = badgeText + bg;
  if (trayBadgeKey === key) return;

  try {
    const dataUrl = await hostWin.webContents.executeJavaScript(`(() => {
      const c = document.createElement('canvas');
      c.width = 64; c.height = 64;
      const ctx = c.getContext('2d');
      ctx.fillStyle = ${JSON.stringify(bg)};
      const r = 16;
      ctx.beginPath();
      ctx.moveTo(r, 4); ctx.lineTo(60 - r, 4); ctx.quadraticCurveTo(60, 4, 60, 4 + r);
      ctx.lineTo(60, 60 - r); ctx.quadraticCurveTo(60, 60, 60 - r, 60);
      ctx.lineTo(r, 60); ctx.quadraticCurveTo(4, 60, 4, 60 - r);
      ctx.lineTo(4, 4 + r); ctx.quadraticCurveTo(4, 4, r, 4);
      ctx.closePath(); ctx.fill();
      ctx.fillStyle = '#FFFFFF';
      const txt = ${JSON.stringify(badgeText)};
      ctx.font = (txt.length >= 3 ? 'bold 26px' : 'bold 34px') + ' "Segoe UI", system-ui, sans-serif';
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(txt, 32, 34);
      return c.toDataURL('image/png');
    })()`, true);
    if (revision === trayRevision && dataUrl && tray && !tray.isDestroyed()) {
      tray.setImage(nativeImage.createFromDataURL(dataUrl).resize({ width: 20, height: 20 }));
      trayBadgeKey = key;
    }
  } catch {
    // 忽略渲染窗口尚未就绪时的偶发异常
  }
}

// MARK: - Windows 倒计时胶囊。屏幕与窗口都用 DIP，不能再次乘缩放比例。

function barWorkArea({ bounds, workArea }) {
  // 任务栏自动隐藏时，工作区通常只缩小 0–2 DIP。为底边临时弹出的任务栏留出空间。
  const autoHide = bounds.width === workArea.width && bounds.height - workArea.height <= 2;
  return autoHide ? { ...workArea, height: Math.max(32, workArea.height - 48) } : workArea;
}

function fitToDisplay(rect, fallback, isBar = false) {
  const { x, y, width, height } = rect;
  if (!Number.isFinite(x) || !Number.isFinite(y)) return fallback;
  const displays = screen.getAllDisplays();
  const at = (px, py) => displays.find(({ bounds }) =>
    px >= bounds.x && px < bounds.x + bounds.width &&
    py >= bounds.y && py < bounds.y + bounds.height);
  // 用保存的左上角判定屏幕，防止标题变长后中心点越过两个屏幕的分界。
  const display = (isBar && at(x, y)) || at(x + width / 2, y + height / 2);
  if (!display) return fallback;
  const region = isBar ? barWorkArea(display) : display.workArea;
  return {
    x: Math.round(Math.max(region.x, Math.min(x, region.x + region.width - width))),
    y: Math.round(Math.max(region.y, Math.min(y, region.y + region.height - height))),
    width, height,
  };
}

function barBounds(width = 168, position) {
  // Win11 的系统任务栏会盖住 floating 窗口。默认、旧坐标和拖动结束都必须在工作区内。
  const area = barWorkArea(screen.getPrimaryDisplay());
  const height = 32;
  const initial = {
    width, height,
    x: area.x + Math.max(0, area.width - width - 16),
    y: area.y + Math.max(0, area.height - height - 8),
  };
  const { taskbar_bar_x: x, taskbar_bar_y: y } = store.preferences;
  return fitToDisplay({ width, height, ...(position || { x, y }) }, initial, true);
}

function widgetBounds(dim) {
  const wa = screen.getPrimaryDisplay().workArea;
  const initial = { ...dim, x: wa.x + wa.width - dim.width - 24, y: wa.y + 24 };
  const { desktop_widget_x: x, desktop_widget_y: y } = store.preferences;
  return fitToDisplay({ ...dim, x, y }, initial);
}

// 仅记录手动拖动，程序设置宽度和屏幕变化不能将默认位置变成自定义坐标。
function rememberMovedPosition(win, key) {
  let dragging = false;
  win.on('will-move', () => { dragging = true; });
  win.on('moved', () => {
    if (!dragging || win.isDestroyed()) return;
    dragging = false;
    let [x, y] = win.getPosition();
    if (key === 'taskbar_bar') {
      if (taskbarBarWin !== win) return;
      const safe = barBounds(win.getSize()[0], { x, y });
      if (safe.x !== x || safe.y !== y) win.setBounds(safe);
      ({ x, y } = safe);
    }
    try {
      store.savePreferences({ [key + '_x']: x, [key + '_y']: y });
    } catch (error) {
      console.warn('无法保存窗口位置', error.message);
    }
  });
}

function repositionWindows() {
  ensureTaskbarBarWindow();
  if (widgetWin && !widgetWin.isDestroyed()) {
    widgetWin.setBounds(widgetBounds(WIDGET_SIZES[store.preferences.desktop_widget_size]));
  }
}

function showTaskbarBar(win) {
  if (win !== taskbarBarWin || isQuitting || win.isDestroyed() || !store.preferences.taskbar_bar_enabled) return;
  win.setBounds(barBounds(win.getSize()[0]));
  win.setAlwaysOnTop(true, 'floating');
  win.showInactive();
}

function ensureTaskbarBarWindow(retry = true) {
  if (isQuitting) return;
  if (!store.preferences.taskbar_bar_enabled) {
    const old = taskbarBarWin;
    taskbarBarWin = null;
    if (old && !old.isDestroyed()) old.close();
    return;
  }
  if (taskbarBarWin && !taskbarBarWin.isDestroyed()) {
    if (!taskbarBarWin.webContents.isLoadingMainFrame()) showTaskbarBar(taskbarBarWin);
    return;
  }

  const win = new BrowserWindow({
    ...barBounds(),
    show: false,
    frame: false,
    thickFrame: false,
    transparent: true,
    resizable: false,
    movable: true,
    minimizable: false,
    maximizable: false,
    skipTaskbar: true,
    focusable: false,
    hasShadow: false,
    alwaysOnTop: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });

  taskbarBarWin = win;
  rememberMovedPosition(win, 'taskbar_bar');
  win.on('closed', () => {
    if (taskbarBarWin === win) taskbarBarWin = null;
  });
  win.webContents.on('did-finish-load', () => {
    if (taskbarBarWin !== win || win.isDestroyed()) return;
    showTaskbarBar(win);
    broadcastState();
  });
  // 透明窗口的渲染进程退出时会留下一个不可见的空壳。只重建一次，以免连续崩溃。
  function failed(reason) {
    if (taskbarBarWin !== win || isQuitting) return;
    console.warn('倒计时条加载失败', reason);
    taskbarBarWin = null;
    if (!win.isDestroyed()) win.destroy();
    if (retry && store.preferences.taskbar_bar_enabled) ensureTaskbarBarWindow(false);
  }
  win.webContents.on('render-process-gone', (_, details) => failed(details.reason));
  win.loadFile(path.join(__dirname, 'renderer', 'taskbar.html')).catch(error => failed(error.message));
}

function resetTaskbarBarPosition() {
  store.savePreferences({ taskbar_bar_enabled: true, taskbar_bar_x: null, taskbar_bar_y: null });
  ensureTaskbarBarWindow();
  broadcastState();
}

// MARK: - 托盘弹出面板（与 macOS MenuBarPopoverView 对齐）

function createPopoverWindow() {
  if (popoverWin && !popoverWin.isDestroyed()) return popoverWin;
  popoverWin = new BrowserWindow({
    width: 450,
    height: 610,
    show: false,
    frame: false,
    resizable: false,
    skipTaskbar: true,
    alwaysOnTop: true,
    transparent: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });

  popoverWin.loadFile(path.join(__dirname, 'renderer', 'popover.html'));
  popoverWin.on('blur', () => {
    if (popoverWin && !popoverWin.isDestroyed() && popoverWin.isVisible()) {
      popoverWin.hide();
    }
  });
  popoverWin.webContents.on('did-finish-load', () => {
    broadcastState();
  });
  popoverWin.on('closed', () => {
    popoverWin = null;
  });
  return popoverWin;
}

function togglePopover(anchorRect) {
  const win = createPopoverWindow();
  if (win.isVisible()) {
    win.hide();
    return;
  }

  const [popW, popH] = win.getSize();
  const display = anchorRect
    ? screen.getDisplayNearestPoint({ x: anchorRect.x, y: anchorRect.y })
    : screen.getPrimaryDisplay();
  const wa = display.workArea;

  let x;
  let y;
  if (anchorRect && anchorRect.width > 0) {
    x = Math.round(anchorRect.x + anchorRect.width / 2 - popW / 2);
    y = anchorRect.y > wa.y + wa.height / 2
      ? Math.round(anchorRect.y - popH - 10)
      : Math.round(anchorRect.y + anchorRect.height + 10);
  } else {
    x = wa.x + wa.width - popW - 14;
    y = wa.y + wa.height - popH - 12;
  }

  x = Math.max(wa.x + 8, Math.min(x, wa.x + wa.width - popW - 8));
  y = Math.max(wa.y + 8, Math.min(y, wa.y + wa.height - popH - 8));

  win.setPosition(x, y, false);
  win.show();
  broadcastState();
  win.focus();
}

// MARK: - 设置与会议可视化选择窗口

function openSettingsWindow(initialPane = 'catalog') {
  if (popoverWin && !popoverWin.isDestroyed()) popoverWin.hide();
  if (settingsWin && !settingsWin.isDestroyed()) {
    settingsWin.show();
    settingsWin.focus();
    settingsWin.webContents.send('ccf:switchPane', initialPane);
    broadcastState();
    return;
  }

  settingsWin = new BrowserWindow({
    width: 940,
    height: 720,
    minWidth: 820,
    minHeight: 640,
    title: 'CCF 截止提醒 · 会议与期刊',
    icon: path.join(__dirname, '..', 'assets', 'icon.png'),
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });

  settingsWin.loadFile(path.join(__dirname, 'renderer', 'settings.html'));
  settingsWin.webContents.on('did-finish-load', () => {
    broadcastState();
    settingsWin.webContents.send('ccf:switchPane', initialPane);
  });
  settingsWin.on('closed', () => {
    settingsWin = null;
  });
}

// MARK: - 可选 Windows 桌面悬浮小组件

function ensureWidgetWindow() {
  const enabled = Boolean(store.preferences.desktop_widget_enabled);
  if (!enabled) {
    if (widgetWin && !widgetWin.isDestroyed()) {
      widgetWin.close();
      widgetWin = null;
    }
    return;
  }

  const sizeKey = store.preferences.desktop_widget_size || 'medium';
  const dim = WIDGET_SIZES[sizeKey] || WIDGET_SIZES.medium;

  if (widgetWin && !widgetWin.isDestroyed()) {
    widgetWin.setBounds(widgetBounds(dim));
    widgetWin.setAlwaysOnTop(Boolean(store.preferences.desktop_widget_always_on_top));
    widgetWin.showInactive();
    broadcastState();
    return;
  }

  widgetWin = new BrowserWindow({
    ...widgetBounds(dim),
    frame: false,
    transparent: true,
    resizable: false,
    skipTaskbar: true,
    alwaysOnTop: Boolean(store.preferences.desktop_widget_always_on_top),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });

  widgetWin.loadFile(path.join(__dirname, 'renderer', 'widget.html'));

  rememberMovedPosition(widgetWin, 'desktop_widget');

  widgetWin.webContents.on('did-finish-load', () => {
    broadcastState();
  });
  widgetWin.on('closed', () => {
    widgetWin = null;
  });
}

// MARK: - 托盘菜单与每日通知调度

function buildQuickContextMenu() {
  return Menu.buildFromTemplate([
    { label: '打开会议面板', click: () => togglePopover(tray ? tray.getBounds() : null) },
    { label: '浏览 CCF 会议库…', click: () => openSettingsWindow('catalog') },
    { label: '浏览期刊库…', click: () => openSettingsWindow('journals') },
    { label: '特刊发现…', click: () => openSettingsWindow('issues') },
    { label: '截止日历…', click: () => openSettingsWindow('calendar') },
    { type: 'separator' },
    {
      label: store.preferences.taskbar_bar_enabled ? '隐藏任务栏倒计时条' : '显示任务栏倒计时条',
      click: () => {
        store.savePreferences({ taskbar_bar_enabled: !store.preferences.taskbar_bar_enabled });
        ensureTaskbarBarWindow();
        broadcastState();
      },
    },
    {
      id: 'recover-taskbar-bar',
      label: '找回倒计时条（主屏右下角）',
      click: () => resetTaskbarBarPosition(),
    },
    {
      label: store.preferences.desktop_widget_enabled ? '关闭桌面悬浮小组件' : '开启桌面悬浮小组件',
      click: () => {
        store.savePreferences({ desktop_widget_enabled: !store.preferences.desktop_widget_enabled });
        ensureWidgetWindow();
        broadcastState();
      },
    },
    { type: 'separator' },
    {
      label: store.isUpdating ? '正在更新会议数据…' : '立即更新会议数据',
      enabled: !store.isUpdating,
      click: () => triggerDataRefresh(),
    },
    { label: '偏好设置…', click: () => openSettingsWindow('filters') },
    { type: 'separator' },
    { label: '退出 CCF 会议截止提醒', click: () => { isQuitting = true; app.quit(); } },
  ]);
}

function setupTray() {
  const iconPath = path.join(__dirname, '..', 'assets', 'icon.png');
  const baseImg = fs.existsSync(iconPath)
    ? nativeImage.createFromPath(iconPath).resize({ width: 20, height: 20 })
    : nativeImage.createEmpty();

  defaultTrayIcon = baseImg;
  tray = new Tray(baseImg);
  tray.setToolTip('CCF 会议截止提醒');

  tray.on('click', (_, bounds) => {
    togglePopover(bounds);
  });
  tray.on('right-click', () => {
    tray.popUpContextMenu(buildQuickContextMenu());
  });
}

function sendDeadlineNotification(title, body, clickUrl) {
  if (!Notification.isSupported()) return false;
  const n = new Notification({
    title,
    body,
    icon: path.join(__dirname, '..', 'assets', 'icon.png'),
  });
  if (clickUrl && /^https?:\/\//i.test(clickUrl)) {
    n.on('click', () => shell.openExternal(clickUrl));
  } else {
    n.on('click', () => togglePopover(tray ? tray.getBounds() : null));
  }
  n.show();
  return true;
}

function checkStarredNotifications() {
  store.notifyStarred((item, hours, days) => {
    if (item.day) return sendDeadlineNotification('收藏特刊 · ' + (days ? '还有 ' + days + ' 天' : '今日截稿'),
      item.conference + ' · ' + item.day + '，具体时刻请查看原文。', item.website);
    const label = parser.deadlineTypeLabel(item);
    return sendDeadlineNotification(
      '收藏提醒 · ' + displayName(item) + ' 将在 ' + hours + ' 小时内截止',
      label + ' · 剩余 ' + parser.formatRemaining(item.deadline_ts),
      item.website || item.link
    );
  });
}

function checkDailyNotificationTick() {
  if (!store || !store.preferences.notify_daily) return;
  const now = new Date();
  const h = now.getHours();
  const m = now.getMinutes();
  const targetH = Number(store.preferences.notify_hour ?? 9);
  const targetM = Number(store.preferences.notify_minute ?? 0);
  if (h < targetH || (h === targetH && m < targetM)) return;

  const todayKey = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
  if (store.meta.lastNotifiedDate === todayKey) return;

  const upcoming = store.getUpcomingItems(now.getTime()).filter(item =>
    !item.day || (!item.stale && !(store.preferences.notify_starred && store.preferences.starred_ids.includes(item.id)
      && [3,1,0].includes(daysApart(todayKey,item.day)))));
  if (!upcoming.length) return;

  store.meta.lastNotifiedDate = todayKey;
  store.saveMeta();

  const first = upcoming[0];
  const lines = upcoming.slice(0, 4).map((it) => {
    const tag = it.ccf && it.ccf.ccf ? `[CCF-${it.ccf.ccf}] ` : '';
    const tLabel = parser.deadlineTypeLabel(it);
    return `${tag}${displayName(it)} · ${tLabel} · ${eventRemaining(it,now.getTime())}`;
  });
  if (upcoming.length > 4) lines.push(`以及其余 ${upcoming.length - 4} 项临近截止`);

  sendDeadlineNotification(
    `CCF 截止提醒（${upcoming.length} 项临近）`,
    lines.join('\n'),
    first.website || first.link
  );
}

async function triggerIssueRefresh() {
  if (store.checkingIssues) return;
  const pending = store.refreshIssues();
  broadcastState();
  await pending;
  broadcastState();
  checkStarredNotifications();
}

async function triggerDataRefresh() {
  if (store.isUpdating) return;
  const request = store.refreshData(appVersion(), 2);
  broadcastState();
  const result = await request;
  broadcastState();
  if (result.ok) checkStarredNotifications();
}

function applyLaunchAtLogin(enabled) {
  try {
    app.setLoginItemSettings({ openAtLogin: Boolean(enabled) });
  } catch {
    // 非打包开发态忽略
  }
}

async function importPreferences() {
  try {
    const { canceled, filePaths } = await dialog.showOpenDialog(settingsWin, {
      title: '导入偏好设置', filters: [{ name: '偏好设置', extensions: ['json'] }], properties: ['openFile'],
    });
    if (canceled) return { ok: false, canceled };
    const stat = await fs.promises.stat(filePaths[0]);
    if (!stat.isFile() || stat.size > 5 * 1024 * 1024) throw new Error('请选择小于 5 MB 的偏好设置文件');
    const raw = await fs.promises.readFile(filePaths[0], 'utf8');
    const prefs = parser.portablePreferences(JSON.parse(raw.replace(/^\uFEFF/, '')));
    const confirmation = await dialog.showMessageBox(settingsWin, {
      type: 'question', message: '导入偏好设置？',
      detail: '文件中的同名设置将替换现有值，包括外观、关注名单、收藏、个人期刊、个人截止和备注。开机启动和窗口位置会保留。',
      buttons: ['取消', '导入'], defaultId: 0, cancelId: 0,
    });
    if (confirmation.response !== 1) return { ok: false, canceled: true };
    if (store.preferences.art_mode === 'photo') delete prefs.art_mode;
    store.savePreferences(prefs);
    nativeTheme.themeSource = store.preferences.theme;
    broadcastState();
    checkStarredNotifications();
    return { ok: true };
  } catch (error) {
    return { ok: false, error: '导入失败，' + error.message };
  }
}

async function exportFile(defaultPath, name, content, count) {
  try {
    if (!content) return { ok: false, error: '没有可导出的未来截止' };
    const { canceled, filePath } = await dialog.showSaveDialog(settingsWin, {
      defaultPath, filters: [{ name, extensions: [path.extname(defaultPath).slice(1)] }],
    });
    if (canceled) return { ok: false, canceled };
    await fs.promises.writeFile(filePath, content, 'utf8');
    return { ok: true, count };
  } catch (error) {
    return { ok: false, error: '导出失败，' + error.message };
  }
}

// MARK: - IPC Handlers

function setupIPC() {
  ipcMain.handle('ccf:getState', event => stateFor(BrowserWindow.fromWebContents(event.sender), store.getSnapshot(appVersion())));
  ipcMain.handle('ccf:importPreferences', importPreferences);
  ipcMain.handle('ccf:refreshIssues', async () => {
    await triggerIssueRefresh();
    return store.getSnapshot(appVersion());
  });
  ipcMain.handle('ccf:exportPreferences', () => exportFile('preferences.json', '偏好设置',
    JSON.stringify(parser.portablePreferences(store.preferences), null, 2)));
  ipcMain.handle('ccf:exportCalendar', (_,ids,prefix) => {
    if (!Array.isArray(ids) || typeof prefix !== 'string' || !/^\d{4}(-\d{2})?$/.test(prefix)) {
      return {ok:false,error:'请选择有效日历范围'};
    }
    const selected = new Set(ids);
    const entries = store.getFilteredItems().filter(it => selected.has(it.id) && eventDay(it).startsWith(prefix));
    return exportFile('CCFDDL-' + prefix + '.ics','iCalendar',parser.buildICS(entries),entries.length);
  });
  ipcMain.handle('ccf:exportBatchICS', (_, scope) => {
    const items = scope === 'starred' ? store.getStarredItems() : store.getFilteredItems();
    const filename = scope === 'starred' ? 'CCFDDL-Starred.ics' : 'CCFDDL.ics';
    return exportFile(filename, 'iCalendar', parser.buildICS(items), items.length);
  });

  ipcMain.handle('ccf:refreshData', async () => {
    await triggerDataRefresh();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:savePreferences', (_, partial) => {
    store.savePreferences(partial);
    if (partial?.issue_sync && net.isOnline() && store.issuesDue(true)) triggerIssueRefresh();
    if (partial?.theme) nativeTheme.themeSource = store.preferences.theme;
    if (['notify_starred', 'starred_ids', 'deadline_overrides', 'custom_deadlines'].some(key => Object.hasOwn(partial, key))) {
      checkStarredNotifications();
    }
    if (partial && Object.prototype.hasOwnProperty.call(partial, 'launch_at_login')) {
      applyLaunchAtLogin(partial.launch_at_login);
    }
    if (partial && (
      Object.prototype.hasOwnProperty.call(partial, 'taskbar_bar_enabled') ||
      Object.prototype.hasOwnProperty.call(partial, 'menubar_display_mode')
    )) {
      ensureTaskbarBarWindow();
    }
    if (partial && (
      Object.prototype.hasOwnProperty.call(partial, 'desktop_widget_enabled') ||
      Object.prototype.hasOwnProperty.call(partial, 'desktop_widget_size') ||
      Object.prototype.hasOwnProperty.call(partial, 'desktop_widget_always_on_top')
    )) {
      ensureWidgetWindow();
    }
    broadcastState();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:toggleStar', (_, itemId) => {
    store.toggleStar(itemId);
    checkStarredNotifications();
    broadcastState();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:hideItem', (_, itemId) => {
    store.hideItem(itemId);
    broadcastState();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:restoreHidden', () => {
    store.restoreHidden();
    broadcastState();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:toggleConference', (_, baseName, excludeMode) => {
    store.toggleConferenceInList(baseName, Boolean(excludeMode));
    broadcastState();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:addConferences', (_, baseNames, excludeMode) => {
    store.addConferencesToList(baseNames || [], Boolean(excludeMode));
    broadcastState();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:clearConferenceList', (_, excludeMode) => {
    store.clearConferenceList(Boolean(excludeMode));
    broadcastState();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:openExternal', (_, url) => {
    if (typeof url === 'string' && /^https?:\/\//i.test(url)) {
      shell.openExternal(url);
    }
  });

  ipcMain.handle('ccf:exportICS', async (_, item) => {
    try {
      const ics = parser.buildICS(item);
      if (!ics) return false;
      const folder = await fs.promises.mkdtemp(path.join(app.getPath('temp'), 'CCFDDL-'));
      const file = path.join(folder, 'deadline.ics');
      await fs.promises.writeFile(file, ics, 'utf8');
      const errorMessage = await shell.openPath(file);
      if (errorMessage) throw new Error(errorMessage);
      return true;
    } catch (error) {
      console.warn('无法打开日历文件', error.message);
      return false;
    }
  });

  ipcMain.handle('ccf:copySummary', (_, item) => {
    const tag = item.ccf && item.ccf.ccf ? `[CCF-${item.ccf.ccf}] ` : '';
    const tLabel = parser.deadlineTypeLabel(item);
    const parts = [`${tag}${displayName(item)} · ${tLabel}`];
    if (item.note) parts.push(`备注：${item.note}`);
    if (item.day) parts.push('截稿日期 ' + item.day + '（未公布具体时刻）');
    if (item.deadline_ts) {
      const d = new Date(item.deadline_ts * 1000);
      parts.push(`本地截止：${d.toLocaleString()}（剩余 ${parser.formatRemaining(item.deadline_ts)}）`);
    }
    if (item.raw_deadline) parts.push('原始截止：' + [item.raw_timezone, item.raw_deadline].filter(Boolean).join(' '));
    if (item.website || item.link) parts.push(item.website || item.link);
    clipboard.writeText(parts.join('\n'));
    return true;
  });

  ipcMain.handle('ccf:openSettings', (_, pane) => {
    openSettingsWindow(pane || 'catalog');
  });

  ipcMain.handle('ccf:togglePopoverFromBar', () => {
    const rect = (taskbarBarWin && !taskbarBarWin.isDestroyed())
      ? taskbarBarWin.getBounds()
      : (tray ? tray.getBounds() : null);
    togglePopover(rect);
  });

  ipcMain.handle('ccf:showBarContextMenu', () => {
    buildQuickContextMenu().popup({ window: taskbarBarWin || undefined });
  });

  ipcMain.handle('ccf:resetTaskbarBarPosition', () => {
    resetTaskbarBarPosition();
  });

  ipcMain.handle('ccf:resetWidgetPosition', () => {
    store.savePreferences({ desktop_widget_x: null, desktop_widget_y: null });
    repositionWindows();
  });

  ipcMain.handle('ccf:resizeTaskbar', (event, width) => {
    if (!taskbarBarWin || event.sender !== taskbarBarWin.webContents || !Number.isFinite(width)) return;
    const target = Math.min(400, Math.max(58, Math.ceil(width)));
    if (taskbarBarWin.getSize()[0] !== target) taskbarBarWin.setBounds(barBounds(target));
  });

  ipcMain.handle('ccf:hidePopover', () => popoverWin?.hide());

  ipcMain.handle('ccf:sendTestNotification', () => {
    const next = store.getPrimaryStatusItem();
    if (next) {
      const tag = next.ccf && next.ccf.ccf ? `[CCF-${next.ccf.ccf}] ` : '';
      const tLabel = parser.deadlineTypeLabel(next);
      sendDeadlineNotification(
        'CCF 截止提醒 · 测试通知',
        `${tag}${next.conference} · ${tLabel} · 剩余 ${eventRemaining(next,Date.now())}`,
        next.website || next.link
      );
    } else {
      sendDeadlineNotification(
        'CCF 截止提醒 · 测试通知',
        '通知工作正常！后续将在每天设定时间推送临近截稿提醒。',
        null
      );
    }
    return true;
  });

  ipcMain.handle('ccf:checkSoftwareUpdate', async () => {
    const request = store.checkSoftwareUpdates(appVersion(), true);
    broadcastState();
    const res = await request;
    broadcastState();
    return res;
  });

  ipcMain.handle('ccf:quitApp', () => {
    isQuitting = true;
    app.quit();
  });
}

// MARK: - 应用生命周期

app.whenReady().then(() => {
  app.setAppUserModelId('com.ccfddl.reminder.windows');
  store = new DataStore(path.join(app.getPath('userData')));
  nativeTheme.themeSource = store.preferences.theme;

  setupIPC();
  const checkFolder = setupLocalServices({
    store,ipcMain,dialog,clipboard,nativeImage,settingsWindow:() => settingsWin,
    notify:() => {
      nativeTheme.themeSource = store.preferences.theme;
      broadcastState();
      checkStarredNotifications();
    },
  });
  setupTray();
  createPopoverWindow();
  ensureTaskbarBarWindow();
  ensureWidgetWindow();

  // 每分钟更新倒计时。失败后每 10 分钟重试，休眠唤醒、网络恢复时立即重试。
  let retryAfter = 0;
  let issueRetry = 0;
  function refreshIfNeeded(forceRetry = false) {
    if (net.isOnline() && store.issuesDue(forceRetry) && (forceRetry || Date.now() >= issueRetry)) {
      issueRetry = Date.now() + 10 * 60 * 1000;
      triggerIssueRefresh();
    }
    if (store.isUpdating || !net.isOnline() || (!store.lastUpdateFailed && !store.isDataStale())) return;
    if (!forceRetry && Date.now() < retryAfter) return;
    retryAfter = Date.now() + 10 * 60 * 1000;
    triggerDataRefresh();
  }
  function tick(forceRetry = false) {
    checkFolder();
    refreshIfNeeded(forceRetry);
    if (!store.isUpdating) broadcastState();
    checkDailyNotificationTick();
    checkStarredNotifications();
  }

  tick();
  setInterval(tick, 60 * 1000);
  powerMonitor.on('resume', () => {
    repositionWindows();
    tick(true);
  });
  powerMonitor.on('unlock-screen', repositionWindows);
  ipcMain.on('ccf:online', () => refreshIfNeeded(true));

  // 启动 10 秒后检查一次软件更新
  setTimeout(async () => {
    const res = await store.checkSoftwareUpdates(appVersion(), false);
    broadcastState();
    if (res && res.ok && res.hasUpdate && store.preferences.skipped_release_version !== res.latestVersion) {
      sendDeadlineNotification(
        `发现新版本 ${res.latestVersion}`,
        `CCF 会议截止提醒已发布新稳定版，点击前往 GitHub 下载页更新。`,
        res.downloadUrl
      );
    }
  }, 10 * 1000);

  for (const event of ['display-metrics-changed', 'display-added', 'display-removed']) {
    screen.on(event, repositionWindows);
  }

  nativeTheme.on('updated', () => {
    broadcastState();
  });
});

app.on('before-quit', () => { isQuitting = true; });

app.on('second-instance', () => {
  togglePopover(tray ? tray.getBounds() : null);
});

app.on('window-all-closed', (e) => {
  if (!isQuitting) {
    e.preventDefault(); // 常驻系统托盘，不因关闭设置窗口而退出
  }
});
