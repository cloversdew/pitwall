'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { FuelTracker } = require('../src/main/core/fuel');

/** Drives the tracker like the game would: 100 s laps sampled at 10 Hz. */
function drive(tracker, state, laps, { perLap = 3, totalLaps = 10, type = 'race', pitOnLap = -1 } = {}) {
  let view;
  const steps = Math.round(laps * 1000);
  for (let i = 0; i < steps; i++) {
    state.spline += 0.001;
    state.fuel -= perLap * 0.001;
    if (state.spline >= 1) {
      state.spline -= 1;
      // Like the game: crossing the line from the grid does not count a lap.
      if (state.onGrid) state.onGrid = false;
      else state.lapCount += 1;
    }
    const inPit = state.lapCount === pitOnLap && state.spline > 0.9;
    view = tracker.update({
      focusedCarId: 0,
      cars: [{
        id: 0, spline: state.spline, lapCount: state.lapCount, bestLapMs: 100000, lastLapMs: 100000,
        inPitLane: inPit, inPitBox: false,
      }],
      player: { fuel: state.fuel, maxFuel: 100 },
      session: { type, totalLaps, timeLeftMs: state.timeLeftMs === undefined ? -1 : state.timeLeftMs },
    });
  }
  return view;
}

const near = (actual, expected, tolerance = 0.02) =>
  assert.ok(Math.abs(actual - expected) <= tolerance, `${actual} is not within ${tolerance} of ${expected}`);

test('shows nothing for a car without a fuel tank reading', () => {
  const view = new FuelTracker().update({
    focusedCarId: 0, cars: [{ id: 0, spline: 0.1, lapCount: 0 }], player: { fuel: 0, maxFuel: 0 },
    session: { type: 'race', totalLaps: 5, timeLeftMs: -1 },
  });
  assert.equal(view.available, false);
});

test('estimates consumption during the first lap, then measures whole laps', () => {
  const tracker = new FuelTracker();
  const state = { spline: 0.05, lapCount: 0, fuel: 50 };

  assert.equal(drive(tracker, state, 0.1).perLap, null, 'too little driven to say anything');

  const early = drive(tracker, state, 0.4);
  assert.equal(early.estimated, true);
  near(early.perLap, 3);

  // The lap in progress when tracking began is not a whole lap: still estimated.
  assert.equal(drive(tracker, state, 0.6).estimated, true);

  const measured = drive(tracker, state, 1);
  assert.equal(measured.estimated, false);
  near(measured.perLap, 3);
  near(measured.lastLap, 3);
  near(measured.lapsOfFuel, measured.fuel / 3);
});

test('works out what a lap race still needs', () => {
  const tracker = new FuelTracker();
  const state = { spline: 0.05, lapCount: 0, fuel: 20 };
  const view = drive(tracker, state, 2.5, { totalLaps: 10 }); // now at lap 2.55
  near(view.lapsToGo, 7.45);
  near(view.toFinish, 22.35, 0.1);
  near(view.margin, view.fuel - 22.35, 0.1);
  assert.ok(view.margin < 0, 'not enough fuel: the margin is what must be added');
});

test('a lap race counts the lap not yet started when on the grid behind the line', () => {
  const tracker = new FuelTracker();
  const state = { spline: 0.985, lapCount: 0, fuel: 40, onGrid: true };
  near(drive(tracker, state, 0.005, { totalLaps: 5 }).lapsToGo, 5.01);
  // Across the line the game still reports lap 0; the distance left carries on smoothly.
  near(drive(tracker, state, 0.03, { totalLaps: 5 }).lapsToGo, 4.98);
  // The early estimate works across the line too, where lap count + position jumps back.
  const early = drive(tracker, state, 0.3, { totalLaps: 5 });
  assert.equal(early.estimated, true);
  near(early.perLap, 3);
  // Lap 1 is measured as a whole lap even though the game never counted its start.
  const afterLapOne = drive(tracker, state, 1);
  assert.equal(afterLapOne.estimated, false);
  near(afterLapOne.lastLap, 3);
});

test('a timed race needs the laps that fit in the time left, finishing the last one', () => {
  const tracker = new FuelTracker();
  const state = { spline: 0.0, lapCount: 0, fuel: 60, timeLeftMs: 230000 };
  const view = drive(tracker, state, 0.5, { totalLaps: 0 }); // 230 s left at 100 s laps, half a lap in
  near(view.lapsToGo, 2.5); // ends during lap 3, which is completed
});

test('laps with a pit visit or a refuel do not count towards the average', () => {
  const tracker = new FuelTracker();
  const state = { spline: 0.05, lapCount: 0, fuel: 50 };
  drive(tracker, state, 2); // lap 1 measured at 3 L
  drive(tracker, state, 1, { perLap: 1.5, pitOnLap: 2 }); // lap 2 ends in the pit lane
  state.fuel += 30; // refuelled
  const view = drive(tracker, state, 1.2, { perLap: 3 }); // lap 3 started in the pits
  near(view.perLap, 3);
  near(view.lastLap, 3);
});

test('other sessions have no distance to plan for', () => {
  const view = drive(new FuelTracker(), { spline: 0.05, lapCount: 0, fuel: 50 }, 2.2, { type: 'practice' });
  near(view.perLap, 3);
  assert.equal(view.lapsToGo, null);
  assert.equal(view.margin, null);
});

test('starts again when the session restarts', () => {
  const tracker = new FuelTracker();
  const state = { spline: 0.05, lapCount: 0, fuel: 50 };
  drive(tracker, state, 2.2);
  const restarted = drive(tracker, { spline: 0.05, lapCount: 0, fuel: 50 }, 0.1);
  assert.equal(restarted.perLap, null);
  assert.equal(restarted.lastLap, null);
});
