/**
 * Smooth motion between telemetry samples.
 *
 * Data arrives 30 to 60 times a second and not evenly: the game, the app's
 * polling and the network each add a few milliseconds either way. Drawing a
 * sample the moment it arrives therefore stutters, however fast the data.
 * Instead every sample carries the time `t` it was taken at (seconds on the
 * game's clock), and the page draws a moment slightly in the past, blended
 * from the two samples around it, on every display frame. Motion then runs
 * at the monitor's refresh rate and at the speed it really happened.
 *
 * The price is a delay of about one sample interval (15 to 45 ms).
 */

/** How quickly the estimate of "game time now" follows the arrivals (per sample). */
const SYNC_GAIN = 0.05;
/** An arrival this far off the estimate (seconds) means a pause ended: start the estimate afresh. */
const RESYNC_AFTER = 0.25;
/** A jump this long in the samples' own time (seconds) is a new session: older samples are dropped. */
const NEW_HISTORY_AFTER = 1;
/** Extra delay on top of the measured interval and jitter (seconds). */
const SAFETY = 0.004;

export class Timeline {
  /**
   * @param {object} [options]
   * @param {number} [options.keep] seconds of history to keep (more than one
   *   sample pair is only needed by pages that draw the past, like a trace)
   */
  constructor({ keep = 1 } = {}) {
    this.keep = keep;
    /** @type {{t: number, value: any}[]} oldest first */
    this.samples = [];
    this.reset();
  }

  reset() {
    this.samples.length = 0;
    this._offset = null; // local seconds minus sample time, smoothed
    this._interval = 0; // seconds between samples, smoothed
    this._jitter = 0; // how uneven the arrivals are (seconds), smoothed
    this._frozen = false;
    this._revision = (this._revision || 0) + 1;
    this._drawn = null;
  }

  /**
   * Shows a fixed picture that is not tied to the clock, e.g. the sample
   * data of edit mode. The last sample is the one drawn.
   * @param {{t: number, value: any}[]} samples oldest first
   */
  freeze(samples) {
    this.reset();
    this.samples.push(...samples);
    this._frozen = true;
  }

  /**
   * @param {number} t when the sample was taken (seconds); anything that is
   *   not a number freezes the timeline on `value`
   * @param {any} value
   * @param {number} [now] local milliseconds, performance.now() by default
   */
  push(t, value, now = performance.now()) {
    if (!Number.isFinite(t)) {
      this.freeze([{ t: 0, value }]);
      return;
    }
    if (this._frozen) this.reset();
    this._revision += 1;

    let last = this.samples[this.samples.length - 1];
    if (last && t === last.t) {
      // The clock stands still (game paused): newest values, same moment.
      last.value = value;
      return;
    }
    if (last && (t < last.t || t - last.t > NEW_HISTORY_AFTER)) {
      this.reset();
      last = undefined;
    }

    const offset = now / 1000 - t;
    if (this._offset === null || Math.abs(offset - this._offset) > RESYNC_AFTER) {
      this._offset = offset;
      this._jitter = 0;
    } else {
      const error = offset - this._offset;
      this._offset += error * SYNC_GAIN;
      this._jitter += (Math.abs(error) - this._jitter) * SYNC_GAIN;
    }
    if (last) {
      const step = t - last.t;
      this._interval = this._interval > 0 ? this._interval + (step - this._interval) * SYNC_GAIN : step;
    }

    this.samples.push({ t, value });
    const oldest = t - this.keep;
    while (this.samples.length > 2 && this.samples[1].t < oldest) this.samples.shift();
  }

  /** How far behind the newest data the picture runs (seconds). */
  get delay() {
    return this._interval + 2 * this._jitter + SAFETY;
  }

  /**
   * The moment to draw, in the samples' own time.
   * @returns {number|null} null while there is nothing to draw
   */
  time(now = performance.now()) {
    const count = this.samples.length;
    if (count === 0) return null;
    const newest = this.samples[count - 1].t;
    if (this._frozen) return newest;
    const wanted = now / 1000 - this._offset - this.delay;
    return Math.min(newest, Math.max(this.samples[0].t, wanted));
  }

  /**
   * The two samples around the moment to draw and how far between them it
   * lies (0 = `a`, 1 = `b`).
   * @returns {{a: any, b: any, k: number, time: number}|null}
   */
  at(now = performance.now()) {
    const time = this.time(now);
    if (time === null) return null;
    const samples = this.samples;
    let index = samples.length - 1;
    while (index > 0 && samples[index - 1].t >= time) index -= 1;
    const b = samples[index];
    const a = index > 0 ? samples[index - 1] : b;
    const span = b.t - a.t;
    const k = span > 0 ? Math.min(1, Math.max(0, (time - a.t) / span)) : 1;
    return { a: a.value, b: b.value, k, time };
  }

  /**
   * Like at(), but null when the picture is the one returned last time, so
   * a page redraws only when something moved (nothing does while the game
   * is paused or the timeline is frozen).
   */
  next(now = performance.now()) {
    const frame = this.at(now);
    if (!frame) return null;
    if (this._drawn && this._drawn.time === frame.time && this._drawn.revision === this._revision) return null;
    this._drawn = { time: frame.time, revision: this._revision };
    return frame;
  }
}

/** Linear blend of two numbers. */
export function lerp(a, b, k) {
  return a + (b - a) * k;
}

/** Blend of two angles in degrees, the short way round. */
export function lerpAngle(a, b, k) {
  const turn = ((((b - a) % 360) + 540) % 360) - 180;
  return a + turn * k;
}
