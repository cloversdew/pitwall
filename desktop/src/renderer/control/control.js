'use strict';

/**
 * Control panel. The main process owns all state; this page renders the
 * state it is sent and turns user input into actions (window.controlApi.invoke).
 */

const api = window.controlApi;
const $ = (id) => document.getElementById(id);

const SESSION_LABELS = {
  practice: 'Practice', qualify: 'Qualifying', race: 'Race', hotlap: 'Hotlap',
  timeattack: 'Time Attack', drift: 'Drift', drag: 'Drag',
};

let state = null;
/** A short-lived message shown in the notice bar (e.g. after installing). */
let flash = null;
let flashTimer = null;
/** overlay id -> references to the card's controls */
const cards = new Map();
let sessionChecks = null;

const activeLayout = () =>
  state.layouts.layouts.find((layout) => layout.id === state.layouts.activeLayoutId);

// -- startup ------------------------------------------------------------------

api.onState(update);
api.invoke('control:get-state').then(update);
bindStaticControls();

function update(next) {
  state = next;
  if (!state) return;
  renderStatus();
  renderNotice();
  renderLayouts();
  renderOverlays();
  renderRules();
  const s = state.shortcuts;
  $('footer-shortcuts').textContent = [
    s.editAvailable
      ? `${s.edit} move overlays`
      : `${s.edit} is taken by another program: use the Move overlays button`,
    s.hideAvailable
      ? `${s.hide} hide overlays`
      : `${s.hide} is taken by another program`,
  ].join(' · ');
  $('footer-version').textContent = `v${state.version} · overlays served at ${state.serverUrl}`;
}

// -- top bar ------------------------------------------------------------------

function renderStatus() {
  const t = state.telemetry;
  const where = [
    prettify(t.track) + (t.layout ? ` (${prettify(t.layout)})` : ''),
    SESSION_LABELS[t.sessionType],
    t.carModel ? prettify(t.carModel) : '',
    t.carCount ? `${t.carCount} cars` : '',
  ].filter(Boolean).join(' · ');

  const text = {
    live: ['Live', where],
    demo: ['Demo data', 'Sample cars, for arranging overlays without the game'],
    'no-plugin': [
      'Assetto Corsa is running, but the plugin is not sending data',
      'Enable SimRaceOverlays in Options › General › UI Modules, then restart the session',
    ],
    waiting: ['Waiting for Assetto Corsa', 'Overlays appear when you are on track'],
  }[t.state] || ['', ''];

  $('status-dot').dataset.state = t.state;
  $('status-title').textContent = text[0];
  $('status-detail').textContent = text[1];

  setChecked($('demo'), state.demo);
  setChecked($('hidden'), state.overlaysHidden);
  $('kbd-hide').textContent = state.shortcuts.hideAvailable ? state.shortcuts.hide : '';

  const edit = $('edit');
  edit.textContent = state.editMode ? 'Lock overlays' : 'Move overlays';
  edit.classList.toggle('active', state.editMode);
  edit.title = state.editMode
    ? 'Lock overlays in place so clicks go through to the game again'
    : 'Unlock overlays, then drag one to move it or scroll over it to resize it'
      + (state.shortcuts.editAvailable ? ` (${state.shortcuts.edit})` : '');
}

// -- plugin notice --------------------------------------------------------------

function renderNotice() {
  const p = state.plugin;
  let notice = null;

  if (flash) {
    notice = { text: flash };
  } else if (state.updateReady) {
    notice = {
      text: 'A newer version of SimRaceOverlays is ready.',
      primary: ['Restart now', () => api.invoke('control:restart')],
    };
  } else if (!p.acDir) {
    notice = {
      text: 'Assetto Corsa was not found. Select its folder to install the telemetry plugin.',
      primary: ['Choose folder…', chooseFolder],
    };
  } else if (!p.installed) {
    notice = {
      text: `The telemetry plugin is not installed in ${p.acDir}.`,
      secondary: ['Different folder…', chooseFolder],
      primary: ['Install plugin', installPlugin],
    };
  } else if (!p.upToDate) {
    notice = {
      text: `Telemetry plugin ${p.installedVersion} is installed; this app includes ${p.bundledVersion}.`,
      primary: ['Update plugin', installPlugin],
    };
  } else if (!p.enabled) {
    notice = {
      text: 'The telemetry plugin is installed but not enabled in Assetto Corsa.',
      primary: ['Enable plugin', installPlugin],
    };
  }

  $('notice').hidden = !notice;
  if (!notice) return;
  $('notice-text').textContent = notice.text;
  bindNoticeButton($('notice-primary'), notice.primary);
  bindNoticeButton($('notice-secondary'), notice.secondary);
}

function bindNoticeButton(button, spec) {
  button.hidden = !spec;
  if (!spec) return;
  button.textContent = spec[0];
  button.onclick = spec[1];
}

