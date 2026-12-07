'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const { Pipeline } = require('../src/main/pipeline');

function setup() {
  const hub = new EventEmitter();
  hub.state = 'live';
  const published = [];
  const server = { publish: (topic, payload) => published.push({ topic, payload }) };
  const settings = { relative: { rowsAhead: 3, rowsBehind: 3 }, standings: { rows: 12 } };
  const pipeline = new Pipeline({ hub, server, getSettings: (id) => settings[id] });
  return { hub, published, pipeline };
}

/** Two cars lapping in 100 s, car 1 two seconds ahead of car 0. */
function snapshotAt(pluginTime, raceTime, status = 'live') {
  const car = (id, offset) => ({
    id, spline: (offset + raceTime / 100) % 1, speedMs: 50, lapCount: 0, lastLapMs: 0, bestLapMs: 0,
    realtimePos: 1 - id, leaderboardPos: 2 - id, driver: `D${id}`, model: 'car',
    connected: true, inPitLane: false, inPitBox: false,
  });
  return {
    time: pluginTime,
    focusedCarId: 0,
    cars: [car(0, 0.30), car(1, 0.32)],
    session: { type: 'race', status, flag: 'none', track: 't', timeLeftMs: -1, totalLaps: 5, completedLaps: 0, trackLength: 5000 },
  };
}

const lastRelative = (published) => published.filter((m) => m.topic === 'relative').pop().payload;

test('publishes the connection state and the relative', () => {
  const { hub, published } = setup();
  assert.deepEqual(published[0], { topic: 'status', payload: { state: 'live' } });

  hub.emit('snapshot', snapshotAt(0, 0));
  const relative = lastRelative(published);
  assert.deepEqual(relative.rows.map((row) => row.carId), [1, 0]);
  assert.equal(relative.session.type, 'race');
});

test('publishes a view model for every overlay', () => {
  const { hub, published, pipeline } = setup();
  const snapshot = snapshotAt(0, 0);
  snapshot.session.flag = 'yellow';
  snapshot.player = { gas: 0.5, brake: 0, clutch: 1, steerDeg: 12, gear: 3, rpm: 5000, speedMs: 50, fuel: 30, maxFuel: 60 };
  snapshot.cars.forEach((car, index) => Object.assign(car, { x: 10 * index, z: 5 }));
  hub.emit('snapshot', snapshot);

  const last = (topic) => published.filter((m) => m.topic === topic).pop().payload;
  assert.deepEqual(last('standings').rows.map((row) => row.carId), [1, 0]);
  assert.deepEqual(last('flags'), { flag: 'yellow' });
  assert.deepEqual(last('inputs'),
    { t: 0, throttle: 0.5, brake: 0, clutch: 0, steerDeg: 12, gear: 3, rpm: 5000, speedKmh: 180, ers: null });
  assert.equal(last('fuel').fuel, 30);
  assert.deepEqual(last('trackmap').cars.map((car) => [car.id, car.x, car.position, car.isFocus]),
    [[0, 0, 2, true], [1, 10, 1, false]]);
  assert.equal(last('trackmap-outline').complete, false);
  assert.equal(last('delta').delta, null, 'no best lap to compare with yet');
  assert.equal(last('tyres').available, false, 'no tyre data in this snapshot');
  assert.equal(last('radar').ready, false, 'nobody has moved yet');

  const later = {
    ...snapshot,
    time: 0.05,
    player: {
      ...snapshot.player,
      performanceMeter: -0.5,
      tyres: [1, 2, 3, 4].map((n) => ({ pressure: 26 + n, wear: 99, core: 80 + n, inner: 85, middle: 81, outer: 77 })),
    },
    cars: snapshot.cars.map((car) => ({ ...car, bestLapMs: 90000, x: car.x, z: car.z - 3 })),
  };
  hub.emit('snapshot', later);
  published.length = 0;
  pipeline.refresh(); // publish every topic now, whatever its rate
  assert.equal(last('delta').delta, -0.5);
  assert.deepEqual(last('tyres').wheels[0], { pressure: 27, wear: 99, core: 81, inner: 85, middle: 81, outer: 77 });
  // Both cars drove 3 m "up the screen"; car 1 is 10 m to the right of car 0: off the radar.
  assert.deepEqual(last('radar'), { t: 0.05, ready: true, left: false, right: false, cars: [] });

  // The flag is only sent again when it changes.
  const flagsSent = () => published.filter((m) => m.topic === 'flags').length;
  hub.emit('snapshot', { ...snapshot, time: 0.1 });
  assert.equal(flagsSent(), 1);
  hub.emit('snapshot', { ...snapshot, time: 0.2, session: { ...snapshot.session, flag: 'none' } });
  assert.equal(flagsSent(), 2);
});

