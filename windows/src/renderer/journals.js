'use strict';

// These are view filters. Following a journal must never change conference filters.
const initialJournalView = () => ({search:'', scope:'', level:'', category:'', language:'', followed:false, scroll:0});
let journalView = initialJournalView();
const personalLevels = ['未标注', 'SCI', 'SCIE', 'EI', 'CSSCI', '其他'];

function domainOptions(allLabel) {
  return `<option value="">${allLabel}</option>` + state.domains.map(d =>
    `<option value="${esc(d.abbr)}">${esc(d.abbr)} · ${esc(d.shortName)}</option>`).join('');
}

function journalURL(value) {
  if (!/^https?:\/\/[^/\s]/i.test(value) || /[\s\\]/.test(value)) return '';
  try {
    const url = new URL(value);
    if (['https:', 'http:'].includes(url.protocol) && url.hostname && !url.username && !url.password) return url.href;
  } catch { /* No link for incomplete or malformed addresses. */ }
  return '';
}

function journalScope(journal) {
  if (journal.id.startsWith('journal:')) return 'personal';
  return journal.id.startsWith('CN-') ? 'domestic' : 'international';
}

function journalLevelOptions(scope) {
  const groups = [
    ['international','CCF 国际期刊',['A','B','C']],
    ['domestic','国内科技期刊',['T1','T2','T3']],
    ['personal','个人标签',personalLevels],
  ];
  return '<option value="">全部级别</option>' + groups.filter(([key]) => !scope || scope === key)
    .map(([key,label,levels]) => `<optgroup label="${label}">${levels.map(level =>
      `<option value="${level}">${key === 'international' ? 'CCF ' : ''}${level}</option>`).join('')}</optgroup>`).join('');
}

function renderJournals(body) {
  const {journalCatalog, domesticCatalog} = state;
  body.innerHTML = `
    <section class="catalog-controls journal-controls">
      <div class="form-row">
        <div id="journalScopes" class="seg" role="group" aria-label="期刊目录"></div>
        <label class="check-row"><input id="followedOnly" type="checkbox" ${journalView.followed ? 'checked' : ''}>仅关注</label>
      </div>
      <div class="form-row">
        <label class="search-field">${searchIcon}<input id="journalSearch" class="form-input" type="search"
          aria-label="搜索期刊" placeholder="刊名、简称、刊号、出版方或学科" value="${esc(journalView.search)}"></label>
        <select id="journalLevel" aria-label="期刊级别"></select>
        <select id="journalLanguage" aria-label="期刊语种" hidden>
          <option value="">全部语种</option><option>中文</option><option>英文</option>
        </select>
        <select id="journalCategory" aria-label="期刊学科">${domainOptions('全部学科')}</select>
      </div>
    </section>
    <div class="form-row journal-summary">
      <span id="journalCount" class="hint" aria-live="polite"></span>
      <div class="button-group">
        ${journalCatalog?.source ? `<button class="text-link" id="journalSource">国际目录 · ${esc(journalCatalog.edition)} ↗</button>` : ''}
        ${domesticCatalog?.source ? `<button class="text-link" id="domesticSource">国内目录 · ${esc(domesticCatalog.edition)} ↗</button>` : ''}
      </div>
    </div>
    <div id="journalList" class="cat-list"></div>
    <span class="hint" id="journalHint" role="status">关注后，已核实的开放特刊会加入日程。其他特刊可手动添加截止。</span>
    <dialog id="journalDialog" aria-labelledby="journalDialogTitle"></dialog>`;
  if (byId('journalSource')) byId('journalSource').onclick = () => window.ccfApi.openExternal(journalCatalog.source);
  if (byId('domesticSource')) byId('domesticSource').onclick = () => window.ccfApi.openExternal(domesticCatalog.source);
  byId('newJournal').onclick = () => openJournalEditor();
  const category = byId('journalCategory');
  category.onchange = () => { journalView.category = category.value; updateJournalList(); };
  byId('followedOnly').onchange = e => { journalView.followed = e.target.checked; updateJournalList(); };
  bindSearch(byId('journalSearch'), search => { journalView.search = search; updateJournalList(); });
  const language = byId('journalLanguage');
  language.onchange = () => { journalView.language = language.value; updateJournalList(); };
  const levels = byId('journalLevel');
  levels.onchange = () => { journalView.level = levels.value; updateJournalList(); };
  const syncSelectors = () => {
    category.hidden = journalView.scope === 'domestic';
    language.hidden = !category.hidden;
    language.value = journalView.language;
    category.value = journalView.category;
    levels.innerHTML = journalLevelOptions(journalView.scope);
    levels.value = journalView.level;
  };
  syncSelectors();
  byId('journalScopes').onclick = e => {
    const button = e.target.closest('[data-journal-scope]');
    if (!button) return;
    journalView.scope = button.dataset.journalScope;
    journalView.level = journalView.category = journalView.language = '';
    syncSelectors();
    updateJournalList();
    byId('journalScopes').querySelector('.active').focus({preventScroll:true});
  };
  const list = byId('journalList');
  list.onscroll = () => { if (list.isConnected) journalView.scroll = list.scrollTop; };
  list.onclick = onJournalClick;
  updateJournalList();
  list.scrollTop = journalView.scroll;
}

