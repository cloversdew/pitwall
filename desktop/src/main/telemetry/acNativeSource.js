'use strict';

const { SharedMemoryReader } = require('./sharedMemory');

/**
 * Reads Assetto Corsa's own shared-memory pages (acpmf_graphics / _static /
 * _physics). They only describe the player's car, but they carry what the
 * Python API does not expose: session type, flag, time left, fuel, tyres
 * and the hybrid system.
 *
 * Offsets follow Kunos' SPageFileGraphic / SPageFileStatic / SPageFilePhysics
 * (pack 4, wchar_t = UTF-16LE). Only fields that have been stable since
 * AC 1.7 are used.
 */

const STATUS = ['off', 'replay', 'live', 'paused'];
const SESSION = { '-1': 'unknown', 0: 'practice', 1: 'qualify', 2: 'race', 3: 'hotlap', 4: 'timeattack', 5: 'drift', 6: 'drag' };
const FLAG = ['none', 'blue', 'yellow', 'black', 'white', 'checkered', 'penalty'];

const GRAPHICS = {
  size: 272,
  packetId: 0,
  status: 4,
  session: 8,
  completedLaps: 132,
  position: 136,
  sessionTimeLeft: 152,
  numberOfLaps: 172,
  flag: 268,
};
const STATIC = {
  size: 596,
  numCars: 64,
  carModel: 68, // wchar_t[33]
  track: 134, // wchar_t[33]
  maxFuel: 416,
  hasERS: 500,
  hasKERS: 504,
  kersMaxJ: 508, // joules a KERS may deploy per lap
  ersPowerControllerCount: 516, // number of MGU-K delivery profiles
  trackLength: 520,
  ersMaxJ: 592, // joules an ERS may deploy per lap
};
/** Per-wheel arrays are float[4] in the order front-left, front-right, rear-left, rear-right. */
const PHYSICS = {
  size: 416,
  fuel: 12,
  wheelsPressure: 88, // psi
  tyreWear: 120, // 100 = new
  tyreCoreTemperature: 152, // °C
  // Hybrid system. Offsets checked against a live car with ERS (4 MJ a lap).
  kersCharge: 256, // battery, 0..1
  kersInput: 260, // how hard the electric motor is pushing, 0..1
  ersRecoveryLevel: 320, // MGU-K recovery, 0..10
  ersPowerLevel: 324, // MGU-K delivery profile, counted from 0
  ersHeatCharging: 328, // MGU-H: 1 charges the battery, 0 drives the motor
  ersIsCharging: 332,
  kersCurrentKJ: 336, // kJ deployed so far this lap
  tyreTempI: 368, // surface temperature: inner, middle, outer
  tyreTempM: 384,
  tyreTempO: 400,
};

const OPEN_RETRY_MS = 1000;
const FRESH_MS = 3000;
const STATIC_REFRESH_MS = 2000;

function readWideString(buf, offset, maxChars) {
  let end = offset;
  const limit = offset + maxChars * 2;
  while (end + 1 < limit && buf.readUInt16LE(end) !== 0) end += 2;
  return buf.toString('utf16le', offset, end);
}

class AcNativeSource {
  constructor({ readers, now } = {}) {
    this._readers = readers || {
      graphics: new SharedMemoryReader('Local\\acpmf_graphics'),
      static: new SharedMemoryReader('Local\\acpmf_static'),
      physics: new SharedMemoryReader('Local\\acpmf_physics'),
    };
    this._now = now || (() => performance.now());
    this._g = Buffer.alloc(GRAPHICS.size);
    this._s = Buffer.alloc(STATIC.size);
    this._p = Buffer.alloc(PHYSICS.size);

    this._lastOpenAttempt = -Infinity;
    this._openedAt = 0;
    this._lastPacket = -1;
    this._lastPacketChange = -Infinity;
    this._lastStaticRead = -Infinity;
    this._staticInfo = null;
  }

