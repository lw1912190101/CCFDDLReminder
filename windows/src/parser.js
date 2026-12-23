'use strict';

/**
 * 纯 JS ccfddl.com RSS 解析器、多时区处理、385 会议库聚合、筛选与 ICS 生成器
 * 与 macOS 版 Shared/SharedModels.swift & Shared/CCFDDLParser.swift 保持 100% 行为一致
 */

const RSS_URL = 'https://ccfddl.com/conference/deadlines/deadlines_en.xml';

const CCF_DOMAINS = [
  { abbr: 'AI', name: '人工智能', shortName: '人工智能' },
  { abbr: 'SE', name: '软件工程/系统软件/程序设计语言', shortName: '软件工程与系统' },
  { abbr: 'SC', name: '网络与信息安全', shortName: '网络与信息安全' },
  { abbr: 'DS', name: '计算机体系结构/并行与分布计算/存储系统', shortName: '体系结构与存储' },
  { abbr: 'CG', name: '计算机图形学与多媒体', shortName: '图形学与多媒体' },
  { abbr: 'DB', name: '数据库/数据挖掘/内容检索', shortName: '数据库与数据挖掘' },
  { abbr: 'NW', name: '计算机网络', shortName: '计算机网络' },
  { abbr: 'HI', name: '人机交互与普适计算', shortName: '人机交互与普适' },
  { abbr: 'CT', name: '计算机科学理论', shortName: '计算机科学理论' },
  { abbr: 'MX', name: '交叉/综合/新兴', shortName: '交叉/综合/新兴' },
];

const DOMAIN_BY_ABBR = Object.fromEntries(CCF_DOMAINS.map((d) => [d.abbr, d]));

const ALL_DEADLINE_TYPES = [
  'Paper Submission',
  'Abstract Deadline',
  'Rebuttal',
  'Notification',
  'Camera Ready',
  'Workshop',
  'Conference Opening',
  'Other',
];

const DEADLINE_TYPE_LABELS = {
  'Paper Submission': '论文投稿',
  'Abstract Deadline': '摘要提交',
  Rebuttal: '作者答辩',
  Notification: '录用通知',
  'Conference Opening': '会议开幕',
  'Camera Ready': '终稿提交',
  Workshop: '研讨会',
  Deadline: '投稿截止',
  Other: '其他',
};

const REGIONAL_IANA = {
  PT: 'America/Los_Angeles',
  PACIFIC: 'America/Los_Angeles',
  ET: 'America/New_York',
  EASTERN: 'America/New_York',
  CT: 'America/Chicago',
  CENTRAL: 'America/Chicago',
  MT: 'America/Denver',
  MOUNTAIN: 'America/Denver',
  CET: 'Europe/Paris',
  UK: 'Europe/London',
  BST: 'Europe/London',
  JST: 'Asia/Tokyo',
  KST: 'Asia/Seoul',
  HKT: 'Asia/Hong_Kong',
  SGT: 'Asia/Singapore',
  IST: 'Asia/Kolkata',
  AEST: 'Australia/Sydney',
  AEDT: 'Australia/Sydney',
};

const FIXED_OFFSETS_HOURS = {
  PST: -8, PDT: -7,
  EST: -5, EDT: -4,
  CST: -6, CDT: -5,
  MST: -7, MDT: -6,
  CEST: 2, WET: 0, WEST: 1,
  EET: 2, EEST: 3,
};

const DEFAULT_PREFERENCES = {
  ccf_levels: ['A', 'B'],
  include_no_ccf: false,
  categories: [],
  keywords: [],
  excluded_conferences: [],
  included_conferences: [],
  deadline_types: ['Paper Submission', 'Abstract Deadline'],
  remind_days_ahead: 7,
  notify_daily: true,
  notify_hour: 9,
  notify_minute: 0,
  max_menu_items: 10,
  menubar_display_mode: 'nameAndCountdown', // nameAndCountdown | countdownOnly | iconOnly
  starred_ids: [],
  hidden_ids: [],
  widget_starred_only: false,
  skipped_release_version: null,
  auto_check_updates: true,
  // Windows 专属界面配置
  taskbar_bar_enabled: true,
  taskbar_bar_x: null,
  taskbar_bar_y: null,
  desktop_widget_enabled: false,
  desktop_widget_size: 'medium', // small | medium | large
  desktop_widget_always_on_top: false,
  desktop_widget_x: null,
  desktop_widget_y: null,
  launch_at_login: false,
};

