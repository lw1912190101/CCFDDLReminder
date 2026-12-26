'use strict';

let state = null;
let activePane = 'catalog';
let pendingPane = null;

// The main process persists whole lists. Read the latest snapshot *after* the
// preceding save's state event, so consecutive clicks don't replace each other.
let pendingListSave = Promise.resolve();
function updatePreferenceList(key, change) {
  const save = pendingListSave.then(() => {
    const values = new Set(state.preferences[key]);
    change(values);
    return window.ccfApi.savePreferences({[key]:[...values]});
  });
  pendingListSave = save.catch(() => {});
  return save;
}

function setPreferenceMember(key, value, checked) {
  return updatePreferenceList(key, values => checked ? values.add(value) : values.delete(value));
}


// 会议库筛选态
let catSearch = '';
let catLevel = '';        // '' | A | B | C | NONE
let catDomain = '';       // '' | AI | SE | ...
let catExcludeMode = false;
let catOnlySelected = false;
let catOnlyUpcoming = false;
let sortByDeadline = false;
let editingId = null;
let specialJournal = null;
const searchIcon = '<svg width="14" height="14" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><circle cx="8" cy="8" r="6"/><path d="m12 12 6 6"/></svg>';
const byId = (id) => document.getElementById(id);
const PRESETS = {
  'AI / ML': ['NeurIPS', 'ICML', 'ICLR', 'AAAI', 'IJCAI'],
  'NLP / LLM': ['ACL', 'EMNLP', 'NAACL', 'COLING'],
  CV: ['CVPR', 'ICCV', 'ECCV'],
  Systems: ['SOSP', 'OSDI', 'NSDI', 'EuroSys', 'ASPLOS'],
  Security: ['CCS', 'S&P', 'NDSS', 'USENIX Security'],
};

const PANE_META = {
  catalog: ['会议库', ''],
  journals: ['期刊库', ''],
  issues: ['特刊发现', '关注期刊或收藏特刊可加入日程。待复核和已忽略的条目暂停提醒。'],
  calendar: ['截止日历', '按当前筛选汇总未来截止。特刊按公布日期列出，会议与个人截止使用本地时间。'],
  appearance: ['外观', '调整倒计时面板、桌面小组件和侧栏的配色与山景。选择后自动保存。'],
  deadlines: ['个人截止', '添加自定义事项。要修改会议日期或备注，请在倒计时面板展开对应日程。'],
  transfer: ['备份与同步', '恢复历史版本、在设备间迁移设置，或将截止日期订阅到本机日历。'],
  filters: ['筛选规则', '按 CCF 级别、学科领域、截止类型与关键词做精细规则组合。'],
  reminders: ['提醒与任务栏', '配置 Windows 任务栏倒计时胶囊条、桌面悬浮小组件、系统通知与开机自启。'],
  updates: ['软件更新', '检查 GitHub 最新稳定版，替换安装保留本地设置与收藏。'],
  about: ['关于', 'CCF 会议截止提醒 Windows 版 · 让每一次投稿都从容一点。'],
};

function renderSidebar() {
  if (!state) return;
  applyScenery(state);
  const next = state.filtered[0];
  const foot = byId('verFoot');
  const {art, scene} = document.documentElement.dataset;
  const key = JSON.stringify([next?.id, next?.deadline_ts, next?.day, state.photoVersion, next && displayName(next), art, scene]);
  if (foot.dataset.key !== key) {
    foot.dataset.key = key;
    const artLayer = landscapeMarkup(next?.conference || 'ICML');
    foot.innerHTML = next ? `${artLayer}<div class="next-label">${uiIcon('calendar',13)} 下一项截止</div>
      <strong title="${esc(displayName(next))}">${esc(next.journal_name || displayName(next))}</strong>
      <span>${esc(itemTypeLabel(next, state.deadlineTypeLabels))} · <span data-ts></span></span>`
      : artLayer + 'CCF DDL　v' + esc(state.currentVersion);
  }
  if (next) foot.querySelector('[data-ts]').textContent = eventRemaining(next,state.nowMs);
  const count = state.preferences.followed_journals?.length || 0;
  const issueCount = state.issues.filter(i => !state.preferences.ignored_issues.includes(i.id)).length;
  byId('navIssuesBadge').textContent = issueCount;
  byId('navIssuesBadge').hidden = !issueCount;
  byId('navJournalBadge').hidden = !count;
  byId('navJournalBadge').textContent = count;
  byId('newJournal').hidden = activePane !== 'journals';
  const wlCount = (state.preferences.included_conferences || []).length;
  const badge = byId('navCatalogBadge');
  badge.style.display = wlCount > 0 ? 'inline-block' : 'none';
  badge.textContent = String(wlCount);
  byId('navUpdateDot').style.display = state.softwareUpdate && state.softwareUpdate.hasUpdate ? 'inline-block' : 'none';

  document.querySelectorAll('#sidebarNav .nav-item').forEach((el) => {
    el.classList.toggle('active', el.dataset.pane === activePane);
    if (el.dataset.pane === activePane) el.setAttribute('aria-current', 'page');
    else el.removeAttribute('aria-current');
  });
  const [title, sub] = PANE_META[activePane] || PANE_META.catalog;
  byId('pageTitle').textContent = title;
  byId('pageSub').textContent = activePane === 'catalog'
    ? `共 ${state.catalog.length} 个会议　·　已关注 ${wlCount} 个　·　${state.filtered.length} 项待截止`
    : activePane === 'journals'
      ? `共 ${state.journals.length} 条记录　·　已关注 ${count} 条　·　跨学科期刊按领域分别收录`
      : sub;
}

function render() {
  if (!state) return;
  renderSidebar();
  const body = byId('pageBody');
  body.scrollTop = 0;
  if (activePane === 'catalog') renderCatalog(body);
  else if (activePane === 'journals') renderJournals(body);
  else if (activePane === 'issues') renderIssues(body);
  else if (activePane === 'calendar') renderCalendar(body);
  else if (activePane === 'appearance') renderAppearance(body);
  else if (activePane === 'deadlines') renderDeadlines(body);
  else if (activePane === 'transfer') renderTransfer(body);
  else if (activePane === 'filters') renderFilters(body);
  else if (activePane === 'reminders') renderReminders(body);
  else if (activePane === 'updates') renderUpdates(body);
  else renderAbout(body);
}

