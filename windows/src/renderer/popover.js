'use strict';

let state = null;
let selectedTab = 'upcoming';
let searchText = '';
let quickLevel = '';
let searchAllCached = false;
let expandedId = null;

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

function fmtRemaining(ts, nowMs) {
  if (!Number.isFinite(ts)) return '未知';
  const delta = ts - nowMs / 1000;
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

function heroParts(ts, nowMs) {
  if (!Number.isFinite(ts)) return { num: '—', tail: '' };
  const delta = Math.max(0, Math.floor(ts - nowMs / 1000));
  if (delta < 60) return { num: '<1', tail: '分钟后截止' };
  const days = Math.floor(delta / 86400);
  const hours = Math.floor((delta % 86400) / 3600);
  const mins = Math.floor((delta % 3600) / 60);
  if (days) return { num: String(days), tail: '天', next: hours, unit: '时' };
  if (hours) return { num: String(hours), tail: '时', next: mins, unit: '分' };
  return { num: String(mins), tail: '分' };
}

function urgencyOf(ts, nowMs) {
  if (!Number.isFinite(ts)) return 'later';
  const d = ts - nowMs / 1000;
  if (d <= 0) return 'expired';
  if (d < 3 * 86400) return 'critical';
  if (d < 7 * 86400) return 'soon';
  if (d < 30 * 86400) return 'upcoming';
  return 'later';
}

function ccfBadge(ccf) {
  if (!ccf) return '';
  const cls = ccf === 'A' ? 'badge-a' : ccf === 'B' ? 'badge-b' : 'badge-c';
  return `<span class="badge ${cls}">CCF ${esc(ccf)}</span>`;
}

function typeLabel(type) {
  return (state && state.deadlineTypeLabels && state.deadlineTypeLabels[type]) || type;
}

function matchesSearch(item, q) {
  if (!q) return true;
  const hay = [
    item.conference, item.full_name,
    item.category && item.category.abbr,
    item.category && item.category.name,
    typeLabel(item.type), item.type, item.note, item.location,
  ].filter(Boolean).join(' ').toLowerCase();
  return hay.includes(q);
}

function selectedArtwork(prefs) {
  const [name] = prefs.included_conferences;
  const single = name && prefs.included_conferences.length === 1 && selectedTab !== 'starred';
  return single
    ? `<div class="empty-art">${landscapeMarkup(name)}<span>✓ 已关注</span><strong>${esc(name)}</strong></div>`
    : '<div class="empty-art"></div>';
}

function render() {
  if (!state) return;
  const prefs = state.preferences;
  const nowMs = state.nowMs || Date.now();
  const q = searchText.trim().toLowerCase();

  document.getElementById('windowPill').textContent = selectedTab !== 'upcoming' ? '全部日期' : `未来 ${prefs.remind_days_ahead} 天`;
  const wlHint = prefs.included_conferences.length ? ` · 已关注 ${prefs.included_conferences.length} 场` : '';
  document.getElementById('headerSub').textContent = state.isUpdating
    ? '正在同步 ccfddl.com 最新数据…'
    : (state.items.length ? `${state.upcoming.length} 项临近 · ${state.filtered.length} 项待投${wlHint}` : '尚未获取会议数据');

  const btnRefresh = document.getElementById('btnRefresh');
  btnRefresh.disabled = state.isUpdating;
  btnRefresh.textContent = state.isUpdating ? '…' : '↻';

  const banner = document.getElementById('updateBanner');
  if (state.softwareUpdate && state.softwareUpdate.hasUpdate) {
    banner.style.display = 'flex';
    banner.innerHTML = `<span>⬇ 发现新版本 ${esc(state.softwareUpdate.latestVersion)}</span><span>前往下载 ›</span>`;
    banner.onclick = () => window.ccfApi.openExternal(state.softwareUpdate.downloadUrl);
  } else {
    banner.style.display = 'none';
  }

  document.getElementById('tabUpcoming').textContent = `临近 ${state.upcoming.length}`;
  document.getElementById('tabAll').textContent = `全部 ${state.filtered.length}`;
  document.getElementById('tabStarred').textContent = `收藏 ${state.starred.length}`;
  document.querySelectorAll('[data-tab]').forEach((el) => {
    el.classList.toggle('active', !searchAllCached && el.dataset.tab === selectedTab);
  });

  document.querySelectorAll('[data-level]').forEach((el) => {
    const lv = el.dataset.level;
    el.className = 'level-btn' + (quickLevel === lv ? (lv ? ` active-${lv}` : ' active') : '');
  });

  document.getElementById('btnClearSearch').style.display = searchText ? 'inline-block' : 'none';
  document.getElementById('globalSearchHint').style.display = (q && searchAllCached) ? 'flex' : 'none';

  // Footer
  const dot = document.getElementById('statusDot');
  dot.style.background = state.isUpdating ? 'var(--accent)' : (state.lastUpdateFailed ? 'var(--red)' : (state.isDataStale ? 'var(--orange)' : 'var(--green)'));
  document.getElementById('footerStatus').textContent = state.isUpdating
    ? '正在同步…'
    : (state.lastUpdateFailed ? '上次更新失败（使用缓存）' : `${state.lastFetchedAt ? '更新于 ' + fmtShortDate(state.lastFetchedAt) : '尚未同步'} · 会议库 ${state.catalog.length}`);

  const listWrap = document.getElementById('listWrap');
  if (!state.items.length) {
    listWrap.innerHTML = `<div class="empty">
      ${selectedArtwork(prefs)}
      <div class="empty-title">${state.isUpdating ? '正在获取会议数据…' : '暂无本地会议数据'}</div>
      <div class="empty-desc">从 ccfddl.com 同步最新截止日期与 385 个 CCF 会议库</div>
      <div class="empty-btns"><button class="btn btn-primary" id="emptyFetch">立即获取数据</button></div>
    </div>`;
    const b = document.getElementById('emptyFetch');
    if (b) b.onclick = () => window.ccfApi.refreshData();
    return;
  }

  let source;
  if (q && searchAllCached) {
    source = state.items.filter((i) => i.deadline_ts > nowMs / 1000);
  } else if (selectedTab === 'upcoming') {
    source = state.upcoming;
  } else if (selectedTab === 'all') {
    source = state.filtered;
  } else {
    source = state.starred;
  }

  let items = source.filter((it) => {
    if (quickLevel && (!it.ccf || it.ccf.ccf !== quickLevel)) return false;
    return matchesSearch(it, q);
  });

  const isFiltering = Boolean(q || quickLevel || searchAllCached);
  if (selectedTab === 'upcoming' && !isFiltering) {
    items = items.slice(0, Math.max(1, prefs.max_menu_items || 10));
  }

  if (!items.length) {
    if (q && !searchAllCached) {
      const globalHits = state.items.filter((i) => i.deadline_ts > nowMs / 1000 && matchesSearch(i, q)).length;
      if (globalHits > 0) {
        listWrap.innerHTML = `<div class="empty">
          <div class="empty-icon">🔍</div>
          <div class="empty-title">当前筛选下无“${esc(searchText)}”</div>
          <div class="empty-desc">在全部缓存会议中找到 ${globalHits} 条匹配结果</div>
          <div class="empty-btns">
            <button class="btn btn-primary" id="btnGlobalSearch">在全库中查看 (${globalHits})</button>
            <button class="btn" id="btnGoCat">去会议库勾选</button>
          </div>
        </div>`;
        document.getElementById('btnGlobalSearch').onclick = () => { searchAllCached = true; render(); };
        document.getElementById('btnGoCat').onclick = () => window.ccfApi.openSettings('catalog');
        return;
      }
    }
    if (!isFiltering && selectedTab !== 'starred' && state.selectionHint) {
      const { other, hasDates } = state.selectionHint;
      const detail = other
        ? other.conference + ' · ' + typeLabel(other.type) + ' 还剩 ' + fmtRemaining(other.deadline_ts, nowMs) + '。可在筛选规则中开启此类型。'
        : (hasDates ? '相关日期已隐藏，可在筛选规则中恢复。' : '数据源暂未提供所选会议的下一次截止日期。已保留关注，同步到新日期后会自动显示。');
      listWrap.innerHTML = '<div class="empty">' + selectedArtwork(prefs) + '<div class="empty-title">暂无可显示的截止日期</div>'
        + '<div class="empty-desc">' + esc(detail) + '</div><div class="empty-btns">'
        + '<button class="btn btn-primary" id="adjustDates">' + (hasDates ? '调整筛选规则' : '刷新数据') + '</button>'
        + '<button class="btn" id="openCatalog">查看会议库</button></div></div>';
      document.getElementById('adjustDates').onclick = () => hasDates ? window.ccfApi.openSettings('filters') : window.ccfApi.refreshData();
      document.getElementById('openCatalog').onclick = () => window.ccfApi.openSettings('catalog');
      return;
    }
    if (selectedTab === 'upcoming' && !isFiltering && state.filtered.length > 0) {
      listWrap.innerHTML = `<div class="empty">
        ${selectedArtwork(prefs)}
        <div class="empty-title">未来 ${prefs.remind_days_ahead} 天内暂无截稿</div>
        <div class="empty-desc">你的筛选条件下共有 ${state.filtered.length} 条更远期的会议截止日期</div>
        <div class="empty-btns">
          <button class="btn btn-primary" id="btnShowAll">查看全部 ${state.filtered.length} 条会议</button>
          <button class="btn" id="btnGoCat2">去会议库选更多</button>
        </div>
      </div>`;
      document.getElementById('btnShowAll').onclick = () => { selectedTab = 'all'; render(); };
      document.getElementById('btnGoCat2').onclick = () => window.ccfApi.openSettings('catalog');
      return;
    }
    listWrap.innerHTML = `<div class="empty">
      <div class="empty-icon">${selectedTab === 'starred' ? '⭐' : '📋'}</div>
      <div class="empty-title">${selectedTab === 'starred' ? '还没有收藏的会议' : '暂无符合条件的会议'}</div>
      <div class="empty-desc">${selectedTab === 'starred' ? '点击任意会议上的星标即可收藏置顶' : '打开 385 个 CCF 会议库，按领域和级别可视化勾选'}</div>
      <div class="empty-btns"><button class="btn btn-primary" id="btnEmptyAction">${selectedTab === 'starred' ? '浏览全部会议' : '浏览会议库'}</button></div>
    </div>`;
    document.getElementById('btnEmptyAction').onclick = () => {
      if (selectedTab === 'starred') { selectedTab = 'all'; render(); }
      else window.ccfApi.openSettings('catalog');
    };
    return;
  }

  const starredSet = new Set(prefs.starred_ids || []);
  const showHero = !isFiltering && selectedTab !== 'starred';
  const htmlParts = [];

  if (showHero) {
    const hero = items[0];
    const urg = urgencyOf(hero.deadline_ts, nowMs);
    const parts = heroParts(hero.deadline_ts, nowMs);
    const windowSec = 30 * 86400;
    const remSec = Math.max(0, (hero.deadline_ts || 0) - nowMs / 1000);
    const ratio = Math.min(100, Math.max(0, Math.round((1 - remSec / windowSec) * 100)));
    const meta = [hero.category && hero.category.abbr, typeLabel(hero.type)].filter(Boolean);
    const isFav = starredSet.has(hero.id);

    htmlParts.push(`
      <div class="hero ${urg}" data-hero-id="${esc(hero.id)}">
        ${landscapeMarkup(hero.conference)}
        <div class="hero-top">
          <span class="hero-meta">${hero.ccf && hero.ccf.ccf ? `<b>CCF ${esc(hero.ccf.ccf)}</b>` : ''}${esc(meta.join('  ·  '))}</span>
          <div class="spacer"></div>
          <button class="icon-btn ${isFav ? 'starred' : ''}" data-action="star" data-id="${esc(hero.id)}" title="${isFav ? '取消收藏' : '收藏'}">${isFav ? '★' : '☆'}</button>
        </div>
        <div class="hero-title" title="${esc(hero.full_name || hero.conference)}">${esc(hero.conference)}</div>
        ${hero.note ? `<div class="hero-note" title="${esc(hero.note)}">${esc(hero.note)}</div>` : ''}
        <div class="hero-count-row">
          <span class="hero-big mono">${esc(parts.num)}</span> <span class="hero-unit">${esc(parts.tail)}</span>
          ${parts.unit ? `<span class="hero-big mono">${parts.next}</span> <span class="hero-unit">${parts.unit}</span>` : ''}
        </div>
        <div class="hero-date mono">${esc(fmtLocal(hero.deadline_ts))}　 本地截止</div>
        <div class="progress-track" title="最后 30 天的倒计时进度"><div class="progress-fill ${ratio ? 'started' : ''}" style="width:${ratio}%;background:#ffe1ab"></div></div>
        <div class="hero-actions">
          ${(hero.website || hero.link) ? `<button data-action="open" data-id="${esc(hero.id)}">会议官网 ↗</button>` : ''}
          <button data-action="ics" data-id="${esc(hero.id)}">加入日历</button>
          <div class="spacer"></div>
          ${hero.dblp ? `<button data-action="dblp" data-id="${esc(hero.id)}">DBLP</button>` : ''}
          <button data-action="copy" data-id="${esc(hero.id)}">复制</button>
        </div>
      </div>
    `);
  }

  const rest = showHero ? items.slice(1) : items;
  const bucketTitle = {
    urgent: '7 天内紧急',
    month: '30 天内',
    later: '更远期',
  };
  const bucketKey = (it) => {
    const u = urgencyOf(it.deadline_ts, nowMs);
    if (u === 'critical' || u === 'soon' || u === 'expired') return 'urgent';
    if (u === 'upcoming') return 'month';
    return 'later';
  };

  let lastBucket = null;
  const distinctBuckets = new Set(rest.map(bucketKey)).size;

  if (showHero && distinctBuckets === 1) htmlParts.push(`<div class="section-hdr">接下来　${rest.length}</div>`);
  for (const it of rest) {
    if (!isFiltering && distinctBuckets > 1) {
      const bk = bucketKey(it);
      if (bk !== lastBucket) {
        lastBucket = bk;
        htmlParts.push(`<div class="section-hdr">${bucketTitle[bk]}</div>`);
      }
    }
    const urg = urgencyOf(it.deadline_ts, nowMs);
    const isFav = starredSet.has(it.id);
    const isExp = expandedId === it.id;

    htmlParts.push(`
      <div class="row-card" data-open-id="${esc(it.id)}">
        <div class="calendar-day">${landscapeMarkup(it.conference)}${new Date(it.deadline_ts * 1000).getMonth() + 1}月<strong>${fmtLocal(it.deadline_ts).slice(8, 10)}</strong></div>
        <div class="row-body">
          <div class="row-line1">
            <span class="row-name">${esc(it.conference)}</span>
            ${ccfBadge(it.ccf && it.ccf.ccf)}
            ${it.category && it.category.abbr ? `<span class="badge badge-domain">${esc(it.category.abbr)}</span>` : ''}
            <span class="row-remain mono urgency-${urg}">${esc(fmtRemaining(it.deadline_ts, nowMs))}</span>
          </div>
          <div class="row-line3">
            <span class="mono">${esc(fmtLocal(it.deadline_ts).slice(11))}</span>
            <span class="row-line2" title="${esc(it.location || it.full_name)}">${esc(typeLabel(it.type))}${it.note || it.location ? ' · ' + esc(it.note || it.location) : ''}</span>
            <div class="row-tools">
              <button class="icon-btn ${isFav ? 'starred' : ''}" data-action="star" data-id="${esc(it.id)}" title="${isFav ? '取消收藏' : '收藏'}">${isFav ? '★' : '☆'}</button>
              <button class="icon-btn" data-action="ics" data-id="${esc(it.id)}" title="导出日历 (.ics)"><svg width="13" height="13" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-linecap="round"><rect x="1.5" y="3" width="13" height="11" rx="2"/><path d="M5 1v4m6-4v4M2 6h12M6 10h4M8 8v4"/></svg></button>
              <button class="icon-btn" data-action="expand" data-id="${esc(it.id)}" title="${isExp ? '收起详情' : '展开详情'}"><svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.3"><path d="${isExp ? 'M1 8l5-5 5 5' : 'M1 4l5 5 5-5'}"/></svg></button>
            </div>
          </div>
          ${isExp ? `
            <div class="row-expand">
              <div class="detail-art">${landscapeMarkup(it.conference)}<strong>${esc(it.conference)}</strong>${esc(it.full_name)}</div>
              ${it.date || it.location ? `<div>${[it.date, it.location].filter(Boolean).map(esc).join(' · ')}</div>` : ''}
              ${it.note ? `<div>备注：${esc(it.note)}</div>` : ''}
              <div class="row-expand-actions">
                ${(it.website || it.link) ? `<button class="btn btn-primary" style="padding:3px 8px;font-size:11px;" data-action="open" data-id="${esc(it.id)}">官网</button>` : ''}
                ${it.dblp ? `<button class="btn" style="padding:3px 8px;font-size:11px;" data-action="dblp" data-id="${esc(it.id)}">DBLP</button>` : ''}
                <button class="btn" style="padding:3px 8px;font-size:11px;" data-action="copy" data-id="${esc(it.id)}">复制</button>
                <div class="spacer"></div>
                <button class="btn btn-danger" style="padding:3px 8px;font-size:11px;" data-action="hide" data-id="${esc(it.id)}">隐藏</button>
              </div>
            </div>
          ` : ''}
        </div>
      </div>
    `);
  }

  if (selectedTab === 'all' && !isFiltering && state.missingConferences.length) {
    htmlParts.push('<div class="empty-desc">暂无匹配截止：' + esc(state.missingConferences.join('、')) + '</div>');
  }
  listWrap.innerHTML = htmlParts.join('');

  const byId = new Map(state.items.map((x) => [x.id, x]));
  listWrap.querySelectorAll('[data-action]').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const act = btn.dataset.action;
      const item = byId.get(btn.dataset.id);
      if (!item) return;
      if (act === 'star') window.ccfApi.toggleStar(item.id);
      else if (act === 'ics') window.ccfApi.exportICS(item);
      else if (act === 'copy') window.ccfApi.copySummary(item);
      else if (act === 'hide') window.ccfApi.hideItem(item.id);
      else if (act === 'open') window.ccfApi.openExternal(item.website || item.link);
      else if (act === 'dblp' && item.dblp) window.ccfApi.openExternal(item.dblp);
      else if (act === 'expand') { expandedId = expandedId === item.id ? null : item.id; render(); }
    });
  });

  listWrap.querySelectorAll('[data-open-id]').forEach((card) => {
    card.addEventListener('click', () => {
      const item = byId.get(card.dataset.openId);
      if (item && (item.website || item.link)) window.ccfApi.openExternal(item.website || item.link);
    });
  });
}

