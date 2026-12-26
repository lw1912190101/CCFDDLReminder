'use strict';

function fmtDate(item) { return item.day || fmtLocal(item.deadline_ts).slice(5); }

function bigCountdown(ts, nowMs) {
  const sec = Math.max(0, Math.floor(ts - nowMs / 1000));
  if (sec < 60) return ['&lt;1', '分钟后截止'];
  if (sec >= 86400) return [String(Math.floor(sec / 86400)), '天后截止'];
  if (sec >= 3600) return [String(Math.floor(sec / 3600)), '小时后截止'];
  return [String(Math.max(1, Math.floor(sec / 60))), '分钟后截止'];
}

function urgColor(u) {
  return u === 'critical' || u === 'expired' ? 'var(--red)' : (u === 'soon' ? 'var(--orange)' : 'var(--accent)');
}

function compactTitle(item) {
  return item.day ? item.full_name : displayName(item);
}

function render(state) {
  const root = document.getElementById('widget');
  if (!state) return;
  const items = state.widgetItems || [];
  const size = (state.preferences && state.preferences.desktop_widget_size) || 'medium';
  const nowMs = state.nowMs || Date.now();
  const labels = state.deadlineTypeLabels || {};

  applyScenery(state);
  const prefs = state.preferences;
  const issuesOnly = prefs.widget_layout === 'issues';
  root.style.opacity = String((prefs.widget_opacity || 100)/100);
  root.style.setProperty('--scale',String((prefs.widget_scale || 100)/100));
  root.dataset.size = size;
  root.classList.toggle('compact', prefs.widget_layout === 'compact');
  root.classList.toggle('large-type',prefs.widget_scale > 110);
  root.classList.toggle('illustrated', items.length > 0 && state.preferences.art_mode !== 'minimal');
  if (!items.length) {
    root.innerHTML = `
      <div class="w-header"><span>${issuesOnly ? '特刊截稿' : 'CCF DDL'}</span></div>
      <div id="emptyWidget" class="clickable" style="flex:1; display:flex; flex-direction:column; justify-content:center; gap:4px;">
        <div style="font-weight:700;">${issuesOnly ? '尚未关注开放特刊' : '暂无匹配截止'}</div>
        <div class="w-sub">${issuesOnly ? '点击查看特刊发现' : '点击查看截止与筛选条件'}</div>
      </div>
    `;
    document.getElementById('emptyWidget').onclick = () => issuesOnly ? window.ccfApi.openSettings('issues') : window.ccfApi.togglePopoverFromBar();
    return;
  }

  const first = items[0];
  const u1 = eventUrgency(first,nowMs);
  const days = first.day ? daysApart(dateKey(nowMs),first.day) : null;
  const [val,unit] = first.day ? (days ? [String(days),'天后截稿'] : ['今日','截稿']) : bigCountdown(first.deadline_ts, nowMs);
  const ratio = Math.min(100, Math.max(0, Math.round((1 - Math.max(0, first.day ? days*86400 : first.deadline_ts - nowMs / 1000) / (30 * 86400)) * 100)));
  const ccf1 = first.ccf && first.ccf.ccf;
  const ccfCls = ccf1 === 'A' ? 'badge-a' : ccf1 === 'B' ? 'badge-b' : ccf1 === 'C' ? 'badge-c' : 'badge-none';
  const sub1 = `${first.journal_name || itemTypeLabel(first, labels)}${first.note ? ' · ' + first.note : ''}`;

  if (prefs.widget_layout === 'compact') {
    const max = size === 'large' ? 7 : size === 'medium' ? 3 : 3;
    root.innerHTML = `<div class="w-header"><span>CCF DDL</span><span class="w-sub">${items.length} 项待截止</span></div>
      <div class="compact-list w-agenda">
      ${items.slice(0,max).map(item => `<div class="w-row" data-url="${esc(item.website || item.link)}">
        <div class="w-rail" style="background:${urgColor(eventUrgency(item,nowMs))}"></div>
        <div class="compact-info"><strong class="w-main-conf">${esc(compactTitle(item))}</strong>
          <div class="w-sub">${esc(fmtDate(item))} · ${esc(item.journal_name || itemTypeLabel(item,labels))}</div>
        </div><b class="mono">${esc(eventRemaining(item,nowMs,true))}</b></div>`).join('')}</div>`;
  } else if (size === 'small') {
    root.innerHTML = `
      <div class="w-header">
        <span>${issuesOnly ? '特刊截稿' : 'CCF DDL'}</span>
        <span class="badge ${ccfCls}">${ccf1 ? 'CCF ' + esc(ccf1) : first.journal_id ? '特刊' : first.type === 'Custom' ? '个人' : '未评级'}</span>
      </div>
      <div class="clickable" data-url="${esc(first.website || first.link || '')}">
        <div class="w-main-conf">${esc(compactTitle(first))}</div>
        <div class="w-sub">${esc(sub1)}</div>
      </div>
      <div style="margin-top:auto;" class="clickable" data-url="${esc(first.website || first.link || '')}">
        <div style="color:${urgColor(u1)};"><span class="w-big-num mono">${val}</span><span class="w-big-unit">${unit}</span></div>
        <div class="progress-track" style="margin:6px 0 4px;"><div class="progress-fill" style="width:${ratio}%;background:${urgColor(u1)};"></div></div>
        <div class="w-date mono">${fmtDate(first)}</div>
      </div>
    `;
  } else if (size === 'medium') {
    const nexts = items.slice(1, 3);
    root.innerHTML = `
      <div class="w-header">
        <span>${issuesOnly ? '特刊截稿' : 'CCF DDL'}</span>
        <span class="w-sub mono">${items.length} 项截止</span>
      </div>
      <div class="w-split">
        <div class="w-col clickable" data-url="${esc(first.website || first.link || '')}">
          <div>
            <div style="display:flex;align-items:center;gap:5px;">
              <div class="w-main-conf" style="flex:1;">${esc(compactTitle(first))}</div>
              <span class="badge ${ccfCls}">${ccf1 ? 'CCF ' + esc(ccf1) : first.journal_id ? '特刊' : first.type === 'Custom' ? '个人' : '未评级'}</span>
            </div>
            <div class="w-sub">${esc(sub1)}</div>
          </div>
          <div>
            <div style="color:${urgColor(u1)};"><span class="w-big-num mono">${val}</span><span class="w-big-unit">${unit}</span></div>
            <div class="w-date mono" style="margin-top:4px;">${fmtDate(first)}</div>
          </div>
        </div>
        <div class="w-col ${nexts.length ? 'w-agenda' : ''}">
          ${nexts.length ? nexts.map((n) => {
            const un = eventUrgency(n,nowMs);
            return `
              <div class="clickable" data-url="${esc(n.website || n.link || '')}">
                <div style="font-size:12px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(compactTitle(n))}</div>
                <div class="mono" style="font-size:11.5px;font-weight:700;color:${urgColor(un)};">${eventRemaining(n,nowMs)}</div>
                <div class="w-sub">${esc(n.journal_name || itemTypeLabel(n, labels))}</div>
              </div>
            `;
          }).join('') : `<div class="w-sub" style="margin:auto 0;">暂无其他截止</div>`}
        </div>
      </div>
    `;
  } else {
    const nexts = items.slice(1, 5);
    root.innerHTML = `
      <div class="w-header">
        <span>${issuesOnly ? '特刊截稿' : 'CCF DDL'}</span>
        <span class="w-sub mono">${items.length} 项截止</span>
      </div>
      <div class="clickable" data-url="${esc(first.website || first.link || '')}">
        <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;">
          <div class="w-main-conf" style="font-size:18px;">${esc(compactTitle(first))}</div>
          <span class="badge ${ccfCls}">${ccf1 ? 'CCF ' + esc(ccf1) : first.journal_id ? '特刊' : first.type === 'Custom' ? '个人' : '未评级'}</span>
        </div>
        <div style="display:flex;align-items:baseline;justify-content:space-between;margin-top:4px;">
          <div style="color:${urgColor(u1)};"><span class="w-big-num mono">${val}</span><span class="w-big-unit">${unit}</span></div>
          <span class="w-sub">${esc(first.journal_name || itemTypeLabel(first, labels))}</span>
        </div>
        <div class="progress-track" style="margin:5px 0 4px;"><div class="progress-fill" style="width:${ratio}%;background:${urgColor(u1)};"></div></div>
        <div class="w-date mono">${fmtDate(first)}${first.note ? ' · ' + esc(first.note) : ''}</div>
      </div>
      <div class="${nexts.length ? 'w-agenda' : ''}" style="flex:1;overflow:hidden;">
        ${nexts.map((n) => {
          const un = eventUrgency(n,nowMs);
          return `
            <div class="w-row" data-url="${esc(n.website || n.link || '')}">
              <div class="w-rail" style="background:${urgColor(un)};"></div>
              <div style="flex:1;min-width:0;">
                <div style="font-size:12.5px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(compactTitle(n))}</div>
                <div class="w-sub">${esc(n.journal_name || itemTypeLabel(n, labels))}${n.note ? ' · ' + esc(n.note) : ''}</div>
              </div>
              <div style="text-align:right;flex-shrink:0;">
                <div class="mono" style="font-size:11.5px;font-weight:700;color:${urgColor(un)};">${eventRemaining(n,nowMs)}</div>
                <div class="w-date mono" style="font-size:10px;">${fmtDate(n)}</div>
              </div>
            </div>
          `;
        }).join('')}
      </div>

    `;
  }

  root.insertAdjacentHTML('afterbegin', landscapeMarkup(first.conference));
  root.querySelectorAll('[data-url]').forEach((el) => {
    el.title = el.textContent.trim().replace(/\s+/g,' ');
    el.onclick = () => {
      if (el.dataset.url) window.ccfApi.openExternal(el.dataset.url);
      else window.ccfApi.togglePopoverFromBar();
    };
  });
}

window.ccfApi.onStateUpdated(render);
window.ccfApi.getState().then(render);