  /**
   * @returns {null | {
   *   fresh: boolean, status: string, sessionType: string, flag: string,
   *   completedLaps: number, position: number, timeLeftMs: number,
   *   totalLaps: number, fuel: number, maxFuel: number, carModel: string,
   *   track: string, trackLength: number, numCars: number,
   *   tyres: {pressure: number, wear: number, core: number, inner: number, middle: number, outer: number}[],
   *   ers: null | {charge: number, input: number, charging: boolean, lapKJ: number, lapMaxKJ: number,
   *                modes: null | {recovery: number, power: number, powerCount: number, heatCharging: boolean}} }}
   *   null when the game's pages do not exist; `ers` is null for a car without a hybrid system
   */
  poll() {
    const now = this._now();
    if (!this._ensureOpen(now)) return null;

    const r = this._readers;
    if (!r.graphics.read(this._g) || !r.physics.read(this._p)) {
      this.close();
      return null;
    }

    const packet = this._g.readInt32LE(GRAPHICS.packetId);
    if (packet !== this._lastPacket) {
      this._lastPacket = packet;
      this._lastPacketChange = now;
    }
    const fresh = now - this._lastPacketChange <= FRESH_MS;

    if (!fresh && now - this._openedAt > FRESH_MS) {
      // Release our handles so pages of a closed game can disappear (other
      // tools such as wheel software may keep them alive regardless, which
      // is why `fresh` -- not mere existence -- means "game running").
      this.close();
      return null;
    }

    if (!this._staticInfo || now - this._lastStaticRead > STATIC_REFRESH_MS) {
      this._lastStaticRead = now;
      if (r.static.read(this._s)) {
        this._staticInfo = {
          numCars: this._s.readInt32LE(STATIC.numCars),
          carModel: readWideString(this._s, STATIC.carModel, 33),
          track: readWideString(this._s, STATIC.track, 33),
          maxFuel: this._s.readFloatLE(STATIC.maxFuel),
          trackLength: this._s.readFloatLE(STATIC.trackLength),
          hybrid: this._readHybridSpec(),
        };
      }
    }
    const { hybrid, ...st } = this._staticInfo ||
      { numCars: 0, carModel: '', track: '', maxFuel: 0, trackLength: 0, hybrid: null };

    const statusId = this._g.readInt32LE(GRAPHICS.status);
    const flagId = this._g.readInt32LE(GRAPHICS.flag);
    return {
      fresh,
      status: STATUS[statusId] || 'off',
      sessionType: SESSION[this._g.readInt32LE(GRAPHICS.session)] || 'unknown',
      flag: FLAG[flagId] || 'none',
      completedLaps: this._g.readInt32LE(GRAPHICS.completedLaps),
      position: this._g.readInt32LE(GRAPHICS.position),
      timeLeftMs: this._g.readFloatLE(GRAPHICS.sessionTimeLeft),
      totalLaps: this._g.readInt32LE(GRAPHICS.numberOfLaps),
      fuel: this._p.readFloatLE(PHYSICS.fuel),
      tyres: this._readTyres(),
      ers: hybrid ? this._readErs(hybrid) : null,
      ...st,
    };
  }

  /** What the car's hybrid system is, or null when it has none. */
  _readHybridSpec() {
    const hasErs = this._s.readInt32LE(STATIC.hasERS) === 1;
    const hasKers = this._s.readInt32LE(STATIC.hasKERS) === 1;
    if (!hasErs && !hasKers) return null;
    const maxJ = this._s.readFloatLE(hasErs ? STATIC.ersMaxJ : STATIC.kersMaxJ);
    return {
      hasErs,
      lapMaxKJ: Number.isFinite(maxJ) && maxJ > 0 ? maxJ / 1000 : 0, // 0 = no limit per lap
      powerCount: Math.max(0, this._s.readInt32LE(STATIC.ersPowerControllerCount)),
    };
  }

  _readErs(hybrid) {
    const p = this._p;
    const float = (offset) => {
      const value = p.readFloatLE(offset);
      return Number.isFinite(value) ? value : 0;
    };
    return {
      charge: float(PHYSICS.kersCharge),
      input: float(PHYSICS.kersInput),
      charging: p.readInt32LE(PHYSICS.ersIsCharging) === 1,
      lapKJ: float(PHYSICS.kersCurrentKJ),
      lapMaxKJ: hybrid.lapMaxKJ,
      // A plain KERS has a button, not modes.
      modes: hybrid.hasErs ? {
        recovery: p.readInt32LE(PHYSICS.ersRecoveryLevel),
        power: p.readInt32LE(PHYSICS.ersPowerLevel),
        powerCount: hybrid.powerCount,
        heatCharging: p.readInt32LE(PHYSICS.ersHeatCharging) === 1,
      } : null,
    };
  }

  /** Four wheels, front-left first. Values are finite; a car without tyre data reads as zeros. */
  _readTyres() {
    const wheel = (offset, index) => {
      const value = this._p.readFloatLE(offset + index * 4);
      return Number.isFinite(value) ? value : 0;
    };
    return [0, 1, 2, 3].map((index) => ({
      pressure: wheel(PHYSICS.wheelsPressure, index),
      wear: wheel(PHYSICS.tyreWear, index),
      core: wheel(PHYSICS.tyreCoreTemperature, index),
      inner: wheel(PHYSICS.tyreTempI, index),
      middle: wheel(PHYSICS.tyreTempM, index),
      outer: wheel(PHYSICS.tyreTempO, index),
    }));
  }

  close() {
    for (const reader of Object.values(this._readers)) reader.close();
    this._staticInfo = null;
  }

  _ensureOpen(now) {
    const r = this._readers;
    if (r.graphics.isOpen && r.static.isOpen && r.physics.isOpen) return true;
    if (now - this._lastOpenAttempt < OPEN_RETRY_MS) return false;
    this._lastOpenAttempt = now;

    const ok =
      r.graphics.open() && r.graphics.size >= GRAPHICS.size &&
      r.static.open() && r.static.size >= STATIC.size &&
      r.physics.open() && r.physics.size >= PHYSICS.size;
    if (!ok) {
      this.close();
      return false;
    }
    // Deliberately not touching _lastPacketChange: a reopened page whose
    // packet id has not moved must stay "not fresh".
    this._openedAt = now;
    return true;
  }
}

module.exports = { AcNativeSource };