// Controls stay mounted across searches, background syncs and preference changes.
function renderCatalog(body) {
  body.innerHTML = `
    <div class="card catalog-controls">
      <div class="form-row">
        <div class="seg">
          <button id="modeInclude">关注会议</button>
          <button id="modeExclude">排除会议</button>
        </div>
        <div class="button-group">
          <select id="preset" aria-label="添加方向预设">
            <option value="">＋ 方向预设</option>
            ${Object.entries(PRESETS).map(([name, entries]) =>
              `<option title="${esc(entries.join('、'))}">${esc(name)}</option>`).join('')}
          </select>
          <button id="btnBatchAdd" class="btn"></button>
          <button id="btnClearList" class="btn btn-danger"></button>
        </div>
      </div>
      <div id="selection"></div>
      <div class="form-row">
        <label class="search-field">${searchIcon}<input id="catSearchInput" class="form-input" type="search"
          value="${esc(catSearch)}" placeholder="简称、别名、全称或领域" aria-label="搜索会议" /></label>
        <label class="check-row"><input id="chkOnlySel" type="checkbox" ${catOnlySelected ? 'checked' : ''}/> 仅已选</label>
        <label class="check-row"><input id="chkOnlyUp" type="checkbox" ${catOnlyUpcoming ? 'checked' : ''}/> 有倒计时</label>
        <select id="catSort" aria-label="会议排序">
          <option value="level">按 CCF 级别</option>
          <option value="time" ${sortByDeadline ? 'selected' : ''}>按最近可投时间</option>
        </select>
      </div>
      <div class="pill-scroll">
        <div id="levelChoices" class="button-group"></div>
        <select id="domainChoice" aria-label="学科领域">
          <option value="">全部领域</option>
          ${(state.domains || []).map(d => `<option value="${esc(d.abbr)}" ${catDomain === d.abbr ? 'selected' : ''}>${esc(d.abbr)} · ${esc(d.shortName)}</option>`).join('')}
        </select>
      </div>
    </div>
    <div id="catList" class="cat-list"></div>
  `;
  byId('modeInclude').onclick = () => { catExcludeMode = false; updateCatalog(); };
  byId('modeExclude').onclick = () => { catExcludeMode = true; updateCatalog(); };
  byId('preset').onchange = ({target}) => {
    const names = PRESETS[target.value];
    if (names) window.ccfApi.addConferences(names, catExcludeMode);
    target.value = '';
  };
  byId('btnClearList').onclick = () => window.ccfApi.clearConferenceList(catExcludeMode);
  bindSearch(byId('catSearchInput'), (text) => { catSearch = text; updateCatalogList(); });
  byId('chkOnlySel').onchange = e => { catOnlySelected = e.target.checked; updateCatalogList(); };
  byId('chkOnlyUp').onchange = e => { catOnlyUpcoming = e.target.checked; updateCatalogList(); };
  byId('catSort').onchange = e => { sortByDeadline = e.target.value === 'time'; updateCatalogList(); };
  byId('domainChoice').onchange = e => { catDomain = e.target.value; updateCatalog(); };
  byId('levelChoices').onclick = e => {
    const button = e.target.closest('[data-cat-level]');
    if (button) { catLevel = button.dataset.catLevel; updateCatalog(); }
  };
  byId('selection').onclick = e => {
    const button = e.target.closest('[data-remove-conf]');
    if (button) window.ccfApi.toggleConference(button.dataset.removeConf, catExcludeMode);
  };
  byId('catList').onclick = e => {
    const button = e.target.closest('button');
    if (button?.dataset.catUrl) return window.ccfApi.openExternal(button.dataset.catUrl);
    if (button?.id === 'btnSyncCatalog') return window.ccfApi.refreshData();
    if (button?.id === 'btnResetCat') {
      catSearch = catLevel = catDomain = '';
      catOnlySelected = catOnlyUpcoming = false;
      return renderCatalog(body);
    }
    const row = e.target.closest('[data-toggle-conf]');
    if (row) window.ccfApi.toggleConference(row.dataset.toggleConf, catExcludeMode);
  };
  byId('catList').onkeydown = e => {
    if (e.target.matches('[data-toggle-conf]') && (e.key === 'Enter' || e.key === ' ')) {
      e.preventDefault();
      e.target.click();
    }
  };
  updateCatalog();
}

function currentList() {
  return state.preferences[catExcludeMode ? 'excluded_conferences' : 'included_conferences'];
}

function updateCatalog(keepScroll = false) {
  const activeList = currentList();
  byId('modeInclude').classList.toggle('active', !catExcludeMode);
  byId('modeExclude').classList.toggle('active', catExcludeMode);
  byId('btnClearList').hidden = !activeList.length;
  byId('btnClearList').textContent = `清空已选 (${activeList.length})`;
  const selection = byId('selection');
  const left = selection.scrollLeft;
  selection.innerHTML = activeList.length ? `
    <span class="hint">${catExcludeMode ? '已排除' : '已关注'}</span>
    ${activeList.map(n => `
      <span class="chip ${catExcludeMode ? 'exclude' : ''}">
        <span class="chip-art ${conferenceScenery(n).scene}"></span>${esc(n)}
        <button title="移除 ${esc(n)}" data-remove-conf="${esc(n)}">✕</button>
      </span>`).join('')}` :
      `<span class="hint">${catExcludeMode ? '关注名单为空时，排除的会议会从提醒和小组件中隐藏。' : '勾选后只显示关注会议。清空后恢复自动筛选。'}</span>`;
  if (keepScroll) selection.scrollLeft = left;
  const inDomain = state.catalog.filter(e => !catDomain || e.category?.abbr === catDomain);
  byId('levelChoices').innerHTML = ['', 'A', 'B', 'C', 'NONE'].map(level => {
    const count = inDomain.filter(e => !level || (e.ccf?.ccf || 'NONE') === level).length;
    const title = !level ? '全部' : level === 'NONE' ? '未评级' : 'CCF ' + level;
    return `<button class="pill ${catLevel === level ? 'active' : ''}" data-cat-level="${level}">${title} ${count}</button>`;
  }).join('');
  updateCatalogList(keepScroll);
}

