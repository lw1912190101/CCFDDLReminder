'use strict';

function render(state) {
  const confEl = document.getElementById('conf');
  const remainEl = document.getElementById('remain');
  const dotEl = document.getElementById('dot');
  const item = state && state.primary;
  const mode = (state && state.preferences && state.preferences.menubar_display_mode) || 'nameAndCountdown';

  if (!item) {
    confEl.textContent = state && state.isUpdating ? '同步中…' : 'CCF DDL';
    remainEl.textContent = '';
    dotEl.className = 'dot later';
    return;
  }

  const urg = getUrgency(item.deadline_ts, state.nowMs);
  dotEl.className = 'dot ' + urg;
  remainEl.className = 'remain mono urgency-' + urg;

  if (mode === 'iconOnly') {
    confEl.textContent = '▲';
    remainEl.textContent = '';
  } else if (mode === 'countdownOnly') {
    confEl.textContent = '';
    remainEl.textContent = formatCompactRemaining(item.deadline_ts, state.nowMs);
  } else {
    confEl.textContent = item.type === 'Custom' ? item.conference : shortConferenceName(item.catalog_name || item.conference);
    remainEl.textContent = formatCompactRemaining(item.deadline_ts, state.nowMs);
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