function updateJournalList(keepScroll = false) {
  const {search, scope, level, category, language, followed} = journalView;
  const following = new Set(state.preferences.followed_journals);
  const domains = new Map(state.domains.map(d => [d.abbr,d]));
  const terms = search.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const matches = state.journals.filter(j => {
    if (followed && !following.has(j.id)) return false;
    if (!terms.length) return true;
    const domain = domains.get(j.category);
    const source = state.issueSources.find(s => s.journal_id === j.id);
    const haystack = [j.id,source?.name,...Object.values(state.preferences.journal_profiles[j.id] || {}), j.abbr, j.title, j.publisher, j.cn, j.language, j.category, domain?.name, domain?.shortName,
      j.id.startsWith('journal:') ? j.level : 'CCF ' + j.level].join(' ').toLowerCase();
    return terms.every(word => haystack.includes(word));
  });
  const entries = matches.filter(j => (!scope || journalScope(j) === scope)
    && (!level || j.level === level) && (!category || j.category === category) && (!language || j.language === language));
  const scopes = {'':'全部', international:'国际', domestic:'国内', personal:'个人'};
  byId('journalScopes').innerHTML = Object.entries(scopes).map(([key, label]) =>
    `<button class="${key === scope ? 'active' : ''}" data-journal-scope="${key}" aria-pressed="${key === scope}">
      ${label} <span>${key ? matches.filter(j => journalScope(j) === key).length : matches.length}</span></button>`).join('');
  byId('journalCount').textContent = '找到 ' + entries.length + ' 条记录';
  const linked = new Map();
  for (const entry of state.preferences.custom_deadlines) {
    if (!entry.journal_id) continue;
    if (!linked.has(entry.journal_id)) linked.set(entry.journal_id, []);
    linked.get(entry.journal_id).push(entry);
  }
  const list = byId('journalList');
  const top = keepScroll ? list.scrollTop : 0;
  const focused = keepScroll && list.contains(document.activeElement) && document.activeElement;
  const focusID = focused && focused.closest('[data-journal]')?.dataset.journal;
  const action = focused?.dataset?.action;
  list.innerHTML = entries.map(j => journalMarkup(j, domains.get(j.category), following.has(j.id), linked.get(j.id)))
    .join('') || `
    <div class="card journal-empty">
      <div class="card-title">${scope === 'personal' && !state.preferences.custom_journals.length ? '还没有个人期刊' :
        followed && !following.size ? '还没有关注期刊' : '没有找到匹配的期刊'}</div>
      <div class="hint">可按简称、全称、出版方或学科检索，也可手动添加其他期刊。</div>
      <div class="button-group">
        <button class="btn" data-action="reset">重置筛选</button>
        <button class="btn btn-primary" data-action="add">添加个人期刊</button>
      </div>
    </div>`;
  if (focusID && action) list.querySelector(`[data-journal="${CSS.escape(focusID)}"] [data-action="${action}"]`)?.focus({preventScroll:true});
  list.scrollTop = top;
}