function mergePreferences(saved) {
  const base = { ...DEFAULT_PREFERENCES };
  if (!saved || typeof saved !== 'object') return base;
  for (const key of Object.keys(DEFAULT_PREFERENCES)) {
    if (saved[key] !== undefined && saved[key] !== null) {
      base[key] = saved[key];
    } else if (key === 'skipped_release_version' || key.endsWith('_x') || key.endsWith('_y')) {
      if (saved[key] === null) base[key] = null;
    }
  }
  return base;
}

function decodeXmlEntities(str) {
  if (!str) return '';
  return str
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
    .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))
    .replace(/&#(\d+);/g, (_, dec) => String.fromCodePoint(parseInt(dec, 10)))
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&amp;/g, '&');
}

function extractTag(block, tagName) {
  const re = new RegExp(`<${tagName}(?:\\s[^>]*)?>([\\s\\S]*?)<\\/${tagName}>`, 'i');
  const m = block.match(re);
  return m ? decodeXmlEntities(m[1]).trim() : '';
}

/**
 * 利用 Intl.DateTimeFormat 精确计算指定 IANA 时区在某墙钟时间对应的 UTC epoch 毫秒（含夏令时）
 */
function wallClockToEpochMs(year, month, day, hour, minute, second, ianaTimeZone) {
  const guessUtc = Date.UTC(year, month - 1, day, hour, minute, second);
  const fmt = new Intl.DateTimeFormat('en-US', {
    timeZone: ianaTimeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  });

  function partsToUtc(ms) {
    const parts = fmt.formatToParts(new Date(ms));
    const map = {};
    for (const p of parts) map[p.type] = p.value;
    const h = map.hour === '24' ? 0 : parseInt(map.hour, 10);
    return Date.UTC(
      parseInt(map.year, 10),
      parseInt(map.month, 10) - 1,
      parseInt(map.day, 10),
      h,
      parseInt(map.minute, 10),
      parseInt(map.second, 10)
    );
  }

  let offset1 = partsToUtc(guessUtc) - guessUtc;
  let result = guessUtc - offset1;
  // 第二次校正，确保跨夏令时边界精准
  let offset2 = partsToUtc(result) - result;
  if (offset2 !== offset1) {
    result = guessUtc - offset2;
  }
  return result;
}

function parseDeadlineDate(text) {
  if (!text) return null;
  const m = text.match(/Deadline\s*\(([^)]+)\):\s*(\d{4})-(\d{2})-(\d{2})\s+(\d{2}):(\d{2}):(\d{2})/);
  if (!m) return null;

  const tzLabel = m[1].trim();
  const upper = tzLabel.toUpperCase();
  const year = parseInt(m[2], 10);
  const month = parseInt(m[3], 10);
  const day = parseInt(m[4], 10);
  const hour = parseInt(m[5], 10);
  const minute = parseInt(m[6], 10);
  const second = parseInt(m[7], 10);

  if (upper === 'AOE') {
    return new Date(Date.UTC(year, month - 1, day, hour, minute, second) + 12 * 3600 * 1000);
  }
  if (upper === 'UTC' || upper === 'GMT' || upper === 'Z') {
    return new Date(Date.UTC(year, month - 1, day, hour, minute, second));
  }

  const utcMatch = upper.match(/^(?:UTC|GMT)([+-])(\d{1,2})(?::(\d{2}))?$/);
  if (utcMatch) {
    const sign = utcMatch[1] === '-' ? -1 : 1;
    const offH = parseInt(utcMatch[2], 10);
    const offM = utcMatch[3] ? parseInt(utcMatch[3], 10) : 0;
    if (offH > 14 || offM > 59) return null;
    const offsetMs = sign * (offH * 3600 + offM * 60) * 1000;
    return new Date(Date.UTC(year, month - 1, day, hour, minute, second) - offsetMs);
  }

  if (REGIONAL_IANA[upper]) {
    try {
      return new Date(wallClockToEpochMs(year, month, day, hour, minute, second, REGIONAL_IANA[upper]));
    } catch {
      return null;
    }
  }

  if (Object.prototype.hasOwnProperty.call(FIXED_OFFSETS_HOURS, upper)) {
    const offsetMs = FIXED_OFFSETS_HOURS[upper] * 3600 * 1000;
    return new Date(Date.UTC(year, month - 1, day, hour, minute, second) - offsetMs);
  }

  if (tzLabel.includes('/')) {
    try {
      return new Date(wallClockToEpochMs(year, month, day, hour, minute, second, tzLabel));
    } catch {
      return null;
    }
  }

  return null;
}

