'use strict';

const { GapTracker } = require('./core/gapTracker');
const { buildRelative } = require('./core/relative');
const { buildStandings } = require('./core/standingsView');
const { computePositions } = require('./core/standings');
const { FuelTracker } = require('./core/fuel');
const { TrackOutline } = require('./core/trackOutline');
const { Radar } = require('./core/radar');
const { carTints } = require('./core/carTint');

/**
 * Minimum time between two messages of a topic (ms). 0 = as often as there
 * is new data: every snapshot (about 60 a second) for the driver's own car,
 * every new car table (30 a second) for positions. Those topics carry the
 * time `t` they were sampled at, and the pages animate between samples at
 * the display's refresh rate (see renderer/shared/timeline.js).
 */
const INTERVALS = {
  relative: 90,
  standings: 500,
  inputs: 0,
  fuel: 500,
  trackmap: 0,
  'trackmap-outline': 1000,
  delta: 0,
  radar: 0,
  tyres: 500,
};
/** The outline is re-sent this often even when unchanged, for clients that missed it. */
const OUTLINE_RESEND_MS = 5000;

/**
 * Turns telemetry snapshots into the view models overlays render, and
 * publishes them on the overlay server. Overlay pages stay dumb: all racing
 * logic lives here, in one place, for the app windows and OBS alike.
 *
 * Topics:
 *   status            { state }                    connection state, on change
 *   relative          see core/relative.js         10 Hz
 *   standings         see core/standingsView.js    2 Hz
 *   inputs            pedals, steering, gear       every snapshot, with `t`
 *   fuel              see core/fuel.js             2 Hz
 *   flags             { flag }                     on change
 *   trackmap          car positions                every car table, with `t`
 *   trackmap-outline  see core/trackOutline.js     when it grows
 *   delta             time against the best lap    every snapshot, with `t`
 *   radar             see core/radar.js            every car table, with `t`
 *   tyres             temperatures, pressure, wear 2 Hz
 *
 * `t` is the race clock in seconds at which the data was sampled.
 */
class Pipeline {
  /**
   * @param {object} deps
   * @param {import('./telemetry/telemetryHub').TelemetryHub} deps.hub
   * @param {{publish(topic: string, payload: any): void}} deps.server
   * @param {(overlayId: string) => object} deps.getSettings settings of an overlay in the active layout
   * @param {{load(track: string, layout: string): TrackOutline|null,
   *          save(track: string, layout: string, outline: TrackOutline): boolean}} [deps.trackStore]
   */
  constructor({ hub, server, getSettings, trackStore = null }) {
    this._server = server;
    this._getSettings = getSettings;
    this._trackStore = trackStore;
    this._tracker = new GapTracker();
    this._fuel = new FuelTracker();
    this._fuelView = null;
    this._radar = new Radar();
    this._lastSnapshot = null;
    this._lastSent = new Map(); // topic -> performance.now() of the last message
    this._lastFlag = null;
    this._publishedCarsRev = null;
    this._outline = null;
    this._outlineKey = null;
    this._outlineSaved = false;
    this._outlineSentRevision = -1;
    // Seconds of actual running. The plugin's clock keeps counting while the
    // game is paused (Python apps still update), which would inflate every
    // measured gap by the length of the pause.
    this._raceClock = 0;
    this._lastPluginTime = null;

    hub.on('state', (state) => this._onState(state));
    hub.on('snapshot', (snapshot) => this._onSnapshot(snapshot));
    this._onState(hub.state);
  }

  /** Re-publishes immediately, e.g. after the layout's settings changed. */
  refresh() {
    if (!this._lastSnapshot) return;
    this._lastSent.clear();
    this._publishAll(this._lastSnapshot);
  }

  _onState(state) {
    if (state !== 'live' && state !== 'demo') {
      this._tracker.reset();
      this._fuel.reset();
      this._fuelView = null;
      this._radar.reset();
      this._lastSnapshot = null;
      this._lastPluginTime = null;
      this._lastFlag = null;
      this._outline = null;
      this._outlineKey = null;
      this._lastSent.clear();
    }
    this._server.publish('status', { state });
  }

