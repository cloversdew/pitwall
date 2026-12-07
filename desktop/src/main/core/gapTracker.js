'use strict';

/**
 * Measures time gaps between cars the way timing systems do: by remembering
 * when each car passed each point of the track.
 *
 * The lap is divided into `buckets` equal slices. For every car we store the
 * session time at which it entered each slice. The gap from car A (ahead) to
 * a point further back is then simply "now minus the time A was there",
 * which stays correct through corners and braking zones where a
 * distance/speed estimate swings wildly.
 */

const DEFAULT_BUCKETS = 512;
/** A move of more than this fraction of a lap in one update, either way, is a teleport. */
const MAX_STEP_FRACTION = 0.25;
/**
 * Faster than this (laps per second) is a teleport too, however short the
 * hop: a restart can drop a car onto the grid just ahead of where it was.
 * No car laps any circuit in ten seconds.
 */
const MAX_LAPS_PER_SECOND = 0.1;
/** History older than this is never used (seconds). */
const MAX_GAP_SECONDS = 900;

class GapTracker {
  constructor({ buckets = DEFAULT_BUCKETS } = {}) {
    this._buckets = buckets;
    /** @type {Map<number, {times: Float64Array, spline: number, time: number}>} */
    this._cars = new Map();
    this._lastTime = -Infinity;
  }

  reset() {
    this._cars.clear();
    this._lastTime = -Infinity;
  }

  /**
   * Feeds the current track positions.
   * @param {{id: number, spline: number}[]} cars
   * @param {number} time session time in seconds
   */
  update(cars, time) {
    if (time < this._lastTime) this.reset(); // clock went backwards: new session
    this._lastTime = time;

    const B = this._buckets;
    const seen = new Set();
    for (const car of cars) {
      const spline = normalise(car.spline);
      seen.add(car.id);

      let state = this._cars.get(car.id);
      if (!state) {
        // No stamp for the slice the car is first seen in: we do not know
        // when it got there. History starts at the first boundary crossed.
        state = { times: new Float64Array(B).fill(NaN), spline, time };
        this._cars.set(car.id, state);
        continue;
      }

      const moved = wrapForward(spline - state.spline);
      if (moved === 0) {
        state.time = time;
        continue;
      }
      if (moved > 1 - MAX_STEP_FRACTION) {
        // Rolling backwards (a spin, reversing out of gravel). History in
        // front of the car is still valid; just follow it.
        state.spline = spline;
        state.time = time;
        continue;
      }
      const dt = time - state.time;
      if (moved > MAX_STEP_FRACTION || (dt > 0 && moved / dt > MAX_LAPS_PER_SECOND)) {
        // Teleport in either direction (back to the pits, session restart
        // putting the car on the grid): history is meaningless. A car parked
        // on the grid must not look like it "just drove" to its slot.
        state.times.fill(NaN);
        state.spline = spline;
        state.time = time;
        continue;
      }

      // Stamp every slice boundary crossed since the last update,
      // interpolating the crossing time linearly.
      const from = state.spline * B;
      const to = from + moved * B;
      for (let boundary = Math.floor(from) + 1; boundary <= to; boundary++) {
        const fraction = (boundary - from) / (to - from);
        state.times[boundary % B] = state.time + dt * fraction;
      }
      state.spline = spline;
      state.time = time;
    }

    for (const id of this._cars.keys()) {
      if (!seen.has(id)) this._cars.delete(id);
    }
  }

  /**
   * How long ago car `aheadId` was at track position `spline`.
   * That is the time gap from the car ahead to something now at `spline`.
   * @returns {number|null} seconds, or null when there is no usable history
   */
  timeSince(aheadId, spline, now) {
    const state = this._cars.get(aheadId);
    if (!state) return null;

    const B = this._buckets;
    const p = normalise(spline) * B;
    const index = Math.floor(p);
    const within = p - index;
    const entered = state.times[index];
    if (Number.isNaN(entered)) return null;

    let at;
    const aheadP = state.spline * B;
    if (Math.floor(aheadP) === index && aheadP - index >= within) {
      // The car ahead is still inside this slice: interpolate between
      // entering the slice and where it is right now.
      const span = aheadP - index;
      at = span > 0 ? entered + (state.time - entered) * (within / span) : entered;
    } else {
      const left = state.times[(index + 1) % B];
      at = Number.isNaN(left) || left < entered ? entered : entered + (left - entered) * within;
    }

    const gap = now - at;
    if (!(gap >= 0) || gap > MAX_GAP_SECONDS) return null;
    return gap;
  }
}

function normalise(spline) {
  if (!Number.isFinite(spline)) return 0;
  const s = spline - Math.floor(spline);
  return s >= 1 ? 0 : s;
}

/** Maps a spline difference to [0, 1): how far forward `delta` is. */
function wrapForward(delta) {
  const d = delta - Math.floor(delta);
  return d >= 1 ? 0 : d;
}

module.exports = { GapTracker, MAX_GAP_SECONDS };
