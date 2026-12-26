'use strict';

// Shared by the Node parser and the sandboxed renderers. Timestamps are seconds, nowMs is milliseconds.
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

function esc(s) {
  return String(s || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function fmtLocal(ts) {
  if (!Number.isFinite(ts)) return '';
  const d = new Date(ts * 1000);
  const pad = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

function fmtShortDate(iso) {
  if (!iso) return '未同步';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '未同步';
  const pad = (n) => String(n).padStart(2, '0');
  return `${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

// Add the disambiguation suffix only on colliding series. Do not strip years from personal titles.
function displayName(item) {
  const name = item.conference;
  const base = item.base_name || extractBaseConferenceName(name);
  if (!item.catalog_name || !item.catalog_name.startsWith(base + ' (')) return name;
  return name + item.catalog_name.slice(base.length);
}

function searchAliases(name) {
  const aliases = {
    NEURIPS: 'NIPS',
    'S&P': 'Oakland IEEE S&P IEEE SP',
    'IEEE S&P': 'Oakland IEEE SP',
    WWW: 'WebConf The Web Conference',
    SIGKDD: 'KDD',
  };
  return aliases[extractBaseConferenceName(name).toUpperCase()] || '';
}

// Do not filter on uncommitted IME candidates. Some engines also emit input after compositionend.
function bindSearch(input, update) {
  let composing = false;
  let previous = input.value;
  const commit = () => {
    if (previous === input.value) return;
    previous = input.value;
    update(input.value);
  };
  input.addEventListener('compositionstart', () => { composing = true; });
  input.addEventListener('compositionend', () => { composing = false; commit(); });
  input.addEventListener('input', event => { if (!composing && !event.isComposing) commit(); });
}

function itemTypeLabel(item, labels) {
  return item.journal_id ? '期刊特刊' : (labels?.[item.type] || item.type);
}

if (typeof module !== 'undefined') {
  module.exports = {
    extractBaseConferenceName, shortConferenceName, formatRemaining, formatCompactRemaining,
    getUrgency, fmtLocal, displayName, searchAliases, itemTypeLabel,
  };
}