function parseConferenceNameAndNote(title) {
  const notes = [];
  const bracketRe = /\[([^\]]+)\]/g;
  let bm;
  while ((bm = bracketRe.exec(title)) !== null) {
    const t = bm[1].trim();
    if (t) notes.push(t);
  }

  let name = title.replace(/\[[^\]]*\]/g, ' ');
  const suffixes = [
    'abstract deadline', 'abstract submission', 'rebuttal submission', 'author response',
    'final decisions', 'final decision', 'author notification', 'notification',
    'decisions', 'decision', 'acceptance', 'camera-ready deadline', 'camera ready deadline',
    'camera-ready', 'camera ready', 'conference opening', 'paper submission deadline',
    'paper submission', 'submission deadline', 'submission', 'workshop deadline',
    'workshop', 'abstract', 'rebuttal', 'opening', 'deadline',
  ];

  for (let pass = 0; pass < 2; pass++) {
    let changed = false;
    for (const s of suffixes) {
      const escaped = s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const next = name.replace(new RegExp(`\\s+${escaped}\\s*$`, 'i'), '');
      if (next !== name) {
        name = next;
        changed = true;
      }
    }
    const rNext = name.replace(/\s+round\s*\d+\s*$/i, '');
    if (rNext !== name) {
      name = rNext;
      changed = true;
    }
    if (!changed) break;
  }

  name = name.replace(/\s{2,}/g, ' ').trim();
  return {
    conference: name || title,
    note: notes.length ? notes.join(' · ') : null,
  };
}

function extractBaseConferenceName(conference) {
  return (conference || '').trim().replace(/\s+20\d{2}$/, '').trim();
}

function shortConferenceName(conference) {
  let text = extractBaseConferenceName(conference);
  const prefixes = ['ACM/IEEE ', 'IEEE/ACM ', 'IEEE/CVF ', 'ACM ', 'IEEE ', 'USENIX ', 'IFIP ', 'SIAM '];
  for (const p of prefixes) {
    if (text.startsWith(p) && text.length > p.length + 2) {
      text = text.slice(p.length);
      break;
    }
  }
  text = text.trim();
  if (text.length > 14) return text.slice(0, 13) + '…';
  return text || conference;
}

function detectType(title, guid, description, note) {
  const noteLower = (note || '').toLowerCase();
  const gm = (guid || '').match(/-\d{4}-([a-zA-Z_-]+)-\d{4}-/);
  if (gm) {
    switch (gm[1].toLowerCase()) {
      case 'abstract': return 'Abstract Deadline';
      case 'rebuttal': return 'Rebuttal';
      case 'decision':
      case 'notification': return 'Notification';
      case 'camera_ready':
      case 'cameraready':
      case 'camera-ready': return 'Camera Ready';
      case 'opening': return 'Conference Opening';
      case 'workshop': return 'Workshop';
      case 'deadline':
      case 'submission':
      case 'paper':
        if (noteLower.includes('camera-ready') || noteLower.includes('camera ready')) return 'Camera Ready';
        if (noteLower.includes('workshop') && !noteLower.includes('main') && !noteLower.includes('conference')) return 'Workshop';
        return 'Paper Submission';
      default:
        break;
    }
  }

  const cleanTitle = (title || '').replace(/\[[^\]]*\]/g, ' ').toLowerCase();
  const ordered = [
    ['Abstract Deadline', ['abstract']],
    ['Rebuttal', ['rebuttal', 'author response']],
    ['Notification', ['final decisions', 'final decision', 'notification', 'decision', 'acceptance']],
    ['Conference Opening', ['conference opening', 'opening']],
    ['Camera Ready', ['camera ready', 'camera-ready']],
    ['Workshop', ['workshop']],
    ['Paper Submission', ['paper submission', 'submission', 'deadline']],
  ];
  for (const [typeName, kws] of ordered) {
    if (kws.some((k) => cleanTitle.includes(k))) return typeName;
  }
  const descLower = (description || '').toLowerCase();
  for (const [typeName, kws] of ordered) {
    if (typeName === 'Paper Submission') continue;
    if (kws.some((k) => descLower.includes(k))) return typeName;
  }
  return 'Other';
}

