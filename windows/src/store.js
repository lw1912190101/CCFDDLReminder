'use strict';

const fs = require('fs');
const path = require('path');
const https = require('https');
const os = require('os');
const parser = require('./parser');

const GITHUB_REPO = 'lw1912190101/CCFDDLReminder';

class DataStore {
  constructor(baseDir) {
    this.baseDir = baseDir || path.join(os.homedir(), 'AppData', 'Roaming', 'CCFDDLReminder');
    this.dataFile = path.join(this.baseDir, 'conferences.json');
    this.prefFile = path.join(this.baseDir, 'preferences.json');
    this.metaFile = path.join(this.baseDir, 'meta.json');

    fs.mkdirSync(this.baseDir, { recursive: true });

    this.preferences = this._readJson(this.prefFile, null);
    this.preferences = parser.mergePreferences(this.preferences);

    const savedData = this._readJson(this.dataFile, null);
    this.items = (savedData && Array.isArray(savedData.items)) ? savedData.items : [];
    this.catalog = (savedData && Array.isArray(savedData.catalog) && savedData.catalog.length)
      ? savedData.catalog
      : (this.items.length ? parser.buildCatalog(this.items) : []);
    this.lastFetchedAt = savedData ? savedData.fetched_at || null : null;

    this.meta = this._readJson(this.metaFile, {
      lastNotifiedDate: null,
      lastUpdateCheck: null,
      latestVersion: null,
      releaseNotes: '',
    });

    this.isUpdating = false;
    this.updateMessage = '';
    this.lastUpdateFailed = false;
    this.isCheckingSoftware = false;
    this.softwareMessage = '可以立即检查是否有新版本。';
  }

  _readJson(filePath, fallback) {
    try {
      if (!fs.existsSync(filePath)) return fallback;
      return JSON.parse(fs.readFileSync(filePath, 'utf8'));
    } catch {
      return fallback;
    }
  }