function showFlash(message) {
  flash = message;
  clearTimeout(flashTimer);
  flashTimer = setTimeout(() => {
    flash = null;
    renderNotice();
  }, 8000);
  renderNotice();
}

async function installPlugin() {
  const result = await api.invoke('plugin:install');
  showFlash(result.ok
    ? 'Plugin installed and enabled. If Assetto Corsa is running, restart the session to load it.'
    : `Could not install the plugin: ${result.error}`);
}

async function chooseFolder() {
  const result = await api.invoke('plugin:choose-folder');
  if (!result.ok && !result.cancelled) showFlash(result.error);
}

// -- layouts --------------------------------------------------------------------

function renderLayouts() {
  const list = $('layout-list');
  list.replaceChildren(...state.layouts.layouts.map((layout) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.setAttribute('aria-current', String(layout.id === state.layouts.activeLayoutId));
    button.onclick = () => api.invoke('layout:select', layout.id);

    const name = document.createElement('span');
    name.textContent = layout.name;
    const rules = document.createElement('span');
    rules.className = 'rules-summary';
    rules.textContent = rulesSummary(layout.activation);
    button.append(name, rules);

    const item = document.createElement('li');
    item.append(button);
    return item;
  }));

  setChecked($('auto-switch'), state.layouts.autoSwitch);
  $('layout-delete').disabled = state.layouts.layouts.length <= 1;

  const nameInput = $('layout-name');
  if (document.activeElement !== nameInput) nameInput.value = activeLayout().name;
}

function rulesSummary({ cars, sessions }) {
  if (!cars.length && !sessions.length) return 'Any car, any session';
  const carText = cars.length === 0 ? 'Any car'
    : cars.length === 1 ? prettify(cars[0]) : `${cars.length} cars`;
  const sessionText = sessions.length === 0 ? 'any session'
    : sessions.map((s) => SESSION_LABELS[s]).join(', ');
  return `${carText} · ${sessionText}`;
}

// -- overlays -------------------------------------------------------------------

function renderOverlays() {
  const layout = activeLayout();
  for (const definition of state.overlays) {
    if (!cards.has(definition.id)) cards.set(definition.id, buildCard(definition));
    const card = cards.get(definition.id);
    const placement = layout.overlays[definition.id];

    card.root.classList.toggle('disabled', !placement.enabled);
    setChecked(card.enabled, placement.enabled);
    setRange(card.scale, card.scaleOut, placement.scale);
    setRange(card.opacity, card.opacityOut, placement.opacity);
    for (const [key, input] of Object.entries(card.settings)) {
      if (document.activeElement !== input) input.value = placement.settings[key];
    }
    card.url.textContent = state.serverUrl + definition.path;
  }
}

function buildCard(definition) {
  const patch = (change) =>
    api.invoke('layout:update-overlay', { overlayId: definition.id, patch: change });

  const root = el('article', 'overlay-card');
  const header = el('header');
  const enabled = el('input');
  enabled.type = 'checkbox';
  enabled.id = `enabled-${definition.id}`;
  enabled.onchange = () => patch({ enabled: enabled.checked });
  const titleWrap = el('label');
  titleWrap.htmlFor = enabled.id;
  titleWrap.append(el('div', 'title', definition.name), el('div', 'desc', definition.description));
  header.append(enabled, titleWrap);

  const body = el('div', 'body');
  const limits = state.limits;
  const scale = rangeField('Size', limits.scaleMin, limits.scaleMax, (v) => patch({ scale: v }));
  const opacity = rangeField('Opacity', limits.opacityMin, limits.opacityMax, (v) => patch({ opacity: v }));
  body.append(scale.field, opacity.field);

  const settings = {};
  for (const [key, spec] of Object.entries(definition.settings)) {
    const field = el('label', 'field inline');
    const input = el('input');
    input.type = 'number';
    input.min = spec.min;
    input.max = spec.max;
    input.step = 1;
    input.onchange = () => {
      const value = Math.min(spec.max, Math.max(spec.min, Math.round(Number(input.value) || spec.default)));
      input.value = value;
      patch({ settings: { [key]: value } });
    };
    field.append(el('span', '', spec.label), input);
    body.append(field);
    settings[key] = input;
  }

  const obs = el('div', 'obs');
  const url = el('code');
  const copy = el('button', '', 'Copy');
  copy.type = 'button';
  copy.onclick = async () => {
    await api.invoke('control:copy-text', url.textContent);
    copy.textContent = 'Copied';
    setTimeout(() => { copy.textContent = 'Copy'; }, 1500);
  };
  obs.append(el('span', '', 'OBS browser source'), url, copy);
  body.append(obs);

  root.append(header, body);
  $('overlay-list').append(root);
  return {
    root, enabled, settings, url,
    scale: scale.input, scaleOut: scale.output,
    opacity: opacity.input, opacityOut: opacity.output,
  };
}