function parseCategory(text) {
  const m = (text || '').match(/^Category:\s*(.+)$/m);
  if (!m) return { abbr: null, name: null };
  const raw = m[1].trim();
  const m2 = raw.match(/\(([A-Z]{2,})\)\s*$/);
  if (m2) {
    const abbr = m2[1].toUpperCase();
    const stripped = raw.replace(/\s*\([A-Z]{2,}\)\s*$/, '').trim();
    const resolved = stripped || (DOMAIN_BY_ABBR[abbr] ? DOMAIN_BY_ABBR[abbr].name : abbr);
    return { abbr, name: resolved };
  }
  return { abbr: null, name: raw || null };
}

function parseCCFLevels(text) {
  const ccfM = (text || '').match(/\bCCF\s+([ABC])\b/i);
  const coreM = (text || '').match(/\bCORE\s+(A\*|A|B|C)\b/i);
  const thcplM = (text || '').match(/\bTHCPL\s+([ABC])\b/i);
  return {
    ccf: ccfM ? ccfM[1].toUpperCase() : null,
    core: coreM ? coreM[1].toUpperCase() : null,
    thcpl: thcplM ? thcplM[1].toUpperCase() : null,
  };
}

function parseDescriptionMetadata(description) {
  const lines = (description || '').split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  const full_name = lines[0] || null;
  const matchLine = (prefix) => {
    const m = (description || '').match(new RegExp(`^${prefix}:\\s*(.+)$`, 'm'));
    return m ? m[1].trim() : null;
  };
  return {
    full_name,
    date: matchLine('Date'),
    location: matchLine('Location'),
    website: matchLine('Conference Website'),
    dblp: matchLine('DBLP'),
  };
}

function parseRSS(xmlString) {
  const items = [];
  const itemRe = /<item\b[^>]*>([\s\S]*?)<\/item>/gi;
  let m;
  while ((m = itemRe.exec(xmlString)) !== null) {
    const block = m[1];
    const title = extractTag(block, 'title');
    const link = extractTag(block, 'link');
    const description = extractTag(block, 'description');
    const pubDate = extractTag(block, 'pubDate');
    const guid = extractTag(block, 'guid');

    const { conference, note } = parseConferenceNameAndNote(title);
    const type = detectType(title, guid, description, note);
    let dt = parseDeadlineDate(description);
    if (!dt && pubDate) {
      const parsedPub = Date.parse(pubDate);
      if (!Number.isNaN(parsedPub)) dt = new Date(parsedPub);
    }
    const meta = parseDescriptionMetadata(description);
    const deadline_ts = dt ? dt.getTime() / 1000 : null;
    const id = guid || `${conference}|${type}|${Math.floor(deadline_ts || 0)}`;

    items.push({
      id,
      title,
      conference,
      base_name: extractBaseConferenceName(conference),
      type,
      link,
      guid,
      deadline: dt ? dt.toISOString() : null,
      deadline_ts,
      ...meta,
      note,
      category: parseCategory(description),
      ccf: parseCCFLevels(description),
    });
  }
  if (!items.length) {
    throw new Error('未从数据源解析到有效会议条目');
  }
  return items;
}

function filterFuture(items, nowMs = Date.now(), maxDays = 365) {
  const nowTs = nowMs / 1000;
  const maxTs = maxDays != null ? nowTs + maxDays * 86400 : null;
  return items
    .filter((it) => Number.isFinite(it.deadline_ts) && it.deadline_ts >= nowTs && (maxTs == null || it.deadline_ts <= maxTs))
    .sort((a, b) => (a.deadline_ts || 0) - (b.deadline_ts || 0));
}

