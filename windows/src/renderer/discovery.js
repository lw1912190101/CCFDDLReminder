'use strict';

const discovery = {scope:'all',search:'',journal:''};

function renderIssues(body) {
  body.innerHTML = `
    <div class="discovery-controls">
      <div class="form-row">
        <label class="search-field">${searchIcon}<input type="search" class="form-input" aria-label="搜索特刊" id="issueSearch"
          placeholder="特刊标题、刊名、研究方向" value="${esc(discovery.search)}"></label>
        <select class="form-input" id="issueJournal" aria-label="按期刊筛选">
          <option value="">全部来源期刊</option>
          ${[...new Map(state.issueSources.map(s => [s.journal_id,s.name]))].map(([id,name]) =>
            `<option value="${esc(id)}">${esc(name)}</option>`).join('')}
        </select>
        <button class="btn btn-primary" id="refreshIssues">检查更新</button>
      </div>
      <div class="form-row">
        <div id="issueScopes" class="button-group" role="group" aria-label="特刊状态"></div>
        <button class="text-link" id="showSources">来源状态</button>
      </div>
    </div>
    <div class="issue-list cat-list" id="issueList"></div>
    <div class="form-row issue-footer">
      <label class="check-row"><input type="checkbox" id="issueSync">自动检查特刊</label>
      <span id="issueSummary" class="hint" role="status"></span>
    </div>
    <dialog id="sourceDialog" class="sheet" aria-label="特刊来源状态">
      <div class="form-row"><h2>来源状态</h2><button id="closeSources" class="btn">关闭</button></div>
      <p class="hint">自动来源每 6 小时核查一次。手工核实的条目随软件更新，请查阅征稿原文确认最新时间。</p>
      <div id="sourceRows"></div>
    </dialog>`;
  bindSearch(byId('issueSearch'),value => { discovery.search = value; updateIssues(); });
  byId('issueJournal').value = discovery.journal;
  byId('issueJournal').onchange = event => { discovery.journal = event.target.value; updateIssues(); };
  byId('issueScopes').onclick = e => {
    const button = e.target.closest('[data-issue-scope]');
    if (!button) return;
    discovery.scope = button.dataset.issueScope;
    updateIssues();
    byId('issueScopes').querySelector('.active').focus({preventScroll:true});
  };
  byId('issueSync').onchange = e => window.ccfApi.savePreferences({issue_sync:e.target.checked});
  byId('refreshIssues').onclick = () => window.ccfApi.refreshIssues();
  byId('showSources').onclick = () => byId('sourceDialog').showModal();
  byId('closeSources').onclick = () => byId('sourceDialog').close();
  byId('sourceRows').onclick = event => {
    const url = event.target.closest('button')?.dataset.url;
    if (url) window.ccfApi.openExternal(url);
  };
  byId('issueList').onclick = async event => {
    const button = event.target.closest('[data-issue-action]');
    if (!button) return;
    const action = button.dataset.issueAction;
    if (action === 'reset') {
      Object.assign(discovery,{scope:'all',search:'',journal:''});
      return renderIssues(body);
    }
    const issue = state.issues.find(e => e.id === button.closest('[data-issue]').dataset.issue);
    if (!issue) return;
    if (action === 'open') return window.ccfApi.openExternal(issue.url);
    const key = action === 'follow' ? 'followed_journals' : action === 'ignore' ? 'ignored_issues' : 'starred_ids';
    const id = action === 'follow' ? issue.journal_id : issue.id;
    const enable = action === 'ignore' ? discovery.scope !== 'muted' : button.getAttribute('aria-pressed') !== 'true';
    try { await setPreferenceMember(key,id,enable); }
    catch { if (button.isConnected) byId('issueSummary').textContent = '无法保存，请检查文件权限。'; }
  };
  updateIssues();
}