function updateCatalogList(keepScroll = false) {
  const selectedSet = new Set(currentList().map(n => n.toLowerCase()));
  const dlMap = new Map(state.catalogDeadlines);
  const catalog = state.catalog;
  const q = catSearch.trim().toLowerCase();
  const filtered = catalog.filter((e) => {
    if (catLevel) {
      if (catLevel === 'NONE') { if (e.ccf && e.ccf.ccf) return false; }
      else if (!e.ccf || e.ccf.ccf !== catLevel) return false;
    }
    if (catDomain && (!e.category || e.category.abbr !== catDomain)) return false;
    if (catOnlySelected && !selectedSet.has(e.name.toLowerCase())) return false;
    if (catOnlyUpcoming && !dlMap.has(e.name.toLowerCase())) return false;
    if (q) {
      const hay = [
        e.name, searchAliases(e.name), e.full_name, e.category && e.category.abbr, e.category && e.category.name,
        e.ccf && e.ccf.ccf ? `ccf ${e.ccf.ccf}` : '',
      ].filter(Boolean).join(' ').toLowerCase();
      return hay.includes(q);
    }
    return true;
  });

  if (sortByDeadline) {
    const time = e => dlMap.get(e.name.toLowerCase())?.deadline_ts ?? Infinity;
    filtered.sort((a, b) => time(a) - time(b));
  }
  const batch = byId('btnBatchAdd');
  batch.hidden = !filtered.length || filtered.length > 80;
  batch.textContent = `勾选当前 ${filtered.length} 项`;
  batch.onclick = () => window.ccfApi.addConferences(filtered.map(e => e.name), catExcludeMode);
  const list = byId('catList');
  const top = keepScroll ? list.scrollTop : 0;
  const focused = keepScroll && document.activeElement.dataset.toggleConf;
  list.innerHTML = `
      ${catalog.length === 0 ? `
        <div class="card" style="align-items:center; padding:32px;">
          <div class="card-title">尚未同步全量会议库</div>
          <div class="hint">同步后即可浏览会议并勾选关注项</div>
          <button id="btnSyncCatalog" class="btn btn-primary">立即同步会议库</button>
        </div>
      ` : (filtered.length === 0 ? `
        <div class="card" style="align-items:center; padding:28px;">
          <div class="card-title">没有找到匹配的会议</div>
          <button id="btnResetCat" class="btn">重置筛选条件</button>
        </div>
      ` : filtered.map((e) => {
        const sel = selectedSet.has(e.name.toLowerCase());
        const next = dlMap.get(e.name.toLowerCase());
        const ccf = e.ccf && e.ccf.ccf;
        const ccfCls = ccf === 'A' ? 'badge-a' : ccf === 'B' ? 'badge-b' : ccf === 'C' ? 'badge-c' : 'badge-none';
        const rowCls = sel ? (catExcludeMode ? 'selected-exclude' : 'selected') : '';
        return `
          <div class="cat-row ${rowCls}" role="checkbox" aria-checked="${sel}" tabindex="0" data-toggle-conf="${esc(e.name)}">
            <div class="cat-check" style="color:${sel ? (catExcludeMode ? 'var(--red)' : 'var(--accent)') : 'var(--text-tertiary)'};">
              ${sel ? (catExcludeMode ? '⊖' : '✓') : '<span></span>'}
            </div>
            <div class="cat-info">
              <div class="cat-top">
                <span class="cat-name">${esc(e.name)}</span>
                <span class="badge ${ccfCls}">${ccf ? 'CCF ' + esc(ccf) : '未评级'}</span>
                ${e.ccf && e.ccf.core ? `<span class="badge badge-core">CORE ${esc(e.ccf.core)}</span>` : ''}
                ${e.category && e.category.abbr ? `<span class="badge badge-domain">${esc(e.category.abbr)}</span>` : ''}
              </div>
              ${e.full_name ? `<div class="cat-full" title="${esc(e.full_name)}">${esc(e.full_name)}</div>` : ''}
            </div>
            <div class="cat-right">
              ${next ? `
                <div class="cat-dl mono" style="color:var(--accent);"><span data-ts="${next.deadline_ts}">${esc(eventRemaining(next,state.nowMs))}</span></div>
                <div class="cat-dl-type">${esc((state.deadlineTypeLabels && state.deadlineTypeLabels[next.type]) || next.type)}</div>
              ` : `<div class="hint" style="font-size:10.5px;">暂无匹配截止</div>`}
            </div>
            ${e.website ? `<button class="btn btn-ghost" data-cat-url="${esc(e.website)}" title="打开会议官网">↗</button>` : ''}
          </div>
        `;
      }).join(''))}
  `;
  if (focused) list.querySelector(`[data-toggle-conf="${CSS.escape(focused)}"]`)?.focus({preventScroll:true});
  list.scrollTop = top;
}

// MARK: - 2. 筛选规则页

function changeFilterList(key, change) {
  const status = byId('filterStatus');
  status.textContent = '';
  updatePreferenceList(key,change).catch(() => {
    if (!status.isConnected) return;
    updateFilterControls();
    status.textContent = '保存失败，请检查文件访问权限。';
    status.scrollIntoView({block:'nearest'});
  });
}

function renderFilters(body) {
  const p = state.preferences;
  const toggleArrayVal = (key, value, checked) =>
    changeFilterList(key, values => checked ? values.add(value) : values.delete(value));

  body.innerHTML = `
    <span id="filterStatus" class="notice error" role="alert"></span>
    <div class="stats-grid">
      <div class="stat-card"><span class="stat-val mono">${state.catalog.length}</span><span class="stat-lbl">会议库总数</span></div>
      <div class="stat-card"><span class="stat-val mono">${state.filtered.length}</span><span class="stat-lbl">符合筛选待投</span></div>
      <div class="stat-card"><span class="stat-val mono">${state.upcoming.length}</span><span class="stat-lbl">临近截止</span></div>
      <div class="stat-card"><span class="stat-val mono">${state.starred.length}</span><span class="stat-lbl">已收藏</span></div>
    </div>

    <div class="card">
      <div class="card-title">会议级别</div>
      <div style="display:flex; gap:18px; flex-wrap:wrap;">
        ${['A', 'B', 'C'].map((lv) => `
          <label class="check-row"><input type="checkbox" data-ccf="${lv}" ${(p.ccf_levels || []).includes(lv) ? 'checked' : ''}/> CCF ${lv}</label>
        `).join('')}
        <label class="check-row"><input type="checkbox" id="chkNoCCF" ${p.include_no_ccf ? 'checked' : ''}/> 包含未评级会议</label>
      </div>
      <div class="hint">级别全部取消时表示不限制 A/B/C。</div>
    </div>

    <div class="card">
      <div class="form-row">
        <div class="card-title">CCF 10 大官方学科领域</div>
        <button id="btnClearDomains" class="btn" style="padding:3px 8px;font-size:11px;">清空学科限制</button>
      </div>
      <div class="grid-2">
        ${(state.domains || []).map((d) => `
          <label class="check-row">
            <input type="checkbox" data-dom="${esc(d.abbr)}" ${(p.categories || []).includes(d.abbr) ? 'checked' : ''}/>
            <span class="badge badge-domain">${esc(d.abbr)}</span>
            <span>${esc(d.shortName)}</span>
          </label>
        `).join('')}
      </div>
    </div>

    <div class="card">
      <div class="card-title">截止类型</div>
      <div class="grid-2">
        ${(state.allDeadlineTypes || []).map((t) => `
          <label class="check-row">
            <input type="checkbox" data-dtype="${esc(t)}" ${(p.deadline_types || []).includes(t) ? 'checked' : ''}/>
            <span>${esc((state.deadlineTypeLabels && state.deadlineTypeLabels[t]) || t)}</span>
          </label>
        `).join('')}
      </div>
      <div class="hint">各会议主论文截稿（如 ICML / CVPR / ACL Deadline）均归入“论文投稿”。</div>
    </div>

    <div class="card">
      <div class="form-row">
        <div class="card-title">只关注这些会议（白名单）</div>
        <button id="btnJumpCatalog" class="btn btn-primary" style="padding:4px 10px;font-size:11.5px;">打开会议库</button>
      </div>
      <div id="chipWhitelist"></div>
      <div class="hint">关注后仅显示所选会议，忽略级别、学科、关键词和排除名单。截止类型和隐藏设置仍生效。</div>
    </div>

    <div class="card">
      <div class="card-title">研究方向 / 关键词</div>
      <div id="chipKeywords"></div>
    </div>

    <div class="card">
      <div class="card-title">排除这些会议（黑名单）</div>
      <div id="chipBlacklist"></div>
    </div>

      <div class="card" id="hiddenItems">
        <div class="form-row">
          <span>已手动隐藏 <span id="hiddenCount"></span> 条截止日期</span>
          <button id="btnRestoreHidden" class="btn">恢复全部</button>
        </div>
      </div>
  `;

  body.querySelectorAll('[data-ccf]').forEach((el) => { el.onchange = () => toggleArrayVal('ccf_levels', el.dataset.ccf, el.checked); });
  byId('chkNoCCF').onchange = (e) => window.ccfApi.savePreferences({ include_no_ccf: e.target.checked });
  body.querySelectorAll('[data-dom]').forEach((el) => { el.onchange = () => toggleArrayVal('categories', el.dataset.dom, el.checked); });
  body.querySelectorAll('[data-dtype]').forEach((el) => { el.onchange = () => toggleArrayVal('deadline_types', el.dataset.dtype, el.checked); });
  byId('btnClearDomains').onclick = () => changeFilterList('categories',values => values.clear());
  byId('btnJumpCatalog').onclick = () => switchPane('catalog');
  byId('btnRestoreHidden').onclick = () => window.ccfApi.restoreHidden();

  mountTagEditor(byId('chipWhitelist'), 'included_conferences', '输入会议简称后按回车，如 CVPR、ACL');
  mountTagEditor(byId('chipKeywords'), 'keywords', '输入关键词后按回车，如 NLP、Vision、LLM');
  mountTagEditor(byId('chipBlacklist'), 'excluded_conferences', '输入不希望提醒的会议简称');
  updateFilterControls();
}

