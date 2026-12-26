'use strict';

const fs = require('fs');
const path = require('path');
const https = require('https');
const os = require('os');
const { promisify } = require('util');
const gunzip = promisify(require('zlib').gunzip);
const parser = require('./parser');
const issues = require('./issues');
const { Continuity, CalendarServer } = require('./continuity');
const { dateKey, daysApart, eventDay } = require('./renderer/format');

function mergeAgenda(timed, daily) {
  // All-day entries appear ahead of timed events on the same calendar day.
  if (!daily.length) return timed;
  const merged = [];
  let index = 0;
  for (const row of timed) {
    while (index < daily.length && daily[index].day <= eventDay(row)) merged.push(daily[index++]);
    merged.push(row);
  }
  return merged.concat(daily.slice(index));
}


function widgetSelection(preferences, filtered, starred) {
  const eligible = items => preferences.widget_layout === 'issues' ? items.filter(it => it.journal_id) : items;
  const favorites = preferences.widget_starred_only ? eligible(starred) : [];
  return favorites.length ? favorites : eligible(filtered);
}

const GITHUB_REPO = 'lw1912190101/CCFDDLReminder';
const BASELINE_PATH = path.join(__dirname, '..', 'assets', 'baseline.json');
const journalPath = name => path.join(__dirname, '..', 'assets', name + '.json');
const MAX_RESPONSE_SIZE = 16 * 1024 * 1024;

// Windows Defender/同步客户端可能短暂持有目标文件。只重试短暂的文件锁错误。
function withFileRetry(operation) {
  for (let i = 0; ; i++) {
    try {
      return operation();
    } catch (error) {
      if (!['EPERM', 'EBUSY'].includes(error.code) || i >= 4) throw error;
      Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 8 * 2 ** i);
    }
  }
}

class DataStore {
  constructor(baseDir) {
    this.baseDir = baseDir || path.join(os.homedir(), 'AppData', 'Roaming', 'CCFDDLReminder');
    this.dataFile = path.join(this.baseDir, 'conferences.json');
    this.prefFile = path.join(this.baseDir, 'preferences.json');
    this.metaFile = path.join(this.baseDir, 'meta.json');

    fs.mkdirSync(this.baseDir, { recursive: true });

    this.preferences = this._readJson(this.prefFile, null);
    this.preferencesDamaged = !this.validDiskPreferences();
    this.preferences = parser.mergePreferences(this.preferences);

    this.journals = [];
    const loadDirectory = name => {
      const data = this._readJson(journalPath(name), null);
      if (!Array.isArray(data?.journals)) return null;
      this.journals.push(...data.journals);
      const { edition, source, fetched_at } = data;
      return { edition, source, fetched_at };
    };
    this.journalCatalog = loadDirectory('journals');
    this.domesticCatalog = loadDirectory('domestic-journals');
    this.journalLinks = this._readJson(journalPath('journal-links'), {});
    this.issueFile = path.join(this.baseDir,'issues.json');
    this.photoFile = path.join(this.baseDir,'background.jpg');
    this.photoVersion = fs.existsSync(this.photoFile) ? fs.statSync(this.photoFile).mtimeMs : 0;
    this.issueFeed = issues.withCache(this._readJson(journalPath('issues'),{}),this._readJson(this.issueFile,null));
    this.checkingIssues = false;
    this.issueError = '';
    this.continuity = new Continuity(this);
    this.calendar = new CalendarServer(this);

    const cache = this._readJson(this.dataFile, null);
    this.usingBaseline = !Array.isArray(cache?.items) || !cache.items.length;
    const savedData = this.usingBaseline ? this._readJson(BASELINE_PATH, null) : cache;
    this.items = savedData?.items || [];
    this.catalog = (savedData && Array.isArray(savedData.catalog) && savedData.catalog.length)
      ? savedData.catalog.map(entry => ({ ...entry, id: entry.name.toLowerCase() }))
      : (this.items.length ? parser.buildCatalog(this.items) : []);
    this.source = this.usingBaseline ? null : savedData.source;
    this.validators = savedData?.validators || {};
    this.lastFetchedAt = this.usingBaseline ? null : savedData.fetched_at || null;
    this.preferences = parser.expandLegacySelections(this.preferences, this.catalog);

    this.meta = this._readJson(this.metaFile, {
      lastNotifiedDate: null,
      lastUpdateCheck: null,
      latestVersion: null,
      releaseNotes: '',
    });
    if (this.lastFetchedAt && this.meta.validatedCache === this.lastFetchedAt) {
      this.lastFetchedAt = this.meta.lastValidatedAt || this.lastFetchedAt;
    }
    this.cacheDate = savedData?.fetched_at;

    this.isUpdating = false;
    this.updateMessage = this.usingBaseline && this.catalog.length ? '正在使用内置会议库，联网后可获取最新日期。' : '';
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
    const body = JSON.stringify(obj, null, filePath === this.dataFile ? 0 : 2);
    try {
      withFileRetry(() => fs.writeFileSync(tmp, body, 'utf8'));
      withFileRetry(() => fs.renameSync(tmp, filePath));
    } finally {
      try { fs.unlinkSync(tmp); } catch { /* renamed or cleanup denied */ }
    }
  }