function journalMarkup(journal, domain, following, deadlines = []) {
  const {id, title, abbr, level, publisher, source, url} = journal;
  const scope = journalScope(journal);
  const personal = scope === 'personal';
  const domestic = scope === 'domestic';
  const name = esc(abbr || title);
  const link = journalURL(url);
  const info = state.journalLinks[id] || {};
  const profile = state.preferences.journal_profiles[id];
  const home = journalURL(profile?.website || info.website);
  const submission = journalURL(profile?.submission || info.submission);
  const active = state.issues.filter(i => i.journal_id === id).length;
  const levelLabel = personal ? '个人 · ' + esc(level || '未标注') : (domestic ? '国内 ' : 'CCF ') + esc(level);
  const metadata = [domain?.shortName, journal.cn, journal.language, publisher].filter(Boolean).map(s => `<span>${esc(s)}</span>`).join('');
  return `
    <article class="journal-row" data-journal="${esc(id)}">
      <button class="bookmark" data-action="follow" aria-pressed="${following}" title="${following ? '取消关注' : '关注'} ${name}">
        <svg viewBox="0 0 20 22" stroke="currentColor" fill="${following ? 'currentColor' : 'none'}" stroke-width="1.7" stroke-linejoin="round" aria-hidden="true">
          <path d="M3 20V4a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16l-7-4.5z"/>
        </svg>
      </button>
      <div class="journal-info">
        <div class="journal-heading">
          <strong class="${abbr ? 'journal-abbr' : ''}">${name}</strong>
          ${journalURL(source) ? `<button data-action="source" class="journal-rank ${domestic ? 'domestic' : ''}" title="查看 ${name} 的 CCF 目录原文">${levelLabel} ↗</button>`
            : `<span class="journal-rank personal">${levelLabel}</span>`}
        </div>
        ${abbr ? `<div class="journal-title">${esc(title)}</div>` : ''}
        <div class="journal-meta">
          ${metadata}
          ${link ? `<button class="text-link" data-action="open" title="${esc(link)}">${new URL(link).hostname === 'dblp.org' ? 'DBLP' : '期刊网站'} ↗</button>` : ''}
          ${home && home !== link ? `<button class="text-link" data-action="home" title="${esc(home)}">官网 ↗</button>` : ''}
          ${submission ? `<button class="text-link" data-action="submit" title="${esc(submission)}">投稿 ↗</button>` : ''}
          <button class="text-link" data-action="profile">${profile ? '个人资料' : '期刊资料'}</button>
          ${active ? `<button class="text-link" data-action="discover">特刊 ${active}</button>` : ''}
          ${personal ? '<button class="text-link" data-action="edit">编辑</button><button class="text-link danger" data-action="remove">移除</button>' : ''}
        </div>
        ${deadlines.map(d => `<button class="linked-deadline" data-action="deadline" data-id="${esc(d.id)}" title="编辑特刊截止">
          <span class="mono">${fmtLocal(d.deadline_ts)}</span> ${esc(d.title)}</button>`).join('')}
      </div>
      <button class="btn special-add" data-action="special" title="添加 ${name} 的特刊截止">＋ 特刊截止</button>
    </article>`;
}

async function onJournalClick(event) {
  const button = event.target.closest('[data-action]');
  if (!button || button.hasAttribute('aria-busy')) return;
  const {action, id} = button.dataset;
  if (action === 'reset') {
    journalView = initialJournalView();
    return renderJournals(byId('pageBody'));
  }
  if (action === 'add') return openJournalEditor();
  const jid = button.closest('[data-journal]').dataset.journal;
  const journal = state.journals.find(j => j.id === jid);
  if (!journal) return;
  if (action === 'source' || action === 'open') return window.ccfApi.openExternal(journalURL(action === 'source' ? journal.source : journal.url));
  if (action === 'edit') return openJournalEditor(journal);
  if (action === 'profile') return openJournalProfile(journal);
  if (action === 'discover') return switchPane({pane:'issues',journalId:jid});
  if (action === 'home' || action === 'submit') {
    const key = action === 'home' ? 'website' : 'submission';
    const url = journalURL(state.preferences.journal_profiles[jid]?.[key] || state.journalLinks[jid]?.[key]);
    if (url) window.ccfApi.openExternal(url);
    return;
  }
  if (action === 'special' || action === 'deadline') {
    journalView.scroll = byId('journalList').scrollTop;
    return switchPane({pane:'deadlines', journalId:jid, id});
  }
  const changes = {};
  if (action === 'remove') {
    if (!window.confirm(`移除个人期刊「${journal.title}」？已有特刊截止将保留。`)) return;
    changes.journal_profiles = {...state.preferences.journal_profiles};
    delete changes.journal_profiles[jid];
    changes.custom_journals = state.preferences.custom_journals.filter(j => j.id !== jid);
    changes.followed_journals = state.preferences.followed_journals.filter(id => id !== jid);
  } else if (action !== 'follow') return;
  button.setAttribute('aria-busy', 'true');
  try {
    if (action === 'follow') {
      await setPreferenceMember('followed_journals',jid,button.getAttribute('aria-pressed') !== 'true');
    } else await window.ccfApi.savePreferences(changes);
  } catch {
    button.removeAttribute('aria-busy');
    if (button.isConnected) byId('journalHint').textContent = '保存失败，请检查文件访问权限。';
  }
}

