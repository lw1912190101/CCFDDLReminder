'use strict';

const bar = document.getElementById('bar');
const confEl = document.getElementById('conf');
const remainEl = document.getElementById('remain');
const dotEl = document.getElementById('dot');
const instructions = bar.title;
let requestedWidth = 0;

// Request the natural width independently of the current viewport. A
// ResizeObserver on the visible bar alone cannot detect a longer title when
// the bar is already at the viewport limit. Electron expects DIP, not pixels
// multiplied by devicePixelRatio.
async function fitBar() {
  bar.classList.add('measuring');
  const width = Math.ceil(bar.getBoundingClientRect().width);
  bar.classList.remove('measuring');
  // A fractional monitor scale can round the native width down by one DIP.
  bar.classList.toggle('tight', width > document.documentElement.clientWidth + 1);
  if (!width || requestedWidth === width) return;
  requestedWidth = width;
  try {
    await window.ccfApi.resizeTaskbar(width);
  } catch (error) {
    if (requestedWidth === width) requestedWidth = 0; // Retry on the next state update.
    console.warn('无法调整倒计时条宽度', error);
  }
}

function render(state) {
  const item = state?.primary;
  const mode = state?.preferences?.menubar_display_mode || 'nameAndCountdown';
  const nowMs = state?.nowMs ?? Date.now();
  bar.title = [item && displayName(item), item && eventRemaining(item,nowMs), instructions].filter(Boolean).join(' · ');
  if (!item) {
    confEl.textContent = state?.isUpdating ? '同步中…' : 'CCF DDL';
    remainEl.textContent = '';
    dotEl.className = 'dot later';
    return fitBar();
  }

  const urg = eventUrgency(item,nowMs);
  dotEl.className = 'dot ' + urg;
  remainEl.className = 'remain mono urgency-' + urg;

  if (mode === 'iconOnly') {
    confEl.textContent = '▲';
    remainEl.textContent = '';
  } else if (mode === 'countdownOnly') {
    confEl.textContent = '';
    remainEl.textContent = eventRemaining(item,nowMs,true);
  } else {
    confEl.textContent = item.type === 'Custom' || item.day ? item.conference : shortConferenceName(item.catalog_name || item.conference);
    remainEl.textContent = eventRemaining(item,nowMs,true);
  }
  fitBar();
}

function connect(api) {
  if (!api) {
    // Keep the label visible if Electron could not load its preload script.
    dotEl.className = 'dot critical';
    bar.title = '无法连接提醒程序，请重新启动应用。';
    return;
  }
  bar.addEventListener('click', e => {
    if (!e.target.closest('.drag-grip')) api.togglePopoverFromBar();
  });
  bar.addEventListener('contextmenu', e => {
    e.preventDefault();
    api.showBarContextMenu();
  });
  window.addEventListener('resize', fitBar);
  document.fonts.ready.then(fitBar);

  // A did-finish-load broadcast may arrive while the initial IPC snapshot is in flight.
  let receivedUpdate = false;
  api.onStateUpdated(state => {
    receivedUpdate = true;
    render(state);
  });
  api.getState().then(initial => {
    if (!receivedUpdate) render(initial);
  }, error => {
    console.warn('无法获取初始倒计时，等待下一次更新', error);
    if (!receivedUpdate) render(null);
  });
}

connect(window.ccfApi);