document.getElementById('searchInput').addEventListener('input', (e) => {
  searchText = e.target.value;
  if (!searchText) searchAllCached = false;
  render();
});
document.getElementById('btnClearSearch').onclick = () => {
  searchText = '';
  searchAllCached = false;
  document.getElementById('searchInput').value = '';
  render();
};
document.getElementById('btnRestoreFilter').onclick = () => { searchAllCached = false; render(); };
document.querySelectorAll('[data-tab]').forEach((el) => {
  el.onclick = () => { selectedTab = el.dataset.tab; searchAllCached = false; render(); };
});
document.querySelectorAll('[data-level]').forEach((el) => {
  el.onclick = () => { quickLevel = el.dataset.level; render(); };
});
document.getElementById('btnCatalog').onclick = () => window.ccfApi.openSettings('catalog');
document.getElementById('footCatalog').onclick = () => window.ccfApi.openSettings('catalog');
document.getElementById('btnSettings').onclick = () => window.ccfApi.openSettings('filters');
document.getElementById('footSettings').onclick = () => window.ccfApi.openSettings('filters');
document.getElementById('btnRefresh').onclick = () => window.ccfApi.refreshData();
document.getElementById('footQuit').onclick = () => window.ccfApi.quitApp();

function applyState(next) {
  const selection = next.preferences.included_conferences;
  if (!state || JSON.stringify(selection) !== JSON.stringify(state.preferences.included_conferences)) {
    selectedTab = selection.length ? 'all' : 'upcoming';
    searchText = quickLevel = '';
    searchAllCached = false;
    expandedId = null;
    document.getElementById('searchInput').value = '';
    document.getElementById('listWrap').scrollTop = 0;
  }
  state = next;
  render();
}

window.ccfApi.onStateUpdated(applyState);
window.ccfApi.getState().then((initial) => { if (!state) applyState(initial); });
