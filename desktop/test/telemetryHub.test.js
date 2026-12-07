'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TelemetryHub } = require('../src/main/telemetry/telemetryHub');

function frameWith(clock, x) {
  return {
    clock,
    focusedCar: 0,
    static: { track: 't', layout: '', trackLength: 5000, server: '', cars: [{ id: 0, driver: 'A', model: 'car' }] },
    cars: [{ id: 0, connected: true, x, z: 0, spline: x / 5000, lapTimeMs: Math.round(clock * 1000) }],
    player: { gas: 1 },
  };
}

function setup() {
  let frame = null;
  const hub = new TelemetryHub({
    plugin: { poll: () => ({ state: frame ? 'live' : 'waiting', frame }), close() {} },
    native: { poll: () => null, close() {} },
    demo: { step: () => ({ frame: null, native: null }), reset() {} },
  });
  const snapshots = [];
  hub.on('snapshot', (snapshot) => snapshots.push(snapshot));
  return { hub, snapshots, feed: (next) => { frame = next; hub.tick(); } };
}

test('emits a frame once, however often it is polled', () => {
  const { hub, snapshots, feed } = setup();
  feed(frameWith(1, 10));
  hub.tick();
  hub.tick();
  assert.equal(snapshots.length, 1);
  feed(frameWith(1.016, 10));
  assert.equal(snapshots.length, 2);
});

test('carsRev goes up only when the car table changed', () => {
  const { snapshots, feed } = setup();
  const table = frameWith(1, 10);
  feed(table);
  // A new game frame with new inputs but the same car table.
  feed({ ...table, clock: 1.016, cars: table.cars.map((car) => ({ ...car })) });
  feed(frameWith(1.033, 12));
  assert.deepEqual(snapshots.map((s) => s.carsRev), [1, 1, 2]);
});

test('starts again after telemetry stopped', () => {
  const { hub, snapshots, feed } = setup();
  const frame = frameWith(1, 10);
  feed(frame);
  feed(null);
  assert.equal(hub.state, 'waiting');
  feed(frame);
  assert.equal(snapshots.length, 2, 'the same frame is news again after a gap');
});