function updateFilterControls() {
  const p = state.preferences;
  byId('btnClearDomains').hidden = !p.categories.length;
  byId('hiddenItems').hidden = !p.hidden_ids.length;
  byId('hiddenCount').textContent = p.hidden_ids.length;
  byId('chkNoCCF').checked = p.include_no_ccf;
  document.querySelectorAll('[data-ccf]').forEach(el => { el.checked = p.ccf_levels.includes(el.dataset.ccf); });
  document.querySelectorAll('[data-dtype]').forEach(el => { el.checked = p.deadline_types.includes(el.dataset.dtype); });
  document.querySelectorAll('[data-dom]').forEach(el => { el.checked = p.categories.includes(el.dataset.dom); });
  document.querySelectorAll('[data-tags]').forEach(container => {
    const tags = p[container.dataset.tags];
    container.querySelector('.btn-ghost').hidden = !tags.length;
    const bar = container.querySelector('.chip-bar');
    bar.hidden = !tags.length;
    bar.innerHTML = tags.map(t => `<span class="chip">${esc(t)}<button data-rm="${esc(t)}" title="移除 ${esc(t)}">✕</button></span>`).join('');
  });
}

function mountTagEditor(container, prefKey, placeholder) {
  container.dataset.tags = prefKey;
  container.innerHTML = `
    <div class="chip-bar" style="margin-bottom:8px;"></div>
    <div style="display:flex; gap:8px;">
      <input class="form-input" style="flex:1;" type="text" placeholder="${esc(placeholder)}" />
      <button class="btn">添加</button>
      <button class="btn btn-ghost">清空</button>
    </div>
  `;
  container.querySelector('.chip-bar').onclick = e => {
    const tag = e.target.dataset.rm;
    if (tag) changeFilterList(prefKey,values => values.delete(tag));
  };
  const inp = container.querySelector('input');
  const btns = container.querySelectorAll('button:not([data-rm])');
  const commit = () => {
    const pieces = inp.value.split(/[,，\n]/).map((s) => s.trim()).filter(Boolean);
    if (!pieces.length) return;
    inp.value = '';
    changeFilterList(prefKey,values => {
      const folded = new Set([...values].map(value => value.toLowerCase()));
      for (const piece of pieces) {
        if (!folded.has(piece.toLowerCase())) values.add(piece);
        folded.add(piece.toLowerCase());
      }
    });
  };
  btns[0].onclick = commit;
  btns[1].onclick = () => changeFilterList(prefKey,values => values.clear());
  inp.onkeydown = (e) => { if (e.key === 'Enter' && !e.isComposing && e.keyCode !== 229) commit(); };
}

// MARK: - 3. 提醒与 Windows 任务栏 / 桌面小组件设置

