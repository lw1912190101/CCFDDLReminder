'use strict';

const fs = require('fs');
const os = require('os');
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
} = require('electron');

const parser = require('./parser');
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
  return app.getVersion() || '2.3.0';
}

function broadcastState() {
  if (!store) return;
  const snap = store.getSnapshot(appVersion());
  for (const win of [popoverWin, settingsWin, taskbarBarWin, widgetWin]) {
    if (win && !win.isDestroyed()) {
      win.webContents.send('ccf:stateUpdated', snap);
    }
  }
  updateTrayPresentation(snap);
}

// MARK: - 动态托盘图标（含倒计时数字徽章）与悬停提示

let trayRevision = 0;
async function updateTrayPresentation(snap) {
  const revision = ++trayRevision;
  if (!tray || tray.isDestroyed()) return;
  const primary = snap.primary;
  const topList = (snap.upcoming.length ? snap.upcoming : snap.filtered).slice(0, 3);
  if (topList.length) {
    const lines = topList.map((it) => {
      const tag = it.ccf && it.ccf.ccf ? `[${it.ccf.ccf}] ` : '';
      const tLabel = parser.DEADLINE_TYPE_LABELS[it.type] || it.type;
      return `${tag}${it.conference} (${tLabel}) · ${parser.formatRemaining(it.deadline_ts, snap.nowMs)}`;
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
    const fallbackPath = path.join(__dirname, '..', 'assets', 'icon.png');
    if (fs.existsSync(fallbackPath)) {
      tray.setImage(nativeImage.createFromPath(fallbackPath).resize({ width: 20, height: 20 }));
    }
    return;
  }

  const sec = Math.max(0, Math.floor((primary.deadline_ts || 0) - snap.nowMs / 1000));
  const days = Math.floor(sec / 86400);
  const hours = Math.floor(sec / 3600);
  const badgeText = hours < 1 ? (sec < 60 ? '<1m' : Math.floor(sec / 60) + 'm') : days >= 1 ? (days > 99 ? '99+' : `${days}`) : `${Math.max(1, hours)}h`;
  const urgency = parser.getUrgency(primary.deadline_ts, snap.nowMs);
  const bg = urgency === 'critical' || urgency === 'expired'
    ? '#E53935'
    : (urgency === 'soon' ? '#F57C00' : '#2563EB');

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
    }
  } catch {
    // 忽略渲染窗口尚未就绪时的偶发异常
  }
}

// MARK: - Windows 任务栏嵌入式倒计时胶囊条（紧贴托盘区常驻显示「会议简称 + 倒计时」）

function computeDefaultTaskbarBarBounds(width = 168, height = 32) {
  const display = screen.getPrimaryDisplay();
  const { bounds, workArea } = display;

  // 判断任务栏位置（默认位于底部）
  const bottomBarH = (bounds.y + bounds.height) - (workArea.y + workArea.height);
  const topBarH = workArea.y - bounds.y;

  if (bottomBarH >= 28) {
    // 贴合底部任务栏右侧（避开系统时钟与托盘图标约 245px）
    const y = workArea.y + workArea.height + Math.max(2, Math.floor((bottomBarH - height) / 2));
    const x = Math.max(bounds.x + 12, bounds.x + bounds.width - width - 250);
    return { x, y, width, height };
  }
  if (topBarH >= 28) {
    const y = bounds.y + Math.max(2, Math.floor((topBarH - height) / 2));
    const x = Math.max(bounds.x + 12, bounds.x + bounds.width - width - 250);
    return { x, y, width, height };
  }
  // 自动隐藏任务栏或侧边任务栏时，贴靠工作区右下角
  return {
    x: workArea.x + workArea.width - width - 16,
    y: workArea.y + workArea.height - height - 10,
    width,
    height,
  };
}

