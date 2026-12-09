'use strict';

const { computePositions, totalDistance } = require('./standings');
const { carTints } = require('./carTint');

/** Floor for the distance/speed fallback so a stationary car does not produce absurd gaps. */
const MIN_REFERENCE_SPEED = 20; // m/s
/** Cars always shown from the top of the order when the field does not fit. */
const LEADERS_KEPT = 3;

/**
 * Builds the view model of the Standings overlay: the classification with
 * the gap to the leader, best and last laps.
 *
 * Gap columns:
 *   race            time behind the leader, or whole laps down (`laps` > 0)
 *   other sessions  best lap minus the fastest best lap
 *
 * @param {import('../telemetry/telemetryHub').Snapshot} snapshot
 * @param {import('./gapTracker').GapTracker} tracker already updated with this snapshot
 * @param {{rows?: number}} [options] most rows to show
 */
function buildStandings(snapshot, tracker, { rows = 12 } = {}) {
  const { cars, session } = snapshot;
  const model = {
    session: {
      type: session.type,
      flag: session.flag,
      track: session.track,
      timeLeftMs: session.timeLeftMs,
      totalLaps: session.totalLaps,
      completedLaps: session.completedLaps,
    },
    total: cars.length,
    rows: [],
  };
  if (cars.length === 0) return model;

  const isRace = session.type === 'race';
  const positions = computePositions(cars, session.type);
  const ordered = [...cars].sort((a, b) => positions.get(a.id) - positions.get(b.id));
  const leader = ordered[0];
  const focus = cars.find((car) => car.id === snapshot.focusedCarId) || cars[0];
  const fastestMs = ordered.reduce(
    (best, car) => (car.bestLapMs > 0 && (best === 0 || car.bestLapMs < best) ? car.bestLapMs : best), 0);

  const tintOf = carTints(cars);
  const all = ordered.map((car) => ({
    carId: car.id,
    position: positions.get(car.id),
    driver: car.driver,
    model: car.model,
    tint: tintOf(car.model),
    isFocus: car.id === focus.id,
    inPit: car.inPitLane || car.inPitBox,
    finished: Boolean(car.finished),
    bestLapMs: car.bestLapMs,
    lastLapMs: car.lastLapMs,
    isFastest: fastestMs > 0 && car.bestLapMs === fastestMs,
    separated: false,
    ...(isRace ? raceGap(car, leader, tracker, snapshot) : lapGap(car, fastestMs)),
  }));

  model.rows = pickRows(all, all.findIndex((row) => row.isFocus), rows);
  return model;
}

/** Time or laps behind the race leader. */
function raceGap(car, leader, tracker, snapshot) {
  if (car.id === leader.id) return { gap: 0, laps: 0, estimated: false };

  // How far ahead on the road the leader is, as a fraction of a lap.
  const d = wrapForward(leader.spline - car.spline);
  // Whole laps down. Rounding absorbs the first lap, where the game's lap
  // counter is 0 for every car on both sides of the start line.
  const laps = Math.max(0, Math.round(totalDistance(leader) - totalDistance(car) - d));
  if (laps >= 1) return { gap: null, laps, estimated: false };

  const measured = tracker.timeSince(leader.id, car.spline, snapshot.time);
  if (measured !== null) return { gap: measured, laps: 0, estimated: false };

  const trackLength = snapshot.session.trackLength;
  if (!(trackLength > 0)) return { gap: null, laps: 0, estimated: true };
  return {
    gap: (d * trackLength) / Math.max(car.speedMs, MIN_REFERENCE_SPEED),
    laps: 0,
    estimated: true,
  };
}

/** Best lap compared with the fastest best lap of the session. */
function lapGap(car, fastestMs) {
  if (!(car.bestLapMs > 0) || !(fastestMs > 0)) return { gap: null, laps: 0, estimated: false };
  return { gap: (car.bestLapMs - fastestMs) / 1000, laps: 0, estimated: false };
}

/**
 * Chooses which rows to show when the field is larger than the overlay: the
 * leaders, then a window around the focused car. The first row after a jump
 * in the order is marked `separated` so the page can draw a divider.
 */
function pickRows(all, focusIndex, rows) {
  rows = Math.max(1, Math.floor(rows));
  if (all.length <= rows) return all;

  const kept = rows > LEADERS_KEPT + 2 ? LEADERS_KEPT : Math.min(1, rows - 1);
  const windowSize = rows - kept;
  if (focusIndex < 0 || focusIndex < rows - Math.floor(windowSize / 2)) return all.slice(0, rows);

  const start = Math.min(
    Math.max(kept, focusIndex - Math.floor((windowSize - 1) / 2)),
    all.length - windowSize);
  const window = all.slice(start, start + windowSize);
  if (start > kept && window.length > 0) window[0] = { ...window[0], separated: true };
  return [...all.slice(0, kept), ...window];
}

/** Maps a spline difference to [0, 1): how far forward `delta` is. */
function wrapForward(delta) {
  const d = delta - Math.floor(delta);
  return d >= 1 ? 0 : d;
}

module.exports = { buildStandings, pickRows };
