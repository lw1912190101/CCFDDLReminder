'use strict';

// The same order and UTF-8 arithmetic as Shared/ConferenceScenery.swift.
const scenes = ['glacier', 'karst', 'alpine', 'canyon', 'sakura', 'falls',
  'volcano', 'autumn', 'coast', 'dunes', 'winter', 'cloudsea'];
const originals = new Map(['NEURIPS', 'ICML', 'CVPR', 'SIGKDD', 'ACL', 'ICLR',
  'AAAI', 'EMNLP', 'SIGGRAPH', 'SIGIR', 'ICCV', 'ECCV'].map((key, i) => [key, scenes[i]]));

function conferenceScenery(conference) {
  const name = conference.trim().replace(/\s+20\d{2}$/, '').toUpperCase();
  const key = name === 'ACM SIGGRAPH' ? 'SIGGRAPH' : name === 'KDD' ? 'SIGKDD' : name;
  if (originals.has(key)) return {scene: originals.get(key), hue: 0, zoom: 1, anchor: 0.75};
  let code = 2166136261;
  for (const byte of new TextEncoder().encode(key)) code = Math.imul(code ^ byte, 16777619) >>> 0;
  const scene = scenes[code % scenes.length];
  code = Math.floor(code / scenes.length);
  const hue = code % 29 - 14;
  code = Math.floor(code / 29);
  return {scene, hue, zoom: 1 + (1 + code % 16) / 100, anchor: 0.60 + Math.floor(code / 16) % 4 / 10};
}

function landscapeMarkup(conference, lazy = false) {
  const {scene, hue, zoom, anchor} = conferenceScenery(conference);
  return `<div class="landscape" aria-hidden="true"><img ${lazy ? 'loading="lazy"' : ''} src="../../assets/Landscapes/${scene}.jpg" alt=""
    style="filter:hue-rotate(${hue}deg);transform:scale(${zoom});transform-origin:${anchor * 100}% 50%"></div>`;
}

if (typeof module !== 'undefined') module.exports = {conferenceScenery, landscapeMarkup};