function renderReminders(body) {
  const p = state.preferences;
  body.innerHTML = `
    <div class="card">
      <div class="form-row"><div class="card-title">外观</div><button class="btn" id="openAppearance">山景与预览 →</button></div>
      <div class="form-row">
        <label for="selTheme">主题</label>
        <select id="selTheme" class="form-input">
          <option value="system">跟随系统</option><option value="light">暖纸浅色</option><option value="dark">松墨深色</option>
        </select>
      </div>
      <div class="form-row">
        <label for="selListStyle">列表日期</label>
        <select id="selListStyle" class="form-input">
          <option value="scenery">山景日期卡</option><option value="plain">极简文字日期</option>
        </select>
      </div>
    </div>
    <div class="card">
      <div class="card-title">Windows 任务栏倒计时</div>
      <label class="check-row"><input type="checkbox" id="chkTaskbarBar" ${p.taskbar_bar_enabled ? 'checked' : ''}/> 在 Windows 任务栏常驻显示倒计时胶囊条（推荐）</label>
      <div class="form-row">
        <span>倒计时展示样式</span>
        <select id="selBarMode" class="form-input">
          <option value="nameAndCountdown" ${p.menubar_display_mode === 'nameAndCountdown' ? 'selected' : ''}>会议简称 + 倒计时（如 ACL 38天）</option>
          <option value="countdownOnly" ${p.menubar_display_mode === 'countdownOnly' ? 'selected' : ''}>仅显示倒计时（如 38天）</option>
          <option value="iconOnly" ${p.menubar_display_mode === 'iconOnly' ? 'selected' : ''}>仅显示图标</option>
        </select>
      </div>
      <div class="form-row">
        <span class="hint">可拖动胶囊条左侧 ⋮ 调整任务栏上的水平位置，左键直接弹出面板。</span>
        <button id="btnResetBar" class="btn">重置到默认位置</button>
      </div>
    </div>

    <div class="card">
      <div class="card-title">Windows 桌面悬浮小组件</div>
      <label class="check-row"><input type="checkbox" id="chkWidget" ${p.desktop_widget_enabled ? 'checked' : ''}/> 显示桌面悬浮小组件</label>
      <div class="form-row">
        <span>小组件尺寸</span>
        <select id="selWidgetSize" class="form-input">
          <option value="small" ${p.desktop_widget_size === 'small' ? 'selected' : ''}>小尺寸（单场焦点倒计时）</option>
          <option value="medium" ${p.desktop_widget_size === 'medium' ? 'selected' : ''}>中尺寸（主倒计时 + 2 场预告）</option>
          <option value="large" ${p.desktop_widget_size === 'large' ? 'selected' : ''}>大尺寸（主倒计时 + 4 场列表）</option>
        </select>
      </div>
      <div class="form-row">
        <label for="widgetLayout">组件布局</label>
        <select class="form-input" id="widgetLayout">
          <option value="standard">标准倒计时</option><option value="compact">紧凑列表</option>
          <option value="issues">仅期刊特刊</option>
        </select>
      </div>
      <div class="form-row">
        <label for="widgetScale">组件字号</label>
        <label class="range-pair"><input id="widgetScale" type="range" min="85" max="125" step="5"><output></output></label>
      </div>
      <div class="form-row">
        <label for="widgetOpacity">组件不透明度</label>
        <label class="range-pair"><input id="widgetOpacity" type="range" min="30" max="100" step="5"><output></output></label>
      </div>
      <label class="check-row"><input type="checkbox" id="chkWidgetTop" ${p.desktop_widget_always_on_top ? 'checked' : ''}/> 小组件始终置顶</label>
      <div class="form-row">
        <label class="check-row"><input type="checkbox" id="chkWidgetStar" ${p.widget_starred_only ? 'checked' : ''}/> 小组件优先展示已收藏日程</label>
        <button id="btnResetWidget" class="btn">重置小组件位置</button>
      </div>
    </div>

    <div class="card">
      <div class="card-title">启动与系统通知</div>
      <label class="check-row"><input type="checkbox" id="chkStarNotify" ${p.notify_starred ? 'checked' : ''}/> 已收藏的会议与个人截止提前 72、24、6、1 小时提醒</label>
      <span class="hint">收藏特刊按公布日期，提前 3 天、1 天和当天按下方时间提醒。请保持应用在托盘运行。</span>
      <label class="check-row"><input type="checkbox" id="chkBoot" ${p.launch_at_login ? 'checked' : ''}/> 开机登录 Windows 时自动启动</label>
      <div class="form-row">
        <span>提前提醒窗口（天）</span>
        <input id="inpDays" class="form-input mono" style="width:90px;" type="number" min="1" max="365" value="${p.remind_days_ahead}" />
      </div>
      <div class="form-row">
        <span>临近列表最多展示条数</span>
        <input id="inpMaxItems" class="form-input mono" style="width:90px;" type="number" min="1" max="50" value="${p.max_menu_items}" />
      </div>
      <div class="form-row">
        <label class="check-row"><input type="checkbox" id="chkDaily" ${p.notify_daily ? 'checked' : ''}/> 每日推送 Windows 系统通知</label>
        <input id="inpTime" class="form-input mono" type="time" />
      </div>
      <div class="form-row">
        <span class="hint">点击 Windows 通知可直接打开对应会议官网。</span>
        <button id="btnTestNotify" class="btn">发送测试通知</button>
      </div>
    </div>

    <div class="card">
      <div class="card-title">会议数据同步</div>
      <div class="form-row">
        <span class="hint" id="syncStatus"></span>
        <button id="btnSyncNow" class="btn btn-primary"></button>
      </div>
    </div>
  `;

  byId('openAppearance').onclick = () => switchPane('appearance');
  byId('selTheme').onchange = e => window.ccfApi.savePreferences({theme:e.target.value});
  byId('selListStyle').onchange = e => window.ccfApi.savePreferences({list_style:e.target.value});
  byId('chkStarNotify').onchange = e => window.ccfApi.savePreferences({notify_starred:e.target.checked});
  byId('btnResetWidget').onclick = () => window.ccfApi.resetWidgetPosition();
  byId('chkTaskbarBar').onchange = (e) => window.ccfApi.savePreferences({ taskbar_bar_enabled: e.target.checked });
  byId('selBarMode').onchange = (e) => window.ccfApi.savePreferences({ menubar_display_mode: e.target.value });
  byId('btnResetBar').onclick = () => window.ccfApi.resetTaskbarBarPosition();
  byId('chkWidget').onchange = (e) => window.ccfApi.savePreferences({ desktop_widget_enabled: e.target.checked });
  byId('selWidgetSize').onchange = (e) => window.ccfApi.savePreferences({ desktop_widget_size: e.target.value });
  byId('widgetLayout').onchange = e => window.ccfApi.savePreferences({widget_layout:e.target.value});
  for (const [id,key] of [['widgetScale','widget_scale'],['widgetOpacity','widget_opacity']]) {
    const control = byId(id);
    control.oninput = () => { control.nextElementSibling.textContent = control.value + '%'; };
    control.onchange = () => window.ccfApi.savePreferences({[key]:control.valueAsNumber});
  }
  byId('chkWidgetTop').onchange = (e) => window.ccfApi.savePreferences({ desktop_widget_always_on_top: e.target.checked });
  byId('chkWidgetStar').onchange = (e) => window.ccfApi.savePreferences({ widget_starred_only: e.target.checked });
  byId('chkBoot').onchange = (e) => window.ccfApi.savePreferences({ launch_at_login: e.target.checked });
  for (const [id, key] of [['inpDays', 'remind_days_ahead'], ['inpMaxItems', 'max_menu_items']]) {
    byId(id).onchange = ({target}) => {
      const n = Number.isFinite(target.valueAsNumber) ? Math.trunc(target.valueAsNumber) : state.preferences[key];
      target.value = Math.max(Number(target.min), Math.min(Number(target.max), n));
      window.ccfApi.savePreferences({[key]: target.valueAsNumber});
    };
  }
  byId('chkDaily').onchange = (e) => window.ccfApi.savePreferences({ notify_daily: e.target.checked });
  byId('inpTime').onchange = (e) => {
    if (!e.target.value) {
      e.target.value = notificationTime(state.preferences);
      return;
    }
    const [h, m] = e.target.value.split(':').map(Number);
    window.ccfApi.savePreferences({ notify_hour: Number.isFinite(h) ? h : 9, notify_minute: Number.isFinite(m) ? m : 0 });
  };
  byId('btnTestNotify').onclick = () => window.ccfApi.sendTestNotification();
  byId('btnSyncNow').onclick = () => window.ccfApi.refreshData();
  updateReminderStatus();
}

function notificationTime(p) {
  return [p.notify_hour,p.notify_minute].map(n => String(n).padStart(2,'0')).join(':');
}

