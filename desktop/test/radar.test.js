'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { Radar } = require('../src/main/core/radar');

const car = (id, x, z, extra = {}) => ({ id, x, z, spline: 0, inPitBox: false, ...extra });
const snapshot = (cars, focusedCarId = 0) => ({ focusedCarId, cars });

/**
 * Drives every car along `heading` (a unit vector) for a few metres so the
 * radar learns which way they face, then returns the view.
 */
function driven(start, heading, focusedCarId = 0) {
  const radar = new Radar();
  let cars;
  for (let step = 0; step <= 6; step++) {
    cars = start.map((c) => ({ ...c, x: c.x + heading[0] * step, z: c.z + heading[1] * step }));
    radar.update(cars);
  }
  return radar.view(snapshot(cars, focusedCarId));
}

const find = (view, id) => view.cars.find((c) => c.id === id);

test('knows nothing until the focused car has moved', () => {
  const radar = new Radar();
  const cars = [car(0, 0, 0), car(1, 3, 0)];
  radar.update(cars);
  assert.deepEqual(radar.view(snapshot(cars)), { ready: false, left: false, right: false, cars: [] });
});

test('places cars in the focused car\'s own frame', () => {
  // Seen from above the game's world has +x to the right and +z down the
  // screen. Heading "up the screen" is (0, -1): +x is then on our right.
  const up = driven([
    car(0, 0, 0),
    car(1, 3, 0), // right
    car(2, -3, 0), // left
    car(3, 0, -8), // ahead
    car(4, 0, 8), // behind
  ], [0, -1]);
  assert.deepEqual([find(up, 1).side, find(up, 1).ahead], [3, 0]);
  assert.deepEqual([find(up, 2).side, find(up, 2).ahead], [-3, 0]);
  assert.deepEqual([find(up, 3).side, find(up, 3).ahead], [0, 8]);
  assert.deepEqual([find(up, 4).side, find(up, 4).ahead], [0, -8]);

  // Heading along +x (to the right of the screen): our right is now +z.
  const right = driven([car(0, 0, 0), car(1, 0, 3), car(2, 8, 0)], [1, 0]);
  assert.deepEqual([find(right, 1).side, find(right, 1).ahead], [3, 0]);
  assert.deepEqual([find(right, 2).side, find(right, 2).ahead], [0, 8]);
});

test('warns on the side a car is alongside, not for cars ahead or far away', () => {
  const view = driven([
    car(0, 0, 0),
    car(1, -2.5, 1), // alongside on the left
    car(2, 0.3, 7), // ahead in our lane
    car(3, 4, -9), // behind and to the right
    car(4, 30, 0), // out of range
  ], [0, -1]);
  assert.equal(view.left, true);
  assert.equal(view.right, false);
  assert.equal(find(view, 1).alongside, true);
  assert.equal(find(view, 2).alongside, false);
  assert.equal(find(view, 3).alongside, false);
  assert.equal(find(view, 4), undefined);
});

test('shows which way other cars point relative to ours', () => {
  const radar = new Radar();
  let cars;
  for (let step = 0; step <= 6; step++) {
    cars = [
      car(0, 0, -step), // we drive up the screen
      car(1, 4 + step, -3), // this one drives to the right: 90 degrees clockwise of us
    ];
    radar.update(cars);
  }
  assert.equal(find(radar.view(snapshot(cars)), 1) === undefined, true, 'it has driven out of range');

  const close = new Radar();
  for (let step = 0; step <= 3; step++) {
    cars = [car(0, 0, -step), car(1, 2 + step, -3)];
    close.update(cars);
  }
  assert.equal(find(close.view(snapshot(cars)), 1).angle, 90);
});

test('ignores cars parked in their pit box and forgets headings after a teleport', () => {
  const view = driven([car(0, 0, 0), car(1, 3, 0, { inPitBox: true })], [0, -1]);
  assert.deepEqual(view.cars, []);

  const radar = new Radar();
  for (let step = 0; step <= 3; step++) radar.update([car(0, 0, -step)]);
  radar.update([car(0, 500, 500)]); // back to the pits
  assert.equal(radar.view(snapshot([car(0, 500, 500), car(1, 503, 500)])).ready, false);
});

test('uses the direction of the track until the car has moved', () => {
  const radar = new Radar();
  const cars = [car(0, 0, 0), car(1, 3, 0)];
  radar.update(cars);
  const view = radar.view(snapshot(cars), () => [0, -1]);
  assert.equal(view.ready, true);
  assert.equal(view.right, true);
  assert.equal(find(view, 1).angle, 0);
});
