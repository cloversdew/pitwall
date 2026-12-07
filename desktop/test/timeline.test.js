'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

// The module is served to overlay pages as an ES module.
const load = () => import(pathToFileURL(path.join(__dirname, '../src/renderer/shared/timeline.js')).href);
const near = (actual, expected, tolerance, message) =>
  assert.ok(Math.abs(actual - expected) <= tolerance, `${message || ''} expected ${expected}, got ${actual}`);

/** Feeds samples of a value moving at 1 unit per second, every `step` s, arriving `jitter(i)` ms late. */
function feed(timeline, { count, step, jitter = () => 0, start = 100 }) {
  for (let i = 0; i < count; i++) {
    const t = start + i * step;
    timeline.push(t, t, 5000 + i * step * 1000 + jitter(i));
  }
  return 5000 + (count - 1) * step * 1000; // local time of the last sample
}

test('draws a moment about one sample interval in the past, between two samples', async () => {
  const { Timeline, lerp } = await load();
  const timeline = new Timeline();
  const end = feed(timeline, { count: 60, step: 1 / 30 });
  const { a, b, k, time } = timeline.at(end);
  near(timeline.delay, 1 / 30 + 0.004, 0.001, 'delay');
  near(lerp(a, b, k), time, 1e-9, 'the blend is the value at the drawn moment');
  near(time, 100 + 59 / 30 - timeline.delay, 0.001, 'drawn moment');
});

test('moves evenly on every display frame although samples arrive unevenly', async () => {
  const { Timeline, lerp } = await load();
  const timeline = new Timeline();
  // 30 samples a second, each arriving up to 12 ms late.
  const jitter = (i) => [0, 12, 3, 9, 1, 7][i % 6];
  feed(timeline, { count: 90, step: 1 / 30, jitter });

  // Keep feeding while drawing at 144 frames a second.
  const steps = [];
  let previous = null;
  let next = 90;
  for (let frame = 0; frame < 288; frame++) {
    const now = 5000 + 89 * (1000 / 30) + frame * (1000 / 144);
    while (5000 + next * (1000 / 30) + jitter(next) <= now) {
      const t = 100 + next / 30;
      timeline.push(t, t, 5000 + next * (1000 / 30) + jitter(next));
      next += 1;
    }
    const { a, b, k } = timeline.at(now);
    const value = lerp(a, b, k);
    if (previous !== null) steps.push(value - previous);
    previous = value;
  }
  const ideal = 1 / 144;
  assert.ok(steps.every((step) => step > 0), 'never stands still or goes back');
  assert.ok(Math.max(...steps) < ideal * 1.5 && Math.min(...steps) > ideal * 0.5,
    `steps between ${Math.min(...steps)} and ${Math.max(...steps)}, ideal ${ideal}`);
});

test('holds the last sample while the game is paused and carries on after', async () => {
  const { Timeline } = await load();
  const timeline = new Timeline();
  const end = feed(timeline, { count: 30, step: 1 / 30 });
  const pausedAt = 100 + 29 / 30;

  // Paused for ten seconds: the clock stands still, values may still change.
  for (let i = 1; i <= 300; i++) timeline.push(pausedAt, 'paused', end + i * 33);
  assert.equal(timeline.at(end + 10000).b, 'paused');
  assert.equal(timeline.at(end + 10000).k, 1);
  timeline.next(end + 10000);
  assert.equal(timeline.next(end + 10007), null, 'nothing moved: no redraw');

  timeline.push(pausedAt + 1 / 30, 'running', end + 10033);
  const { a, b, k } = timeline.at(end + 10033 + 20);
  assert.deepEqual([a, b], ['paused', 'running'], 'glides on from the paused picture');
  assert.ok(k > 0 && k < 1, `part of the way there: ${k}`);
});

test('drops the history when the clock jumps', async () => {
  const { Timeline } = await load();
  const timeline = new Timeline({ keep: 5 });
  feed(timeline, { count: 30, step: 1 / 30 });
  timeline.push(3, 'new session', 9000);
  assert.equal(timeline.samples.length, 1);
  assert.equal(timeline.at(9000).b, 'new session');
});

test('keeps the history a trace needs, and no more', async () => {
  const { Timeline } = await load();
  const timeline = new Timeline({ keep: 2 });
  feed(timeline, { count: 300, step: 1 / 60 });
  const span = timeline.samples[timeline.samples.length - 1].t - timeline.samples[0].t;
  assert.ok(span >= 2 && span < 2.05, `kept ${span} s`);
});

test('a sample without a time is a fixed picture', async () => {
  const { Timeline, lerpAngle } = await load();
  const timeline = new Timeline();
  timeline.push(undefined, 'placeholder');
  assert.equal(timeline.at(123456).b, 'placeholder');
  assert.ok(timeline.next(1), 'drawn once');
  assert.equal(timeline.next(2), null);
  timeline.push(50, 'live', 1000);
  assert.equal(timeline.samples.length, 1, 'live data replaces it');

  assert.equal(lerpAngle(170, -170, 0.5), 180, 'angles blend the short way round');
});
