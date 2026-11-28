'use strict';

let state = null;
let activePane = 'catalog';

// 会议库筛选态
let catSearch = '';
let catLevel = '';        // '' | A | B | C | NONE
let catDomain = '';       // '' | AI | SE | ...
let catExcludeMode = false;
let catOnlySelected = false;
let catOnlyUpcoming = false;

const PANE_META = {
  catalog: ['会议库', '不用背会议缩写——按 CCF 级别与 10 大学科可视化勾选你想追踪的会议。'],
  filters: ['筛选规则', '按 CCF 级别、学科领域、截止类型与关键词做精细规则组合。'],
  reminders: ['提醒与任务栏', '配置 Windows 任务栏倒计时胶囊条、桌面悬浮小组件、系统通知与开机自启。'],
  updates: ['软件更新', '检查 GitHub 最新稳定版，替换安装保留本地设置与收藏。'],
  about: ['关于', 'CCF 会议截止提醒 Windows 版 · 让每一次投稿都从容一点。'],
};

function esc(s) {
  return String(s || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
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
  if (hours > 0) return `${hours} 小时`;
  return `${Math.floor(sec / 60)} 分钟`;
}

function nextDeadlineMap() {
  const map = new Map();
  const nowTs = (state.nowMs || Date.now()) / 1000;
  for (const it of state.items || []) {
    if (!Number.isFinite(it.deadline_ts) || it.deadline_ts <= nowTs) continue;
    const base = (it.base_name || it.conference.replace(/\s+20\d{2}$/, '')).toLowerCase();
    const cur = map.get(base);
    const isMain = it.type === 'Paper Submission' || it.type === 'Abstract Deadline';
    if (!cur || (!cur._isMain && isMain)) {
      map.set(base, { ...it, _isMain: isMain });
    }
  }
  return map;
}

function renderSidebar() {
  if (!state) return;
  document.getElementById('verFoot').textContent = 'v' + state.currentVersion;
  const wlCount = (state.preferences.included_conferences || []).length;
  const badge = document.getElementById('navCatalogBadge');
  badge.style.display = wlCount > 0 ? 'inline-block' : 'none';
  badge.textContent = String(wlCount);
  document.getElementById('navUpdateDot').style.display = state.softwareUpdate && state.softwareUpdate.hasUpdate ? 'inline-block' : 'none';

  document.querySelectorAll('#sidebarNav .nav-item').forEach((el) => {
    el.classList.toggle('active', el.dataset.pane === activePane);
  });
  const [title, sub] = PANE_META[activePane] || PANE_META.catalog;
  document.getElementById('pageTitle').textContent = title;
  document.getElementById('pageSub').textContent = sub;
}

function render() {
  if (!state) return;
  renderSidebar();
  const body = document.getElementById('pageBody');
  if (activePane === 'catalog') renderCatalog(body);
  else if (activePane === 'filters') renderFilters(body);
  else if (activePane === 'reminders') renderReminders(body);
  else if (activePane === 'updates') renderUpdates(body);
  else renderAbout(body);
}

// MARK: - 1. 可视化 385 会议库选择界面

function renderCatalog(body) {
  const prefs = state.preferences;
  const activeList = catExcludeMode ? (prefs.excluded_conferences || []) : (prefs.included_conferences || []);
  const selectedSet = new Set(activeList.map((x) => x.toLowerCase()));
  const dlMap = nextDeadlineMap();
  const catalog = state.catalog || [];
  const q = catSearch.trim().toLowerCase();

  const countLevel = (lv) => catalog.filter((e) => {
    if (catDomain && (!e.category || e.category.abbr !== catDomain)) return false;
    if (!lv) return true;
    if (lv === 'NONE') return !e.ccf || !e.ccf.ccf;
    return e.ccf && e.ccf.ccf === lv;
  }).length;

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
        e.name, e.full_name, e.category && e.category.abbr, e.category && e.category.name,
        e.ccf && e.ccf.ccf ? `ccf ${e.ccf.ccf}` : '',
      ].filter(Boolean).join(' ').toLowerCase();
      return hay.includes(q);
    }
    return true;
  });

  body.innerHTML = `
    <div class="card catalog-controls">
      <div class="form-row">
        <div class="seg">
          <button id="modeInclude" class="${!catExcludeMode ? 'active' : ''}">只关注这些会议（白名单）</button>
          <button id="modeExclude" class="${catExcludeMode ? 'active' : ''}">排除这些会议（黑名单）</button>
        </div>
        <div style="display:flex; gap:8px;">
          ${filtered.length > 0 && filtered.length <= 80 ? `<button id="btnBatchAdd" class="btn">✓ 勾选当前 ${filtered.length} 项</button>` : ''}
          ${activeList.length > 0 ? `<button id="btnClearList" class="btn btn-danger">清空已选 (${activeList.length})</button>` : ''}
        </div>
      </div>

      ${activeList.length > 0 ? `
        <div class="chip-bar">
          <span class="hint">${catExcludeMode ? '已排除：' : '已关注：'}</span>
          ${activeList.map((n) => `
            <span class="chip ${catExcludeMode ? 'exclude' : ''}">
              ${esc(n)}
              <button data-remove-conf="${esc(n)}">✕</button>
            </span>
          `).join('')}
        </div>
      ` : `<div class="hint">${catExcludeMode ? '未设置排除名单：勾选任意会议即可将其从提醒中隐藏。' : '未设置白名单（当前按 CCF 级别与学科展示全部会议）：勾选常投会议即可精准聚焦。'}</div>`}

      <div style="display:flex; gap:10px; align-items:center;">
        <input id="catSearchInput" class="form-input" style="flex:1;" type="text" value="${esc(catSearch)}" placeholder="搜索 ${catalog.length} 个 CCF 会议（缩写、全称、领域，如 CVPR / NLP / SIGMOD）…" />
        <label class="check-row"><input id="chkOnlySel" type="checkbox" ${catOnlySelected ? 'checked' : ''}/> 仅已选</label>
        <label class="check-row"><input id="chkOnlyUp" type="checkbox" ${catOnlyUpcoming ? 'checked' : ''}/> 近期可投</label>
      </div>

      <div class="pill-scroll" style="align-items:center;">
        <button class="pill ${!catLevel ? 'active' : ''}" data-cat-level="">全部 ${countLevel('')}</button>
        <button class="pill ${catLevel === 'A' ? 'active-red' : ''}" data-cat-level="A">CCF A · ${countLevel('A')}</button>
        <button class="pill ${catLevel === 'B' ? 'active' : ''}" data-cat-level="B">CCF B · ${countLevel('B')}</button>
        <button class="pill ${catLevel === 'C' ? 'active-teal' : ''}" data-cat-level="C">CCF C · ${countLevel('C')}</button>
        <button class="pill ${catLevel === 'NONE' ? 'active' : ''}" data-cat-level="NONE">未评级 · ${countLevel('NONE')}</button>
        <span class="hint mono" style="margin-left:auto;">共显示 ${filtered.length} 个会议</span>
      </div>

      <div class="pill-scroll">
        <button class="pill ${!catDomain ? 'active' : ''}" data-cat-domain="">全部领域</button>
        ${(state.domains || []).map((d) => `
          <button class="pill ${catDomain === d.abbr ? 'active' : ''}" data-cat-domain="${esc(d.abbr)}">${esc(d.abbr)} · ${esc(d.shortName)}</button>
        `).join('')}
      </div>
    </div>

    <div class="cat-list">
      ${catalog.length === 0 ? `
        <div class="card" style="align-items:center; padding:32px;">
          <div class="card-title">尚未同步全量会议库</div>
          <div class="hint">同步一次即可浏览约 385 个 CCF A/B/C 会议并可视化勾选</div>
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
          <div class="cat-row ${rowCls}" data-toggle-conf="${esc(e.name)}">
            <div class="cat-check" style="color:${sel ? (catExcludeMode ? 'var(--red)' : 'var(--accent)') : 'var(--text-tertiary)'};">
              ${sel ? (catExcludeMode ? '⊖' : '☑') : '☐'}
            </div>
            <div class="cat-info">
              <div class="cat-top">
                <span class="cat-name">${esc(e.name)}</span>
                <span class="badge ${ccfCls}">${ccf ? 'CCF ' + esc(ccf) : '未评级'}</span>
                ${e.ccf && e.ccf.core ? `<span class="badge badge-core">CORE ${esc(e.ccf.core)}</span>` : ''}
                ${e.category && e.category.abbr ? `<span class="badge badge-domain">${esc(e.category.abbr)}</span>` : ''}
              </div>
              ${e.full_name ? `<div class="cat-full">${esc(e.full_name)}</div>` : ''}
            </div>
            <div class="cat-right">
              ${next ? `
                <div class="cat-dl mono" style="color:var(--accent);">${esc(fmtRemaining(next.deadline_ts, state.nowMs))}</div>
                <div class="cat-dl-type">${esc((state.deadlineTypeLabels && state.deadlineTypeLabels[next.type]) || next.type)}</div>
              ` : `<div class="hint" style="font-size:10.5px;">暂未公布新截稿</div>`}
            </div>
            ${e.website ? `<button class="btn btn-ghost" data-cat-url="${esc(e.website)}" title="打开会议官网">↗</button>` : ''}
          </div>
        `;
      }).join(''))}
    </div>
  `;

  document.getElementById('modeInclude').onclick = () => { catExcludeMode = false; render(); };
  document.getElementById('modeExclude').onclick = () => { catExcludeMode = true; render(); };
  const btnBatch = document.getElementById('btnBatchAdd');
  if (btnBatch) btnBatch.onclick = () => window.ccfApi.addConferences(filtered.map((x) => x.name), catExcludeMode);
  const btnClear = document.getElementById('btnClearList');
  if (btnClear) btnClear.onclick = () => window.ccfApi.clearConferenceList(catExcludeMode);
  const btnSync = document.getElementById('btnSyncCatalog');
  if (btnSync) btnSync.onclick = () => window.ccfApi.refreshData();
  const btnReset = document.getElementById('btnResetCat');
  if (btnReset) btnReset.onclick = () => { catSearch = ''; catLevel = ''; catDomain = ''; catOnlySelected = false; catOnlyUpcoming = false; render(); };

  const inp = document.getElementById('catSearchInput');
  inp.oninput = (e) => {
    const pos = e.target.selectionStart;
    catSearch = e.target.value;
    render();
    const again = document.getElementById('catSearchInput');
    if (again) { again.focus(); again.setSelectionRange(pos, pos); }
  };
  document.getElementById('chkOnlySel').onchange = (e) => { catOnlySelected = e.target.checked; render(); };
  document.getElementById('chkOnlyUp').onchange = (e) => { catOnlyUpcoming = e.target.checked; render(); };

  body.querySelectorAll('[data-cat-level]').forEach((b) => { b.onclick = () => { catLevel = b.dataset.catLevel; render(); }; });
  body.querySelectorAll('[data-cat-domain]').forEach((b) => { b.onclick = () => { catDomain = b.dataset.catDomain; render(); }; });
  body.querySelectorAll('[data-remove-conf]').forEach((b) => {
    b.onclick = (e) => { e.stopPropagation(); window.ccfApi.toggleConference(b.dataset.removeConf, catExcludeMode); };
  });
  body.querySelectorAll('[data-cat-url]').forEach((b) => {
    b.onclick = (e) => { e.stopPropagation(); window.ccfApi.openExternal(b.dataset.catUrl); };
  });
  body.querySelectorAll('[data-toggle-conf]').forEach((row) => {
    row.onclick = () => window.ccfApi.toggleConference(row.dataset.toggleConf, catExcludeMode);
  });
}