function rangeField(label, min, max, onInput) {
  const field = el('label', 'field');
  const caption = el('span', '', label);
  const output = el('output');
  caption.append(output);
  const input = el('input');
  input.type = 'range';
  input.min = min;
  input.max = max;
  input.step = 0.05;
  input.oninput = () => {
    output.textContent = percent(input.value);
    onInput(Number(input.value));
  };
  field.append(caption, input);
  return { field, input, output };
}

// -- activation rules -----------------------------------------------------------

function renderRules() {
  const { cars, sessions } = activeLayout().activation;

  $('rule-cars').replaceChildren(...cars.map((car) => {
    const item = el('li', '', car);
    const remove = el('button', '', '×');
    remove.type = 'button';
    remove.setAttribute('aria-label', `Remove ${car}`);
    remove.onclick = () => setActivation({ cars: cars.filter((c) => c !== car) });
    item.append(remove);
    return item;
  }));

  const current = state.telemetry.carModel;
  const addCurrent = $('rule-add-current');
  addCurrent.textContent = current ? `Add current car (${current})` : 'Add current car';
  addCurrent.disabled = !current || cars.includes(current);

  if (!sessionChecks) {
    sessionChecks = new Map();
    for (const type of state.sessionTypes) {
      const label = el('label', 'check');
      const input = el('input');
      input.type = 'checkbox';
      input.onchange = () => {
        const selected = [...sessionChecks].filter(([, box]) => box.checked).map(([key]) => key);
        setActivation({ sessions: selected });
      };
      label.append(input, el('span', '', SESSION_LABELS[type] || type));
      $('rule-sessions').append(label);
      sessionChecks.set(type, input);
    }
  }
  for (const [type, input] of sessionChecks) setChecked(input, sessions.includes(type));
}

function setActivation(change) {
  const layout = activeLayout();
  return api.invoke('layout:set-activation', {
    id: layout.id,
    activation: { ...layout.activation, ...change },
  });
}

function addCar(model) {
  const car = model.trim();
  const { cars } = activeLayout().activation;
  if (car && !cars.includes(car)) setActivation({ cars: [...cars, car] });
}

// -- wiring ---------------------------------------------------------------------

function bindStaticControls() {
  $('edit').onclick = () => api.invoke('control:set-edit-mode', !state.editMode);
  $('demo').onchange = (event) => api.invoke('control:set-demo', event.target.checked);
  $('hidden').onchange = (event) => api.invoke('control:set-overlays-hidden', event.target.checked);
  $('auto-switch').onchange = (event) => api.invoke('layout:set-auto-switch', event.target.checked);

  $('layout-new').onclick = async () => {
    await api.invoke('layout:create', { name: 'New layout' });
    const input = $('layout-name');
    input.focus();
    input.select();
  };
  $('layout-duplicate').onclick = () => {
    const layout = activeLayout();
    api.invoke('layout:create', { name: `${layout.name} copy`.slice(0, 40), fromId: layout.id });
  };
  $('layout-delete').onclick = () => {
    const layout = activeLayout();
    if (window.confirm(`Delete the layout "${layout.name}"?`)) api.invoke('layout:delete', layout.id);
  };

  const nameInput = $('layout-name');
  nameInput.onchange = () => {
    const layout = activeLayout();
    const name = nameInput.value.trim();
    if (name) api.invoke('layout:rename', { id: layout.id, name });
    else nameInput.value = layout.name;
  };
  nameInput.onkeydown = (event) => {
    if (event.key === 'Enter') nameInput.blur();
  };

  $('rule-add-current').onclick = () => addCar(state.telemetry.carModel);
  const carInput = $('rule-car-input');
  const addTyped = () => {
    addCar(carInput.value);
    carInput.value = '';
  };
  $('rule-car-add').onclick = addTyped;
  carInput.onkeydown = (event) => {
    if (event.key === 'Enter') addTyped();
  };
}

// -- helpers --------------------------------------------------------------------

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function setChecked(input, checked) {
  if (input.checked !== checked) input.checked = checked;
}

/** Leaves a slider alone while the user is dragging it. */
function setRange(input, output, value) {
  if (document.activeElement !== input) input.value = value;
  output.textContent = percent(value);
}

function percent(value) {
  return `${Math.round(Number(value) * 100)}%`;
}

/**
 * "ks_ferrari_488_gt3" -> "Ferrari 488 GT3". AC only exposes folder names;
 * short tokens are almost always acronyms or model codes (GT3, LMS, R8).
 */
function prettify(id) {
  return (id || '')
    .replace(/^ks_/, '')
    .split(/[_\s]+/)
    .filter(Boolean)
    .map((word) => (word.length <= 3 ? word.toUpperCase() : word.charAt(0).toUpperCase() + word.slice(1)))
    .join(' ');
}