function openJournalEditor(journal) {
  const dialog = byId('journalDialog');
  dialog.innerHTML = `
    <form id="journalForm" class="edit-fields">
      <h2 id="journalDialogTitle">${journal ? '编辑' : '添加'}个人期刊</h2>
      <label>期刊全称<input autofocus required maxlength="240" class="form-input" id="journalTitle" value="${esc(journal?.title)}"></label>
      <div class="grid-2">
        <label>简称<input class="form-input" id="journalAbbr" maxlength="60" value="${esc(journal?.abbr)}"></label>
        <label>出版方<input class="form-input" id="journalPublisher" maxlength="160" value="${esc(journal?.publisher)}"></label>
        <label>学科<select id="journalDomain" class="form-input">${domainOptions('未分类')}</select></label>
        <label>个人标签<select id="journalLabel" class="form-input">${personalLevels.map(level => `<option>${level}</option>`).join('')}</select></label>
      </div>
      <label>期刊网址<input class="form-input" id="journalURL" type="url" maxlength="2048" placeholder="https://" value="${esc(journal?.url)}"></label>
      <p class="hint">仅全称必填。SCI、SCIE、EI 等标签由你自行标注，请另行核实收录情况。</p>
      <div class="form-row">
        <span id="journalError" role="alert" class="notice error"></span>
        <div class="button-group">
          <button class="btn" id="cancelJournal" type="button">取消</button>
          <button class="btn btn-primary" id="saveJournal" type="submit">保存期刊</button>
        </div>
      </div>
    </form>`;
  byId('journalDomain').value = journal?.category || '';
  byId('journalLabel').value = journal?.level || '未标注';
  byId('cancelJournal').onclick = () => dialog.close();
  byId('journalForm').onsubmit = async event => {
    event.preventDefault();
    const error = byId('journalError');
    const field = id => byId(id).value.trim();
    const url = field('journalURL');
    const title = field('journalTitle');
    if (!title) { error.textContent = '请填写期刊全称。'; return; }
    if (url && !journalURL(url)) { error.textContent = '请使用完整的 http 或 https 网址。'; return; }
    const entry = {
      id:journal?.id || 'journal:' + crypto.randomUUID(), title, abbr:field('journalAbbr'),
      publisher:field('journalPublisher'), level:field('journalLabel'), category:field('journalDomain'), url, source:'',
    };
    const saved = state.preferences.custom_journals;
    if (journal && recordChanged(journal, saved.find(j => j.id === journal.id))) {
      error.textContent = editConflict;
      return;
    }
    const records = journal ? saved.map(j => j.id === entry.id ? entry : j) : [entry,...saved];
    const submit = byId('saveJournal');
    submit.disabled = true;
    try {
      const snapshot = await window.ccfApi.savePreferences({custom_journals:records});
      if (!dialog.isConnected) return;
      if (snapshot?.preferences) applyState(snapshot);
      dialog.close();
      if (!journal || !byId('journalList').querySelector(`[data-journal="${CSS.escape(entry.id)}"]`)) {
        journalView = {...initialJournalView(), scope:'personal'};
        renderJournals(byId('pageBody'));
      }
      const row = byId('journalList').querySelector(`[data-journal="${CSS.escape(entry.id)}"]`);
      row?.scrollIntoView({block:'nearest'});
      row?.querySelector('.bookmark').focus({preventScroll:true});
    } catch {
      submit.disabled = false;
      error.textContent = '保存失败，请检查输入和文件权限。';
    }
  };
  dialog.showModal();
}