// MARK: - 2. 筛选规则页

function renderFilters(body) {
  const p = state.preferences;
  const toggleArrayVal = (key, val, checked) => {
    const set = new Set(p[key] || []);
    if (checked) set.add(val); else set.delete(val);
    window.ccfApi.savePreferences({ [key]: Array.from(set) });
  };

  body.innerHTML = `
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
        ${(p.categories || []).length ? `<button id="btnClearDomains" class="btn" style="padding:3px 8px;font-size:11px;">清空学科限制</button>` : ''}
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
        <button id="btnJumpCatalog" class="btn btn-primary" style="padding:4px 10px;font-size:11.5px;">✓ 打开 385 会议库勾选…</button>
      </div>
      <div id="chipWhitelist"></div>
    </div>

    <div class="card">
      <div class="card-title">研究方向 / 关键词</div>
      <div id="chipKeywords"></div>
    </div>

    <div class="card">
      <div class="card-title">排除这些会议（黑名单）</div>
      <div id="chipBlacklist"></div>
    </div>

    ${(p.hidden_ids || []).length ? `
      <div class="card">
        <div class="form-row">
          <span>已手动隐藏 ${p.hidden_ids.length} 条截止日期</span>
          <button id="btnRestoreHidden" class="btn">恢复全部</button>
        </div>
      </div>
    ` : ''}
  `;

  body.querySelectorAll('[data-ccf]').forEach((el) => { el.onchange = () => toggleArrayVal('ccf_levels', el.dataset.ccf, el.checked); });
  document.getElementById('chkNoCCF').onchange = (e) => window.ccfApi.savePreferences({ include_no_ccf: e.target.checked });
  body.querySelectorAll('[data-dom]').forEach((el) => { el.onchange = () => toggleArrayVal('categories', el.dataset.dom, el.checked); });
  body.querySelectorAll('[data-dtype]').forEach((el) => { el.onchange = () => toggleArrayVal('deadline_types', el.dataset.dtype, el.checked); });
  const btnCD = document.getElementById('btnClearDomains');
  if (btnCD) btnCD.onclick = () => window.ccfApi.savePreferences({ categories: [] });
  document.getElementById('btnJumpCatalog').onclick = () => { activePane = 'catalog'; render(); };
  const btnRH = document.getElementById('btnRestoreHidden');
  if (btnRH) btnRH.onclick = () => window.ccfApi.restoreHidden();

  mountTagEditor(document.getElementById('chipWhitelist'), p.included_conferences || [], 'included_conferences', '输入会议简称后按回车，如 CVPR、ACL');
  mountTagEditor(document.getElementById('chipKeywords'), p.keywords || [], 'keywords', '输入关键词后按回车，如 NLP、Vision、LLM');
  mountTagEditor(document.getElementById('chipBlacklist'), p.excluded_conferences || [], 'excluded_conferences', '输入不希望提醒的会议简称');
}

