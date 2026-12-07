'use strict';

const protocol = require('./protocol');
const { SharedMemoryReader } = require('./sharedMemory');

const OPEN_RETRY_MS = 1000;
const STALE_AFTER_MS = 2000;
const REOPEN_WHEN_STALE_MS = 3000;
const SEQLOCK_ATTEMPTS = 4;

/**
 * @typedef {'waiting'|'stale'|'live'} PluginState
 *   waiting: the page does not exist (game or plugin not running)
 *   stale:   the page exists but the plugin stopped updating it
 *   live:    fresh data
 *
 * @typedef {object} PluginFrame
 * @property {number} clock        seconds of game time
 * @property {number} focusedCar
 * @property {number} staticRev
 * @property {object} static       parsed static JSON (track, cars[...])
 * @property {object[]} cars       see protocol.decodeCar
 * @property {object} player       see protocol.decodePlayer
 */

/** Reads the page published by the in-game plugin. */
class PluginSource {
  /**
   * @param {object} [deps]
   * @param {{open():boolean, read(target:Buffer, offset?:number, length?:number):boolean, close():void, isOpen:boolean, size:number}} [deps.reader]
   * @param {() => number} [deps.now] monotonic milliseconds
   */
  constructor({ reader, now } = {}) {
    this._reader = reader || new SharedMemoryReader(protocol.MAP_NAME);
    this._now = now || (() => performance.now());

    this._dynamic = Buffer.alloc(protocol.DYNAMIC_SIZE);
    this._seqCheck = Buffer.alloc(4);
    this._staticBuf = Buffer.alloc(protocol.STATIC_CAPACITY);

    this._lastOpenAttempt = -Infinity;
    this._lastHeartbeat = -1;
    this._lastHeartbeatChange = -Infinity;
    this._openedAt = 0;
    this._static = null;
    this._staticRev = -1;
    /** @type {PluginFrame|null} */
    this._frame = null;
  }

  /** @returns {{state: PluginState, frame: PluginFrame|null}} */
  poll() {
    const now = this._now();

    if (!this._reader.isOpen) {
      if (now - this._lastOpenAttempt < OPEN_RETRY_MS) return this._result('waiting');
      this._lastOpenAttempt = now;
      if (!this._reader.open()) return this._result('waiting');
      if (this._reader.size < protocol.MAP_SIZE) {
        // Something else owns a mapping with our name.
        this._reader.close();
        return this._result('waiting');
      }
      this._openedAt = now;
    }

    const read = this._readConsistent();
    if (read === 'dead') {
      // Magic cleared: the plugin shut down cleanly.
      this._drop();
      return this._result('waiting');
    }
    if (read && read.header.heartbeat !== this._lastHeartbeat) {
      this._lastHeartbeat = read.header.heartbeat;
      this._lastHeartbeatChange = now;
      this._frame = read.frame;
    }

    if (now - this._lastHeartbeatChange <= STALE_AFTER_MS) return this._result('live');

    // Our own handle keeps the page alive after the game exits, so release
    // it periodically: if nobody else holds it, the next open fails and we
    // correctly report "waiting".
    if (now - this._openedAt > REOPEN_WHEN_STALE_MS) this._reader.close();
    return this._result('stale');
  }

  close() {
    this._drop();
  }

  _result(state) {
    return { state, frame: state === 'live' ? this._frame : null };
  }

  _drop() {
    this._reader.close();
    this._frame = null;
    this._static = null;
    this._staticRev = -1;
  }

  /**
   * Seqlock read of the dynamic block (and the static block when its
   * revision changed).
   * @returns {{header: object, frame: PluginFrame}|'dead'|null} null when no
   *   consistent copy could be taken this tick
   */
  _readConsistent() {
    const buf = this._dynamic;
    let sawHeader = false;

    for (let attempt = 0; attempt < SEQLOCK_ATTEMPTS; attempt++) {
      if (!this._reader.read(buf, 0, protocol.DYNAMIC_SIZE)) return null;
      const header = protocol.decodeHeader(buf);
      if (!header) continue; // could be torn; decided after the loop
      sawHeader = true;
      if (header.seq & 1) continue; // write in progress

      let staticBytes = 0;
      if (header.staticRev !== this._staticRev) {
        if (!this._reader.read(this._staticBuf, header.staticOffset, header.staticLen)) return null;
        staticBytes = header.staticLen;
      }

      if (!this._reader.read(this._seqCheck, 8, 4)) return null;
      if (this._seqCheck.readUInt32LE(0) !== header.seq) continue; // changed while copying

      if (header.staticRev !== this._staticRev) {
        const parsed = parseStatic(this._staticBuf, staticBytes);
        if (parsed) {
          this._static = parsed;
          this._staticRev = header.staticRev;
        }
      }
      if (!this._static) return null; // names not published yet

      return {
        header,
        frame: {
          clock: header.clock,
          focusedCar: header.focusedCar,
          staticRev: this._staticRev,
          static: this._static,
          cars: protocol.decodeCars(buf, header),
          player: protocol.decodePlayer(buf, header.playerOffset),
        },
      };
    }
    return sawHeader ? null : 'dead';
  }
}

function parseStatic(buf, length) {
  if (length <= 0) return null;
  try {
    const value = JSON.parse(buf.toString('utf8', 0, length));
    if (!value || typeof value !== 'object' || !Array.isArray(value.cars)) return null;
    return value;
  } catch {
    return null;
  }
}

module.exports = { PluginSource, STALE_AFTER_MS };