function openJournalProfile(journal) {
  const dialog = byId('journalDialog');
  const saved = state.preferences.journal_profiles[journal.id] || {};
  const meta = state.journalLinks[journal.id] || {};
  const fields = [
    ['website','期刊官网'],['submission','投稿入口'],['scope','收稿方向'],['indexing','收录索引'],
    ['cas','中科院分区'],['jcr','JCR 分区'],['impact','影响因子'],['year','指标年份'],
    ['oa','开放获取'],['fee','版面费 / APC'],['review','审稿周期'],['source','资料来源网址'],
  ];
  const fieldsURL = ['website','submission','source'];
  const link = (label,url) => journalURL(url) ? `<button class="text-link" data-url="${esc(url)}" type="button">${esc(label)} ↗</button>` : '';
  const links = [link('官网',meta.website),link('投稿入口',meta.submission),link('征稿',meta.cfp),
    link('目录',journal.source),link('资料来源',meta.source !== meta.website ? meta.source : ''),link('个人官网链接',saved.website),
    link('个人投稿链接',saved.submission),link('个人来源',saved.source)].filter(Boolean);
  dialog.innerHTML = `
    <form id="profileForm" class="edit-fields profile-form">
      <div class="profile-title">
        <h2 id="journalDialogTitle">${esc(journal.abbr || journal.title)} · 期刊资料</h2>
        ${journal.abbr ? `<p>${esc(journal.title)}</p>` : ''}
      </div>
      ${links.length ? `<div class="profile-links">${links.join('')}</div>` : ''}
      ${meta.metrics?.length ? `<div class="metric-grid">
        ${meta.metrics.map(m => `<div><span>${esc(m.name)}</span><b>${esc(String(m.value))}</b>
          ${link((m.year ? m.year + ' ' : '') + '来源',m.source)}</div>`).join('')}
      </div>` : ''}
      ${meta.as_of ? `<div class="hint">资料核对日期　${esc(meta.as_of)}</div>` : ''}
      <div class="profile-block"><strong>个人补充</strong>
        <p class="hint">以下内容由你填写，不改变官方记录。保留指标年份和来源，方便后续核对。</p></div>
      <div class="grid-2">${fields.map(([key,label]) =>
        `<label>${label}<input type="${fieldsURL.includes(key) ? 'url' : 'text'}" class="form-input"
          maxlength="${fieldsURL.includes(key) ? 2048 : 300}" data-profile="${key}" value="${esc(saved[key])}"
          placeholder="${fieldsURL.includes(key) ? 'https://' : '未填写'}"></label>`).join('')}</div>
      <div class="form-row profile-submit">
        <span class="notice error profile-status" role="alert" id="profileError"></span>
        <div class="button-group"><button id="cancelProfile" type="button" class="btn">取消</button>
          <button class="btn btn-primary" id="saveProfile" type="submit">保存资料</button></div>
      </div>
    </form>`;
  byId('profileForm').onclick = e => {
    const url = e.target.closest('[data-url]')?.dataset.url;
    if (url) window.ccfApi.openExternal(url);
  };
  byId('cancelProfile').onclick = () => dialog.close();
  byId('profileForm').onsubmit = async event => {
    event.preventDefault();
    const error = byId('profileError');
    const profile = {};
    for (const input of dialog.querySelectorAll('[data-profile]')) {
      const key = input.dataset.profile;
      const value = input.value.trim();
      if (!value) continue;
      if (fieldsURL.includes(key) && !journalURL(value)) {
        input.focus();
        error.textContent = '请使用完整的 http 或 https 网址。';
        return;
      }
      profile[key] = value;
    }
    const profiles = {...state.preferences.journal_profiles};
    if (recordChanged(saved,profiles[journal.id] || {}) || recordChanged(journal,state.journals.find(j => j.id === journal.id))) {
      error.textContent = editConflict;
      return;
    }
    if (Object.keys(profile).length) profiles[journal.id] = profile;
    else delete profiles[journal.id];
    try {
      await window.ccfApi.savePreferences({journal_profiles:profiles});
      if (dialog.isConnected) dialog.close();
    } catch { error.textContent = '保存失败，请检查输入或本机权限。'; }
  };
  dialog.showModal();
}