  _onSnapshot(snapshot) {
    snapshot = { ...snapshot, time: this._advanceRaceClock(snapshot) };
    // The trackers need every sample; publishing can be slower.
    this._tracker.update(snapshot.cars, snapshot.time);
    this._fuelView = this._fuel.update(snapshot);
    if (snapshot.session.status !== 'paused') this._radar.update(snapshot.cars);
    this._updateOutline(snapshot);
    this._lastSnapshot = snapshot;
    this._publishAll(snapshot);
  }

  _publishAll(snapshot) {
    const now = performance.now();
    const due = (topic, interval = INTERVALS[topic]) => {
      const last = this._lastSent.get(topic);
      if (last !== undefined && now - last < interval) return false;
      this._lastSent.set(topic, now);
      return true;
    };
    // Positions are only worth sending again when the car table is new
    // (sources that do not say are taken to be new every time).
    const carsMoved = snapshot.carsRev === undefined || snapshot.carsRev !== this._publishedCarsRev;
    this._publishedCarsRev = snapshot.carsRev;
    const duePositions = (topic) => (carsMoved || !this._lastSent.has(topic)) && due(topic);
    const t = Math.round(snapshot.time * 10000) / 10000;

    if (due('relative')) {
      this._server.publish('relative',
        buildRelative(snapshot, this._tracker, this._getSettings('relative')));
    }
    if (due('standings')) {
      this._server.publish('standings',
        buildStandings(snapshot, this._tracker, this._getSettings('standings')));
    }
    if (due('inputs')) this._server.publish('inputs', { t, ...buildInputs(snapshot) });
    if (due('fuel') && this._fuelView) this._server.publish('fuel', this._fuelView);
    if (duePositions('trackmap')) this._server.publish('trackmap', { t, ...buildTrackMap(snapshot) });
    if (due('delta')) this._server.publish('delta', { t, ...buildDelta(snapshot) });
    if (due('tyres')) this._server.publish('tyres', buildTyres(snapshot));
    if (duePositions('radar')) {
      const outline = this._outline;
      const view = this._radar.view(snapshot, outline ? (spline) => outline.directionAt(spline) : null);
      this._server.publish('radar', { t, ...view });
    }

    const flag = snapshot.session.flag || 'none';
    if (flag !== this._lastFlag || !this._lastSent.has('flags')) {
      this._lastFlag = flag;
      this._lastSent.set('flags', now);
      this._server.publish('flags', { flag });
    }

    if (this._outline) {
      const grew = this._outline.revision !== this._outlineSentRevision;
      if (due('trackmap-outline', grew ? INTERVALS['trackmap-outline'] : OUTLINE_RESEND_MS)) {
        this._outlineSentRevision = this._outline.revision;
        this._server.publish('trackmap-outline', {
          key: this._outlineKey,
          complete: this._outline.complete,
          coverage: this._outline.coverage,
          points: this._outline.points,
        });
      }
    }
  }

  /** Keeps the outline of the current track, loading a saved one when there is one. */
  _updateOutline(snapshot) {
    const { track, layout } = snapshot.session;
    // Demo data drives a made-up circuit: never save it as, or load it from,
    // the real track of the same name.
    const store = snapshot.state === 'demo' || !track ? null : this._trackStore;
    const key = `${snapshot.state === 'demo' ? 'demo' : 'game'}|${track}|${layout || ''}`;
    if (key !== this._outlineKey) {
      this._outlineKey = key;
      const saved = store ? store.load(track, layout) : null;
      this._outline = saved || new TrackOutline();
      this._outlineSaved = Boolean(saved) && saved.complete;
      this._outlineSentRevision = -1;
      this._lastSent.delete('trackmap-outline');
    }
    if (this._outline.complete) {
      if (!this._outlineSaved && store) {
        // Saved once, when first complete; failing to save only means recording again.
        this._outlineSaved = true;
        store.save(track, layout, this._outline);
      }
      return;
    }
    if (snapshot.session.status !== 'paused') this._outline.add(snapshot.cars);
  }

  /** @returns {number} the race clock after accounting for this snapshot */
  _advanceRaceClock(snapshot) {
    const previous = this._lastPluginTime;
    this._lastPluginTime = snapshot.time;
    if (previous === null || snapshot.time < previous) return this._raceClock; // first sample / plugin restarted
    if (snapshot.session.status !== 'paused') this._raceClock += snapshot.time - previous;
    return this._raceClock;
  }
}