function ensureTaskbarBarWindow() {
  const enabled = Boolean(store.preferences.taskbar_bar_enabled);
  if (!enabled) {
    if (taskbarBarWin && !taskbarBarWin.isDestroyed()) {
      taskbarBarWin.close();
      taskbarBarWin = null;
    }
    return;
  }

  if (taskbarBarWin && !taskbarBarWin.isDestroyed()) {
    taskbarBarWin.showInactive();
    return;
  }

  const def = computeDefaultTaskbarBarBounds();
  const x = typeof store.preferences.taskbar_bar_x === 'number' ? store.preferences.taskbar_bar_x : def.x;
  const y = typeof store.preferences.taskbar_bar_y === 'number' ? store.preferences.taskbar_bar_y : def.y;

  taskbarBarWin = new BrowserWindow({
    x,
    y,
    width: def.width,
    height: def.height,
    frame: false,
    transparent: true,
    resizable: false,
    movable: true,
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

  // 在 Windows 任务栏上层稳定常驻，不抢占焦点
  taskbarBarWin.setAlwaysOnTop(true, 'screen-saver');
  taskbarBarWin.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: false });
  taskbarBarWin.loadFile(path.join(__dirname, 'renderer', 'taskbar.html'));

  let saveTimer = null;
  taskbarBarWin.on('moved', () => {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => {
      if (!taskbarBarWin || taskbarBarWin.isDestroyed()) return;
      const [nx, ny] = taskbarBarWin.getPosition();
      store.savePreferences({ taskbar_bar_x: nx, taskbar_bar_y: ny });
    }, 300);
  });

  taskbarBarWin.webContents.on('did-finish-load', () => {
    broadcastState();
  });

  taskbarBarWin.on('closed', () => {
    taskbarBarWin = null;
  });
}

function resetTaskbarBarPosition() {
  const def = computeDefaultTaskbarBarBounds();
  store.savePreferences({ taskbar_bar_x: null, taskbar_bar_y: null });
  if (taskbarBarWin && !taskbarBarWin.isDestroyed()) {
    taskbarBarWin.setPosition(def.x, def.y);
  }
}

// MARK: - 托盘弹出面板（与 macOS MenuBarPopoverView 对齐）

