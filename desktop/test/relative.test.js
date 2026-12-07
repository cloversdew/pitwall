'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { GapTracker } = require('../src/main/core/gapTracker');
const { buildRelative, relativeSpline } = require('../src/main/core/relative');
const { computePositions } = require('../src/main/core/standings');

function car(id, spline, extra = {}) {
  return {
    id, spline, speedMs: 50, lapCount: 3, lastLapMs: 100000, bestLapMs: 99000,
    realtimePos: id, leaderboardPos: id + 1, driver: `Driver ${id}`, model: 'car',
    connected: true, inPitLane: false, inPitBox: false, ...extra,
  };
}

function snapshot(cars, { type = 'race', focusedCarId = 0, time = 100, trackLength = 5000 } = {}) {
  return {
    time,
    focusedCarId,
    cars,
    session: { type, flag: 'none', track: 'monza', timeLeftMs: -1, totalLaps: 10, completedLaps: 3, trackLength },
  };
}

test('relativeSpline wraps around the start/finish line', () => {
  assert.ok(Math.abs(relativeSpline(0.02, 0.98) - 0.04) < 1e-9);
  assert.ok(Math.abs(relativeSpline(0.98, 0.02) + 0.04) < 1e-9);
  assert.equal(relativeSpline(0.5, 0.0), 0.5);
  assert.equal(relativeSpline(0.3, 0.3), 0);
});

test('orders rows by track position with the focused car in the middle', () => {
  const cars = [
    car(0, 0.50),
    car(1, 0.52), car(2, 0.51), car(3, 0.60), // ahead
    car(4, 0.49), car(5, 0.45), // behind
    car(6, 0.98), // almost half a lap ahead
  ];
  const model = buildRelative(snapshot(cars), new GapTracker(), { rowsAhead: 2, rowsBehind: 2 });
  assert.deepEqual(model.rows.map((row) => row.carId), [1, 2, 0, 4, 5]);
  assert.equal(model.rows[2].isFocus, true);
  assert.equal(model.rows[2].gap, 0);
});

test('gives unused rows to the other side instead of leaving them blank', () => {
  // Second on the road in a bunched field: one car ahead, six behind.
  const cars = [
    car(0, 0.500), car(1, 0.504),
    car(2, 0.498), car(3, 0.494), car(4, 0.491), car(5, 0.484), car(6, 0.482), car(7, 0.478),
  ];
  const nearFront = buildRelative(snapshot(cars), new GapTracker(), { rowsAhead: 3, rowsBehind: 3 });
  assert.deepEqual(nearFront.rows.map((row) => row.carId), [1, 0, 2, 3, 4, 5, 6],
    'two spare "ahead" rows show two more cars behind');

  // Last on the road: the mirror image.
  const atBack = buildRelative(snapshot(cars, { focusedCarId: 7 }), new GapTracker(),
    { rowsAhead: 3, rowsBehind: 3 });
  assert.deepEqual(atBack.rows.map((row) => row.carId), [0, 2, 3, 4, 5, 6, 7]);

  // A field smaller than the overlay simply shows everyone, once.
  const small = buildRelative(snapshot(cars.slice(0, 3)), new GapTracker(), { rowsAhead: 3, rowsBehind: 3 });
  assert.deepEqual(small.rows.map((row) => row.carId), [1, 0, 2]);
});

test('leaves out cars parked in their pit box, but keeps their classification', () => {
  const cars = [
    car(0, 0.50, { realtimePos: 0 }),
    car(1, 0.51, { realtimePos: 3, inPitBox: true, inPitLane: true, speedMs: 0 }), // retired
    car(2, 0.52, { realtimePos: 1, inPitLane: true }), // driving down the pit lane
    car(3, 0.49, { realtimePos: 2, speedMs: 0 }), // stopped out on the circuit
  ];
  const model = buildRelative(snapshot(cars), new GapTracker());
  assert.deepEqual(model.rows.map((row) => row.carId), [2, 0, 3]);
  assert.equal(model.rows[0].inPit, true, 'pit-lane traffic is still tagged');
  // The parked car still counts in the standings: car 3 is third, behind car 2 and us.
  assert.equal(model.rows[2].position, 3);

  // The focused car is always shown, even from its own pit box, and the
  // freed row goes to the next car on track.
  const fromBox = buildRelative(
    snapshot([car(0, 0.50, { inPitBox: true }), car(1, 0.51, { inPitBox: true }), car(2, 0.52), car(3, 0.49)]),
    new GapTracker(), { rowsAhead: 1, rowsBehind: 1 });
  assert.deepEqual(fromBox.rows.map((row) => row.carId), [2, 0, 3]);
});

test('finds neighbours across the start/finish line', () => {
  const cars = [car(0, 0.99), car(1, 0.01), car(2, 0.97)];
  const model = buildRelative(snapshot(cars), new GapTracker());
  assert.deepEqual(model.rows.map((row) => row.carId), [1, 0, 2]);
});

