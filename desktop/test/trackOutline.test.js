'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { TrackOutline, TrackStore } = require('../src/main/core/trackOutline');

const onTrack = (spline, extra = {}) => ({
  spline, x: 100 * Math.cos(spline * 2 * Math.PI), z: 100 * Math.sin(spline * 2 * Math.PI),
  speedMs: 40, inPitLane: false, inPitBox: false, ...extra,
});

function lap(outline, step = 0.001) {
  for (let s = 0; s < 1; s += step) outline.add([onTrack(s)]);
}

test('builds the outline from cars at speed and reports its progress', () => {
  const outline = new TrackOutline({ buckets: 100 });
  assert.equal(outline.coverage, 0);

  assert.equal(outline.add([onTrack(0.105)]), true);
  assert.equal(outline.add([onTrack(0.109)]), false, 'a slice keeps its first position');
  assert.deepEqual(outline.points[10], [79, 61.3]);
  assert.equal(outline.coverage, 0.01);
  assert.equal(outline.complete, false);

  lap(outline);
  assert.equal(outline.complete, true);
  assert.equal(outline.points.every(Boolean), true);
});

test('ignores cars that say nothing about the racing line', () => {
  const outline = new TrackOutline({ buckets: 100 });
  outline.add([
    onTrack(0.1, { inPitLane: true }),
    onTrack(0.2, { inPitBox: true }),
    onTrack(0.3, { speedMs: 1 }), // spun or parked
    onTrack(0.4, { x: NaN }),
    onTrack(1.2),
    { spline: 0.5 }, // no position at all
  ]);
  assert.equal(outline.coverage, 0);
  assert.equal(outline.revision, 0);
});

test('a saved outline is there again next time', (t) => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'sro-tracks-'));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  const store = new TrackStore(directory);

  assert.equal(store.load('imola', ''), null);
  const outline = new TrackOutline({ buckets: 64 });
  lap(outline);
  assert.equal(store.save('imola', '', outline), true);

  const loaded = store.load('imola', '');
  assert.equal(loaded.complete, true);
  assert.deepEqual(loaded.points, outline.points);
  assert.equal(store.load('imola', 'short'), null, 'layouts are separate tracks');
});

test('track names cannot address files outside the store', (t) => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'sro-tracks-'));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  const store = new TrackStore(path.join(directory, 'tracks'));
  const outline = new TrackOutline({ buckets: 64 });
  lap(outline);

  store.save('..\\..\\evil', '../up', outline);
  assert.deepEqual(fs.readdirSync(directory), ['tracks']);
  const files = fs.readdirSync(path.join(directory, 'tracks'));
  assert.equal(files.length, 1);
  assert.match(files[0], /^[a-z0-9_-]+\.json$/i);
});

test('rejects files that are not outlines', () => {
  assert.equal(TrackOutline.fromJSON(null), null);
  assert.equal(TrackOutline.fromJSON({ buckets: 4, points: [null, null, null, null] }), null);
  assert.equal(TrackOutline.fromJSON({ buckets: 64, points: [] }), null);
  const partial = TrackOutline.fromJSON({ buckets: 16, points: [[1, 2], 'x', [NaN, 0], ...new Array(13).fill(null)] });
  assert.equal(partial.coverage, 1 / 16);
});