function createPopoverWindow() {
  if (popoverWin && !popoverWin.isDestroyed()) return popoverWin;
  popoverWin = new BrowserWindow({
    width: 430,
    height: 590,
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
  broadcastState();
  win.show();
  win.focus();
}

// MARK: - 设置与 385 会议可视化选择窗口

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
    title: 'CCF 会议截止提醒 · 会议库与偏好设置',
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
    widgetWin.setSize(dim.width, dim.height);
    widgetWin.setAlwaysOnTop(Boolean(store.preferences.desktop_widget_always_on_top));
    widgetWin.showInactive();
    broadcastState();
    return;
  }

  const wa = screen.getPrimaryDisplay().workArea;
  const x = typeof store.preferences.desktop_widget_x === 'number'
    ? store.preferences.desktop_widget_x
    : wa.x + wa.width - dim.width - 24;
  const y = typeof store.preferences.desktop_widget_y === 'number'
    ? store.preferences.desktop_widget_y
    : wa.y + 24;

  widgetWin = new BrowserWindow({
    x,
    y,
    width: dim.width,
    height: dim.height,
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

  let saveTimer = null;
  widgetWin.on('moved', () => {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => {
      if (!widgetWin || widgetWin.isDestroyed()) return;
      const [nx, ny] = widgetWin.getPosition();
      store.savePreferences({ desktop_widget_x: nx, desktop_widget_y: ny });
    }, 300);
  });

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
    { label: '浏览 385 个 CCF 会议库…', click: () => openSettingsWindow('catalog') },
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
      label: '重置任务栏倒计时条位置',
      enabled: Boolean(store.preferences.taskbar_bar_enabled),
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
  if (!Notification.isSupported()) return;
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

  const upcoming = store.getUpcomingItems(now.getTime());
  if (!upcoming.length) return;

  store.meta.lastNotifiedDate = todayKey;
  store.saveMeta();

  const first = upcoming[0];
  const lines = upcoming.slice(0, 4).map((it) => {
    const tag = it.ccf && it.ccf.ccf ? `[CCF-${it.ccf.ccf}] ` : '';
    const tLabel = parser.DEADLINE_TYPE_LABELS[it.type] || it.type;
    return `${tag}${it.conference} · ${tLabel} · ${parser.formatRemaining(it.deadline_ts, now.getTime())}`;
  });
  if (upcoming.length > 4) lines.push(`以及其余 ${upcoming.length - 4} 项临近截止`);

  sendDeadlineNotification(
    `CCF 会议截止提醒（${upcoming.length} 项临近）`,
    lines.join('\n'),
    first.website || first.link
  );
}

async function triggerDataRefresh() {
  broadcastState();
  await store.refreshData(appVersion(), 2);
  broadcastState();
}

function applyLaunchAtLogin(enabled) {
  try {
    app.setLoginItemSettings({ openAtLogin: Boolean(enabled) });
  } catch {
    // 非打包开发态忽略
  }
}

// MARK: - IPC Handlers

function setupIPC() {
  ipcMain.handle('ccf:getState', () => store.getSnapshot(appVersion()));

  ipcMain.handle('ccf:refreshData', async () => {
    await triggerDataRefresh();
    return store.getSnapshot(appVersion());
  });

  ipcMain.handle('ccf:savePreferences', (_, partial) => {
    store.savePreferences(partial);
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

  ipcMain.handle('ccf:exportICS', (_, item) => {
    const ics = parser.buildICS(item);
    if (!ics) return false;
    const safe = String(item.conference || 'conference').replace(/[^A-Za-z0-9_-]+/g, '-');
    const file = path.join(os.tmpdir(), `${safe}-deadline.ics`);
    fs.writeFileSync(file, ics, 'utf8');
    shell.openPath(file);
    return true;
  });

  ipcMain.handle('ccf:copySummary', (_, item) => {
    const tag = item.ccf && item.ccf.ccf ? `[CCF-${item.ccf.ccf}] ` : '';
    const tLabel = parser.DEADLINE_TYPE_LABELS[item.type] || item.type;
    const parts = [`${tag}${item.conference} · ${tLabel}`];
    if (item.note) parts.push(`备注：${item.note}`);
    if (item.deadline_ts) {
      const d = new Date(item.deadline_ts * 1000);
      parts.push(`本地截止：${d.toLocaleString()}（剩余 ${parser.formatRemaining(item.deadline_ts)}）`);
    }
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

  ipcMain.handle('ccf:sendTestNotification', () => {
    const next = store.getPrimaryStatusItem();
    if (next) {
      const tag = next.ccf && next.ccf.ccf ? `[CCF-${next.ccf.ccf}] ` : '';
      const tLabel = parser.DEADLINE_TYPE_LABELS[next.type] || next.type;
      sendDeadlineNotification(
        'CCF 会议截止提醒 · 测试通知',
        `${tag}${next.conference} · ${tLabel} · 剩余 ${parser.formatRemaining(next.deadline_ts)}（点击直达官网）`,
        next.website || next.link
      );
    } else {
      sendDeadlineNotification(
        'CCF 会议截止提醒 · 测试通知',
        '通知工作正常！后续将在每天设定时间推送临近截稿提醒。',
        null
      );
    }
    return true;
  });

  ipcMain.handle('ccf:checkSoftwareUpdate', async () => {
    broadcastState();
    const res = await store.checkSoftwareUpdates(appVersion(), true);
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

  setupIPC();
  setupTray();
  createPopoverWindow();
  ensureTaskbarBarWindow();
  ensureWidgetWindow();

  // 启动时若无数据或缓存过期则自动拉取
  if (store.isDataStale()) {
    triggerDataRefresh();
  } else {
    broadcastState();
  }

  // 每分钟刷新倒计时与每日通知判定
  setInterval(() => {
    broadcastState();
    checkDailyNotificationTick();
  }, 60 * 1000);

  // 每 6 小时后台静默刷新会议数据
  setInterval(() => {
    if (store.isDataStale()) triggerDataRefresh();
  }, 6 * 3600 * 1000);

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

  screen.on('display-metrics-changed', () => {
    if (store.preferences.taskbar_bar_x === null && store.preferences.taskbar_bar_y === null) {
      resetTaskbarBarPosition();
    }
  });

  nativeTheme.on('updated', () => {
    broadcastState();
  });
});

app.on('second-instance', () => {
  togglePopover(tray ? tray.getBounds() : null);
});

app.on('window-all-closed', (e) => {
  if (!isQuitting) {
    e.preventDefault(); // 常驻系统托盘，不因关闭设置窗口而退出
  }
});