function updateReminderStatus(previous) {
  byId('syncStatus').textContent = state.updateMessage || (state.usingBaseline ? '当前使用离线会议库' :
    state.lastFetchedAt ? '最近同步 ' + new Date(state.lastFetchedAt).toLocaleString() : '尚未同步');
  byId('btnSyncNow').disabled = state.isUpdating;
  byId('btnSyncNow').textContent = state.isUpdating ? '正在同步…' : '立即更新会议数据';
  const p = state.preferences;
  // Apply synced fields only when they change. In-progress number edits survive clock ticks.
  const changed = key => !previous || previous[key] !== p[key];
  for (const [id,key] of Object.entries({
    chkTaskbarBar:'taskbar_bar_enabled', chkWidget:'desktop_widget_enabled', chkWidgetTop:'desktop_widget_always_on_top',
    chkWidgetStar:'widget_starred_only', chkBoot:'launch_at_login', chkStarNotify:'notify_starred', chkDaily:'notify_daily',
  })) {
    if (changed(key)) byId(id).checked = p[key];
  }
  for (const [id,key] of Object.entries({
    selTheme:'theme', selBarMode:'menubar_display_mode', selWidgetSize:'desktop_widget_size', widgetLayout:'widget_layout',
    inpDays:'remind_days_ahead', inpMaxItems:'max_menu_items', widgetScale:'widget_scale', widgetOpacity:'widget_opacity',
  })) {
    if (!changed(key)) continue;
    const control = byId(id);
    control.value = p[key];
    if (control.type === 'range') control.oninput();
  }
  if (changed('art_mode') || changed('list_style')) {
    byId('selListStyle').disabled = p.art_mode === 'minimal';
    byId('selListStyle').value = p.art_mode === 'minimal' ? 'plain' : p.list_style;
  }
  if (changed('notify_hour') || changed('notify_minute')) byId('inpTime').value = notificationTime(p);
  byId('inpTime').disabled = !p.notify_daily && !p.notify_starred;
}

// MARK: - 4. 软件更新 & 5. 关于

function renderUpdates(body) {
  const su = state.softwareUpdate;
  body.innerHTML = `
    <div class="card">
      <div class="card-title">CCF 会议截止提醒 · Windows 版 v${esc(state.currentVersion)}</div>
      <div>${esc(su.message)}</div>
      <div style="display:flex; gap:10px; align-items:center;">
        <button id="btnCheckUpd" class="btn btn-primary" ${su.isChecking ? 'disabled' : ''}>${su.isChecking ? '检查中…' : '立即检查更新'}</button>
        ${su.hasUpdate || su.skipped ? `<button id="btnSkip" class="btn">${su.skipped ? '恢复此版本提醒' : '跳过此版本'}</button>` : ''}
        <button id="btnOpenRel" class="btn">${su.hasUpdate ? '打开下载页' : '查看 GitHub Releases'}</button>
      </div>
      <label class="check-row"><input type="checkbox" id="chkAutoUpd" ${state.preferences.auto_check_updates ? 'checked' : ''}/> 每天自动检查新稳定版</label>
    </div>
    ${su.hasUpdate && su.notes ? `<div class="card"><div class="card-title">新版本更新内容 (${esc(su.latestVersion)})</div><pre style="white-space:pre-wrap; font-family:inherit; font-size:12px; color:var(--text-secondary);">${esc(su.notes.slice(0, 2400))}</pre></div>` : ''}
  `;
  if (byId('btnSkip')) byId('btnSkip').onclick = () => window.ccfApi.savePreferences({
    skipped_release_version: su.skipped ? null : su.latestVersion,
  });
  byId('btnCheckUpd').onclick = () => window.ccfApi.checkSoftwareUpdate();
  byId('btnOpenRel').onclick = () => window.ccfApi.openExternal(su.downloadUrl);
  byId('chkAutoUpd').onchange = (e) => window.ccfApi.savePreferences({ auto_check_updates: e.target.checked });
}

function renderAbout(body) {
  body.innerHTML = `
    <div class="card">
      <div class="card-title">CCF 会议截止提醒 (Windows)</div>
      <p class="hint">版本 v${esc(state.currentVersion)} · 支持会议与期刊检索、个人截止及分级提醒。会议日期来自 ccfddl.com，期刊目录来自中国计算机学会。请以主办方或期刊发布的征稿通知为准。</p>
      <div style="display:flex; gap:8px; flex-wrap:wrap; margin-top:4px;">
        <button class="btn" data-url="https://github.com/lw1912190101/CCFDDLReminder">GitHub 仓库</button>
        <button class="btn" data-url="https://github.com/lw1912190101/CCFDDLReminder/issues">反馈问题</button>
        <button class="btn" data-url="https://ccfddl.com">会议数据 ↗</button>
        ${state.journalCatalog?.source ? `<button class="btn" data-url="${esc(state.journalCatalog.source)}">CCF 国际期刊 ↗</button>` : ''}
        ${state.domesticCatalog?.source ? `<button class="btn" data-url="${esc(state.domesticCatalog.source)}">国内科技期刊 ↗</button>` : ''}
      </div>
    </div>
  `;
  body.querySelectorAll('[data-url]').forEach((b) => {
    b.onclick = () => window.ccfApi.openExternal(b.dataset.url);
  });
}

// Records are flat. Other devices may encode the same fields in a different order.
function recordChanged(original, current) {
  if (original == null || current == null) return original !== current;
  const fields = new Set([...Object.keys(original),...Object.keys(current)]);
  return [...fields].some(key => original[key] !== current[key]);
}

const editConflict = '这条记录已在其他位置变更或删除。请先复制需要保留的内容，再取消并重新打开。';

// Personal items and per-deadline overrides live in preferences, independent of RSS refresh.
function localInput(ts) {
  if (!Number.isFinite(ts)) return '';
  const seconds = String(new Date(ts * 1000).getSeconds()).padStart(2, '0');
  return fmtLocal(ts).replace(' ', 'T') + ':' + seconds;
}