function buildCatalog(allItems) {
  const map = new Map();
  for (const item of allItems) {
    const base = item.base_name || extractBaseConferenceName(item.conference);
    if (!base) continue;
    const key = base.toLowerCase();
    const ym = (item.conference || '').match(/\b(20\d{2})\b/);
    const year = ym ? parseInt(ym[1], 10) : null;
    const website = item.website || item.link || null;

    if (map.has(key)) {
      const ex = map.get(key);
      const preferNew = (year || 0) >= (ex.latest_year || 0);
      map.set(key, {
        id: key,
        name: preferNew ? base : ex.name,
        full_name: (preferNew ? item.full_name : ex.full_name) || ex.full_name || item.full_name,
        category: ex.category && ex.category.abbr ? ex.category : item.category,
        ccf: {
          ccf: (item.ccf && item.ccf.ccf) || (ex.ccf && ex.ccf.ccf) || null,
          core: (item.ccf && item.ccf.core) || (ex.ccf && ex.ccf.core) || null,
          thcpl: (item.ccf && item.ccf.thcpl) || (ex.ccf && ex.ccf.thcpl) || null,
        },
        website: preferNew ? (website || ex.website) : (ex.website || website),
        dblp: item.dblp || ex.dblp || null,
        latest_year: Math.max(ex.latest_year || 0, year || 0) || null,
      });
    } else {
      map.set(key, {
        id: key,
        name: base,
        full_name: item.full_name || null,
        category: item.category || { abbr: null, name: null },
        ccf: item.ccf || { ccf: null, core: null, thcpl: null },
        website,
        dblp: item.dblp || null,
        latest_year: year,
      });
    }
  }

  const rankOrder = (ccf) => ({ A: 0, B: 1, C: 2 }[ccf] ?? 3);
  return Array.from(map.values()).sort((a, b) => {
    const r = rankOrder(a.ccf && a.ccf.ccf) - rankOrder(b.ccf && b.ccf.ccf);
    if (r !== 0) return r;
    return a.name.localeCompare(b.name, 'en', { sensitivity: 'base' });
  });
}

function matchesConferenceName(conference, baseName, query) {
  const key = (query || '').trim().toLowerCase();
  if (!key) return false;
  const base = (baseName || extractBaseConferenceName(conference)).toLowerCase();
  const alias = base.replace(/^(?:acm\/ieee|ieee\/acm|ieee\/cvf|acm|ieee|usenix|ifip|siam) /, '');
  return key === base || key === (conference || '').toLowerCase() || key === alias;
}

function acceptsDeadlineType(types, type) {
  return !types.size || types.has(type) || (type === 'Deadline' && types.has('Paper Submission'));
}

function catalogDeadlines(items, prefs, nowMs = Date.now()) {
  const types = new Set(prefs.deadline_types || []);
  const hidden = new Set(prefs.hidden_ids || []);
  const map = new Map();
  for (const item of items) {
    if (!Number.isFinite(item.deadline_ts) || item.deadline_ts <= nowMs / 1000) continue;
    if (!acceptsDeadlineType(types, item.type) || hidden.has(item.id || item.guid)) continue;
    const base = (item.base_name || extractBaseConferenceName(item.conference)).toLowerCase();
    if (!map.has(base) || item.deadline_ts < map.get(base).deadline_ts) map.set(base, item);
  }
  return map;
}