  validDiskPreferences() {
    if (!fs.existsSync(this.prefFile)) return true;
    try {
      const raw = this._readJson(this.prefFile,null);
      parser.portablePreferences(raw);
      parser.mergePreferences(raw,true);
      return true;
    } catch { return false; }
  }

  savePreferences(partial) {
    const next = parser.mergePreferences({ ...this.preferences, ...(partial || {}) }, true);
    const expanded = parser.expandLegacySelections(next, this.catalog);
    if (JSON.stringify(parser.portablePreferences(expanded)) !== JSON.stringify(parser.portablePreferences(this.preferences))) {
      this.continuity.backup(this.preferences);
    }
    if ((this.preferencesDamaged || !this.validDiskPreferences()) && fs.existsSync(this.prefFile)) {
      this.continuity.pauseForRecovery();
      fs.copyFileSync(this.prefFile,path.join(this.baseDir,'preferences-invalid-' + Date.now() + '.json'),fs.constants.COPYFILE_EXCL);
    }
    this._atomicWriteJson(this.prefFile, expanded);
    this.preferencesDamaged = false;
    this.preferences = expanded;
    return this.preferences;
  }

  saveMeta() {
    this._atomicWriteJson(this.metaFile, this.meta);
  }

  isDataStale() {
    if (!this.lastFetchedAt || !this.items.length || !this.items[0].catalog_name || this.catalog.length < 200) return true;
    const ts = Date.parse(this.lastFetchedAt);
    if (Number.isNaN(ts)) return true;
    return (Date.now() - ts) >= 6 * 3600 * 1000;
  }

  getEffectiveItems() {
    return parser.effectiveItems(this.items, this.preferences);
  }

  issueAgenda(nowMs) {
    const p = this.preferences;
    return issues.visible(this.issueFeed,nowMs)
      .filter(e => e.status === 'open' && !p.ignored_issues.includes(e.id) && !p.hidden_ids.includes(e.id)
        && (p.followed_journals.includes(e.journal_id) || p.starred_ids.includes(e.id)))
      .map(e => ({
        id:e.id, guid:e.id, type:'Issue', day:e.deadline, journal_id:e.journal_id,
        journal_name:e.name,conference:e.name + ' · ' + e.title, full_name:e.title, website:e.url,
        note:[e.stale ? '使用上次核实的日期' : '', e.previous ? '原定 ' + e.previous : ''].filter(Boolean).join(' · '),
        stale:e.stale,
      }));
  }

  async refreshIssues(fetch, now = new Date()) {
    if (this.checkingIssues) return {ok:false,busy:true};
    this.checkingIssues = true;
    this.issueError = '';
    try {
      const next = await issues.refresh(this.issueFeed,fetch,now);
      this._atomicWriteJson(this.issueFile,next);
      this.issueFeed = next;
      this.meta.lastIssueCheck = now.toISOString();
      this.saveMeta();
      return {ok:true};
    } catch {
      this.issueError = '写入失败，请检查本机文件权限。';
      return {ok:false,error:this.issueError};
    } finally { this.checkingIssues = false; }
  }