function mountTagEditor(container, tags, prefKey, placeholder) {
  container.innerHTML = `
    <div class="chip-bar" style="margin-bottom:${tags.length ? '8px' : '0'};">
      ${tags.map((t) => `<span class="chip">${esc(t)}<button data-rm="${esc(t)}">✕</button></span>`).join('')}
    </div>
    <div style="display:flex; gap:8px;">
      <input class="form-input" style="flex:1;" type="text" placeholder="${esc(placeholder)}" />
      <button class="btn">添加</button>
      ${tags.length ? `<button class="btn btn-ghost">清空</button>` : ''}
    </div>
  `;
  container.querySelectorAll('[data-rm]').forEach((b) => {
    b.onclick = () => window.ccfApi.savePreferences({ [prefKey]: tags.filter((x) => x !== b.dataset.rm) });
  });
  const inp = container.querySelector('input');
  const btns = container.querySelectorAll('button:not([data-rm])');
  const commit = () => {
    const pieces = inp.value.split(/[,，\n]/).map((s) => s.trim()).filter(Boolean);
    if (!pieces.length) return;
    const next = [...tags];
    for (const piece of pieces) {
      if (!next.some((x) => x.toLowerCase() === piece.toLowerCase())) next.push(piece);
    }
    window.ccfApi.savePreferences({ [prefKey]: next });
  };
  btns[0].onclick = commit;
  if (btns[1]) btns[1].onclick = () => window.ccfApi.savePreferences({ [prefKey]: [] });
  inp.onkeydown = (e) => { if (e.key === 'Enter') commit(); };
}

