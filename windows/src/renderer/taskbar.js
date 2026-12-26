'use strict';

function render(state) {
  const confEl = document.getElementById('conf');
  const remainEl = document.getElementById('remain');
  const dotEl = document.getElementById('dot');
  const item = state && state.primary;
  const mode = (state && state.preferences && state.preferences.menubar_display_mode) || 'nameAndCountdown';

  document.getElementById('bar').title = [
    item && displayName(item), item && eventRemaining(item,state.nowMs),
    '左键打开截止倒计时面板 · 拖动左侧手柄调整位置 · 右键菜单',
  ].filter(Boolean).join(' · ');
  if (!item) {
    confEl.textContent = state && state.isUpdating ? '同步中…' : 'CCF DDL';
    remainEl.textContent = '';
    dotEl.className = 'dot later';
    return;
  }

  const urg = eventUrgency(item,state.nowMs);
  dotEl.className = 'dot ' + urg;
  remainEl.className = 'remain mono urgency-' + urg;

  if (mode === 'iconOnly') {
    confEl.textContent = '▲';
    remainEl.textContent = '';
  } else if (mode === 'countdownOnly') {
    confEl.textContent = '';
    remainEl.textContent = eventRemaining(item,state.nowMs,true);
  } else {
    confEl.textContent = item.type === 'Custom' || item.day ? item.conference : shortConferenceName(item.catalog_name || item.conference);
    remainEl.textContent = eventRemaining(item,state.nowMs,true);
  }
}

const bar = document.getElementById('bar');
// Measure intrinsic content, independent of the current native window width.
new ResizeObserver(() => {
  window.ccfApi.resizeTaskbar(Math.ceil(bar.getBoundingClientRect().width));
}).observe(bar);
bar.addEventListener('click', (e) => {
  if (e.target.classList.contains('drag-grip')) return;
  window.ccfApi.togglePopoverFromBar();
});
bar.addEventListener('contextmenu', (e) => {
  e.preventDefault();
  window.ccfApi.showBarContextMenu();
});

window.ccfApi.onStateUpdated(render);
window.ccfApi.getState().then(render);