function renderDeadlines(body) {
  const p = state.preferences;
  const custom = p.custom_deadlines.find(x => x.id === editingId);
  const item = state.items.find(x => x.id === editingId);
  const override = editingId ? p.deadline_overrides[editingId] : undefined;
  const isOverride = editingId && !custom && (item || override);
  const value = custom || override;
  if (editingId && !isOverride && !custom) {
    // The linked record may have been removed since the originating panel opened.
    editingId = null;
    specialJournal = null;
    renderDeadlines(body);
    byId('deadlineStatus').textContent = '原记录已不存在，请检查最新日程。';
    return;
  }
  const title = item ? displayName(item) + ' · ' + itemTypeLabel(item, state.deadlineTypeLabels) : editingId;
  const journal = specialJournal || (custom?.journal_id && state.journals.find(j => j.id === custom.journal_id));
  const prefix = journal ? (journal.abbr || journal.title) + ' · ' : '';
  // Preserve the full original title from other platforms or journals renamed since creation.
  const splitTitle = journal && (!custom || custom.title.startsWith(prefix));
  const titleField = splitTitle ? custom?.title.slice(prefix.length) : custom?.title;
  const journalID = custom?.journal_id || journal?.id;
  const returnPane = specialJournal ? 'journals' : 'deadlines';
  const heading = (custom ? '编辑' : '添加') + (journalID ? '特刊截止' : '个人截止');
  body.innerHTML = `
    <form id="deadlineForm" class="card">
      <div class="card-title">${isOverride ? '调整会议截止 · ' + esc(title) : heading}</div>
      ${journal ? `<div class="special-context">${journal.abbr ? `<strong>${esc(journal.abbr)}</strong>` : ''}
        <span>${esc(journal.title)}</span></div>` : ''}
      <div class="edit-fields">
        ${isOverride ? `<span class="hint">${item?.raw_deadline ?
          '原定时间 ' + esc(item.raw_timezone) + ' ' + esc(item.raw_deadline) + '。' : ''}日期留空时沿用数据源时间。</span>` :
          `<label>${splitTitle ? '特刊名称' : '事项名称'}<input class="form-input" id="localTitle"
            maxlength="${splitTitle ? Math.max(1,400 - prefix.length) : journalID ? 400 : 160}" required
            value="${esc(titleField)}" placeholder="${splitTitle ? '填写征稿通知中的特刊名称' : '例如，毕业论文盲审'}" /></label>`}
        <label>${isOverride ? '调整后的截止时间' : '截止时间'}（本地）
          <input class="form-input" id="localDate" type="datetime-local" step="1"
            min="1970-01-01T00:00" max="9999-12-31T23:59:59" ${isOverride ? '' : 'required'} value="${localInput(value?.deadline_ts)}" />
        </label>
        <label>个人备注<textarea id="localNote" maxlength="3000" rows="2" class="form-input" placeholder="会随配置导出。开启同步或本机日历订阅后，相应数据也会包含备注。">${esc(value?.note)}</textarea></label>
      </div>
      <div class="button-group">
        <button class="btn btn-primary" id="saveDeadline" type="submit">${editingId ? '保存修改' : '添加截止'}</button>
        ${editingId || specialJournal ? '<button id="cancelDeadline" type="button" class="btn">取消</button>' : ''}
        <span id="deadlineStatus" class="notice" role="status"></span>
      </div>
    </form>
    <div class="card"><div class="card-title">已保存的个人截止与会议调整</div><div id="savedDeadlines"></div></div>`;
  if (specialJournal) byId('localTitle').focus();
  if (editingId || specialJournal) byId('cancelDeadline').onclick = () => switchPane(returnPane);
  byId('deadlineForm').onsubmit = async event => {
    event.preventDefault();
    const note = byId('localNote').value.trim();
    const raw = byId('localDate').value;
    const ts = raw ? new Date(raw).getTime() / 1000 : null;
    const status = byId('deadlineStatus');
    status.className = 'notice error';
    // Reject normalized nonexistent local times during daylight-saving changes.
    if (raw && (!(ts > 0 && ts <= 253402300799) || !localInput(ts).startsWith(raw))) {
      status.textContent = '该时间在当前时区无效，请选择其他时间。';
      return;
    }
    let changes;
    const preferences = state.preferences;
    const current = isOverride ? preferences.deadline_overrides[editingId]
      : preferences.custom_deadlines.find(x => x.id === editingId);
    if ((editingId && recordChanged(value, current)) ||
        (journal && recordChanged(journal,state.journals.find(j => j.id === journal.id)))) {
      status.textContent = editConflict;
      return;
    }
    if (isOverride) {
      const entries = {...preferences.deadline_overrides};
      if (ts || note) entries[editingId] = {...(ts ? {deadline_ts:ts} : {}), note};
      else delete entries[editingId];
      changes = {deadline_overrides: entries};
    } else {
      const input = byId('localTitle').value.trim();
      if (!input) { status.textContent = splitTitle ? '请填写特刊名称。' : '请填写事项名称。'; return; }
      const title = splitTitle ? prefix + input : input;
      if (!ts || ts <= Date.now() / 1000) { status.textContent = '请选择将来的截止时间。'; return; }
      const entry = {id: custom?.id || 'custom:' + crypto.randomUUID(), title, deadline_ts:ts, note};
      if (journalID) entry.journal_id = journalID;
      changes = {custom_deadlines: [...preferences.custom_deadlines.filter(x => x.id !== entry.id), entry]};
    }
    const submit = byId('saveDeadline');
    submit.disabled = true;
    try {
      const saved = await window.ccfApi.savePreferences(changes);
      if (!status.isConnected) return;
      if (saved?.preferences) state = saved;
      switchPane(returnPane);
      if (returnPane === 'journals') byId('journalHint').textContent = '✓ 已保存特刊截止，可在个人截止中查看和修改。';
      else byId('deadlineStatus').textContent = '✓ 已保存';
    } catch {
      submit.disabled = false;
      status.textContent = '保存失败，请检查输入和本地文件权限。';
    }
  };
  updateSavedDeadlines();
}

function updateSavedDeadlines() {
  const p = state.preferences;
  const items = new Map(state.items.map(it => [it.id, it]));
  const adjustments = Object.entries(p.deadline_overrides).map(([id, entry]) => {
    const item = items.get(id);
    const title = item ? displayName(item) + ' · ' + (state.deadlineTypeLabels[item.type] || item.type) : id;
    return {...entry, id, title, adjusted:true};
  });
  const all = [...p.custom_deadlines, ...adjustments].sort((a, b) =>
    (a.deadline_ts ?? Infinity) - (b.deadline_ts ?? Infinity));
  const list = byId('savedDeadlines');
  list.innerHTML = all.map(entry => `
    <div class="local-entry">
      <div class="local-details">
        ${entry.journal_id ? '<span class="badge badge-b">期刊特刊</span> ' : ''}<strong>${esc(entry.title)}</strong>
        <div class="hint">${entry.deadline_ts ? fmtLocal(entry.deadline_ts) : '沿用会议截止'}${entry.note ? ' · ' + esc(entry.note) : ''}</div>
      </div>
      <button class="btn" data-edit="${esc(entry.id)}">编辑</button>
      <button class="btn btn-danger" data-remove="${esc(entry.id)}">${entry.adjusted ? '恢复原值' : '删除'}</button>
    </div>`).join('') || '<div class="hint">暂无记录。你可以为期刊、基金或其他事项单独添加截止日期。</div>';
  list.onclick = async event => {
    const {edit, remove} = event.target.dataset;
    if (edit) return switchPane({pane:'deadlines',id:edit});
    if (!remove) return;
    const entry = all.find(x => x.id === remove);
    if (!window.confirm(`确认${entry.adjusted ? '恢复原始时间并删除个人备注' : '删除个人截止'}「${entry.title}」？`)) return;
    const prefs = state.preferences;
    const entries = {...prefs.deadline_overrides};
    delete entries[remove];
    try {
      await window.ccfApi.savePreferences(entry.adjusted ? {deadline_overrides:entries} : {
        custom_deadlines:prefs.custom_deadlines.filter(x => x.id !== remove),
        starred_ids:prefs.starred_ids.filter(id => id !== remove),
        hidden_ids:prefs.hidden_ids.filter(id => id !== remove),
      });
      if (editingId === remove) switchPane('deadlines');
    } catch {
      byId('deadlineStatus').textContent = '修改失败，请检查本地文件权限。';
    }
  };
}

