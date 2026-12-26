'use strict';

const calendar = {month:null,selected:'',yearly:false,category:''};
const kinds = {full:'会议投稿', abstract:'摘要', other:'其他会议', issue:'特刊', custom:'个人'};

function calendarKind(item) {
  if (item.journal_id) return 'issue';
  if (item.type === 'Custom') return 'custom';
  if (item.type === 'Abstract Deadline') return 'abstract';
  return ['Paper Submission','Deadline'].includes(item.type) ? 'full' : 'other';
}

function renderCalendar(body) {
  if (!calendar.month) {
    calendar.selected = state.filtered.length ? eventDay(state.filtered[0]) : dateKey(state.nowMs);
    calendar.month = calendar.selected.slice(0,7);
  }
  body.innerHTML = `
    <div class="form-row calendar-toolbar">
      <div class="button-group">
        <button class="btn" id="calPrev" aria-label="上一期">‹</button>
        <strong id="calHeading"></strong>
        <button class="btn" id="calNext" aria-label="下一期">›</button>
        <button class="btn" id="calToday">今天</button>
      </div>
      <div class="seg" aria-label="日历视图" role="group">
        <button data-cal-view="month">月历</button>
        <button data-cal-view="year">年度时间轴</button>
      </div>
    </div>
    <div class="form-row" id="calLegend"></div>
    <section id="calGrid"></section>
    <section id="calDetails" class="day-details"></section>
    <div class="form-row calendar-footer">
      <span class="hint" id="calStatus" role="status"></span>
      <div class="button-group"><button class="btn" id="calExport">导出日历</button>
        <button class="btn btn-primary" id="calSubscribe">本机订阅</button></div>
    </div>`;
  const shift = step => {
    const [y,m] = calendar.month.split('-').map(Number);
    const next = new Date(y,m-1+step*(calendar.yearly ? 12 : 1),1);
    if (next.getFullYear() < 1970 || next.getFullYear() > 9999) return;
    calendar.month = dateKey(next).slice(0,7);
    calendar.selected = '';
    updateCalendar();
  };
  byId('calPrev').onclick = () => shift(-1);
  byId('calNext').onclick = () => shift(1);
  byId('calToday').onclick = () => {
    calendar.month = dateKey(state.nowMs).slice(0,7);
    calendar.selected = dateKey(state.nowMs);
    calendar.yearly = false;
    updateCalendar();
  };
  body.querySelectorAll('[data-cal-view]').forEach(btn => {
    btn.onclick = () => { calendar.yearly = btn.dataset.calView === 'year'; updateCalendar(); };
  });
  byId('calLegend').onclick = event => {
    const button = event.target.closest('[data-kind]');
    if (!button) return;
    calendar.category = button.dataset.kind;
    calendar.selected = '';
    updateCalendar();
  };
  byId('calGrid').onclick = event => {
    const button = event.target.closest('button');
    if (!button) return;
    if (button.dataset.month) {
      calendar.month = button.dataset.month;
      calendar.selected = '';
    } else {
      calendar.selected = button.dataset.day;
      calendar.month = calendar.selected.slice(0,7);
    }
    calendar.yearly = false;
    updateCalendar();
    byId('calGrid').querySelector('.chosen')?.focus({preventScroll:true});
  };
  byId('calDetails').onclick = async event => {
    const action = event.target.closest('button')?.dataset.action;
    if (!action) return;
    const id = event.target.closest('[data-cal-item]').dataset.calItem;
    const item = state.filtered.find(it => it.id === id);
    if (!item) return;
    if (action === 'star') return window.ccfApi.toggleStar(id);
    if (action === 'ics') {
      const status = byId('calStatus');
      if (!await window.ccfApi.exportICS(item)) status.textContent = '请检查默认日历应用。';
    }
    if (action === 'detail') {
      if (item.day) window.ccfApi.openExternal(item.website);
      else switchPane({pane:'deadlines',id});
    }
  };
  byId('calSubscribe').onclick = () => {
    switchPane('transfer');
    byId('calendarService').scrollIntoView({block:'nearest'});
    byId('calendarService').querySelector('button').focus();
  };
  updateCalendar();
}

