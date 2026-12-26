'use strict';

// The same order and UTF-8 arithmetic as Shared/ConferenceScenery.swift.
const originalsList = ['glacier', 'karst', 'alpine', 'canyon', 'sakura', 'falls',
  'volcano', 'autumn', 'coast', 'dunes', 'winter', 'cloudsea'];
const seasonalScenes = ['spring','summer','fall','frost'];
const scenes = [...originalsList,...seasonalScenes,'bamboo','moonlake','snowpeak','lavender','grassland','aurora','bay','maple'];
const originals = new Map(['NEURIPS', 'ICML', 'CVPR', 'SIGKDD', 'ACL', 'ICLR',
  'AAAI', 'EMNLP', 'SIGGRAPH', 'SIGIR', 'ICCV', 'ECCV'].map((key, i) => [key, scenes[i]]));

function conferenceScenery(conference) {
  const name = conference.trim().replace(/\s+20\d{2}$/, '').toUpperCase();
  const key = name === 'ACM SIGGRAPH' ? 'SIGGRAPH' : name === 'KDD' ? 'SIGKDD' : name;
  if (originals.has(key)) return {scene: originals.get(key), hue: 0, zoom: 1, anchor: 0.75};
  let code = 2166136261;
  for (const byte of new TextEncoder().encode(key)) code = Math.imul(code ^ byte, 16777619) >>> 0;
  const scene = originalsList[code % originalsList.length];
  code = Math.floor(code / originalsList.length);
  const hue = code % 29 - 14;
  code = Math.floor(code / 29);
  return {scene, hue, zoom: 1 + (1 + code % 16) / 100, anchor: 0.60 + Math.floor(code / 16) % 4 / 10};
}

const sceneTitles = ['冰川','喀斯特','高山','峡谷','樱花','瀑布','火山','秋林','海岸','沙丘','冬雪','云海',
  '春樱','夏野','秋山','霜冬','竹林','月湖','雪峰','薰衣草','草原','极光','海湾','红枫'];
const phases = { dawn:'晨曦', day:'日光', dusk:'暮色', night:'夜幕' };

function localPhase(nowMs) {
  const hour = new Date(nowMs).getHours();
  return hour < 5 || hour >= 20 ? 'night' : hour < 9 ? 'dawn' : hour < 17 ? 'day' : 'dusk';
}

// Resolve once per state update. The clock changes the overlay without reloading artwork.
function applyScenery(state) {
  const {art_mode, art_scene} = state.preferences;
  const {dataset} = document.documentElement;
  dataset.art = art_mode || 'scenery';
  dataset.scene = art_mode === 'season' ? seasonalScenes[Math.floor((new Date(state.nowMs).getMonth()+10)%12/3)]
    : scenes.includes(art_scene) ? art_scene : 'auto';
  const version = art_mode === 'photo' ? String(state.photoVersion || '') : '';
  if (version !== dataset.photoVersion) {
    dataset.photoVersion = version;
    document.documentElement.style.removeProperty('--photo');
    if (version) window.ccfApi.photo().then(data => {
      if (version === dataset.photoVersion && data?.startsWith('data:image/jpeg;base64,')) {
        document.documentElement.style.setProperty('--photo',`url("${data}")`);
      }
    }).catch(() => { delete dataset.photoVersion; });
  }
  dataset.light = art_mode === 'daylight' ? localPhase(state.nowMs) : 'original';
}

function landscapeMarkup(conference, lazy = false) {
  const prefs = typeof document === 'undefined' ? {} : document.documentElement.dataset;
  if (prefs.art === 'minimal') return '';
  if (prefs.art === 'photo' || prefs.art === 'solid') return '<div class="landscape flat" aria-hidden="true"></div>';
  const {scene, hue, zoom, anchor} = scenes.includes(prefs.scene)
    ? {scene:prefs.scene, hue:0, zoom:1, anchor:.75}
    : conferenceScenery(conference);
  return `<div class="landscape" aria-hidden="true"><img ${lazy ? 'loading="lazy"' : ''} src="../../assets/Landscapes/${scene}.jpg" alt=""
    style="filter:hue-rotate(${hue}deg);transform:scale(${zoom});transform-origin:${anchor * 100}% 50%"></div>`;
}

if (typeof module !== 'undefined') module.exports = {conferenceScenery, landscapeMarkup, localPhase, scenes};