  issuesDue(forceRetry = false) {
    if (!this.preferences.issue_sync || this.checkingIssues) return false;
    const failed = this.issueFeed.sources.some(s => s.automatic && !s.ok);
    const elapsed = Date.now() - Date.parse(this.meta.lastIssueCheck);
    return !Number.isFinite(elapsed) || elapsed < 0 || (forceRetry && failed)
      || elapsed >= (failed ? 30 : 360) * 60000;
  }

  getFilteredItems(nowMs = Date.now()) {
    return mergeAgenda(parser.filterConferences(this.getEffectiveItems(), this.preferences, nowMs),this.issueAgenda(nowMs));
  }

  getUpcomingItems(nowMs = Date.now()) {
    const today = dateKey(nowMs);
    const days = this.preferences.remind_days_ahead;
    return this.getFilteredItems(nowMs).filter(it => it.day
      ? daysApart(today,it.day) <= days : it.deadline_ts <= nowMs/1000 + days*86400);
  }

  getStarredItems(nowMs = Date.now()) {
    const daily = this.issueAgenda(nowMs).filter(it => this.preferences.starred_ids.includes(it.id));
    return mergeAgenda(parser.getStarred(this.getEffectiveItems(), this.preferences, nowMs),daily);
  }

  // 唤醒时只补推最近一档。按条目 ID 和有效截止时间去重，延期后会重置。
  notifyStarred(send, nowMs = Date.now()) {
    if (!this.preferences.notify_starred) return;
    const hidden = new Set(this.preferences.hidden_ids);
    const previous = this.meta.notifiedMilestones || {};
    const next = {};
    for (const item of this.getStarredItems(nowMs)) {
      if (item.day) {
        const key = JSON.stringify([item.id,item.day]);
        const local = new Date(nowMs);
        const days = daysApart(dateKey(local), item.day);
        if (Object.hasOwn(previous,key)) next[key] = previous[key];
        const due = local.getHours()*60 + local.getMinutes() >= this.preferences.notify_hour*60 + this.preferences.notify_minute;
        if (due && !item.stale && [3,1,0].includes(days) && previous[key] !== days
            && send(item,null,days) !== false) next[key] = days;
        continue;
      }
      const key = JSON.stringify([item.id || item.guid, item.deadline_ts]);
      const seconds = item.deadline_ts - nowMs / 1000;
      const hours = [1, 6, 24, 72].find(h => seconds <= h * 3600);
      if (previous[key]) next[key] = previous[key];
      if (!hours || hidden.has(item.id || item.guid) || (previous[key] && previous[key] <= hours)) continue;
      if (send(item, hours) !== false) next[key] = hours;
    }
    if (JSON.stringify(previous) !== JSON.stringify(next)) {
      this.meta.notifiedMilestones = next;
      this.saveMeta();
    }
  }

  getPrimaryStatusItem(nowMs = Date.now()) {
    const first = this.getFilteredItems(nowMs)[0];
    if (first) return first;
    if (this.preferences.included_conferences.some((name) => name.trim())) return null;
    return this.getStarredItems(nowMs)[0] || null;
  }

