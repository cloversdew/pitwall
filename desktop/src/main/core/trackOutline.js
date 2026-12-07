'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DEFAULT_BUCKETS = 360;
/** Slower than this a car is spinning, stopped or crawling off line (m/s). */
const MIN_SPEED = 8;
/** Share of the lap that must be known before the outline counts as complete. */
const COMPLETE_COVERAGE = 0.98;
const MAX_COORDINATE = 1e6;

/**
 * Learns the shape of a circuit from where cars drive.
 *
 * The lap is divided into equal slices; the first car seen in a slice at
 * racing speed, outside the pit lane, gives that slice its world position.
 * With a full grid the outline is complete within the first lap; a finished
 * outline is saved per track so it is there immediately next time.
 */
class TrackOutline {
  constructor({ buckets = DEFAULT_BUCKETS } = {}) {
    this._buckets = buckets;
    /** @type {([number, number]|null)[]} world [x, z] per slice */
    this.points = new Array(buckets).fill(null);
    this._known = 0;
    this.revision = 0;
  }

  get coverage() {
    return this._known / this._buckets;
  }

  get complete() {
    return this.coverage >= COMPLETE_COVERAGE;
  }

  /**
   * @param {{spline: number, x: number, z: number, speedMs: number, inPitLane: boolean, inPitBox: boolean}[]} cars
   * @returns {boolean} whether the outline gained points
   */
  add(cars) {
    let changed = false;
    for (const car of cars) {
      if (car.inPitLane || car.inPitBox || !(car.speedMs >= MIN_SPEED)) continue;
      if (!validCoordinate(car.x) || !validCoordinate(car.z)) continue;
      if (!(car.spline >= 0 && car.spline < 1)) continue;
      const index = Math.floor(car.spline * this._buckets);
      if (this.points[index]) continue;
      this.points[index] = [round1(car.x), round1(car.z)];
      this._known += 1;
      changed = true;
    }
    if (changed) this.revision += 1;
    return changed;
  }

  /**
   * Direction of travel at a lap position, as a unit vector in the world's
   * x/z plane, or null where the outline is not known yet.
   * @returns {[number, number]|null}
   */
  directionAt(spline) {
    if (!(spline >= 0 && spline < 1)) return null;
    const B = this._buckets;
    const index = Math.floor(spline * B);
    const from = this.points[index];
    // The neighbouring slice can be a metre away; look a few further for a steadier direction.
    const to = this.points[(index + 3) % B];
    if (!from || !to) return null;
    const dx = to[0] - from[0];
    const dz = to[1] - from[1];
    const length = Math.hypot(dx, dz);
    return length > 0 ? [dx / length, dz / length] : null;
  }

  toJSON() {
    return { buckets: this._buckets, points: this.points };
  }

  /** @returns {TrackOutline|null} null when `raw` is not a usable outline */
  static fromJSON(raw) {
    if (!raw || typeof raw !== 'object' || !Array.isArray(raw.points)) return null;
    if (!Number.isInteger(raw.buckets) || raw.buckets < 16 || raw.buckets > 4096) return null;
    if (raw.points.length !== raw.buckets) return null;
    const outline = new TrackOutline({ buckets: raw.buckets });
    raw.points.forEach((point, index) => {
      if (!Array.isArray(point) || !validCoordinate(point[0]) || !validCoordinate(point[1])) return;
      outline.points[index] = [point[0], point[1]];
      outline._known += 1;
    });
    outline.revision = 1;
    return outline;
  }
}

/** Saves finished outlines as one small JSON file per track layout. */
class TrackStore {
  /** @param {string} directory */
  constructor(directory) {
    this._directory = directory;
  }

  /** @returns {TrackOutline|null} */
  load(track, layout) {
    try {
      return TrackOutline.fromJSON(JSON.parse(fs.readFileSync(this._file(track, layout), 'utf8')));
    } catch {
      return null; // not recorded yet, or unreadable: it will be recorded again
    }
  }

  save(track, layout, outline) {
    try {
      fs.mkdirSync(this._directory, { recursive: true });
      const file = this._file(track, layout);
      fs.writeFileSync(`${file}.tmp`, JSON.stringify(outline));
      fs.renameSync(`${file}.tmp`, file);
      return true;
    } catch {
      return false; // a map that cannot be saved is only recorded again next time
    }
  }

  _file(track, layout) {
    // Track and layout are folder names from the game; never let them
    // address anything outside our directory.
    const clean = (name) => String(name || '').replace(/[^a-z0-9_-]/gi, '_').slice(0, 80);
    return path.join(this._directory, `${clean(track) || 'unknown'}__${clean(layout) || 'default'}.json`);
  }
}

function validCoordinate(value) {
  return typeof value === 'number' && Number.isFinite(value) && Math.abs(value) < MAX_COORDINATE;
}

function round1(value) {
  return Math.round(value * 10) / 10 + 0; // "+ 0" turns -0 into 0, as JSON would
}

module.exports = { TrackOutline, TrackStore };