function updateIssues(keepScroll = false) {
  const p = state.preferences;
  const today = dateKey(state.nowMs);
  const map = new Map(state.journals.map(j => [j.id,j]));
  const sourceMap = new Map(state.issueSources.map(s => [s.id,s]));
  const terms = discovery.search.trim().toLowerCase().split(/\s+/);
  const followed = i => p.followed_journals.includes(i.journal_id);
  const starred = i => p.starred_ids.includes(i.id);
  const muted = i => p.ignored_issues.includes(i.id);
  const matches = state.issues.filter(i => {
    if (discovery.journal && discovery.journal !== i.journal_id) return false;
    const j = map.get(i.journal_id);
    const haystack = [i.journal_id,i.name,i.title,j?.title,j?.abbr,j?.category,p.journal_profiles[i.journal_id]?.scope].join(' ').toLowerCase();
    return terms.every(term => haystack.includes(term));
  });
  const scopes = [
    ['all','全部',() => true], ['follow','我的关注',i => followed(i) || starred(i)],
    ['new','近 7 天发现',i => daysApart(i.discovered_at,today) >= 0 && daysApart(i.discovered_at,today) < 7],
    ['near','30 天内',i => i.days <= 30], ['moved','改期',i => i.previous], ['muted','已忽略',muted],
  ];
  let entries = [];
  byId('issueScopes').innerHTML = scopes.map(([key,label,predicate]) => {
    const found = matches.filter(i => (key === 'muted' || !muted(i)) && predicate(i));
    const active = discovery.scope === key;
    if (active) entries = found;
    return `<button data-issue-scope="${key}" class="pill ${active ? 'active' : ''}" aria-pressed="${active}">${label} ${found.length}</button>`;
  }).join('');
  const list = byId('issueList');
  const top = keepScroll ? list.scrollTop : 0;
  const focused = document.activeElement.closest('[data-issue]')?.dataset.issue;
  const action = document.activeElement.dataset.issueAction;
  list.innerHTML = entries.map(i => {
    const source = sourceMap.get(i.source);
    const note = i.status === 'check' ? '待复核 · 暂不提醒' : i.stale ? '沿用缓存' : source?.automatic ? '自动核查' : '人工核实';
    return `<article class="issue-row" data-issue="${esc(i.id)}">
      <time class="due-day ${i.days <= 30 ? 'near' : ''}" datetime="${i.deadline}">
        <span>${i.deadline.slice(0,4)} 年</span><strong>${i.deadline.slice(5,7)}<small>/</small>${i.deadline.slice(8)}</strong>
        <span>${i.days ? '还剩 ' + i.days + ' 天' : '今日截稿'}</span>
      </time>
      <div class="issue-main">
        <div class="button-group"><b>${esc(i.name)}</b>
          <span class="badge ${i.stale ? 'badge-a' : 'badge-none'}">${note}</span>
          ${i.previous ? `<span class="badge badge-a">原定 ${esc(i.previous)}</span>` : ''}
          ${!muted(i) && i.status === 'open' && (followed(i) || starred(i)) ? '<span class="badge badge-b">已加入日程</span>' : ''}
        </div>
        <h3>${esc(i.title)}</h3>
        <div class="button-group issue-actions">
          <button data-issue-action="open" class="text-link">${uiIcon('open',13)}征稿原文</button>
          <button data-issue-action="follow" class="text-link" aria-pressed="${followed(i)}">${uiIcon(followed(i) ? 'check' : 'add',14)}${followed(i) ? '已关注期刊' : '关注期刊'}</button>
          <button data-issue-action="star" class="text-link" aria-pressed="${starred(i)}">${uiIcon('star',14,starred(i))}${starred(i) ? '已收藏' : '收藏特刊'}</button>
          <button data-issue-action="ignore" class="text-link">${uiIcon(muted(i) ? 'refresh' : 'minus',13)}${muted(i) ? '恢复显示' : '忽略'}</button>
        </div>
      </div>
    </article>`;
  }).join('') || `<div class="card journal-empty"><strong>没有符合条件的特刊</strong>
    <span class="hint">可更改筛选条件，或查看来源状态。</span><button class="btn" data-issue-action="reset">重置筛选</button></div>`;
  if (focused && action) list.querySelector(`[data-issue="${CSS.escape(focused)}"] [data-issue-action="${action}"]`)?.focus({preventScroll:true});
  list.scrollTop = top;
  const auto = state.issueSources.filter(s => s.automatic);
  const failed = auto.filter(s => !s.ok).length;
  byId('issueSync').checked = p.issue_sync;
  byId('refreshIssues').disabled = state.checkingIssues;
  byId('refreshIssues').innerHTML = uiIcon('refresh') + (state.checkingIssues ? '正在核对…' : '检查更新');
  byId('issueSummary').textContent = state.issueError || (state.checkingIssues ? '正在核对官网列表与正文…'
    : `自动来源 ${auto.length} 个　·　${failed ? failed + ' 个未能核实，保留缓存' : '全文截稿仅公布日期，请以原文为准'}`);
  byId('sourceRows').innerHTML = state.issueSources.map(s => `<div class="local-entry">
    <div class="local-details">
      <button class="text-link" data-url="${esc(s.url)}">${esc(s.name)} ↗</button>
      <div class="hint">${esc(s.message)}　·　${s.checked_at ? '上次核实 ' + fmtShortDate(s.checked_at) : '无核实记录'}</div>
    </div>
    <span class="badge ${s.ok ? 'badge-b' : 'badge-a'}">${s.automatic ? (s.ok ? '自动核查' : '待复核') : '手工核实'}</span>
  </div>`).join('');
}