  _atomicWriteJson(filePath, obj) {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    const tmp = `${filePath}.${process.pid}.${Date.now()}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(obj, null, 2), 'utf8');
    fs.renameSync(tmp, filePath);
  }

  savePreferences(partial) {
    this.preferences = parser.mergePreferences({ ...this.preferences, ...(partial || {}) });
    this._atomicWriteJson(this.prefFile, this.preferences);
    return this.preferences;
  }

  saveMeta() {
    this._atomicWriteJson(this.metaFile, this.meta);
  }

  isDataStale() {
    if (!this.lastFetchedAt || !this.items.length || this.catalog.length < 200) return true;
    const ts = Date.parse(this.lastFetchedAt);
    if (Number.isNaN(ts)) return true;
    return (Date.now() - ts) >= 6 * 3600 * 1000;
  }

  getFilteredItems(nowMs = Date.now()) {
    return parser.filterConferences(this.items, this.preferences, nowMs);
  }

  getUpcomingItems(nowMs = Date.now()) {
    return parser.getUpcoming(this.items, this.preferences, nowMs);
  }

  getStarredItems(nowMs = Date.now()) {
    return parser.getStarred(this.items, this.preferences, nowMs);
  }

  getPrimaryStatusItem(nowMs = Date.now()) {
    const first = this.getFilteredItems(nowMs)[0];
    if (first) return first;
    if (this.preferences.included_conferences.some((name) => name.trim())) return null;
    return this.getStarredItems(nowMs)[0] || null;
  }

  getWidgetItems(nowMs = Date.now()) {
    if (this.preferences.widget_starred_only) {
      const favs = this.getStarredItems(nowMs);
      if (favs.length) return favs;
    }
    return this.getFilteredItems(nowMs);
  }

  toggleStar(itemId) {
    const list = new Set(this.preferences.starred_ids || []);
    if (list.has(itemId)) list.delete(itemId);
    else list.add(itemId);
    return this.savePreferences({ starred_ids: Array.from(list) });
  }

  hideItem(itemId) {
    const list = new Set(this.preferences.hidden_ids || []);
    list.add(itemId);
    return this.savePreferences({ hidden_ids: Array.from(list) });
  }

  restoreHidden() {
    return this.savePreferences({ hidden_ids: [] });
  }

  toggleConferenceInList(baseName, excludeMode = false) {
    const key = excludeMode ? 'excluded_conferences' : 'included_conferences';
    const current = Array.isArray(this.preferences[key]) ? [...this.preferences[key]] : [];
    const idx = current.findIndex((x) => x.toLowerCase() === baseName.toLowerCase());
    if (idx >= 0) current.splice(idx, 1);
    else current.push(baseName);
    return this.savePreferences({ [key]: current });
  }

  addConferencesToList(baseNames, excludeMode = false) {
    const key = excludeMode ? 'excluded_conferences' : 'included_conferences';
    const current = Array.isArray(this.preferences[key]) ? [...this.preferences[key]] : [];
    for (const name of baseNames) {
      if (!current.some((x) => x.toLowerCase() === name.toLowerCase())) {
        current.push(name);
      }
    }
    return this.savePreferences({ [key]: current });
  }

  clearConferenceList(excludeMode = false) {
    const key = excludeMode ? 'excluded_conferences' : 'included_conferences';
    return this.savePreferences({ [key]: [] });
  }

  _httpGet(url, headers = {}, timeoutMs = 25000, redirects = 0) {
    return new Promise((resolve, reject) => {
      const req = https.get(url, { headers, timeout: timeoutMs }, (res) => {
        if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location && redirects < 5) {
          res.resume();
          resolve(this._httpGet(res.headers.location, headers, timeoutMs, redirects + 1));
          return;
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          res.resume();
          const err = new Error(`HTTP ${res.statusCode}`);
          err.statusCode = res.statusCode;
          reject(err);
          return;
        }
        const chunks = [];
        res.on('data', (c) => chunks.push(c));
        res.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
      });
      req.on('timeout', () => {
        req.destroy(new Error('网络请求超时'));
      });
      req.on('error', reject);
    });
  }

  async refreshData(appVersion = '2.2.0', maxAttempts = 2) {
    if (this.isUpdating) return { ok: false, busy: true };
    this.isUpdating = true;
    this.updateMessage = '正在从 ccfddl.com 获取最新会议数据…';

    let lastErr = null;
    for (let attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        const xml = await this._httpGet(parser.RSS_URL, {
          'User-Agent': `CCFDDLReminder/${appVersion} (+Windows)`,
          Accept: 'application/xml, text/xml, */*',
        });
        const allItems = parser.parseRSS(xml);
        const futureItems = parser.filterFuture(allItems, Date.now(), null);
        const catalog = parser.buildCatalog(allItems);
        const fetched_at = new Date().toISOString();

        const root = {
          fetched_at,
          source: parser.RSS_URL,
          count: futureItems.length,
          items: futureItems,
          catalog,
        };
        this._atomicWriteJson(this.dataFile, root);

        this.items = futureItems;
        this.catalog = catalog;
        this.lastFetchedAt = fetched_at;
        this.isUpdating = false;
        this.lastUpdateFailed = false;
        this.updateMessage = `已更新 ${futureItems.length} 条未来截止 · 会议库 ${catalog.length} 个`;
        return { ok: true, count: futureItems.length, catalogCount: catalog.length };
      } catch (err) {
        lastErr = err;
        if (attempt < maxAttempts) {
          await new Promise((r) => setTimeout(r, attempt * 1500));
        }
      }
    }

    this.isUpdating = false;
    this.lastUpdateFailed = true;
    this.updateMessage = `更新失败（保留本地缓存）：${lastErr ? lastErr.message : '网络异常'}`;
    return { ok: false, error: lastErr ? lastErr.message : '网络异常' };
  }

  async checkSoftwareUpdates(currentVersion, manual = false) {
    if (this.isCheckingSoftware) return null;
    if (!manual) {
      if (!this.preferences.auto_check_updates) return null;
      if (this.meta.lastUpdateCheck) {
        const elapsed = Date.now() - Date.parse(this.meta.lastUpdateCheck);
        if (elapsed < 86400 * 1000) return null;
      }
    }

    this.isCheckingSoftware = true;
    this.softwareMessage = '正在连接 GitHub 检查最新稳定版本…';
    try {
      const body = await this._httpGet(`https://api.github.com/repos/${GITHUB_REPO}/releases/latest`, {
        Accept: 'application/vnd.github+json',
        'User-Agent': 'CCFDDLReminder-Windows',
      }, 20000);
      const release = JSON.parse(body);
      this.isCheckingSoftware = false;
      if (release.draft || release.prerelease || !parser.versionParts(release.tag_name)) {
        this.softwareMessage = '未发现可用的稳定版发布信息。';
        return { ok: false };
      }
      this.meta.lastUpdateCheck = new Date().toISOString();
      this.meta.latestVersion = release.tag_name;
      this.meta.releaseNotes = release.body || '';
      this.saveMeta();

      const hasUpdate = parser.isNewerVersion(release.tag_name, currentVersion);
      this.softwareMessage = hasUpdate
        ? `发现新版本 ${release.tag_name}，可以前往下载页安装。`
        : `当前已是最新稳定版本（v${currentVersion}）。`;
      return {
        ok: true,
        hasUpdate,
        latestVersion: release.tag_name,
        notes: release.body || '',
        downloadUrl: `https://github.com/${GITHUB_REPO}/releases/latest`,
      };
    } catch (err) {
      this.isCheckingSoftware = false;
      this.softwareMessage = err.statusCode === 403
        ? 'GitHub API 请求受限，请稍后重试。'
        : `检查失败：${err.message}`;
      return { ok: false, error: this.softwareMessage };
    }
  }

  getSnapshot(currentVersion) {
    const nowMs = Date.now();
    const hasUpdate = Boolean(
      this.meta.latestVersion && parser.isNewerVersion(this.meta.latestVersion, currentVersion)
    );
    const filtered = this.getFilteredItems(nowMs);
    let selectionHint = null;
    if (!filtered.length && this.preferences.included_conferences.length) {
      const allTypes = { ...this.preferences, deadline_types: [] };
      const dates = parser.filterConferences(this.items, allTypes, nowMs, false);
      const hasHiddenMatch = parser.filterConferences(this.items, this.preferences, nowMs, false).length > 0;
      const other = hasHiddenMatch ? null : dates.find((item) => !this.preferences.hidden_ids.includes(item.id || item.guid));
      selectionHint = { other, hasDates: dates.length > 0 };
    }
    return {
      nowMs,
      selectionHint,
      missingConferences: this.preferences.included_conferences.filter((name) =>
        !filtered.some((item) => parser.matchesConferenceName(item.conference, item.base_name, name))
      ),
      catalogDeadlines: Array.from(parser.catalogDeadlines(this.items, this.preferences, nowMs)),
      currentVersion,
      preferences: this.preferences,
      items: this.items,
      catalog: this.catalog,
      upcoming: this.getUpcomingItems(nowMs),
      filtered,
      starred: this.getStarredItems(nowMs),
      widgetItems: this.getWidgetItems(nowMs),
      primary: this.getPrimaryStatusItem(nowMs),
      lastFetchedAt: this.lastFetchedAt,
      isDataStale: this.isDataStale(),
      isUpdating: this.isUpdating,
      updateMessage: this.updateMessage,
      lastUpdateFailed: this.lastUpdateFailed,
      domains: parser.CCF_DOMAINS,
      allDeadlineTypes: parser.ALL_DEADLINE_TYPES,
      deadlineTypeLabels: parser.DEADLINE_TYPE_LABELS,
      softwareUpdate: {
        isChecking: this.isCheckingSoftware,
        latestVersion: this.meta.latestVersion,
        lastChecked: this.meta.lastUpdateCheck,
        notes: this.meta.releaseNotes || '',
        message: this.softwareMessage,
        hasUpdate,
        downloadUrl: `https://github.com/${GITHUB_REPO}/releases/latest`,
      },
    };
  }
}

module.exports = { DataStore, GITHUB_REPO };
