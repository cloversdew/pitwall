'use strict';

const protocol = require('../../src/main/telemetry/protocol');

/** Builds a page the way the plugin does (see protocol.py). */
function buildPage({ cars = 2, seq = 4, staticJson = '{"cars":[]}' } = {}) {
  const buf = Buffer.alloc(protocol.MAP_SIZE);
  buf.write('SROV', 0, 'latin1');
  buf.writeUInt32LE(protocol.VERSION, 4);
  buf.writeUInt32LE(seq, 8);
  buf.writeUInt32LE(77, 12); // heartbeat
  buf.writeDoubleLE(12.5, 16); // clock
  buf.writeUInt32LE(9, 24); // static_rev
  buf.writeUInt32LE(Buffer.byteLength(staticJson), 28);
  buf.writeUInt32LE(cars, 32);
  buf.writeUInt32LE(protocol.CAR_STRIDE, 36);
  buf.writeInt32LE(1, 40); // focused car
  buf.writeUInt32LE(protocol.PLAYER_OFFSET, 44);
  buf.writeUInt32LE(protocol.CARS_OFFSET, 48);
  buf.writeUInt32LE(protocol.STATIC_OFFSET, 52);
  buf.write(staticJson, protocol.STATIC_OFFSET, 'utf8');
  return buf;
}

module.exports = { buildPage };