function filterConferences(items, prefs, nowMs = Date.now(), respectHidden = true) {
  const nowTs = nowMs / 1000;
  const levels = new Set((prefs.ccf_levels || []).map((x) => x.toUpperCase()));
  const categories = new Set((prefs.categories || []).map((x) => x.toUpperCase()));
  const types = new Set(prefs.deadline_types || []);
  const included = (prefs.included_conferences || []).map((x) => x.trim().toLowerCase()).filter(Boolean);
  const excluded = (prefs.excluded_conferences || []).map((x) => x.trim().toLowerCase()).filter(Boolean);
  const keywords = (prefs.keywords || []).map((x) => x.trim().toLowerCase()).filter(Boolean);
  const hidden = respectHidden ? new Set(prefs.hidden_ids || []) : new Set();

  return items
    .filter((item) => {
      if (!Number.isFinite(item.deadline_ts) || item.deadline_ts <= nowTs) return false;
      const itemId = item.id || item.guid;
      if (hidden.size && hidden.has(itemId)) return false;

      if (!acceptsDeadlineType(types, item.type)) return false;

      const baseName = item.base_name || extractBaseConferenceName(item.conference);
      if (included.length) {
        return included.some((q) => matchesConferenceName(item.conference, baseName, q));
      }
      if (excluded.some((q) => matchesConferenceName(item.conference, baseName, q))) return false;

      const ccf = item.ccf && item.ccf.ccf ? item.ccf.ccf.toUpperCase() : null;
      if (ccf) {
        if (levels.size && !levels.has(ccf)) return false;
      } else if (!prefs.include_no_ccf) {
        return false;
      }

      if (categories.size) {
        const abbr = (item.category && item.category.abbr ? item.category.abbr : '').toUpperCase();
        if (!categories.has(abbr)) return false;
      }

      if (keywords.length) {
        const hay = [
          item.conference, item.full_name || '',
          (item.category && item.category.name) || '',
          (item.category && item.category.abbr) || '',
          item.title || '', item.note || '',
        ].join(' ').toLowerCase();
        if (!keywords.some((kw) => hay.includes(kw))) return false;
      }
      return true;
    })
    .sort((a, b) => (a.deadline_ts || 0) - (b.deadline_ts || 0));
}

function getUpcoming(items, prefs, nowMs = Date.now()) {
  const nowTs = nowMs / 1000;
  const horizon = nowTs + Math.max(1, prefs.remind_days_ahead || 7) * 86400;
  return filterConferences(items, prefs, nowMs).filter((it) => it.deadline_ts > nowTs && it.deadline_ts <= horizon);
}

function getStarred(items, prefs, nowMs = Date.now()) {
  const nowTs = nowMs / 1000;
  const set = new Set(prefs.starred_ids || []);
  if (!set.size) return [];
  return items
    .filter((it) => Number.isFinite(it.deadline_ts) && it.deadline_ts > nowTs && set.has(it.id || it.guid))
    .sort((a, b) => (a.deadline_ts || 0) - (b.deadline_ts || 0));
}

function formatRemaining(deadlineTs, nowMs = Date.now()) {
  if (!Number.isFinite(deadlineTs)) return '未知';
  const delta = deadlineTs - nowMs / 1000;
  if (delta <= 0) return '已截止';
  if (delta < 60) return '不足 1 分钟';
  const sec = Math.floor(delta);
  const days = Math.floor(sec / 86400);
  const hours = Math.floor((sec % 86400) / 3600);
  if (days > 0) return hours > 0 ? `${days} 天 ${hours} 时` : `${days} 天`;
  if (hours > 0) {
    const mins = Math.floor((sec % 3600) / 60);
    return mins > 0 && hours < 6 ? `${hours} 时 ${mins} 分` : `${hours} 小时`;
  }
  return `${Math.floor(sec / 60)} 分钟`;
}

function formatCompactRemaining(deadlineTs, nowMs = Date.now()) {
  if (!Number.isFinite(deadlineTs)) return '';
  const delta = deadlineTs - nowMs / 1000;
  if (delta <= 0) return '已截止';
  if (delta < 60) return '<1分';
  const sec = Math.floor(delta);
  const days = Math.floor(sec / 86400);
  if (days >= 1) return `${days}天`;
  const hours = Math.floor(sec / 3600);
  if (hours >= 1) return `${hours}时`;
  return `${Math.max(1, Math.floor(sec / 60))}分`;
}

function getUrgency(deadlineTs, nowMs = Date.now()) {
  if (!Number.isFinite(deadlineTs)) return 'later';
  const delta = deadlineTs - nowMs / 1000;
  if (delta <= 0) return 'expired';
  if (delta < 3 * 86400) return 'critical';
  if (delta < 7 * 86400) return 'soon';
  if (delta < 30 * 86400) return 'upcoming';
  return 'later';
}

