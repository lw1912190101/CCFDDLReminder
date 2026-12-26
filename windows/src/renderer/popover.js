'use strict';

let state = null;
let selectedTab = 'upcoming';
let searchText = '';
let quickLevel = '';
let searchAllCached = false;
let expandedId = null;

const element = id => document.getElementById(id);
let animatedStar = null;

for (const [id,icon] of Object.entries({
  btnCalendar:'calendar', btnIssues:'issue', btnJournals:'journal', addDeadline:'add', footQuit:'exit', btnCatalog:'catalog',
})) element(id).insertAdjacentHTML('afterbegin',uiIcon(icon));

function starButton(it, isFav) {
  const label = isFav ? '取消收藏' : '收藏';
  return `<button class="icon-btn ${isFav ? 'starred' : ''}" data-action="star" data-id="${esc(it.id)}"
    title="${label}" aria-label="${label}" aria-pressed="${isFav}">${uiIcon('star',15,isFav)}</button>`;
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

function ccfBadge(ccf) {
  if (!ccf) return '';
  const cls = ccf === 'A' ? 'badge-a' : ccf === 'B' ? 'badge-b' : 'badge-c';
  return `<span class="badge ${cls}">CCF ${esc(ccf)}</span>`;
}

function typeLabel(item) {
  return itemTypeLabel(item, state.deadlineTypeLabels);
}

function matchesSearch(item, q) {
  if (!q) return true;
  const hay = [
    displayName(item), searchAliases(item.conference), item.full_name,
    item.category && item.category.abbr,
    item.category && item.category.name,
    typeLabel(item), item.type, item.note, item.location,
  ].filter(Boolean).join(' ').toLowerCase();
  return hay.includes(q);
}

function selectedArtwork(prefs) {
  const [name] = prefs.included_conferences;
  const single = name && prefs.included_conferences.length === 1 && selectedTab !== 'starred';
  return single
    ? `<div class="empty-art">${landscapeMarkup(name)}<span>✓ 已关注</span><strong>${esc(name)}</strong></div>`
    : `<div class="empty-art">${landscapeMarkup('ICML')}</div>`;
}

function render() {
  if (!state) return;
  applyScenery(state);
  const prefs = state.preferences;
  const plainDates = prefs.list_style === 'plain' || prefs.art_mode === 'minimal';
  const nowMs = state.nowMs || Date.now();
  const q = searchText.trim().toLowerCase();

  element('windowPill').textContent = selectedTab !== 'upcoming' ? '全部日期' : `未来 ${prefs.remind_days_ahead} 天`;
  const wlHint = prefs.included_conferences.length ? ` · 已关注 ${prefs.included_conferences.length} 场` : '';
  element('headerSub').textContent = state.isUpdating
    ? '正在同步 ccfddl.com 最新数据…'
    : (state.items.length ? `会议库 ${state.catalog.length} · ${state.filtered.length} 项待截止${wlHint}` : '尚未获取会议数据');

  const btnRefresh = element('btnRefresh');
  btnRefresh.disabled = state.isUpdating;
  btnRefresh.setAttribute('aria-busy', String(state.isUpdating));

  const banner = element('updateBanner');
  if (state.softwareUpdate && state.softwareUpdate.hasUpdate) {
    banner.style.display = 'flex';
    banner.innerHTML = `<span>⬇ 发现新版本 ${esc(state.softwareUpdate.latestVersion)}</span><span>前往下载 ›</span>`;
    banner.onclick = () => window.ccfApi.openExternal(state.softwareUpdate.downloadUrl);
  } else {
    banner.style.display = 'none';
  }

  element('tabUpcoming').textContent = `临近 ${state.upcoming.length}`;
  element('tabAll').textContent = `全部 ${state.filtered.length}`;
  element('tabStarred').textContent = `收藏 ${state.starred.length}`;
  document.querySelectorAll('[data-tab]').forEach((el) => {
    el.classList.toggle('active', !searchAllCached && el.dataset.tab === selectedTab);
    el.setAttribute('aria-pressed', el.classList.contains('active'));
  });

  const active = document.querySelector('[data-tab].active');
  const line = element('tabLine');
  line.hidden = !active;
  if (active) {
    if (!line.style.width) requestAnimationFrame(() => line.classList.add('ready'));
    line.style.transform = `translateX(${active.offsetLeft}px)`;
    line.style.width = active.offsetWidth + 'px';
  }
  if (element('level').value !== quickLevel) element('level').value = quickLevel;
  element('btnClearSearch').style.display = searchText ? 'inline-block' : 'none';
  element('globalSearchHint').style.display = (q && searchAllCached) ? 'flex' : 'none';

  // Footer
  const dot = element('statusDot');
  dot.style.background = state.isUpdating ? 'var(--accent)' : (state.lastUpdateFailed ? 'var(--red)' : (state.isDataStale ? 'var(--orange)' : 'var(--green)'));
  element('footerStatus').title = [state.updateMessage, `会议库 ${state.catalog.length}${wlHint}`].filter(Boolean).join(' · ');
  element('footerStatus').textContent = state.isUpdating
    ? '正在同步…'
    : state.usingBaseline ? '离线会议库'
    : state.lastUpdateFailed ? '同步失败 · 使用缓存'
    : state.lastFetchedAt ? '更新于 ' + fmtShortDate(state.lastFetchedAt) : '尚未同步';

  const listWrap = element('listWrap');
  if (!state.items.length) {
    listWrap.innerHTML = `<div class="empty">
      ${selectedArtwork(prefs)}
      <div class="empty-title">${state.isUpdating ? '正在获取会议数据…' : '暂无本地会议数据'}</div>
      <div class="empty-desc">从 ccfddl.com 同步最新会议和截止日期</div>
      <div class="empty-btns"><button class="btn btn-primary" id="emptyFetch">立即获取数据</button></div>
    </div>`;
    const b = element('emptyFetch');
    if (b) b.onclick = () => window.ccfApi.refreshData();
    return;
  }

  let source;
  if (q && searchAllCached) {
    source = state.items.filter((i) => (i.day || i.deadline_ts > nowMs / 1000));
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

  const totalMatches = items.length;
  const isFiltering = Boolean(q || quickLevel || searchAllCached);
  if (selectedTab === 'upcoming' && !isFiltering) {
    items = items.slice(0, Math.max(1, prefs.max_menu_items || 10));
  }

  if (!items.length) {
    if (q && !searchAllCached) {
      const globalHits = state.items.filter((i) => (i.day || i.deadline_ts > nowMs / 1000) && matchesSearch(i, q)).length;
      if (globalHits > 0) {
        listWrap.innerHTML = `<div class="empty">
          <div class="empty-icon">${uiIcon('search',30)}</div>
          <div class="empty-title">当前筛选下无“${esc(searchText)}”</div>
          <div class="empty-desc">在已保存的截止中找到 ${globalHits} 条匹配结果</div>
          <div class="empty-btns">
            <button class="btn btn-primary" id="btnGlobalSearch">在全库中查看 (${globalHits})</button>
            <button class="btn" id="btnGoCat">去会议库勾选</button>
          </div>
        </div>`;
        element('btnGlobalSearch').onclick = () => { searchAllCached = true; quickLevel = ''; render(); };
        element('btnGoCat').onclick = () => window.ccfApi.openSettings('catalog');
        return;
      }
    }
    if (!isFiltering && selectedTab !== 'starred' && state.selectionHint) {
      const { other, hasDates } = state.selectionHint;
      const detail = other
        ? displayName(other) + ' · ' + typeLabel(other) + ' 还剩 ' + formatRemaining(other.deadline_ts, nowMs) + '。可在筛选规则中开启此类型。'
        : (hasDates ? '相关日期已隐藏，可在筛选规则中恢复。' : '数据源暂未提供所选会议的下一次截止日期。已保留关注，同步到新日期后会自动显示。');
      listWrap.innerHTML = '<div class="empty">' + selectedArtwork(prefs) + '<div class="empty-title">暂无可显示的截止日期</div>'
        + '<div class="empty-desc">' + esc(detail) + '</div><div class="empty-btns">'
        + '<button class="btn btn-primary" id="adjustDates">' + (hasDates ? '调整筛选规则' : '刷新数据') + '</button>'
        + '<button class="btn" id="openCatalog">查看会议库</button></div></div>';
      element('adjustDates').onclick = () => hasDates ? window.ccfApi.openSettings('filters') : window.ccfApi.refreshData();
      element('openCatalog').onclick = () => window.ccfApi.openSettings('catalog');
      return;
    }
    if (selectedTab === 'upcoming' && !isFiltering && state.filtered.length > 0) {
      listWrap.innerHTML = `<div class="empty">
        ${selectedArtwork(prefs)}
        <div class="empty-title">未来 ${prefs.remind_days_ahead} 天内暂无截稿</div>
        <div class="empty-desc">你的筛选条件下共有 ${state.filtered.length} 条更远期的截止日期</div>
        <div class="empty-btns">
          <button class="btn btn-primary" id="btnShowAll">查看全部 ${state.filtered.length} 条截止</button>
          <button class="btn" id="btnGoCat2">去会议库选更多</button>
        </div>
      </div>`;
      element('btnShowAll').onclick = () => { selectedTab = 'all'; render(); };
      element('btnGoCat2').onclick = () => window.ccfApi.openSettings('catalog');
      return;
    }
    listWrap.innerHTML = `<div class="empty">
      <div class="empty-icon">${uiIcon(selectedTab === 'starred' ? 'star' : 'calendar',30)}</div>
      <div class="empty-title">${selectedTab === 'starred' ? '还没有收藏的截止' : '暂无符合条件的截止'}</div>
      <div class="empty-desc">${selectedTab === 'starred' ? '点击截止旁的星标即可收藏' : '打开会议库，按领域和级别可视化勾选'}</div>
      <div class="empty-btns"><button class="btn btn-primary" id="btnEmptyAction">${selectedTab === 'starred' ? '浏览全部截止' : '浏览会议库'}</button></div>
    </div>`;
    element('btnEmptyAction').onclick = () => {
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
    const urg = eventUrgency(hero,nowMs);
    const days = hero.day ? daysApart(dateKey(nowMs),hero.day) : null;
    const parts = hero.day ? {num:days ? String(days) : '今日',tail:days ? '天后截稿' : '截稿'} : heroParts(hero.deadline_ts, nowMs);
    const windowSec = 30 * 86400;
    const remSec = hero.day ? days*86400 : Math.max(0, (hero.deadline_ts || 0) - nowMs / 1000);
    const ratio = Math.min(100, Math.max(0, Math.round((1 - remSec / windowSec) * 100)));
    const meta = [hero.journal_name || hero.category?.abbr, typeLabel(hero)].filter(Boolean);
    const isFav = starredSet.has(hero.id);

    htmlParts.push(`
      <div class="hero ${urg}" data-open-id="${esc(hero.id)}">
        ${landscapeMarkup(hero.conference)}
        <div class="hero-top">
          <span class="hero-meta">${hero.ccf && hero.ccf.ccf ? `<b>CCF ${esc(hero.ccf.ccf)}</b>` : ''}<span title="${esc(meta.join(' · '))}">${esc(meta.join(' · '))}</span></span>
          <div class="spacer"></div>
          ${starButton(hero,isFav)}
        </div>
        <div class="hero-title ${hero.type === 'Custom' || hero.day ? 'custom-title' : ''}" title="${esc(hero.full_name || hero.conference)}">${esc(hero.day ? hero.full_name : displayName(hero))}</div>
        ${hero.note ? `<div class="hero-note" title="${esc(hero.note)}">${esc(hero.note)}</div>` : ''}
        <div class="hero-count-row">
          <span class="hero-big mono">${esc(parts.num)}</span> <span class="hero-unit">${esc(parts.tail)}</span>
          ${parts.unit ? `<span class="hero-big mono">${parts.next}</span> <span class="hero-unit">${parts.unit}</span>` : ''}
        </div>
        <div class="hero-date mono">${esc(deadlineLabel(hero, true))}</div>
        <div class="progress-track" title="最后 30 天的倒计时进度"><div class="progress-fill ${ratio ? 'started' : ''}" style="width:${ratio}%;background:var(--progress,#ffe1ab)"></div></div>
        <div class="hero-actions">
          ${(hero.website || hero.link) ? `<button data-action="open" data-id="${esc(hero.id)}">${uiIcon('open',13)}${hero.journal_id ? '征稿原文' : '会议官网'}</button>` : ''}
          <button data-action="ics" data-id="${esc(hero.id)}">${uiIcon('calendar',14)}加入日历</button>
          <div class="spacer"></div>
          ${hero.dblp ? `<button data-action="dblp" data-id="${esc(hero.id)}">DBLP</button>` : ''}
          <button data-action="copy" data-id="${esc(hero.id)}">${uiIcon('copy',13)}复制</button>
          <button data-action="expand" data-id="${esc(hero.id)}">${expandedId === hero.id ? '收起' + uiIcon('up',13) : '详情' + uiIcon('down',13)}</button>
        </div>
      </div>
      ${expandedId === hero.id ? detailMarkup(hero) : ''}
    `);
  }

  const rest = showHero ? items.slice(1) : items;
  const bucketTitle = {
    urgent: '7 天内紧急',
    month: '30 天内',
    later: '更远期',
  };
  const bucketKey = (it) => {
    const u = eventUrgency(it,nowMs);
    if (u === 'critical' || u === 'soon' || u === 'expired') return 'urgent';
    if (u === 'upcoming') return 'month';
    return 'later';
  };

  let lastBucket = null;
  const buckets = {};
  for (const item of rest) {
    const key = bucketKey(item);
    buckets[key] = (buckets[key] || 0) + 1;
  }
  const distinctBuckets = Object.keys(buckets).length;

  if (showHero && distinctBuckets === 1) htmlParts.push(`<div class="section-hdr">接下来 <b>${rest.length}</b></div>`);
  for (const [index, it] of rest.entries()) {
    if (!isFiltering && distinctBuckets > 1) {
      const bk = bucketKey(it);
      if (bk !== lastBucket) {
        lastBucket = bk;
        htmlParts.push(`<div class="section-hdr ${bk}">${bucketTitle[bk]} <b>${buckets[bk]}</b></div>`);
      }
    }
    const urg = eventUrgency(it,nowMs);
    const isFav = starredSet.has(it.id);
    const isExp = expandedId === it.id;

    htmlParts.push(`
      <div class="row-card ${isExp ? 'expanded' : ''}" data-open-id="${esc(it.id)}">
        <div class="calendar-day ${urg} ${plainDates ? 'plain' : ''}">${plainDates ? '' : landscapeMarkup(it.conference, index >= 6)}${Number(eventDay(it).slice(5,7))}月<strong>${eventDay(it).slice(8,10)}</strong></div>
        <div class="row-body">
          <div class="row-line1">
            <span class="row-name ${it.day || it.type === 'Custom' ? 'long' : ''}" title="${esc(displayName(it))}">${esc(it.day ? it.full_name : displayName(it))}</span>
            ${ccfBadge(it.ccf && it.ccf.ccf)}
            ${it.category && it.category.abbr ? `<span class="badge badge-domain">${esc(it.category.abbr)}</span>` : ''}
            <span class="row-remain mono urgency-${urg}">${esc(eventRemaining(it,nowMs))}</span>
          </div>
          <div class="row-line3">
            <span class="mono">${it.day ? '仅日期' : esc(fmtLocal(it.deadline_ts).slice(11))}</span>
            <span class="row-line2" title="${esc(it.location || it.full_name)}">${it.journal_name ? esc(it.journal_name)+' · ' : ''}${esc(typeLabel(it))}${it.note || it.location ? ' · ' + esc(it.note || it.location) : ''}</span>
            <div class="row-tools">
              ${starButton(it,isFav)}
              <button class="icon-btn" data-action="ics" data-id="${esc(it.id)}" title="导出日历 (.ics)"><svg width="13" height="13" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-linecap="round"><rect x="1.5" y="3" width="13" height="11" rx="2"/><path d="M5 1v4m6-4v4M2 6h12M6 10h4M8 8v4"/></svg></button>
              <button class="icon-btn" data-action="expand" data-id="${esc(it.id)}" title="${isExp ? '收起详情' : '展开详情'}"><svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.3"><path d="${isExp ? 'M1 8l5-5 5 5' : 'M1 4l5 5 5-5'}"/></svg></button>
            </div>
          </div>
        </div>
      </div>
      ${isExp ? detailMarkup(it) : ''}
    `);
  }

  if (totalMatches > items.length) {
    htmlParts.push(`<button class="btn more" id="showRest">还有 ${totalMatches - items.length} 条临近截止 · 查看全部</button>`);
  }
  if (selectedTab === 'all' && !isFiltering && state.missingConferences.length) {
    htmlParts.push('<div class="empty-desc">暂无匹配截止：' + esc(state.missingConferences.join('、')) + '</div>');
  }
  const previousTimeline = listWrap.querySelector('.timeline');
  const previousOffset = previousTimeline?.scrollTop;
  listWrap.innerHTML = htmlParts.join('');
  const timeline = listWrap.querySelector('.timeline');
  if (timeline) {
    const current = timeline.querySelector('.current');
    timeline.scrollTop = previousTimeline?.dataset.id === timeline.dataset.id
      ? previousOffset : Math.max(0, (current?.offsetTop || 0) - timeline.clientHeight / 2);
  }

  if (animatedStar) {
    const star = listWrap.querySelector(`[data-action="star"][data-id="${CSS.escape(animatedStar)}"]`);
    star?.classList.add('bump');
    animatedStar = null;
  }
}

function deadlineLabel(item, compact = false) {
  if (item.day) return eventTime(item);
  const adjusted = state.preferences.deadline_overrides[item.id]?.deadline_ts;
  const local = (adjusted ? '已调整 ' : '') + fmtLocal(item.deadline_ts) + ' 本地';
  if (!item.raw_deadline) return local;
  const original = compact ? item.raw_deadline.slice(5,16) : item.raw_deadline;
  return `${local} · 原 ${item.raw_timezone || ''} ${original}`;
}

function detailMarkup(item) {
  const personal = item.type === 'Custom' || item.day;
  const events = personal ? [] : state.items.filter(event =>
    event.conference === item.conference && event.catalog_name === item.catalog_name &&
    event.type !== 'Custom' && Number.isFinite(event.deadline_ts)
  ).sort((a, b) => a.deadline_ts - b.deadline_ts);
  const action = (name, text, style = '') =>
    `<button class="btn ${style}" data-action="${name}" data-id="${esc(item.id)}">${text}</button>`;
  return `
    <section class="row-expand">
      <strong>${esc(item.full_name || displayName(item))}</strong>
      <div class="mono">${esc(deadlineLabel(item))}</div>
      ${item.location ? `<div>${esc(item.location)}</div>` : ''}
      ${item.note ? `<div style="white-space:pre-wrap">${esc(item.note)}</div>` : ''}
      ${personal ? '' : `<strong>投稿时间线 · 本地时间</strong>
        <ol class="timeline" data-id="${esc(item.id)}">
          ${events.map(event => `
            <li class="${event.id === item.id ? 'current' : ''}" title="${esc(deadlineLabel(event))}">
              <span class="mono">${fmtLocal(event.deadline_ts)}</span>
              <span>${esc(typeLabel(event))}${state.preferences.deadline_overrides[event.id]?.deadline_ts ? '（已调整）' : ''}</span>
              <span class="event-note" title="${esc(event.note)}">${esc(event.note)}</span>
            </li>`).join('')}
          ${item.date ? `<li>会议日期 · ${esc(item.date)}</li>` : ''}
        </ol>`}
      <div class="row-expand-actions">
        ${item.website || item.link ? action('open', item.journal_id ? '征稿原文 ↗' : '官网 ↗', 'btn-primary') : ''}
        ${item.dblp ? action('dblp', 'DBLP') : ''}
        ${action('copy', '复制')}
        ${item.day ? action('journal','查看特刊') : action('edit', personal ? '编辑' : '延期与备注')}
        <div class="spacer"></div>
        ${action('hide', item.day ? '忽略' : '隐藏', 'btn-danger')}
      </div>
    </section>`;
}

function changeTab(tab) {
  selectedTab = tab;
  searchAllCached = false;
  expandedId = null;
  element('listWrap').scrollTop = 0;
  render();
}

function toggleDetails(id) {
  expandedId = expandedId === id ? null : id;
  render();
  if (expandedId) document.querySelector('.row-expand')?.scrollIntoView({block:'nearest'});
}

element('listWrap').addEventListener('click', async event => {
  const target = event.target;
  const button = target.closest('[data-action]');
  if (target.closest('.row-expand')) {
    event.stopPropagation();
    if (!button) return;
  }
  if (!button) {
    if (target.closest('#showRest')) return changeTab('all');
    const card = target.closest('[data-open-id]');
    if (card) toggleDetails(card.dataset.openId);
    return;
  }
  event.stopPropagation();
  const item = state.items.find(it => it.id === button.dataset.id);
  if (!item) return;
  switch (button.dataset.action) {
    case 'star':
      animatedStar = item.id;
      return window.ccfApi.toggleStar(item.id);
    case 'ics':
      if (!await window.ccfApi.exportICS(item)) {
        element('footerStatus').title = '日历打开失败，请检查默认日历应用';
        element('footerStatus').textContent = '日历打开失败';
      }
      return;
    case 'copy': {
      const copied = await window.ccfApi.copySummary(item).catch(() => false);
      button.textContent = copied ? '✓ 已复制' : '复制失败';
      clearTimeout(button.restoreLabel);
      button.restoreLabel = setTimeout(() => { button.innerHTML = (button.closest('.hero') ? uiIcon('copy',13) : '') + '复制'; }, 1500);
      return;
    }
    case 'journal': return window.ccfApi.openSettings({pane:'issues',journalId:item.journal_id});
    case 'hide': return item.day
      ? window.ccfApi.savePreferences({ignored_issues:[...new Set([...state.preferences.ignored_issues,item.id])]})
      : window.ccfApi.hideItem(item.id);
    case 'open': return window.ccfApi.openExternal(item.website || item.link);
    case 'dblp': return window.ccfApi.openExternal(item.dblp);
    case 'expand': return toggleDetails(item.id);
    case 'edit': return window.ccfApi.openSettings({pane:'deadlines',id:item.id});
  }
});

const search = element('searchInput');
bindSearch(search, value => {
  searchText = value;
  if (!value) searchAllCached = false;
  element('listWrap').scrollTop = 0;
  render();
});

function setSearch(show) {
  element('searchBox').hidden = !show;
  element('btnSearch').setAttribute('aria-expanded', String(show));
  if (show) search.focus();
  else {
    search.value = '';
    search.dispatchEvent(new Event('input'));
    element('btnSearch').focus();
  }
}

document.addEventListener('keydown', e => {
  if (e.isComposing || e.keyCode === 229) return;
  if (e.ctrlKey && e.key.toLowerCase() === 'f') {
    e.preventDefault();
    setSearch(true);
    search.select();
  } else if (e.key === 'Escape') {
    if (!element('searchBox').hidden) setSearch(false);
    else window.ccfApi.hidePopover();
  }
});
element('btnSearch').onclick = () => setSearch(element('searchBox').hidden);
element('btnClearSearch').onclick = () => {
  search.value = '';
  search.dispatchEvent(new Event('input'));
  search.focus();
};
element('btnRestoreFilter').onclick = () => { searchAllCached = false; render(); };
document.querySelectorAll('[data-tab]').forEach(el => {
  el.onclick = () => changeTab(el.dataset.tab);
});
element('level').onchange = e => { quickLevel = e.target.value; element('listWrap').scrollTop = 0; render(); };
element('btnCatalog').onclick = () => window.ccfApi.openSettings('catalog');
element('btnIssues').onclick = () => window.ccfApi.openSettings('issues');
element('btnCalendar').onclick = () => window.ccfApi.openSettings('calendar');
element('btnJournals').onclick = () => window.ccfApi.openSettings('journals');
element('btnSettings').onclick = () => window.ccfApi.openSettings('filters');
element('addDeadline').onclick = () => window.ccfApi.openSettings('deadlines');
element('btnRefresh').onclick = () => window.ccfApi.refreshData();
element('footQuit').onclick = () => window.ccfApi.quitApp();

function applyState(next) {
  const selection = next.preferences.included_conferences;
  const reset = !state || JSON.stringify(selection) !== JSON.stringify(state.preferences.included_conferences);
  state = next;
  if (reset) {
    selectedTab = selection.length || (!next.upcoming.length && next.filtered.some(i => i.day)) ? 'all' : 'upcoming';
    quickLevel = '';
    searchAllCached = false;
    expandedId = null;
    search.value = '';
    search.dispatchEvent(new Event('input'));
    element('listWrap').scrollTop = 0;
  }
  render();
}

window.ccfApi.onStateUpdated(applyState);
window.ccfApi.getState().then(initial => { if (!state) applyState(initial); });
