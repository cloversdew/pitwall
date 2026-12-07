'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { GapTracker } = require('../src/main/core/gapTracker');

const LAP_SECONDS = 100;
const DT = 1 / 30;

/** Runs cars at constant pace; `offsets` are start positions (lap fraction). */
function simulate(tracker, offsets, seconds, { from = 0, pace = () => 1 } = {}) {
  const splines = offsets.slice();
  let time = from;
  const steps = Math.round(seconds / DT);
  for (let i = 0; i <= steps; i++) {
    tracker.update(splines.map((spline, id) => ({ id, spline: spline % 1 })), time);
    if (i === steps) break;
    for (let id = 0; id < splines.length; id++) splines[id] += (pace(id) / LAP_SECONDS) * DT;
    time += DT;
  }
  return { splines: splines.map((s) => s % 1), time };
}

test('measures the time gap between two cars at the same pace', () => {
  const tracker = new GapTracker();
  // Car 0 starts 2% of a lap (2.0 s) ahead of car 1.
  const { splines, time } = simulate(tracker, [0.12, 0.10], 20);
  const gap = tracker.timeSince(0, splines[1], time);
  assert.ok(Math.abs(gap - 2.0) < 0.02, `expected ~2.0 s, got ${gap}`);
});

test('resolves gaps smaller than one track slice', () => {
  const tracker = new GapTracker();
  // 0.05% of a lap = 0.05 s; one slice at 512 buckets is ~0.195 s.
  const { splines, time } = simulate(tracker, [0.5005, 0.5], 10);
  const gap = tracker.timeSince(0, splines[1], time);
  assert.ok(Math.abs(gap - 0.05) < 0.02, `expected ~0.05 s, got ${gap}`);
});

test('works across the start/finish line', () => {
  const tracker = new GapTracker();
  const { splines, time } = simulate(tracker, [0.97, 0.94], 5); // car 0 crosses the line
  assert.ok(splines[0] < 0.1 && splines[1] > 0.9);
  const gap = tracker.timeSince(0, splines[1], time);
  assert.ok(Math.abs(gap - 3.0) < 0.02, `expected ~3.0 s, got ${gap}`);
});

test('follows the real gap when the car ahead slows down', () => {
  const tracker = new GapTracker();
  const first = simulate(tracker, [0.12, 0.10], 10);
  // Car 0 now runs at half pace for 2 s: car 1 closes 1 s of track time.
  const { splines, time } = simulate(tracker, first.splines, 2,
    { from: first.time, pace: (id) => (id === 0 ? 0.5 : 1) });
  const gap = tracker.timeSince(0, splines[1], time);
  // Car 1 is 1% of a lap behind; car 0 covered that last 1% at half pace.
  assert.ok(Math.abs(gap - 2.0) < 0.05, `expected ~2.0 s, got ${gap}`);
});

test('returns null where there is no history', () => {
  const tracker = new GapTracker();
  assert.equal(tracker.timeSince(0, 0.5, 0), null, 'unknown car');
  simulate(tracker, [0.5], 1);
  assert.equal(tracker.timeSince(0, 0.2, 1), null, 'part of the track not yet driven');
});

test('discards history after a teleport to the pits', () => {
  const tracker = new GapTracker();
  const { time } = simulate(tracker, [0.3], 10); // drove 0.30 -> 0.40
  assert.notEqual(tracker.timeSince(0, 0.35, time), null);

  tracker.update([{ id: 0, spline: 0.9 }], time + DT);
  assert.equal(tracker.timeSince(0, 0.35, time + DT), null);
});

test('discards history when a restart moves the car back to the grid', () => {
  const tracker = new GapTracker();
  const { time } = simulate(tracker, [0.3], 10); // drove 0.30 -> 0.40
  tracker.update([{ id: 0, spline: 0.985 }], time + DT); // 0.415 of a lap "backwards"
  assert.equal(tracker.timeSince(0, 0.35, time + DT), null);
});

test('cars parked on the grid have no measured gap', () => {
  const tracker = new GapTracker();
  // Two cars drive, then a restart drops them onto grid slots a few metres
  // apart (same track slice), where they wait for the lights.
  let { time } = simulate(tracker, [0.32, 0.30], 10);
  for (let i = 0; i < 150; i++) {
    time += DT;
    tracker.update([{ id: 0, spline: 0.9892 }, { id: 1, spline: 0.9880 }], time);
  }
  assert.equal(tracker.timeSince(0, 0.9880, time), null);
});

test('a short but impossibly fast hop is a teleport', () => {
  const tracker = new GapTracker();
  let { time } = simulate(tracker, [0.90], 2); // ends at 0.92
  time += DT;
  tracker.update([{ id: 0, spline: 0.985 }], time); // 6.5% of a lap in one frame
  assert.equal(tracker.timeSince(0, 0.95, time), null, 'no stamps for the skipped stretch');
  assert.equal(tracker.timeSince(0, 0.91, time), null, 'earlier history dropped as well');
});

test('keeps history when a car rolls backwards', () => {
  const tracker = new GapTracker();
  const { time } = simulate(tracker, [0.3], 10);
  tracker.update([{ id: 0, spline: 0.399 }], time + DT); // a touch backwards
  assert.notEqual(tracker.timeSince(0, 0.35, time + DT), null);
});

test('forgets cars that left and resets when the clock restarts', () => {
  const tracker = new GapTracker();
  const { time } = simulate(tracker, [0.3, 0.2], 5);
  tracker.update([{ id: 0, spline: 0.36 }], time + DT);
  assert.equal(tracker.timeSince(1, 0.22, time + DT), null, 'car 1 disconnected');

  tracker.update([{ id: 0, spline: 0.36 }], 0); // new session: clock back to zero
  assert.equal(tracker.timeSince(0, 0.32, 0), null);
});

test('tolerates junk positions', () => {
  const tracker = new GapTracker();
  assert.doesNotThrow(() => {
    tracker.update([{ id: 0, spline: NaN }, { id: 1, spline: 1 }, { id: 2, spline: -0.2 }], 0);
    tracker.update([{ id: 0, spline: Infinity }, { id: 1, spline: 1.5 }, { id: 2, spline: -3 }], 1);
  });
});