function updateCalendar() {
  const {month,yearly,category} = calendar;
  const [year,m] = month.split('-').map(Number);
  const today = dateKey(state.nowMs);
  const prefix = yearly ? month.slice(0,4) : month;
  const items = state.filtered.filter(it => eventDay(it).startsWith(prefix) && (!category || category === calendarKind(it)));
  byId('calHeading').textContent = year + ' 年' + (yearly ? '' : ' ' + m + ' 月');
  document.querySelectorAll('[data-cal-view]').forEach(btn => {
    const active = btn.dataset.calView === (yearly ? 'year' : 'month');
    btn.classList.toggle('active',active);
    btn.setAttribute('aria-pressed',active);
  });
  byId('calLegend').innerHTML = Object.entries({'':'全部',...kinds}).map(([key,label]) =>
    `<button class="kind ${category === key ? 'active' : ''}" data-kind="${key}" aria-pressed="${category === key}">
      ${key ? '<i class="marker '+key+'"></i>' : ''}${label}</button>`).join('');
  const grid = byId('calGrid');
  const details = byId('calDetails');
  grid.className = yearly ? 'annual' : 'monthly';
  details.hidden = yearly;
  if (yearly) {
    const months = Array.from({length:12},(_,i) => {
      const key = prefix + '-' + String(i+1).padStart(2,'0');
      return {key,entries:items.filter(it => eventDay(it).startsWith(key))};
    });
    const max = Math.max(1,...months.map(row => row.entries.length));
    grid.innerHTML = months.map(({key,entries},i) => {
      const bars = Object.keys(kinds).map(kind => {
        const count = entries.filter(it => calendarKind(it) === kind).length;
        return count ? `<i class="marker ${kind}" style="width:${count/max*100}%" title="${kinds[kind]} ${count} 项"></i>` : '';
      }).join('');
      return `<button data-month="${key}" class="month-strip ${key === today.slice(0,7) ? 'current' : ''}">
        <strong>${i+1} 月</strong><span class="strip-track">${bars}</span>
        <b>${entries.length || '—'}</b><span class="month-first">${entries.length ? esc(displayName(entries[0])) : ''}</span>
      </button>`;
    }).join('');
  } else {
    const first = new Date(year,m-1,1);
    const offset = (first.getDay()+6)%7;
    const length = new Date(year,m,0).getDate();
    if (!calendar.selected.startsWith(month)) calendar.selected = items.length ? eventDay(items[0]) : today.startsWith(month) ? today : month + '-01';
    const days = new Map();
    for (const item of items) {
      const key = eventDay(item);
      if (!days.has(key)) days.set(key,[]);
      days.get(key).push(item);
    }
    grid.innerHTML = [...'一二三四五六日'].map(d => `<span class="weekday">${d}</span>`).join('') +
      Array.from({length:Math.ceil((length+offset)/7)*7},(_,index) => {
        const n = index-offset+1;
        if (n<1 || n>length) return '<span class="off-month"></span>';
        const key = month + '-' + String(n).padStart(2,'0');
        const entries = days.get(key) || [];
        const tags = [...new Set(entries.map(calendarKind))].map(kind => `<i class="marker ${kind}"></i>`).join('');
        return `<button data-day="${key}" aria-pressed="${key === calendar.selected}" aria-label="${key}，${entries.length} 项截止"
          class="month-day ${key === today ? 'current' : ''} ${key === calendar.selected ? 'chosen' : ''} ${key < today ? 'past' : ''}">
            <span>${n}</span><span class="day-markers">${tags}</span>${entries.length ? `<b>${entries.length}</b>` : ''}</button>`;
      }).join('');
    const selected = days.get(calendar.selected) || [];
    details.innerHTML = `<div class="form-row">
      <strong>${calendar.selected}　·　${selected.length} 项截止</strong>
      <span class="hint">本地时间</span></div>
      ${selected.map(it => `<div class="local-entry" data-cal-item="${esc(it.id)}">
        <i class="marker ${calendarKind(it)}"></i>
        <time>${it.day ? '仅日期' : fmtLocal(it.deadline_ts).slice(11)}</time>
        <div class="local-details"><strong>${esc(displayName(it))}</strong>
          <div class="hint">${esc(itemTypeLabel(it,state.deadlineTypeLabels))}${it.note ? ' · '+esc(it.note) : ''}</div></div>
        <button class="btn btn-ghost" data-action="star" title="切换收藏">${uiIcon('star',15,state.preferences.starred_ids.includes(it.id))}</button>
        <button class="text-link" data-action="detail">${it.day ? '原文 ↗' : '编辑'}</button>
        <button class="btn" data-action="ics">日历</button></div>`).join('') || '<p class="hint">当天没有符合筛选的未来截止。</p>'}`;
  }
  const label = yearly ? '本年' : '本月';
  const status = byId('calStatus');
  status.textContent = label + '共 ' + items.length + ' 项待截止' + (yearly ? '。选择月份查看每日安排。' : '');
  const button = byId('calExport');
  button.textContent = '导出' + label;
  button.disabled = !items.length;
  button.onclick = async () => {
    const result = await window.ccfApi.exportCalendar(items.map(it => it.id),prefix);
    if (result.ok) status.textContent = '已导出 ' + result.count + ' 项截止。';
    else if (!result.canceled) status.textContent = result.error || '导出失败';
  };
}
