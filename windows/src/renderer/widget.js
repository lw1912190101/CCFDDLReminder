'use strict';

function esc(s) {
  return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

function fmtDate(ts) {
  if (!Number.isFinite(ts)) return '';
  const d = new Date(ts * 1000);
  const pad = (n) => String(n).padStart(2, '0');
  return `${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

function fmtRem(ts, nowMs) {
  const delta = ts - nowMs / 1000;
  if (delta <= 0) return '已截止';
  if (delta < 60) return '不足 1 分钟';
  const sec = Math.floor(delta);
  const d = Math.floor(sec / 86400);
  const h = Math.floor((sec % 86400) / 3600);
  if (d > 0) return h > 0 ? `${d} 天 ${h} 时` : `${d} 天`;
  if (h > 0) return `${h} 小时`;
  return `${Math.max(1, Math.floor(sec / 60))} 分钟`;
}

function bigCountdown(ts, nowMs) {
  const sec = Math.max(0, Math.floor(ts - nowMs / 1000));
  if (sec < 60) return ['&lt;1', '分钟后截止'];
  if (sec >= 86400) return [String(Math.floor(sec / 86400)), '天后截止'];
  if (sec >= 3600) return [String(Math.floor(sec / 3600)), '小时后截止'];
  return [String(Math.max(1, Math.floor(sec / 60))), '分钟后截止'];
}

function urg(ts, nowMs) {
  const d = ts - nowMs / 1000;
  if (d <= 0) return 'expired';
  if (d < 3 * 86400) return 'critical';
  if (d < 7 * 86400) return 'soon';
  return 'upcoming';
}

function urgColor(u) {
  return u === 'critical' || u === 'expired' ? 'var(--red)' : (u === 'soon' ? 'var(--orange)' : 'var(--accent)');
}

function render(state) {
  const root = document.getElementById('widget');
  if (!state) return;
  const items = state.widgetItems || [];
  const size = (state.preferences && state.preferences.desktop_widget_size) || 'medium';
  const nowMs = state.nowMs || Date.now();
  const labels = state.deadlineTypeLabels || {};

  root.classList.toggle('illustrated', items.length > 0);
  root.classList.toggle('dense', size !== 'small' && items.length > 1);
  if (!items.length) {
    root.innerHTML = `
      <div class="w-header"><span>CCF DDL</span></div>
      <div style="flex:1; display:flex; flex-direction:column; justify-content:center; gap:4px;">
        <div style="font-weight:700;">暂无匹配截止</div>
        <div class="w-sub">点击托盘图标更新数据或选会议</div>
      </div>
    `;
    return;
  }

  const first = items[0];
  const u1 = urg(first.deadline_ts, nowMs);
  const [val, unit] = bigCountdown(first.deadline_ts, nowMs);
  const ratio = Math.min(100, Math.max(8, Math.round((1 - Math.max(0, first.deadline_ts - nowMs / 1000) / (30 * 86400)) * 100)));
  const ccf1 = first.ccf && first.ccf.ccf;
  const ccfCls = ccf1 === 'A' ? 'badge-a' : ccf1 === 'B' ? 'badge-b' : ccf1 === 'C' ? 'badge-c' : 'badge-none';
  const sub1 = `${labels[first.type] || first.type}${first.note ? ' · ' + first.note : ''}`;

  if (size === 'small') {
    root.innerHTML = `
      <div class="w-header">
        <span>CCF DDL</span>
        <span class="badge ${ccfCls}">${ccf1 ? 'CCF ' + esc(ccf1) : '未评级'}</span>
      </div>
      <div class="clickable" data-url="${esc(first.website || first.link || '')}">
        <div class="w-main-conf">${esc(first.conference)}</div>
        <div class="w-sub">${esc(sub1)}</div>
      </div>
      <div style="margin-top:auto;" class="clickable" data-url="${esc(first.website || first.link || '')}">
        <div style="color:${urgColor(u1)};"><span class="w-big-num mono">${val}</span><span class="w-big-unit">${unit}</span></div>
        <div class="progress-track" style="margin:6px 0 4px;"><div class="progress-fill" style="width:${ratio}%;background:${urgColor(u1)};"></div></div>
        <div class="w-date mono">${fmtDate(first.deadline_ts)}</div>
      </div>
    `;
  } else if (size === 'medium') {
    const nexts = items.slice(1, 3);
    root.innerHTML = `
      <div class="w-header">
        <span>CCF DDL</span>
        <span class="w-sub mono">${items.length} 项待投</span>
      </div>
      <div class="w-split">
        <div class="w-col clickable" data-url="${esc(first.website || first.link || '')}">
          <div>
            <div style="display:flex;align-items:center;gap:5px;">
              <div class="w-main-conf" style="flex:1;">${esc(first.conference)}</div>
              <span class="badge ${ccfCls}">${ccf1 ? 'CCF ' + esc(ccf1) : '未评级'}</span>
            </div>
            <div class="w-sub">${esc(sub1)}</div>
          </div>
          <div>
            <div style="color:${urgColor(u1)};"><span class="w-big-num mono">${val}</span><span class="w-big-unit">${unit}</span></div>
            <div class="w-date mono" style="margin-top:4px;">${fmtDate(first.deadline_ts)}</div>
          </div>
        </div>
        <div class="w-vdiv"></div>
        <div class="w-col" style="justify-content:flex-start; gap:10px;">
          ${nexts.length ? nexts.map((n) => {
            const un = urg(n.deadline_ts, nowMs);
            return `
              <div class="clickable" data-url="${esc(n.website || n.link || '')}">
                <div style="font-size:12px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(n.conference)}</div>
                <div class="mono" style="font-size:11.5px;font-weight:700;color:${urgColor(un)};">${fmtRem(n.deadline_ts, nowMs)}</div>
                <div class="w-sub">${esc(labels[n.type] || n.type)}</div>
              </div>
            `;
          }).join('') : `<div class="w-sub" style="margin:auto 0;">专注下一次投稿</div>`}
        </div>
      </div>
    `;
  } else {
    const nexts = items.slice(1, 5);
    root.innerHTML = `
      <div class="w-header">
        <span>CCF DDL</span>
        <span class="w-sub mono">${items.length} 项待投</span>
      </div>
      <div class="clickable" data-url="${esc(first.website || first.link || '')}">
        <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;">
          <div class="w-main-conf" style="font-size:18px;">${esc(first.conference)}</div>
          <span class="badge ${ccfCls}">${ccf1 ? 'CCF ' + esc(ccf1) : '未评级'}</span>
        </div>
        <div style="display:flex;align-items:baseline;justify-content:space-between;margin-top:4px;">
          <div style="color:${urgColor(u1)};"><span class="w-big-num mono">${val}</span><span class="w-big-unit">${unit}</span></div>
          <span class="w-sub">${esc(labels[first.type] || first.type)}</span>
        </div>
        <div class="progress-track" style="margin:5px 0 4px;"><div class="progress-fill" style="width:${ratio}%;background:${urgColor(u1)};"></div></div>
        <div class="w-date mono">${fmtDate(first.deadline_ts)}${first.note ? ' · ' + esc(first.note) : ''}</div>
      </div>
      <div style="flex:1;overflow:hidden;">
        ${nexts.map((n) => {
          const un = urg(n.deadline_ts, nowMs);
          return `
            <div class="w-row" data-url="${esc(n.website || n.link || '')}">
              <div class="w-rail" style="background:${urgColor(un)};"></div>
              <div style="flex:1;min-width:0;">
                <div style="font-size:12.5px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(n.conference)}</div>
                <div class="w-sub">${esc(labels[n.type] || n.type)}${n.note ? ' · ' + esc(n.note) : ''}</div>
              </div>
              <div style="text-align:right;flex-shrink:0;">
                <div class="mono" style="font-size:11.5px;font-weight:700;color:${urgColor(un)};">${fmtRem(n.deadline_ts, nowMs)}</div>
                <div class="w-date mono" style="font-size:10px;">${fmtDate(n.deadline_ts)}</div>
              </div>
            </div>
          `;
        }).join('')}
      </div>
      <div class="w-sub" style="font-size:10px;">点击任意会议直达官网 · 拖动顶部栏移动位置</div>
    `;
  }

  root.insertAdjacentHTML('afterbegin', landscapeMarkup(first.conference));
  root.querySelectorAll('[data-url]').forEach((el) => {
    el.onclick = () => {
      if (el.dataset.url) window.ccfApi.openExternal(el.dataset.url);
    };
  });
}

window.ccfApi.onStateUpdated(render);
window.ccfApi.getState().then(render);