  getWidgetItems(nowMs = Date.now()) {
    return widgetSelection(this.preferences,this.getFilteredItems(nowMs),
      this.preferences.widget_starred_only ? this.getStarredItems(nowMs) : []);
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

  async _httpGet(url, headers = {}, timeoutMs = 25000, redirects = 0) {
    const res = await new Promise((resolve, reject) => {
      const req = https.get(url, {
        headers: { 'Accept-Encoding': 'gzip', ...headers },
        signal: AbortSignal.timeout(timeoutMs),
      }, resolve);
      req.on('error', reject);
    });
    const { statusCode, headers: responseHeaders } = res;
    if (statusCode === 304) {
      res.resume();
      return { statusCode, headers: responseHeaders };
    }
    if (statusCode >= 300 && statusCode < 400 && responseHeaders.location && redirects < 5) {
      res.resume();
      const target = new URL(responseHeaders.location, url);
      if (target.protocol !== 'https:') throw new Error('数据源重定向需要 HTTPS');
      return this._httpGet(target.href, headers, timeoutMs, redirects + 1);
    }
    if (statusCode !== 200) {
      res.resume();
      throw Object.assign(new Error(`HTTP ${statusCode}`), { statusCode });
    }
    const chunks = [];
    let size = 0;
    for await (const chunk of res) {
      size += chunk.length;
      if (size > MAX_RESPONSE_SIZE) throw new Error('数据源返回内容过大');
      chunks.push(chunk);
    }
    let body = Buffer.concat(chunks);
    if (responseHeaders['content-encoding']?.toLowerCase() === 'gzip') {
      body = await gunzip(body, { maxOutputLength: MAX_RESPONSE_SIZE });
    }
    return { statusCode, headers: responseHeaders, body: body.toString('utf8') };
  }

  async refreshData(appVersion = require('../package.json').version, maxAttempts = 2) {
    if (this.isUpdating) return { ok: false, busy: true };
    this.isUpdating = true;
    this.updateMessage = '正在从 ccfddl.com 获取最新会议数据…';
    try {
      let lastError;
      for (let attempt = 1; attempt <= maxAttempts; attempt++) {
        const source = attempt === 1 ? parser.RSS_URL : parser.MIRROR_URL;
        const headers = {
          'User-Agent': `CCFDDLReminder/${appVersion} (+Windows)`,
          Accept: 'application/xml, text/xml, */*',
        };
        // 缓存校验器只属于产生它的源。旧缓存没有历史节点，需完整刷新一次。
        if (this.source === source && this.items[0]?.catalog_name) {
          if (this.validators.etag) headers['If-None-Match'] = this.validators.etag;
          if (this.validators.lastModified) headers['If-Modified-Since'] = this.validators.lastModified;
        }
        try {
          const response = await this._httpGet(source, headers);
          const fetched_at = new Date().toISOString();
          if (response.statusCode === 304) {
            if (!headers['If-None-Match'] && !headers['If-Modified-Since']) throw new Error('缺少可用缓存');
            this.meta.validatedCache = this.cacheDate;
            this.meta.lastValidatedAt = fetched_at;
            this.saveMeta();
            this.lastFetchedAt = fetched_at;
            this.lastUpdateFailed = false;
            this.updateMessage = '会议数据已是最新，继续使用本地缓存。';
            return { ok: true, notModified: true };
          }
          if (!/<\/rss>\s*$/i.test(response.body)) throw new Error('会议数据不完整');
          const items = parser.parseRSS(response.body);
          const catalog = parser.buildCatalog(items);
          if (!items.some(it => Number.isFinite(it.deadline_ts)) ||
              (!this.usingBaseline && catalog.length < this.catalog.length / 2)) {
            throw new Error('会议数据异常，已保留上次完整数据');
          }
          const validators = {
            etag: response.headers.etag,
            lastModified: response.headers['last-modified'],
          };
          this._atomicWriteJson(this.dataFile, { fetched_at, source, validators, count: items.length, items, catalog });
          this.items = items;
          this.catalog = catalog;
          this.preferences = parser.expandLegacySelections(this.preferences, catalog);
          this.validators = validators;
          this.source = source;
          this.cacheDate = fetched_at;
          this.lastFetchedAt = fetched_at;
          this.usingBaseline = false;
          this.lastUpdateFailed = false;
          const count = parser.filterFuture(items, Date.now(), null).length;
          const prefix = source === parser.RSS_URL ? '' : '通过 GitHub 镜像';
          this.updateMessage = `${prefix}已更新 ${count} 条未来截止 · 会议库 ${catalog.length} 个`;
          return { ok: true, count, catalogCount: catalog.length, source };
        } catch (error) {
          lastError = error;
          if (['EPERM', 'EACCES', 'EBUSY', 'ENOSPC'].includes(error.code)) break;
        }
      }
      this.lastUpdateFailed = true;
      const message = lastError?.message || '网络异常';
      this.updateMessage = `更新失败（${this.usingBaseline ? '显示内置会议库' : '保留本地缓存'}）：${message}`;
      return { ok: false, error: message };
    } finally {
      this.isUpdating = false;
    }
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
      const { body } = await this._httpGet(`https://api.github.com/repos/${GITHUB_REPO}/releases/latest`, {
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
    const effective = this.getEffectiveItems();
    const future = parser.filterFuture(effective, nowMs, null);
    const daily = this.issueAgenda(nowMs);
    const filtered = mergeAgenda(parser.filterConferences(future, this.preferences, nowMs),daily);
    const starred = mergeAgenda(parser.getStarred(future, this.preferences, nowMs),
      daily.filter(it => this.preferences.starred_ids.includes(it.id)));
    const horizon = nowMs / 1000 + this.preferences.remind_days_ahead * 86400;
    // IPC 只传仍有待办的届次及本地修改过的条目，保留这些届次的完整时间线。
    const seriesKey = item => [item.conference, item.catalog_name].join('\n');
    const active = new Set(future.map(seriesKey));
    const items = effective.filter(item => Number.isFinite(item.deadline_ts)
      && (active.has(seriesKey(item)) || Object.hasOwn(this.preferences.deadline_overrides, item.id)))
      .sort((a, b) => a.deadline_ts - b.deadline_ts);
    const skipped = hasUpdate && this.preferences.skipped_release_version === this.meta.latestVersion;
    let selectionHint = null;
    if (!filtered.length && this.preferences.included_conferences.length) {
      const allTypes = { ...this.preferences, deadline_types: [] };
      const dates = parser.filterConferences(future, allTypes, nowMs, false);
      const hasHiddenMatch = parser.filterConferences(future, this.preferences, nowMs, false).length > 0;
      const other = hasHiddenMatch ? null : dates.find((item) => !this.preferences.hidden_ids.includes(item.id || item.guid));
      selectionHint = { other, hasDates: dates.length > 0 };
    }
    return {
      nowMs,
      selectionHint,
      missingConferences: this.preferences.included_conferences.filter((name) =>
        !filtered.some((item) => item.type !== 'Custom' && parser.matchesConferenceName(item.conference, item.base_name, name, item.catalog_name))
      ),
      catalogDeadlines: Array.from(parser.catalogDeadlines(future, this.preferences, nowMs)),
      currentVersion,
      preferences: this.preferences,
      items:items.concat(daily),
      issues:issues.visible(this.issueFeed,nowMs),
      issueSources:this.issueFeed.sources,
      checkingIssues:this.checkingIssues,
      issueError:this.issueError,
      journalLinks:this.journalLinks,
      transfer:this.continuity.snapshot(),
      calendarEnabled:!!this.calendar.url,
      calendarError:this.calendar.error,
      photoVersion:this.photoVersion,
      usingBaseline: this.usingBaseline,
      catalog: this.catalog,
      journalCatalog: this.journalCatalog,
      domesticCatalog: this.domesticCatalog,
      journals: this.journals.concat(this.preferences.custom_journals),
      upcoming: filtered.filter(it => it.day ? daysApart(dateKey(nowMs),it.day) <= this.preferences.remind_days_ahead
        : it.deadline_ts <= horizon),
      filtered,
      starred,
      widgetItems: widgetSelection(this.preferences,filtered,starred),
      primary: filtered[0] || (this.preferences.included_conferences.some(name => name.trim()) ? null : starred[0] || null),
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
        skipped,
        hasUpdate: hasUpdate && !skipped,
        downloadUrl: `https://github.com/${GITHUB_REPO}/releases/latest`,
      },
    };
  }
}

module.exports = { DataStore, GITHUB_REPO };
