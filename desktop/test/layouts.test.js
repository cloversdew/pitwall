'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { LayoutStore } = require('../src/main/layouts/layoutStore');
const { pickLayout } = require('../src/main/layouts/autoSwitch');

function tempFile(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sro-layouts-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return path.join(dir, 'layouts.json');
}

// -- store ---------------------------------------------------------------------

test('starts with a usable default layout', (t) => {
  const store = new LayoutStore(tempFile(t)).load();
  const layout = store.activeLayout;
  assert.equal(layout.name, 'Default');
  assert.equal(layout.overlays.relative.enabled, true);
  assert.deepEqual(layout.overlays.relative.settings, { rowsAhead: 3, rowsBehind: 3 });
  assert.deepEqual(layout.activation, { cars: [], sessions: [] });
});

test('persists changes and reads them back', (t) => {
  const file = tempFile(t);
  const store = new LayoutStore(file).load();
  const id = store.createLayout('GT3 race');
  store.setActivation(id, { cars: ['ks_ferrari_488_gt3'], sessions: ['race'] });
  store.updateOverlay(id, 'relative', { x: 900, y: 40, scale: 1.25, settings: { rowsAhead: 5 } });
  store.flush();

  const reloaded = new LayoutStore(file).load();
  const layout = reloaded.activeLayout;
  assert.equal(layout.name, 'GT3 race');
  assert.deepEqual(layout.activation, { cars: ['ks_ferrari_488_gt3'], sessions: ['race'] });
  assert.deepEqual(layout.overlays.relative,
    { enabled: true, x: 900, y: 40, scale: 1.25, opacity: 1, settings: { rowsAhead: 5, rowsBehind: 3 } });
});

test('clamps out-of-range values instead of storing them', (t) => {
  const store = new LayoutStore(tempFile(t)).load();
  const id = store.activeLayout.id;
  store.updateOverlay(id, 'relative', {
    scale: 99, opacity: -1, x: 'left', settings: { rowsAhead: 500, rowsBehind: 2.6 },
  });
  const overlay = store.activeLayout.overlays.relative;
  assert.equal(overlay.scale, 2.5);
  assert.equal(overlay.opacity, 0.2);
  assert.equal(overlay.x, 48, 'non-numeric position falls back to the default');
  assert.deepEqual(overlay.settings, { rowsAhead: 8, rowsBehind: 3 });
  assert.equal(store.updateOverlay(id, 'no-such-overlay', { scale: 1 }), false);
});

test('repairs a damaged or hand-edited file', (t) => {
  const file = tempFile(t);
  fs.writeFileSync(file, JSON.stringify({
    activeLayoutId: 'ghost',
    layouts: [
      null,
      { id: 'a', name: '  Mine  ', activation: { cars: ['x', 'x', 7], sessions: ['race', 'karaoke'] },
        overlays: { relative: { enabled: 'yes', scale: 'big' } } },
      { id: 'a', name: 'duplicate id' },
    ],
  }));
  const store = new LayoutStore(file).load();
  assert.equal(store.layouts.length, 1);
  const layout = store.activeLayout;
  assert.equal(layout.id, 'a');
  assert.equal(layout.name, 'Mine');
  assert.deepEqual(layout.activation, { cars: ['x'], sessions: ['race'] });
  assert.equal(layout.overlays.relative.enabled, true);
  assert.equal(layout.overlays.relative.scale, 1);
});

test('keeps an unreadable file aside rather than overwriting it', (t) => {
  const file = tempFile(t);
  fs.writeFileSync(file, '{ not json');
  const store = new LayoutStore(file).load();
  assert.equal(store.activeLayout.name, 'Default');
  const kept = fs.readdirSync(path.dirname(file)).filter((name) => name.includes('.corrupt-'));
  assert.equal(kept.length, 1);
});

test('duplicating copies overlays but not activation rules', (t) => {
  const store = new LayoutStore(tempFile(t)).load();
  const source = store.activeLayout.id;
  store.setActivation(source, { cars: ['car_a'], sessions: [] });
  store.updateOverlay(source, 'relative', { scale: 1.5 });
  const copy = store.createLayout('Copy', source);
  assert.equal(store.activeLayout.id, copy);
  assert.equal(store.activeLayout.overlays.relative.scale, 1.5);
  assert.deepEqual(store.activeLayout.activation, { cars: [], sessions: [] });

  store.updateOverlay(copy, 'relative', { scale: 0.8 });
  assert.equal(store.layouts.find((l) => l.id === source).overlays.relative.scale, 1.5,
    'the copy is independent of its source');
});

test('never deletes the last layout and reassigns the active one', (t) => {
  const store = new LayoutStore(tempFile(t)).load();
  const first = store.activeLayout.id;
  assert.equal(store.deleteLayout(first), false);

  const second = store.createLayout('Second');
  assert.equal(store.deleteLayout(second), true);
  assert.equal(store.activeLayout.id, first);
});

test('emits change on every mutation', (t) => {
  const store = new LayoutStore(tempFile(t)).load();
  let changes = 0;
  store.on('change', () => { changes += 1; });
  store.renameLayout(store.activeLayout.id, 'Renamed');
  store.setAutoSwitch(false);
  assert.equal(changes, 2);
  assert.equal(store.renameLayout(store.activeLayout.id, '   '), false, 'blank names are refused');
  store.flush();
});

// -- auto switch ---------------------------------------------------------------

const layout = (id, cars = [], sessions = []) => ({ id, activation: { cars, sessions } });

test('a layout naming the car beats one naming only the session', () => {
  const layouts = [
    layout('general'),
    layout('race', [], ['race']),
    layout('gt3', ['ks_ferrari_488_gt3']),
    layout('gt3-race', ['ks_ferrari_488_gt3'], ['race']),
  ];
  const pick = (carModel, sessionType) => pickLayout(layouts, { carModel, sessionType }, 'general');
  assert.equal(pick('ks_ferrari_488_gt3', 'race'), 'gt3-race');
  assert.equal(pick('ks_ferrari_488_gt3', 'practice'), 'gt3');
  assert.equal(pick('lotus_exos_125', 'race'), 'race');
  assert.equal(pick('lotus_exos_125', 'practice'), 'general');
});

test('keeps the current layout when it ties for the best match', () => {
  const layouts = [layout('a'), layout('b')];
  assert.equal(pickLayout(layouts, { carModel: 'x', sessionType: 'race' }, 'b'), 'b');
  assert.equal(pickLayout(layouts, { carModel: 'x', sessionType: 'race' }, 'gone'), 'a');
});

test('returns null when every layout is restricted to something else', () => {
  const layouts = [layout('only-drift', [], ['drift'])];
  assert.equal(pickLayout(layouts, { carModel: 'x', sessionType: 'race' }, 'only-drift'), null);
});