// MARK: - 3. 提醒与 Windows 任务栏 / 桌面小组件设置

function renderReminders(body) {
  const p = state.preferences;
  const hh = String(p.notify_hour ?? 9).padStart(2, '0');
  const mm = String(p.notify_minute ?? 0).padStart(2, '0');

  body.innerHTML = `
    <div class="card">
      <div class="card-title">Windows 任务栏倒计时显示（类似 macOS 顶部菜单栏）</div>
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
      <label class="check-row"><input type="checkbox" id="chkWidgetTop" ${p.desktop_widget_always_on_top ? 'checked' : ''}/> 小组件始终置顶</label>
      <label class="check-row"><input type="checkbox" id="chkWidgetStar" ${p.widget_starred_only ? 'checked' : ''}/> 小组件仅展示已收藏会议</label>
    </div>

    <div class="card">
      <div class="card-title">启动与系统通知</div>
      <label class="check-row"><input type="checkbox" id="chkBoot" ${p.launch_at_login ? 'checked' : ''}/> 开机登录 Windows 时自动启动</label>
      <div class="form-row">
        <span>提前提醒窗口（天）</span>
        <input id="inpDays" class="form-input mono" style="width:90px;" type="number" min="1" max="180" value="${p.remind_days_ahead}" />
      </div>
      <div class="form-row">
        <span>临近列表最多展示条数</span>
        <input id="inpMaxItems" class="form-input mono" style="width:90px;" type="number" min="1" max="50" value="${p.max_menu_items}" />
      </div>
      <div class="form-row">
        <label class="check-row"><input type="checkbox" id="chkDaily" ${p.notify_daily ? 'checked' : ''}/> 每日推送 Windows 系统通知</label>
        <input id="inpTime" class="form-input mono" type="time" value="${hh}:${mm}" ${p.notify_daily ? '' : 'disabled'} />
      </div>
      <div class="form-row">
        <span class="hint">点击 Windows 通知可直接打开对应会议官网。</span>
        <button id="btnTestNotify" class="btn">发送测试通知</button>
      </div>
    </div>

    <div class="card">
      <div class="card-title">会议数据同步</div>
      <div class="form-row">
        <span class="hint">${esc(state.updateMessage || (state.lastFetchedAt ? '最近同步：' + new Date(state.lastFetchedAt).toLocaleString() : '尚未同步'))}</span>
        <button id="btnSyncNow" class="btn btn-primary" ${state.isUpdating ? 'disabled' : ''}>${state.isUpdating ? '正在同步…' : '立即更新会议数据'}</button>
      </div>
    </div>
  `;

  document.getElementById('chkTaskbarBar').onchange = (e) => window.ccfApi.savePreferences({ taskbar_bar_enabled: e.target.checked });
  document.getElementById('selBarMode').onchange = (e) => window.ccfApi.savePreferences({ menubar_display_mode: e.target.value });
  document.getElementById('btnResetBar').onclick = () => window.ccfApi.resetTaskbarBarPosition();
  document.getElementById('chkWidget').onchange = (e) => window.ccfApi.savePreferences({ desktop_widget_enabled: e.target.checked });
  document.getElementById('selWidgetSize').onchange = (e) => window.ccfApi.savePreferences({ desktop_widget_size: e.target.value });
  document.getElementById('chkWidgetTop').onchange = (e) => window.ccfApi.savePreferences({ desktop_widget_always_on_top: e.target.checked });
  document.getElementById('chkWidgetStar').onchange = (e) => window.ccfApi.savePreferences({ widget_starred_only: e.target.checked });
  document.getElementById('chkBoot').onchange = (e) => window.ccfApi.savePreferences({ launch_at_login: e.target.checked });
  document.getElementById('inpDays').onchange = (e) => window.ccfApi.savePreferences({ remind_days_ahead: Math.max(1, Math.min(180, parseInt(e.target.value, 10) || 7)) });
  document.getElementById('inpMaxItems').onchange = (e) => window.ccfApi.savePreferences({ max_menu_items: Math.max(1, Math.min(50, parseInt(e.target.value, 10) || 10)) });
  document.getElementById('chkDaily').onchange = (e) => window.ccfApi.savePreferences({ notify_daily: e.target.checked });
  document.getElementById('inpTime').onchange = (e) => {
    const [h, m] = String(e.target.value || '09:00').split(':').map((x) => parseInt(x, 10));
    window.ccfApi.savePreferences({ notify_hour: Number.isFinite(h) ? h : 9, notify_minute: Number.isFinite(m) ? m : 0 });
  };
  document.getElementById('btnTestNotify').onclick = () => window.ccfApi.sendTestNotification();
  document.getElementById('btnSyncNow').onclick = () => window.ccfApi.refreshData();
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
        <button id="btnOpenRel" class="btn">${su.hasUpdate ? '打开下载页' : '查看 GitHub Releases'}</button>
      </div>
      <label class="check-row"><input type="checkbox" id="chkAutoUpd" ${state.preferences.auto_check_updates ? 'checked' : ''}/> 每天自动检查新稳定版</label>
    </div>
    ${su.hasUpdate && su.notes ? `<div class="card"><div class="card-title">新版本更新内容 (${esc(su.latestVersion)})</div><pre style="white-space:pre-wrap; font-family:inherit; font-size:12px; color:var(--text-secondary);">${esc(su.notes.slice(0, 2400))}</pre></div>` : ''}
  `;
  document.getElementById('btnCheckUpd').onclick = () => window.ccfApi.checkSoftwareUpdate();
  document.getElementById('btnOpenRel').onclick = () => window.ccfApi.openExternal(su.downloadUrl);
  document.getElementById('chkAutoUpd').onchange = (e) => window.ccfApi.savePreferences({ auto_check_updates: e.target.checked });
}

function renderAbout(body) {
  body.innerHTML = `
    <div class="card">
      <div class="card-title">CCF 会议截止提醒 (Windows)</div>
      <p class="hint">与 macOS 原生版功能对齐：支持 Windows 任务栏常驻倒计时胶囊条、动态数字托盘图标、385 个 CCF 会议库可视化选择、桌面悬浮小组件、日历 .ics 导出与每日系统通知。</p>
      <div style="display:flex; gap:8px; flex-wrap:wrap; margin-top:4px;">
        <button class="btn" data-url="https://github.com/lw1912190101/CCFDDLReminder">GitHub 仓库</button>
        <button class="btn" data-url="https://github.com/lw1912190101/CCFDDLReminder/issues">反馈问题</button>
        <button class="btn" data-url="https://ccfddl.com">数据来源：ccfddl.com</button>
      </div>
    </div>
  `;
  body.querySelectorAll('[data-url]').forEach((b) => {
    b.onclick = () => window.ccfApi.openExternal(b.dataset.url);
  });
}

document.querySelectorAll('#sidebarNav .nav-item').forEach((btn) => {
  btn.onclick = () => { activePane = btn.dataset.pane; render(); };
});

window.ccfApi.onSwitchPane((pane) => {
  if (pane && PANE_META[pane]) { activePane = pane; render(); }
});
window.ccfApi.onStateUpdated((s) => { state = s; render(); });
window.ccfApi.getState().then((s) => { state = s; render(); });
