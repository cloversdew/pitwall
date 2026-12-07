'use strict';

const { EventEmitter } = require('node:events');

/**
 * @typedef {'demo'|'live'|'no-plugin'|'waiting'} HubState
 *   demo:      synthetic data
 *   live:      the in-game plugin is streaming
 *   no-plugin: Assetto Corsa is running but the plugin is not publishing
 *   waiting:   the game is not running
 *
 * @typedef {object} Snapshot  One coherent view of the session.
 * @property {number} time           seconds of game time (monotonic within a session)
 * @property {HubState} state
 * @property {number} focusedCarId   the car the camera follows (the player, normally)
 * @property {object} session        { type, status, flag, timeLeftMs, totalLaps, completedLaps, track, layout, trackLength, server }
 * @property {object[]} cars         connected cars: plugin car record + { driver, model }
 * @property {object} player         inputs of the focused car + { fuel, maxFuel, tyres, ers }
 * @property {number} carsRev        goes up whenever the car table holds new positions.
 *   The plugin writes the focused car's inputs on every game frame but the
 *   car table less often, so consecutive snapshots can carry the same cars.
 */

/**
 * Windows timers fire on a 15.6 ms grid unless something raises the system
 * timer resolution: asking for 33 ms gives 47 ms (21 Hz). 15 ms lands on
 * every slot (64 Hz), fast enough to catch each frame of a game running at
 * 60 fps and to see a new car table within 16 ms of it being written.
 * Overlays animate between samples, so the display is not tied to this rate.
 */
const DEFAULT_INTERVAL_MS = 15;
/** Longest step the demo simulation takes in one tick (seconds), e.g. after the PC slept. */
const MAX_DEMO_STEP = 0.25;

/**
 * Polls the telemetry sources on a fixed tick and emits normalised
 * snapshots. Events:
 *   'snapshot' (Snapshot)   on every tick that has data
 *   'state'    (HubState)   when the connection state changes
 */
class TelemetryHub extends EventEmitter {
  /**
   * @param {object} deps
   * @param {{poll(): {state: string, frame: object|null}, close(): void}} deps.plugin
   * @param {{poll(): object|null, close(): void}} deps.native
   * @param {{step(dt: number): {frame: object, native: object}, reset(): void}} deps.demo
   * @param {number} [deps.intervalMs]
   */
  constructor({ plugin, native, demo, intervalMs = DEFAULT_INTERVAL_MS }) {
    super();
    this._plugin = plugin;
    this._native = native;
    this._demo = demo;
    this._intervalMs = intervalMs;
    this._timer = null;
    this._demoEnabled = false;
    this._lastDemoAt = null;
    /** @type {HubState} */
    this.state = 'waiting';
    /** @type {Snapshot|null} */
    this.lastSnapshot = null;
    this._names = { rev: null, byId: new Map() };
    this._lastFrame = null;
    this._carsRev = 0;
  }

  get demoEnabled() {
    return this._demoEnabled;
  }

  setDemo(enabled) {
    enabled = Boolean(enabled);
    if (enabled === this._demoEnabled) return;
    this._demoEnabled = enabled;
    this._lastDemoAt = null;
    if (enabled) this._demo.reset();
    this.tick();
  }

  start() {
    if (this._timer) return;
    this._timer = setInterval(() => this.tick(), this._intervalMs);
    this.tick();
  }

  stop() {
    if (this._timer) clearInterval(this._timer);
    this._timer = null;
    this._plugin.close();
    this._native.close();
  }

  /** Runs one poll cycle. Exposed for tests. */
  tick() {
    let state;
    let frame = null;
    let native = null;

    try {
      if (this._demoEnabled) {
        // Advance by the time that really passed, so the demo runs at the
        // speed of a real session whatever the timer does.
        const now = performance.now();
        const elapsed = this._lastDemoAt === null ? this._intervalMs / 1000 : (now - this._lastDemoAt) / 1000;
        this._lastDemoAt = now;
        ({ frame, native } = this._demo.step(Math.min(Math.max(elapsed, 0), MAX_DEMO_STEP)));
        state = 'demo';
      } else {
        const polled = this._plugin.poll();
        native = this._native.poll();
        if (polled.state === 'live' && polled.frame) {
          frame = polled.frame;
          state = 'live';
        } else {
          state = native && native.fresh && native.status !== 'off' ? 'no-plugin' : 'waiting';
        }
      }
    } catch (error) {
      // A telemetry fault must never take the app down; report and idle.
      if (this.listenerCount('error') > 0) this.emit('error', error);
      state = 'waiting';
      frame = null;
    }

    const stateChanged = state !== this.state;
    if (stateChanged) {
      this.state = state;
      if (!frame) this.lastSnapshot = null;
      this.emit('state', state);
    }
    if (!frame) {
      this._lastFrame = null;
      return;
    }
    // Polling faster than the game renders returns the same frame again:
    // nothing new to tell anyone.
    if (frame === this._lastFrame && !stateChanged) return;
    if (!this._lastFrame || carsMoved(this._lastFrame.cars, frame.cars)) this._carsRev += 1;
    this._lastFrame = frame;
    this.lastSnapshot = this._buildSnapshot(state, frame, native);
    this.emit('snapshot', this.lastSnapshot);
  }

  _buildSnapshot(state, frame, native) {
    const names = this._namesFor(frame);
    const cars = [];
    for (const car of frame.cars) {
      const info = names.get(car.id);
      if (!info || !car.connected) continue;
      cars.push({ ...car, driver: info.driver, model: info.model });
    }

    const st = frame.static;
    const haveNative = Boolean(native) && (native.fresh || native.status === 'paused');
    return {
      time: frame.clock,
      state,
      focusedCarId: frame.focusedCar,
      carsRev: this._carsRev,
      session: {
        type: haveNative ? native.sessionType : 'unknown',
        status: haveNative ? native.status : 'live',
        flag: haveNative ? native.flag : 'none',
        timeLeftMs: haveNative ? native.timeLeftMs : -1,
        totalLaps: haveNative ? native.totalLaps : 0,
        completedLaps: haveNative ? native.completedLaps : 0,
        track: st.track || '',
        layout: st.layout || '',
        trackLength: st.trackLength > 0 ? st.trackLength : haveNative ? native.trackLength : 0,
        server: st.server || '',
      },
      cars,
      player: {
        ...frame.player,
        fuel: haveNative ? native.fuel : 0,
        maxFuel: haveNative ? native.maxFuel : 0,
        tyres: haveNative && Array.isArray(native.tyres) ? native.tyres : null,
        ers: haveNative && native.ers ? native.ers : null,
      },
    };
  }

  /** Driver/model lookup, rebuilt only when the static block changes. */
  _namesFor(frame) {
    if (this._names.rev !== frame.static) {
      const byId = new Map();
      for (const car of frame.static.cars) {
        if (car && Number.isInteger(car.id)) {
          byId.set(car.id, {
            driver: typeof car.driver === 'string' ? car.driver : '',
            model: typeof car.model === 'string' ? car.model : '',
          });
        }
      }
      this._names = { rev: frame.static, byId };
    }
    return this._names.byId;
  }
}

/** Whether two reads of the car table differ in where or when any car is. */
function carsMoved(before, after) {
  if (before === after) return false;
  if (before.length !== after.length) return true;
  for (let i = 0; i < after.length; i++) {
    const a = before[i];
    const b = after[i];
    if (a.x !== b.x || a.z !== b.z || a.spline !== b.spline || a.lapTimeMs !== b.lapTimeMs) return true;
  }
  return false;
}

module.exports = { TelemetryHub };
