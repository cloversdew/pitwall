import { startOverlay } from '/shared/overlay-client.js';
import { SESSION_NAMES, carLabel, lapTime, sessionProgress, setData, setText } from '/shared/format.js';

/** Shown while arranging the overlay with no telemetry available. */
const PLACEHOLDER = {
  standings: {
    session: { type: 'race', flag: 'none', timeLeftMs: -1, totalLaps: 12, completedLaps: 3 },
    rows: [
      { position: 1, driver: 'Race leader', model: 'car_model', gap: 0, bestLapMs: 103912, lastLapMs: 104120, isFastest: true },
      { position: 2, driver: 'Driver', model: 'car_model', tint: 1, gap: 1.8, bestLapMs: 104201, lastLapMs: 104388 },
      { position: 3, driver: 'Driver', model: 'car_model', tint: 2, gap: 4.6, bestLapMs: 104377, lastLapMs: 104410 },
      { position: 4, driver: 'Driver', model: 'car_model', gap: 9.2, bestLapMs: 104512, lastLapMs: 105002 },
      { position: 5, driver: 'You', model: 'car_model', gap: 11.7, bestLapMs: 104790, lastLapMs: 104873, isFocus: true },
      { position: 6, driver: 'Driver', model: 'car_model', tint: 3, gap: 12.4, bestLapMs: 104911, lastLapMs: 105310 },
      { position: 7, driver: 'Driver', model: 'car_model', tint: 1, gap: 71.3, bestLapMs: 105644, lastLapMs: 0, inPit: true },
      { position: 8, driver: 'Driver', model: 'car_model', gap: null, laps: 1, bestLapMs: 106120, lastLapMs: 106877 },
    ],
  },
};

const CELLS = ['pos', 'mark', 'name', 'car', 'gap', 'best', 'last'];
const rowsEl = document.getElementById('rows');
const sessionNameEl = document.getElementById('session-name');
const sessionProgressEl = document.getElementById('session-progress');

/** @type {{el: HTMLElement, cells: Object<string, HTMLElement>, cache: object}[]} */
let slots = [];

startOverlay({
  root: document.getElementById('overlay'),
  topics: ['standings'],
  placeholder: PLACEHOLDER,
  render: ({ standings }) => render(standings),
});

function render({ rows, session }) {
  ensureSlots(rows.length);
  const isRace = session.type === 'race';
  slots.forEach((slot, index) => renderRow(slot, rows[index], isRace));
  setText(sessionNameEl, SESSION_NAMES[session.type] || 'Session');
  setText(sessionProgressEl, sessionProgress(session));
}

function ensureSlots(count) {
  if (slots.length === count) return;
  rowsEl.replaceChildren();
  slots = [];
  for (let i = 0; i < count; i++) {
    const el = document.createElement('li');
    const cells = {};
    for (const name of CELLS) {
      cells[name] = document.createElement('span');
      cells[name].className = name;
      el.append(cells[name]);
    }
    rowsEl.append(el);
    slots.push({ el, cells, cache: {} });
  }
}

function renderRow(slot, row, isRace) {
  const className = ['row',
    row.isFocus && 'focus', row.inPit && 'in-pit', row.estimated && 'estimated',
    row.isFastest && 'fastest', row.separated && 'separated',
  ].filter(Boolean).join(' ');
  if (slot.cache.className !== className) {
    slot.cache.className = className;
    slot.el.className = className;
  }

  setData(slot.el, 'tint', row.tint || 0);
  setCell(slot, 'pos', row.position > 0 ? String(row.position) : '');
  setCell(slot, 'name', row.driver || 'Unknown driver');
  setCell(slot, 'car', carLabel(row.model));
  setCell(slot, 'gap', gapText(row, isRace));
  setCell(slot, 'best', lapTime(row.bestLapMs));
  setCell(slot, 'last', row.inPit ? 'PIT' : lapTime(row.lastLapMs));
}

/** Touch the DOM only when the text actually changed. */
function setCell(slot, name, text) {
  if (slot.cache[name] === text) return;
  slot.cache[name] = text;
  slot.cells[name].textContent = text;
}

function gapText(row, isRace) {
  if (row.laps > 0) return `+${row.laps} L`;
  if (row.gap === null || row.gap === undefined) return '';
  if (row.gap === 0) return isRace ? 'Leader' : '';
  if (!isRace) return `+${row.gap.toFixed(3)}`;
  if (row.gap < 60) return `+${row.gap.toFixed(1)}`;
  const minutes = Math.floor(row.gap / 60);
  return `+${minutes}:${(row.gap % 60).toFixed(1).padStart(4, '0')}`;
}
