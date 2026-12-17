"use strict";

const glyphs = {
  bell: '<path d="M5 11a7 7 0 0 1 14 0c0 3 1 4 2 6H3c1-2 2-3 2-6ZM10 20a2.5 2.5 0 0 0 4 0M12 2v2"/>',
  send: '<path d="M2 10 22 2l-8 20-3-9-9-3Zm9 3L22 2"/>',
  share: '<path d="m8 10 8-4M8 14l8 4"/><circle cx="5.5" cy="12" r="3"/><circle cx="18.5" cy="5" r="3"/><circle cx="18.5" cy="19" r="3"/>',
  heart: '<path d="M3 12C-2 4 7 0 12 6c5-6 14-2 9 6l-9 9-6-6"/><path d="M1 12h6l2-4 3.5 8 2.5-6 1 2h4"/>',
  help: '<circle cx="12" cy="12" r="9"/><path d="M9 9a3 3 0 1 1 5 2l-2 2v.5M12 17v.1"/>',
  minus: '<path d="M5 12h14"/>',
  expand: '<rect x="4" y="5" width="16" height="14" rx="1"/>',
  compact: '<path d="M4 9h5V4M15 4v5h5M4 15h5v5m6 0v-5h5M3 3l6 6m6 0 6-6M3 21l6-6m6 0 6 6"/>',
  full: '<path d="M3 9V3h6M15 3h6v6M3 15v6h6m6 0h6v-6M3 3l6 6m6 0 6-6M3 21l6-6m6 0 6 6"/>',
  x: '<path d="m5 5 14 14M5 19 19 5"/>',
  link: '<path d="m9 8 3-3a5 5 0 0 1 7 7l-3 3M15 16l-3 3a5 5 0 0 1-7-7l3-3M8 16l8-8"/>',
  users: '<circle cx="9" cy="8" r="3.5"/><path d="M2 20v-1a7 6 0 0 1 14 0v1M16 5a3.5 3.5 0 0 1 0 6.5M18 14a6 6 0 0 1 4 6"/>',
  grid: [3,13].map(x=>[3,13].map(y=>`<rect x="${x}" y="${y}" width="8" height="8" rx="1.4"/>`).join("")).join(""),
  shield: '<path d="M12 2c3 2 6 3 9 3 0 8-2 13-9 17C5 18 3 13 3 5c3 0 6-1 9-3Z"/><path d="M12 6v12"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  chat: '<path d="M6 4h12q3 0 3 3v8q0 3-3 3H9l-5 3v-4q-1-1-1-3V7q0-3 3-3Z"/><path d="M8 9h8M8 13h5"/>',
  edit: '<path d="M3 7h8m4 0h6M3 17h4m4 0h10"/><circle cx="13" cy="7" r="2.2"/><circle cx="9" cy="17" r="2.2"/>',
  play: '<path fill="currentColor" d="M6 4v16l13-8Z"/>',
  pause: '<path stroke-width="4" d="M8 5v14M16 5v14"/>',
  stop: '<rect x="5" y="5" width="14" height="14" rx="1" fill="currentColor"/>',
  loop: '<path d="M4 9a8.5 8.5 0 0 1 15-3l2 3m0-6v6h-6M20 15a8.5 8.5 0 0 1-15 3l-2-3m0 6v-6h6"/>',
  grip: [9,15].map(x=>[5,12,19].map(y=>`<circle fill="currentColor" stroke="none" cx="${x}" cy="${y}" r="1.7"/>`).join("")).join(""),
  down: '<path d="m6 9 6 6 6-6"/>',
  up: '<path d="m6 15 6-6 6 6"/>',
  right: '<path d="m9 6 6 6-6 6"/>',
  arrow: '<path d="M4 12h16m-6-6 6 6-6 6"/>',
  backup: '<path d="M12 2c3 2 6 3 9 3 0 8-2 13-9 17C5 18 3 13 3 5c3 0 6-1 9-3Z"/><path d="M9 11h6m-3-3v6"/>',
  heal: '<path d="M9 3h6v6h6v6h-6v6H9v-6H3V9h6Z"/>',
  skip: '<path d="M5 5v14l10-7ZM19 5v14"/>',
  alert: '<path d="M10.4 4a1.8 1.8 0 0 1 3.2 0l8 14a1.8 1.8 0 0 1-1.6 2.6H4A1.8 1.8 0 0 1 2.4 18Z"/><path d="M12 9v5m0 3v.1"/>',
  log: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  history: '<path d="M3 10a9 9 0 1 1 1 7M3 5v5h5m4-3v5l4 2"/>',
  check: '<path d="m4 12 5 5L20 6"/>',
  other: '<path d="m12 2 2 8 8 2-8 2-2 8-2-8-8-2 8-2Z"/>',
  pencil: '<path d="m4 16 13-13 4 4-13 13-5 1ZM14 6l4 4"/>',
  save: '<path d="M3 3h14l4 4v14H3ZM7 3v6h9V3M7 21v-7h10v7"/>'
};

function icon(name, size = 16) {
  return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" aria-hidden="true"
    stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"
    fill="none">${glyphs[name]}</svg>`;
}
