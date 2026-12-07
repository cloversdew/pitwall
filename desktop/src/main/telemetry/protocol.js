'use strict';

/**
 * Wire format of the plugin's shared-memory page (protocol v1).
 *
 * Mirror of plugin/SimRaceOverlays/simraceoverlays_core/protocol.py -- change
 * both together and bump VERSION whenever the layout changes.
 */

const MAP_NAME = 'Local\\SimRaceOverlays_AC';
const MAP_SIZE = 262144;

const MAGIC = 0x564f5253; // "SROV" read as a little-endian uint32
const VERSION = 1;
const MAX_CARS = 128;

const HEADER_SIZE = 56;
const PLAYER_OFFSET = 64;
const PLAYER_SIZE = 36;
const CARS_OFFSET = 256;
const CAR_STRIDE = 64;
const STATIC_OFFSET = 16384;
const STATIC_CAPACITY = MAP_SIZE - STATIC_OFFSET;

/** Bytes that hold everything except the static JSON block. */
const DYNAMIC_SIZE = STATIC_OFFSET;

const FLAG_CONNECTED = 0x01;
const FLAG_IN_PIT_LANE = 0x02;
const FLAG_IN_PIT_BOX = 0x04;
const FLAG_LAP_INVALID = 0x08;
const FLAG_FINISHED = 0x10;

/**
 * @typedef {object} PageHeader
 * @property {number} seq          seqlock counter (odd while being written)
 * @property {number} heartbeat    increments on every plugin frame
 * @property {number} clock        seconds of game time since the plugin started
 * @property {number} staticRev
 * @property {number} staticLen
 * @property {number} carCount
 * @property {number} carStride
 * @property {number} focusedCar
 * @property {number} playerOffset
 * @property {number} carsOffset
 * @property {number} staticOffset
 */

/**
 * Decodes and validates the page header.
 * @param {Buffer} buf at least HEADER_SIZE bytes from the start of the page
 * @returns {PageHeader|null} null when the page is not a live v1 page
 */
function decodeHeader(buf) {
  if (buf.length < HEADER_SIZE) return null;
  if (buf.readUInt32LE(0) !== MAGIC) return null;
  if (buf.readUInt32LE(4) !== VERSION) return null;

  const header = {
    seq: buf.readUInt32LE(8),
    heartbeat: buf.readUInt32LE(12),
    clock: buf.readDoubleLE(16),
    staticRev: buf.readUInt32LE(24),
    staticLen: buf.readUInt32LE(28),
    carCount: buf.readUInt32LE(32),
    carStride: buf.readUInt32LE(36),
    focusedCar: buf.readInt32LE(40),
    playerOffset: buf.readUInt32LE(44),
    carsOffset: buf.readUInt32LE(48),
    staticOffset: buf.readUInt32LE(52),
  };

  // Never trust offsets read from shared memory: a corrupt page must not be
  // able to make us read out of bounds.
  const carsEnd = header.carsOffset + header.carCount * header.carStride;
  const valid =
    header.carCount <= MAX_CARS &&
    header.carStride >= CAR_STRIDE &&
    header.playerOffset + PLAYER_SIZE <= DYNAMIC_SIZE &&
    carsEnd <= DYNAMIC_SIZE &&
    header.staticOffset >= DYNAMIC_SIZE &&
    header.staticOffset + header.staticLen <= MAP_SIZE;
  return valid ? header : null;
}

/** Inputs of the focused car. */
function decodePlayer(buf, offset) {
  return {
    gas: buf.readFloatLE(offset),
    brake: buf.readFloatLE(offset + 4),
    clutch: buf.readFloatLE(offset + 8),
    steerDeg: buf.readFloatLE(offset + 12),
    gear: buf.readInt32LE(offset + 16), // 0 = R, 1 = N, 2 = 1st ...
    rpm: buf.readFloatLE(offset + 20),
    speedMs: buf.readFloatLE(offset + 24),
    performanceMeter: buf.readFloatLE(offset + 28),
    turboBoost: buf.readFloatLE(offset + 32),
  };
}

/** One record of the per-car table. */
function decodeCar(buf, offset, id) {
  const flags = buf.readUInt8(offset + 40);
  return {
    id,
    spline: buf.readFloatLE(offset),
    speedMs: buf.readFloatLE(offset + 4),
    x: buf.readFloatLE(offset + 8),
    y: buf.readFloatLE(offset + 12),
    z: buf.readFloatLE(offset + 16),
    lapCount: buf.readInt32LE(offset + 20),
    lapTimeMs: buf.readInt32LE(offset + 24),
    lastLapMs: buf.readInt32LE(offset + 28),
    bestLapMs: buf.readInt32LE(offset + 32),
    leaderboardPos: buf.readInt16LE(offset + 36),
    realtimePos: buf.readInt16LE(offset + 38),
    connected: (flags & FLAG_CONNECTED) !== 0,
    inPitLane: (flags & FLAG_IN_PIT_LANE) !== 0,
    inPitBox: (flags & FLAG_IN_PIT_BOX) !== 0,
    lapInvalid: (flags & FLAG_LAP_INVALID) !== 0,
    finished: (flags & FLAG_FINISHED) !== 0,
  };
}

function decodeCars(buf, header) {
  const cars = new Array(header.carCount);
  for (let i = 0; i < header.carCount; i++) {
    cars[i] = decodeCar(buf, header.carsOffset + i * header.carStride, i);
  }
  return cars;
}

module.exports = {
  MAP_NAME,
  MAP_SIZE,
  MAGIC,
  VERSION,
  MAX_CARS,
  HEADER_SIZE,
  PLAYER_OFFSET,
  PLAYER_SIZE,
  CARS_OFFSET,
  CAR_STRIDE,
  STATIC_OFFSET,
  STATIC_CAPACITY,
  DYNAMIC_SIZE,
  FLAG_CONNECTED,
  FLAG_IN_PIT_LANE,
  FLAG_IN_PIT_BOX,
  FLAG_LAP_INVALID,
  FLAG_FINISHED,
  decodeHeader,
  decodePlayer,
  decodeCar,
  decodeCars,
};