function buildICS(item, nowMs = Date.now()) {
  if (!Number.isFinite(item.deadline_ts)) return null;
  const fmtUtc = (ms) => {
    const d = new Date(ms);
    const pad = (n) => String(n).padStart(2, '0');
    return `${d.getUTCFullYear()}${pad(d.getUTCMonth() + 1)}${pad(d.getUTCDate())}T${pad(d.getUTCHours())}${pad(d.getUTCMinutes())}${pad(d.getUTCSeconds())}Z`;
  };
  const esc = (s) => String(s || '').replace(/\\/g, '\\\\').replace(/;/g, '\\;').replace(/,/g, '\\,').replace(/\r?\n/g, '\\n');
  const dlMs = item.deadline_ts * 1000;
  const levelPrefix = item.ccf && item.ccf.ccf ? `[CCF-${item.ccf.ccf}] ` : '';
  const typeLabel = DEADLINE_TYPE_LABELS[item.type] || item.type;
  const summary = `${levelPrefix}${item.conference} · ${typeLabel}`;
  const url = item.website || item.link || '';
  const descParts = [];
  if (item.full_name) descParts.push(item.full_name);
  if (item.note) descParts.push(`备注：${item.note}`);
  if (item.date) descParts.push(`会议日期：${item.date}`);
  if (item.location) descParts.push(`地点：${item.location}`);
  if (url) descParts.push(`官网：${url}`);

  const uid = String(item.id || item.guid || item.conference).replace(/\s+/g, '_');
  const lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//CCFDDLReminder//Windows//ZH',
    'CALSCALE:GREGORIAN',
    'BEGIN:VEVENT',
    `UID:${esc(uid)}@ccfddlreminder`,
    `DTSTAMP:${fmtUtc(nowMs)}`,
    `DTSTART:${fmtUtc(dlMs - 3600 * 1000)}`,
    `DTEND:${fmtUtc(dlMs)}`,
    `SUMMARY:${esc(summary)}`,
  ];
  if (descParts.length) lines.push(`DESCRIPTION:${esc(descParts.join('\n'))}`);
  if (item.location) lines.push(`LOCATION:${esc(item.location)}`);
  if (url && /^https?:\/\//i.test(url)) lines.push(`URL:${url}`);
  lines.push(
    'BEGIN:VALARM', 'TRIGGER:-P3D', 'ACTION:DISPLAY', `DESCRIPTION:${esc(summary)} 还有 3 天截止`, 'END:VALARM',
    'BEGIN:VALARM', 'TRIGGER:-P1D', 'ACTION:DISPLAY', `DESCRIPTION:${esc(summary)} 明天截止`, 'END:VALARM',
    'END:VEVENT', 'END:VCALENDAR'
  );
  return lines.join('\r\n') + '\r\n';
}

function versionParts(v) {
  if (typeof v !== 'string') return null;
  const clean = v.startsWith('v') ? v.slice(1) : v;
  const parts = clean.split('.');
  if (parts.length < 1 || parts.length > 3) return null;
  const nums = [];
  for (const p of parts) {
    if (!/^\d+$/.test(p)) return null;
    nums.push(parseInt(p, 10));
  }
  while (nums.length < 3) nums.push(0);
  return nums;
}

function isNewerVersion(candidate, installed) {
  const a = versionParts(candidate);
  const b = versionParts(installed);
  if (!a || !b) return false;
  for (let i = 0; i < 3; i++) {
    if (a[i] !== b[i]) return a[i] > b[i];
  }
  return false;
}

module.exports = {
  RSS_URL,
  CCF_DOMAINS,
  DOMAIN_BY_ABBR,
  ALL_DEADLINE_TYPES,
  DEADLINE_TYPE_LABELS,
  DEFAULT_PREFERENCES,
  mergePreferences,
  parseDeadlineDate,
  parseConferenceNameAndNote,
  extractBaseConferenceName,
  shortConferenceName,
  detectType,
  parseCategory,
  parseCCFLevels,
  parseRSS,
  filterFuture,
  buildCatalog,
  matchesConferenceName,
  catalogDeadlines,
  filterConferences,
  getUpcoming,
  getStarred,
  formatRemaining,
  formatCompactRemaining,
  getUrgency,
  buildICS,
  versionParts,
  isNewerVersion,
};