test('uses measured gaps: positive ahead, negative behind', () => {
  const tracker = new GapTracker();
  // Everyone laps in 100 s; car 1 is 1.5 s ahead of car 0, car 2 is 3 s behind.
  const start = [0.300, 0.315, 0.270];
  let time = 0;
  let cars;
  for (let i = 0; i <= 600; i++) {
    cars = start.map((s, id) => car(id, (s + time / 100) % 1));
    tracker.update(cars, time);
    if (i < 600) time += 1 / 30;
  }
  const model = buildRelative(snapshot(cars, { time }), tracker);
  const [ahead, , behind] = model.rows;
  assert.equal(ahead.carId, 1);
  assert.equal(ahead.estimated, false);
  assert.ok(Math.abs(ahead.gap - 1.5) < 0.03, `ahead gap ${ahead.gap}`);
  assert.equal(behind.carId, 2);
  assert.ok(Math.abs(behind.gap + 3.0) < 0.03, `behind gap ${behind.gap}`);
});

test('falls back to distance over speed without history, and says so', () => {
  const cars = [car(0, 0.50, { speedMs: 50 }), car(1, 0.51, { speedMs: 40 }), car(2, 0.48, { speedMs: 25 })];
  const model = buildRelative(snapshot(cars, { trackLength: 5000 }), new GapTracker());
  const [ahead, , behind] = model.rows;
  // 1% of 5000 m = 50 m, covered by the trailing car (the focus, 50 m/s).
  assert.equal(ahead.estimated, true);
  assert.ok(Math.abs(ahead.gap - 1.0) < 1e-6);
  // 2% = 100 m, covered by the trailing car (car 2 at 25 m/s).
  assert.ok(Math.abs(behind.gap + 4.0) < 1e-6);
});

test('does not produce absurd estimates for stationary cars or unknown tracks', () => {
  const cars = [car(0, 0.50, { speedMs: 0 }), car(1, 0.51, { speedMs: 0 })];
  const stopped = buildRelative(snapshot(cars, { trackLength: 5000 }), new GapTracker());
  // 50 m at the 20 m/s floor is 2.5 s; without the floor it would be infinite.
  assert.ok(Math.abs(stopped.rows[0].gap - 2.5) < 1e-6, 'uses a minimum reference speed');

  const unknownTrack = buildRelative(snapshot(cars, { trackLength: 0 }), new GapTracker());
  assert.equal(unknownTrack.rows[0].gap, null);
});

test('marks cars that are a lap up or a lap down in a race', () => {
  const cars = [
    car(0, 0.50, { lapCount: 5, realtimePos: 1 }),
    car(1, 0.52, { lapCount: 6, realtimePos: 0 }), // leader, about to lap us
    car(2, 0.48, { lapCount: 4, realtimePos: 2 }), // backmarker
    car(3, 0.51, { lapCount: 5, realtimePos: 3 }), // same lap
  ];
  const model = buildRelative(snapshot(cars), new GapTracker());
  const byId = Object.fromEntries(model.rows.map((row) => [row.carId, row]));
  assert.equal(byId[1].lapDelta, 1);
  assert.equal(byId[2].lapDelta, -1);
  assert.equal(byId[3].lapDelta, 0);
});

test('ignores lap counters that contradict the classification (race start)', () => {
  // Just after the start: car 1 has not crossed the line yet, so it looks
  // a lap "ahead" by the raw numbers although it is classified behind.
  const cars = [
    car(0, 0.002, { lapCount: 0, realtimePos: 0 }),
    car(1, 0.998, { lapCount: 0, realtimePos: 1 }),
  ];
  const model = buildRelative(snapshot(cars), new GapTracker());
  assert.equal(model.rows.find((row) => row.carId === 1).lapDelta, 0);
});

test('never reports lap differences outside a race', () => {
  const cars = [car(0, 0.5, { lapCount: 9 }), car(1, 0.52, { lapCount: 2 })];
  const model = buildRelative(snapshot(cars, { type: 'practice' }), new GapTracker());
  assert.equal(model.rows[0].lapDelta, 0);
});

test('follows the focused car and copes with an empty field', () => {
  const cars = [car(0, 0.2), car(1, 0.5), car(2, 0.52)];
  const model = buildRelative(snapshot(cars, { focusedCarId: 1 }), new GapTracker());
  assert.equal(model.rows.find((row) => row.isFocus).carId, 1);

  const empty = buildRelative(snapshot([]), new GapTracker());
  assert.deepEqual(empty.rows, []);
  assert.equal(empty.session.type, 'race');
});

test('race positions follow the game order; other sessions rank by best lap', () => {
  const cars = [
    car(0, 0.1, { realtimePos: 2, bestLapMs: 90000 }),
    car(1, 0.2, { realtimePos: 0, bestLapMs: 0 }),
    car(2, 0.3, { realtimePos: 1, bestLapMs: 91000 }),
  ];
  const race = computePositions(cars, 'race');
  assert.deepEqual([race.get(0), race.get(1), race.get(2)], [3, 1, 2]);

  const qualifying = computePositions(cars, 'qualify');
  assert.deepEqual([qualifying.get(0), qualifying.get(1), qualifying.get(2)], [1, 3, 2],
    'cars without a lap time go last');
});

test('race positions fall back to distance when the game gives no order', () => {
  const cars = [
    car(0, 0.5, { realtimePos: -1, lapCount: 2 }),
    car(1, 0.1, { realtimePos: -1, lapCount: 3 }),
  ];
  const positions = computePositions(cars, 'race');
  assert.equal(positions.get(1), 1);
  assert.equal(positions.get(0), 2);
});
