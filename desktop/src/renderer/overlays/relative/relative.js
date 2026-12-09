import { connectTelemetry, createOverlayFrame } from '/shared/overlay-client.js';
import { SESSION_NAMES, carLabel, lapTime, sessionProgress, setData, setText } from '/shared/format.js';

/** Shown while arranging the overlay with no telemetry available. */
const PLACEHOLDER = {
  session: { type: 'race', flag: 'none', track: '', timeLeftMs: -1, totalLaps: 12, completedLaps: 3 },
  rows: [
    { position: 4, driver: 'Driver ahead', model: 'car_model', tint: 1, gap: 3.4, lastLapMs: 104512 },
    { position: 5, driver: 'Driver ahead', model: 'car_model', tint: 2, gap: 1.9, lastLapMs: 104873 },
    { position: 6, driver: 'Driver ahead', model: 'car_model', tint: 0, gap: 0.6, lastLapMs: 105021 },
    { position: 7, driver: 'You', model: 'car_model', tint: 0, gap: 0, isFocus: true, lastLapMs: 104790 },
    { position: 8, driver: 'Driver behind', model: 'car_model', tint: 3, gap: -0.8, lastLapMs: 105310 },
    { position: 9, driver: 'Driver behind', model: 'car_model', tint: 1, gap: -2.2, lastLapMs: 105644 },
    { position: 10, driver: 'Driver behind', model: 'car_model', tint: 2, gap: -4.1, lastLapMs: 0, inPit: true },
  ],
};

const panel = document.querySelector('.relative');
const rowsEl = document.getElementById('rows');
const sessionNameEl = document.getElementById('session-name');
const sessionProgressEl = document.getElementById('session-progress');

/** @type {{el: HTMLElement, cells: Object<string, HTMLElement>, cache: object}[]} */
let slots = [];
let live = false;
let lastModel = null;

const frame = createOverlayFrame(document.getElementById('overlay'), { onEditMode: () => refresh() });

connectTelemetry({
  topics: ['status', 'relative'],
  onData: (topic, payload) => {
    if (topic === 'status') {
      live = payload.state === 'live' || payload.state === 'demo';
      if (!live) lastModel = null;
    } else if (topic === 'relative') {
      lastModel = payload;
    }
    refresh();
  },
  onConnection: (connected) => {
    if (!connected) {
      live = false;
      lastModel = null;
      refresh();
    }
  },
});

refresh();

function refresh() {
  const model = live && lastModel ? lastModel : null;
  document.body.classList.toggle('idle', !model);
  if (model) render(model);
  else if (frame.editMode) render(PLACEHOLDER);
}

/** @param {typeof PLACEHOLDER} model */
function render(model) {
  const { rows, session } = model;
  // One line per car, stacked from the top. The app already fills the list
  // (extra cars behind when few are ahead, and vice versa), so the panel
  // only gets shorter when the whole field is smaller than the overlay.
  ensureSlots(rows.length);
  slots.forEach((slot, index) => renderRow(slot, rows[index]));

  setText(sessionNameEl, SESSION_NAMES[session.type] || 'Session');
  setText(sessionProgressEl, sessionProgress(session));
  if (panel.dataset.flag !== session.flag) panel.dataset.flag = session.flag;
}

function ensureSlots(count) {
  if (slots.length === count) return;
  rowsEl.replaceChildren();
  slots = [];
  for (let i = 0; i < count; i++) {
    const el = document.createElement('li');
    const cells = {};
    for (const name of ['pos', 'mark', 'name', 'car', 'lap', 'gap']) {
      cells[name] = document.createElement('span');
      cells[name].className = name;
      el.append(cells[name]);
    }
    rowsEl.append(el);
    slots.push({ el, cells, cache: {} });
  }
}

function renderRow(slot, row) {
  const classes = ['row'];
  if (row.isFocus) classes.push('focus');
  if (row.inPit) classes.push('in-pit');
  if (row.estimated) classes.push('estimated');
  if (row.lapDelta > 0) classes.push('lap-ahead');
  else if (row.lapDelta < 0) classes.push('lap-behind');
  const className = classes.join(' ');
  if (slot.cache.className !== className) {
    slot.cache.className = className;
    slot.el.className = className;
  }

  setData(slot.el, 'tint', row.tint || 0);
  setCell(slot, 'pos', row.position > 0 ? String(row.position) : '');
  setCell(slot, 'name', row.driver || 'Unknown driver');
  setCell(slot, 'car', carLabel(row.model));
  setCell(slot, 'lap', row.inPit ? 'PIT' : lapTime(row.lastLapMs));
  setCell(slot, 'gap', gapText(row));
}

/** Touch the DOM only when the text actually changed. */
function setCell(slot, name, text) {
  if (slot.cache[name] === text) return;
  slot.cache[name] = text;
  slot.cells[name].textContent = text;
}

// -- formatting ---------------------------------------------------------------

function gapText(row) {
  if (row.isFocus) return '0.0';
  if (row.gap === null || row.gap === undefined) return '';
  const magnitude = Math.abs(row.gap);
  const sign = row.gap >= 0 ? '+' : '−';
  return magnitude >= 99.95 ? `${sign}99` : `${sign}${magnitude.toFixed(1)}`;
}