/** Driver inputs of the focused car. */
function buildInputs(snapshot) {
  const p = snapshot.player || {};
  return {
    throttle: unit(p.gas),
    brake: unit(p.brake),
    // The game reports clutch engagement (1 = pedal released); show the pedal.
    clutch: 1 - unit(p.clutch === undefined ? 1 : p.clutch),
    steerDeg: Number.isFinite(p.steerDeg) ? p.steerDeg : 0,
    gear: Number.isInteger(p.gear) ? p.gear : 1, // 0 = R, 1 = N, 2 = 1st ...
    rpm: Number.isFinite(p.rpm) ? Math.round(p.rpm) : 0,
    speedKmh: Number.isFinite(p.speedMs) ? p.speedMs * 3.6 : 0,
    ers: buildErs(p.ers),
  };
}

/** How hard the motor must push before it counts as deploying (share of full power). */
const DEPLOYING_ABOVE = 0.02;

/** The hybrid system of the car the player drives; null for a car without one. */
function buildErs(ers) {
  if (!ers) return null;
  const deploy = unit(ers.input);
  const modes = ers.modes;
  return {
    charge: Math.round(unit(ers.charge) * 10000) / 10000,
    deploy: Math.round(deploy * 1000) / 1000,
    state: deploy > DEPLOYING_ABOVE ? 'deploy' : ers.charging ? 'charge' : 'idle',
    // Share of this lap's deployment allowance still unused; null when the car has no limit.
    lapLeft: ers.lapMaxKJ > 0 ? Math.round(unit(1 - ers.lapKJ / ers.lapMaxKJ) * 1000) / 1000 : null,
    modes: modes ? {
      recovery: modes.recovery,
      power: modes.power,
      powerCount: modes.powerCount,
      heatCharging: Boolean(modes.heatCharging),
    } : null,
  };
}

/** Where every car is, for the track map. */
function buildTrackMap(snapshot) {
  const positions = computePositions(snapshot.cars, snapshot.session.type);
  const focus = snapshot.cars.find((car) => car.id === snapshot.focusedCarId) || snapshot.cars[0];
  const tintOf = carTints(snapshot.cars);
  return {
    cars: snapshot.cars.map((car) => ({
      id: car.id,
      tint: tintOf(car.model),
      x: Math.round(car.x * 10) / 10,
      z: Math.round(car.z * 10) / 10,
      position: positions.get(car.id) || 0,
      isFocus: Boolean(focus) && car.id === focus.id,
      inPit: car.inPitLane || car.inPitBox,
    })),
  };
}

/** The focused car's lap against its best lap of the session. */
function buildDelta(snapshot) {
  const car = snapshot.cars.find((c) => c.id === snapshot.focusedCarId) || snapshot.cars[0];
  const meter = snapshot.player ? snapshot.player.performanceMeter : NaN;
  const hasReference = Boolean(car) && car.bestLapMs > 0 && Number.isFinite(meter);
  return {
    // Seconds; negative is faster than the best lap. Only meaningful with a reference.
    delta: hasReference ? Math.round(meter * 1000) / 1000 : null,
    lapTimeMs: car ? car.lapTimeMs : 0,
    bestLapMs: car ? car.bestLapMs : 0,
    lastLapMs: car ? car.lastLapMs : 0,
    invalid: Boolean(car && car.lapInvalid),
  };
}

/** Tyres of the car the player drives, front-left first. */
function buildTyres(snapshot) {
  const tyres = snapshot.player && Array.isArray(snapshot.player.tyres) ? snapshot.player.tyres : [];
  const round1 = (value) => (Number.isFinite(value) ? Math.round(value * 10) / 10 : 0);
  const wheels = tyres.slice(0, 4).map((tyre) => ({
    pressure: round1(tyre.pressure),
    wear: round1(tyre.wear),
    core: round1(tyre.core),
    inner: round1(tyre.inner),
    middle: round1(tyre.middle),
    outer: round1(tyre.outer),
  }));
  return {
    // A car the game has no tyre model for reads as all zeros.
    available: wheels.length === 4 && wheels.some((wheel) => wheel.core > 0 || wheel.pressure > 0),
    wheels,
  };
}

function unit(value) {
  return Number.isFinite(value) ? Math.min(1, Math.max(0, value)) : 0;
}

module.exports = { Pipeline };