test('saves a finished track outline, but never one drawn from demo data', () => {
  const run = (state) => {
    const hub = new EventEmitter();
    hub.state = state;
    const saved = [];
    const trackStore = { load: () => null, save: (track, layout) => saved.push(`${track}/${layout}`) };
    new Pipeline({ hub, server: { publish() {} }, getSettings: () => ({}), trackStore }); // eslint-disable-line no-new
    for (let i = 0; i <= 1100; i++) {
      const snapshot = snapshotAt(i / 10, i / 10);
      snapshot.state = state;
      snapshot.session.layout = 'gp';
      snapshot.cars.forEach((car) => Object.assign(car, {
        x: 100 * Math.cos(car.spline * 2 * Math.PI), z: 100 * Math.sin(car.spline * 2 * Math.PI),
      }));
      hub.emit('snapshot', snapshot);
    }
    return saved;
  };
  assert.deepEqual(run('live'), ['t/gp'], 'saved once, when the lap is complete');
  assert.deepEqual(run('demo'), []);
});

test('adds the hybrid system to the inputs of a car that has one', () => {
  const { hub, published, pipeline } = setup();
  const last = () => {
    pipeline.refresh();
    return published.filter((m) => m.topic === 'inputs').pop().payload.ers;
  };
  const withErs = (ers) => ({ ...snapshotAt(0, 0), player: { gas: 1, ers } });
  const modes = { recovery: 5, power: 3, powerCount: 4, heatCharging: true };

  // Deploying: 3 of this lap's 4 MJ are used.
  hub.emit('snapshot', withErs({ charge: 0.66401, input: 0.624, charging: false, lapKJ: 3000, lapMaxKJ: 4000, modes }));
  assert.deepEqual(last(), { charge: 0.664, deploy: 0.624, state: 'deploy', lapLeft: 0.25, modes });

  // Off the throttle and harvesting; the allowance cannot go below empty.
  hub.emit('snapshot', withErs({ charge: 0.7, input: 0, charging: true, lapKJ: 4100, lapMaxKJ: 4000, modes }));
  assert.equal(last().state, 'charge');
  assert.equal(last().lapLeft, 0);

  // A plain KERS: no modes, and here no limit per lap.
  hub.emit('snapshot', withErs({ charge: 1, input: 0, charging: false, lapKJ: 0, lapMaxKJ: 0, modes: null }));
  assert.deepEqual(last(), { charge: 1, deploy: 0, state: 'idle', lapLeft: null, modes: null });
});

test('sends positions once per car table, inputs with every snapshot', () => {
  const { hub, published } = setup();
  const count = (topic) => published.filter((m) => m.topic === topic).length;
  // The plugin writes inputs every frame and the car table every other one.
  for (let i = 0; i < 10; i++) {
    const table = Math.floor(i / 2);
    hub.emit('snapshot', { ...snapshotAt(table / 30, table / 30), time: i / 60, carsRev: table });
  }
  assert.equal(count('inputs'), 10);
  assert.equal(count('delta'), 10);
  assert.equal(count('trackmap'), 5);
  assert.equal(count('radar'), 5);
  // Each message says when it was sampled, for the pages to animate between them.
  assert.deepEqual(published.filter((m) => m.topic === 'trackmap').map((m) => m.payload.t),
    [0, 0.0333, 0.0667, 0.1, 0.1333]);
});

test('a pause does not inflate measured gaps', () => {
  const { hub, published, pipeline } = setup();
  const dt = 1 / 30;
  let pluginTime = 0;
  let raceTime = 0;
  const run = (seconds, status) => {
    for (let i = 0; i < Math.round(seconds / dt); i++) {
      pluginTime += dt; // the plugin's clock never stops
      if (status === 'live') raceTime += dt;
      hub.emit('snapshot', snapshotAt(pluginTime, raceTime, status));
    }
  };
  const gapAhead = () => {
    pipeline.refresh();
    return lastRelative(published).rows[0];
  };

  run(10, 'live');
  assert.ok(Math.abs(gapAhead().gap - 2) < 0.05, `before pause: ${gapAhead().gap}`);

  run(30, 'paused');
  assert.ok(Math.abs(gapAhead().gap - 2) < 0.05, `during pause: ${gapAhead().gap}`);

  run(1, 'live');
  const after = gapAhead();
  assert.equal(after.estimated, false);
  assert.ok(Math.abs(after.gap - 2) < 0.05, `after pause: ${after.gap}`);
});

test('forgets timing history when telemetry stops', () => {
  const { hub, published, pipeline } = setup();
  for (let i = 0; i <= 300; i++) hub.emit('snapshot', snapshotAt(i / 30, i / 30));
  pipeline.refresh();
  assert.equal(lastRelative(published).rows[0].estimated, false);

  hub.emit('state', 'waiting');
  assert.deepEqual(published.pop(), { topic: 'status', payload: { state: 'waiting' } });

  hub.emit('state', 'live');
  hub.emit('snapshot', snapshotAt(500, 10));
  pipeline.refresh();
  assert.equal(lastRelative(published).rows[0].estimated, true, 'no history carried over');
});
