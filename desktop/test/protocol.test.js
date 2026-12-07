'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const protocol = require('../src/main/telemetry/protocol');
const { buildPage } = require('./helpers/page');

test('decodes a header written with the plugin layout', () => {
  const header = protocol.decodeHeader(buildPage());
  assert.deepEqual(header, {
    seq: 4,
    heartbeat: 77,
    clock: 12.5,
    staticRev: 9,
    staticLen: 11,
    carCount: 2,
    carStride: 64,
    focusedCar: 1,
    playerOffset: 64,
    carsOffset: 256,
    staticOffset: 16384,
  });
});

test('rejects pages that are not a live v1 page', () => {
  const wrongMagic = buildPage();
  wrongMagic.writeUInt32LE(0, 0);
  assert.equal(protocol.decodeHeader(wrongMagic), null);

  const wrongVersion = buildPage();
  wrongVersion.writeUInt32LE(2, 4);
  assert.equal(protocol.decodeHeader(wrongVersion), null);

  assert.equal(protocol.decodeHeader(Buffer.alloc(8)), null);
});

test('rejects headers whose offsets would read out of bounds', () => {
  const tooManyCars = buildPage();
  tooManyCars.writeUInt32LE(protocol.MAX_CARS + 1, 32);
  assert.equal(protocol.decodeHeader(tooManyCars), null);

  const carsPastDynamicBlock = buildPage({ cars: 100 });
  carsPastDynamicBlock.writeUInt32LE(protocol.STATIC_OFFSET - 64, 48);
  assert.equal(protocol.decodeHeader(carsPastDynamicBlock), null);

  const staticPastEnd = buildPage();
  staticPastEnd.writeUInt32LE(protocol.STATIC_CAPACITY + 1, 28);
  assert.equal(protocol.decodeHeader(staticPastEnd), null);
});

test('decodes car records and flags', () => {
  const buf = buildPage();
  const offset = protocol.CARS_OFFSET + protocol.CAR_STRIDE; // car 1
  buf.writeFloatLE(0.25, offset);
  buf.writeFloatLE(50, offset + 4);
  buf.writeFloatLE(1, offset + 8);
  buf.writeFloatLE(2, offset + 12);
  buf.writeFloatLE(3, offset + 16);
  buf.writeInt32LE(7, offset + 20);
  buf.writeInt32LE(31000, offset + 24);
  buf.writeInt32LE(95000, offset + 28);
  buf.writeInt32LE(94000, offset + 32);
  buf.writeInt16LE(3, offset + 36);
  buf.writeInt16LE(2, offset + 38);
  buf.writeUInt8(protocol.FLAG_CONNECTED | protocol.FLAG_IN_PIT_LANE, offset + 40);

  const cars = protocol.decodeCars(buf, protocol.decodeHeader(buf));
  assert.equal(cars.length, 2);
  assert.deepEqual(cars[1], {
    id: 1, spline: 0.25, speedMs: 50, x: 1, y: 2, z: 3,
    lapCount: 7, lapTimeMs: 31000, lastLapMs: 95000, bestLapMs: 94000,
    leaderboardPos: 3, realtimePos: 2,
    connected: true, inPitLane: true, inPitBox: false, lapInvalid: false, finished: false,
  });
});

test('decodes the player block', () => {
  const buf = buildPage();
  const o = protocol.PLAYER_OFFSET;
  buf.writeFloatLE(1, o);
  buf.writeFloatLE(0.5, o + 4);
  buf.writeInt32LE(4, o + 16);
  buf.writeFloatLE(7200, o + 20);
  const player = protocol.decodePlayer(buf, o);
  assert.equal(player.gas, 1);
  assert.equal(player.brake, 0.5);
  assert.equal(player.gear, 4);
  assert.equal(player.rpm, 7200);
});

test('stays in step with the plugin\'s protocol.py', () => {
  const source = fs.readFileSync(path.join(
    __dirname, '..', '..', 'plugin', 'SimRaceOverlays', 'simraceoverlays_core', 'protocol.py'), 'utf8');
  const constant = (name) => {
    const match = source.match(new RegExp(`^${name}\\s*=\\s*(.+)$`, 'm'));
    assert.ok(match, `${name} not found in protocol.py`);
    return match[1].trim();
  };
  const structSize = (format) => {
    const sizes = { s: 1, x: 1, B: 1, h: 2, I: 4, i: 4, f: 4, d: 8 };
    let total = 0;
    for (const [, count, code] of format.matchAll(/(\d*)([a-zA-Z])/g)) {
      total += (count ? Number(count) : 1) * sizes[code];
    }
    return total;
  };
  const format = (name) => constant(name).replace(/"/g, '').replace('<', '');

  assert.equal(JSON.parse(constant('MAP_NAME')), protocol.MAP_NAME);
  assert.equal(Number(constant('MAP_SIZE')), protocol.MAP_SIZE);
  assert.equal(Number(constant('VERSION')), protocol.VERSION);
  assert.equal(Number(constant('MAX_CARS')), protocol.MAX_CARS);
  assert.equal(Number(constant('PLAYER_OFFSET')), protocol.PLAYER_OFFSET);
  assert.equal(Number(constant('CARS_OFFSET')), protocol.CARS_OFFSET);
  assert.equal(Number(constant('STATIC_OFFSET')), protocol.STATIC_OFFSET);
  assert.equal(structSize(format('HEADER_FMT')), protocol.HEADER_SIZE);
  assert.equal(structSize(format('PLAYER_FMT')), protocol.PLAYER_SIZE);
  assert.equal(structSize(format('CAR_FMT')), protocol.CAR_STRIDE);
  for (const flag of ['CONNECTED', 'IN_PIT_LANE', 'IN_PIT_BOX', 'LAP_INVALID', 'FINISHED']) {
    assert.equal(Number(constant(`FLAG_${flag}`)), protocol[`FLAG_${flag}`]);
  }
});