function renderTransfer(body) {
  body.innerHTML = `
    <section class="card">
      <div class="card-title">跨设备偏好设置</div>
      <p class="hint">使用 preferences.json 在 macOS 和 Windows 间转移外观、筛选、关注、个人期刊、收藏、截止和备注。请妥善保管该文件。</p>
      <div class="button-group">
        <button class="btn btn-primary" id="exportPreferences">导出配置</button>
        <button class="btn" id="importPreferences">导入配置…</button>
      </div>
    </section>
    <section class="card">
      <div class="card-title">批量导出日历</div>
      <p class="hint">将未来截止合并到同一个 .ics 文件，导入 Apple 日历或 Outlook。修改截止后请重新导出。</p>
      <div class="button-group">
        <button class="btn" id="exportFiltered"></button>
        <button class="btn" id="exportStarred"></button>
      </div>
    </section>
    <div id="transferStatus" class="notice" role="status"></div>`;
  renderServices(body);
  updateExportButtons();
  const actions = {
    exportPreferences: () => window.ccfApi.exportPreferences(),
    importPreferences: () => window.ccfApi.importPreferences(),
    exportFiltered: () => window.ccfApi.exportBatchICS('filtered'),
    exportStarred: () => window.ccfApi.exportBatchICS('starred'),
  };
  for (const [id, action] of Object.entries(actions)) {
    byId(id).onclick = async () => {
      const status = byId('transferStatus');
      const result = await action().catch(() => ({error:'操作失败，请检查文件和访问权限。'}));
      status.classList.toggle('error', !result.ok);
      status.textContent = result.canceled ? '' : !result.ok ? result.error || '操作未完成' :
        id === 'importPreferences' ? '✓ 已导入配置' : result.count ? `✓ 已导出 ${result.count} 项截止` : '✓ 已导出配置';
    };
  }
}

function updateExportButtons() {
  const pairs = [['exportFiltered','当前筛选',state.filtered], ['exportStarred','已收藏',state.starred]];
  for (const [id,label,items] of pairs) {
    byId(id).disabled = !items.length;
    byId(id).textContent = `导出${label}（${items.length}）`;
  }
}

function switchPane(request) {
  const pane = typeof request === 'string' ? request : request?.pane;
  if (!Object.hasOwn(PANE_META, pane)) return;
  if (!state) { pendingPane = request; return; }
  editingId = pane === 'deadlines' && typeof request.id === 'string' ? request.id : null;
  specialJournal = pane === 'deadlines' && request?.journalId
    ? state?.journals?.find(j => j.id === request.journalId) : null;
  if (pane === 'issues' && request?.journalId) Object.assign(discovery,{journal:request.journalId,scope:'all',search:''});
  activePane = pane;
  render();
}

document.querySelectorAll('#sidebarNav .nav-item').forEach(btn => {
  btn.onclick = () => switchPane(btn.dataset.pane);
});

// Only refresh the data that changed. Clock ticks must never replace editing controls.
function applyState(next) {
  const prev = state;
  state = next;
  if (!prev) {
    const initial = pendingPane || activePane;
    pendingPane = null;
    return switchPane(initial);
  }
  renderSidebar();
  const changed = (before, after) => JSON.stringify(before) !== JSON.stringify(after);
  const keysChanged = keys => keys.some(key => changed(prev.preferences[key], state.preferences[key]));
  const body = byId('pageBody');
  if (activePane === 'catalog') {
    if (prev.lastFetchedAt !== state.lastFetchedAt || prev.catalog.length !== state.catalog.length ||
        keysChanged(['included_conferences','excluded_conferences']) ||
        changed(prev.catalogDeadlines, state.catalogDeadlines)) return updateCatalog(true);
    for (const span of body.querySelectorAll('[data-ts]')) {
      span.textContent = formatRemaining(Number(span.dataset.ts), state.nowMs);
    }
  } else if (activePane === 'calendar') {
    if (changed(prev.filtered,state.filtered) || keysChanged(['starred_ids']) || dateKey(prev.nowMs) !== dateKey(state.nowMs)) updateCalendar();
  } else if (activePane === 'issues') {
    if (changed(prev.issues,state.issues) || changed(prev.issueSources,state.issueSources) || prev.checkingIssues !== state.checkingIssues ||
        prev.issueError !== state.issueError || dateKey(prev.nowMs) !== dateKey(state.nowMs) ||
        keysChanged(['followed_journals','ignored_issues','issue_sync','starred_ids','journal_profiles'])) updateIssues(true);
  } else if (activePane === 'journals') {
    if (changed(prev.issues,state.issues) || keysChanged(['followed_journals','custom_journals','custom_deadlines','journal_profiles'])) updateJournalList(true);
  } else if (activePane === 'appearance') {
    updateAppearance();
  } else if (activePane === 'filters') {
    const stats = [state.catalog, state.filtered, state.upcoming, state.starred];
    body.querySelectorAll('.stat-val').forEach((el, i) => { el.textContent = stats[i].length; });
    if (keysChanged(['ccf_levels','include_no_ccf','deadline_types','categories','included_conferences','excluded_conferences','keywords','hidden_ids'])) {
      updateFilterControls();
    }
  } else if (activePane === 'reminders') updateReminderStatus(prev.preferences);
  else if (activePane === 'deadlines' && (prev.lastFetchedAt !== state.lastFetchedAt ||
    keysChanged(['custom_deadlines','deadline_overrides']))) updateSavedDeadlines();
  else if (activePane === 'transfer') { updateExportButtons(); updateServices(); }
  else if (activePane === 'updates' && changed(prev.softwareUpdate, state.softwareUpdate)) renderUpdates(body);
}

document.addEventListener('keydown', event => {
  if (!event.ctrlKey || event.key.toLowerCase() !== 'f' || event.isComposing || document.querySelector('dialog[open]')) return;
  const input = byId('catSearchInput') || byId('journalSearch') || byId('issueSearch');
  if (input) {
    event.preventDefault();
    input.focus();
    input.select();
  }
});
window.ccfApi.onSwitchPane(switchPane);
window.ccfApi.onStateUpdated(applyState);
window.ccfApi.getState().then(s => { if (!state) applyState(s); });
