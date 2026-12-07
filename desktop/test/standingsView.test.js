'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { GapTracker } = require('../src/main/core/gapTracker');
const { buildStandings, pickRows } = require('../src/main/core/standingsView');

function car(id, spline, extra = {}) {
  return {
    id, spline, speedMs: 50, lapCount: 3, lastLapMs: 100000, bestLapMs: 99000 + id * 100,
    realtimePos: id, leaderboardPos: id + 1, driver: `Driver ${id}`, model: 'car',
    connected: true, inPitLane: false, inPitBox: false, finished: false, ...extra,
  };
}

function snapshot(cars, { type = 'race', focusedCarId = 0, time = 100, trackLength = 5000 } = {}) {
  return {
    time, focusedCarId, cars,
    session: { type, flag: 'none', track: 'monza', timeLeftMs: -1, totalLaps: 10, completedLaps: 3, trackLength },
  };
}

test('race: rows follow the game order, with the leader first', () => {
  const cars = [car(2, 0.40), car(0, 0.50), car(1, 0.45)];
  const model = buildStandings(snapshot(cars, { focusedCarId: 1 }), new GapTracker());
  assert.deepEqual(model.rows.map((row) => row.carId), [0, 1, 2]);
  assert.deepEqual(model.rows.map((row) => row.position), [1, 2, 3]);
  assert.deepEqual(model.rows[0], { ...model.rows[0], gap: 0, laps: 0, isFocus: false });
  assert.equal(model.rows[1].isFocus, true);
  assert.equal(model.total, 3);
});

test('race: gap to the leader is estimated from distance until there is timing history', () => {
  const cars = [car(0, 0.50), car(1, 0.48)]; // 2% of 5000 m behind at 50 m/s = 2 s
  const row = buildStandings(snapshot(cars), new GapTracker()).rows[1];
  assert.equal(row.estimated, true);
  assert.ok(Math.abs(row.gap - 2) < 1e-6, String(row.gap));
});

test('race: gap to the leader is measured once the leader has been tracked', () => {
  const tracker = new GapTracker();
  // Both lap in 100 s; car 1 runs 3 s (3% of a lap) behind car 0.
  let last;
  for (let i = 0; i <= 600; i++) {
    const t = i / 30;
    last = snapshot([car(0, (0.10 + t / 100) % 1), car(1, (0.07 + t / 100) % 1)], { time: t });
    tracker.update(last.cars, t);
  }
  const row = buildStandings(last, tracker).rows[1];
  assert.equal(row.estimated, false);
  assert.ok(Math.abs(row.gap - 3) < 0.05, String(row.gap));
});

test('race: lapped cars show laps down, also when just ahead of the leader on the road', () => {
  const cars = [
    car(0, 0.50, { lapCount: 5 }),
    car(1, 0.52, { lapCount: 4 }), // not yet lapped: almost a full lap behind
    car(2, 0.48, { lapCount: 4 }), // lapped once
    car(3, 0.999, { lapCount: 0, inPitBox: true, inPitLane: true, speedMs: 0 }), // retired at the start
  ];
  const rows = buildStandings(snapshot(cars), new GapTracker()).rows;
  assert.equal(rows[1].laps, 0);
  assert.equal(rows[2].laps, 1);
  assert.equal(rows[2].gap, null);
  assert.ok(rows[3].laps >= 4, String(rows[3].laps));
  assert.equal(rows[3].inPit, true);
});

test('race: nobody is a lap down on the first lap, on either side of the start line', () => {
  // The game's lap counter is 0 for the whole first lap.
  const cars = [car(0, 0.01, { lapCount: 0 }), car(1, 0.99, { lapCount: 0 })];
  const rows = buildStandings(snapshot(cars), new GapTracker()).rows;
  assert.equal(rows[1].laps, 0);
  assert.ok(rows[1].gap > 0 && rows[1].gap < 5, String(rows[1].gap));
});

test('other sessions: ranked by best lap, gap is the difference to the fastest', () => {
  const cars = [
    car(0, 0.5, { bestLapMs: 101500 }),
    car(1, 0.2, { bestLapMs: 100000 }),
    car(2, 0.9, { bestLapMs: 0 }), // no time yet
  ];
  const rows = buildStandings(snapshot(cars, { type: 'qualify' }), new GapTracker()).rows;
  assert.deepEqual(rows.map((row) => row.carId), [1, 0, 2]);
  assert.equal(rows[0].gap, 0);
  assert.equal(rows[0].isFastest, true);
  assert.equal(rows[1].gap, 1.5);
  assert.equal(rows[1].isFastest, false);
  assert.equal(rows[2].gap, null);
});

test('a field that does not fit shows the leaders, then the cars around you', () => {
  const all = Array.from({ length: 20 }, (_, i) => ({ position: i + 1, separated: false }));
  const positions = (focusIndex, rows) => pickRows(all, focusIndex, rows).map((row) => row.position);

  assert.deepEqual(positions(0, 8), [1, 2, 3, 4, 5, 6, 7, 8], 'near the front: simply the top of the order');
  assert.deepEqual(positions(11, 8), [1, 2, 3, 10, 11, 12, 13, 14], 'mid-field: you are in the window');
  assert.deepEqual(positions(19, 8), [1, 2, 3, 16, 17, 18, 19, 20], 'last: the window stops at the end');
  assert.equal(pickRows(all, 11, 8)[3].separated, true, 'the jump in the order is marked');
  assert.equal(pickRows(all, 11, 8)[4].separated, false);
  assert.equal(pickRows(all, 5, 30).length, 20, 'a field that fits is shown whole');
  assert.ok(pickRows(all, 15, 3).some((row) => row.position === 16), 'you are shown even in a tiny overlay');
});
