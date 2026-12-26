'use strict';

// Shared 20 px line icons. Button labels and accessible names stay in HTML.
const iconPaths = {
  catalog: 'M2 4l2 2 3-4m3 2h8M2 10l2 2 3-4m3 2h8M2 16l2 2 3-4m3 2h8',
  calendar: 'M4 4h12q2 0 2 2v10q0 2-2 2H4q-2 0-2-2V6q0-2 2-2ZM2 8h16M6 2v4m8-4v4M6 12h.15m3.85 0h.15m3.85 0h.15M6 15h.15m3.85 0h.15',
  issue: 'M18 10A8 8 0 1 1 2 10a8 8 0 0 1 16 0Zm-4-4-2.4 5.6L6 14l2.4-5.6Z',
  journal: 'M10 5Q6 2 2 4v12q4-2 8 1 4-3 8-1V4q-4-2-8 1v12',
  add: 'M10 3v14M3 10h14',
  exit: 'M6 4a7.4 7.4 0 1 0 8 0M10 2v7',
  star: 'm10 2 2.47 5.09 5.6.83-4.05 3.96.97 5.6L10 14.82l-5 2.66.95-5.6L1.9 7.92l5.62-.83Z',
  open: 'M8 4H4Q2 4 2 6v10q0 2 2 2h10q2 0 2-2v-4M11 2h7v7M18 2l-9 9',
  copy: 'M6 8q0-2 2-2h8q2 0 2 2v8q0 2-2 2H8q-2 0-2-2ZM3 13H2V4q0-2 2-2h9v1',
  down: 'M4 7l6 6 6-6',
  up: 'M4 13l6-6 6 6',
  check: 'M3 10l5 5 9-10',
  minus: 'M4 10h12',
  refresh: 'M17.7 8A8 8 0 0 0 3 6.6M3 2v5h5M2.3 12A8 8 0 0 0 17 13.4M17 18v-5h-5',
  search: 'M14.5 8.5A6 6 0 1 1 2.5 8.5a6 6 0 0 1 12 0Zm-2 4 5 5',
};

function uiIcon(name, size = 14, filled = false) {
  return `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 20 20" fill="${filled ? 'currentColor' : 'none'}" stroke="currentColor" stroke-width="1.6" stroke-linejoin="round" stroke-linecap="round"><path d="${iconPaths[name]}"/></svg>`;
}
