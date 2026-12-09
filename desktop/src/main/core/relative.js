'use strict';

const { computePositions, totalDistance } = require('./standings');
const { carTints } = require('./carTint');

/** Floor for the distance/speed fallback so a stationary car does not produce absurd gaps. */
const MIN_REFERENCE_SPEED = 20; // m/s

/**
 * Signed track distance from `from` to `to` as a fraction of a lap,
 * in (-0.5, 0.5]: positive means `to` is ahead on the road.
 */
function relativeSpline(to, from) {
  let d = (to - from) % 1;
  if (d > 0.5) d -= 1;
  else if (d <= -0.5) d += 1;
  return d;
}

/**
 * Builds the view model of the Relative overlay: the cars physically around
 * the focused car, nearest in the middle, with time gaps.
 *
 * Gap sign convention: positive = ahead on the road, negative = behind.
 *
 * @param {import('../telemetry/telemetryHub').Snapshot} snapshot
 * @param {import('./gapTracker').GapTracker} tracker already updated with this snapshot
 * @param {{rowsAhead?: number, rowsBehind?: number}} [options]
 */
function buildRelative(snapshot, tracker, { rowsAhead = 3, rowsBehind = 3 } = {}) {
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
    rows: [],
  };

  const focus = cars.find((car) => car.id === snapshot.focusedCarId) || cars[0];
  if (!focus) return model;

  const isRace = session.type === 'race';
  const positions = computePositions(cars, session.type);

  const ahead = [];
  const behind = [];
  for (const car of cars) {
    if (car.id === focus.id) continue;
    // A car parked in its pit box is not traffic: it would sit in the list
    // as "ahead" or "behind" for as long as you lap past the pits. Cars
    // driving through the pit lane, or stopped out on the circuit, stay.
    if (car.inPitBox) continue;
    const d = relativeSpline(car.spline, focus.spline);
    (d > 0 ? ahead : behind).push({ car, d });
  }
  ahead.sort((a, b) => a.d - b.d); // nearest first
  behind.sort((a, b) => b.d - a.d); // nearest first

  const tintOf = carTints(cars);
  const toRow = ({ car, d }) => {
    const { gap, estimated } = gapTo(car, d, focus, tracker, snapshot);
    return {
      carId: car.id,
      position: positions.get(car.id) || 0,
      driver: car.driver,
      model: car.model,
      tint: tintOf(car.model),
      gap,
      estimated,
      isFocus: false,
      inPit: car.inPitLane || car.inPitBox,
      lapDelta: isRace ? lapDelta(car, focus, d, positions) : 0,
      lastLapMs: car.lastLapMs,
      bestLapMs: car.bestLapMs,
    };
  };

  // Rows one side cannot use go to the other, so the overlay always shows
  // as many cars as it has room for: the leader of a bunched field has
  // nobody ahead and sees more of the cars behind instead of blank rows.
  const spareAhead = Math.max(0, rowsAhead - ahead.length);
  const spareBehind = Math.max(0, rowsBehind - behind.length);
  const showAhead = Math.min(ahead.length, rowsAhead + spareBehind);
  const showBehind = Math.min(behind.length, rowsBehind + spareAhead);

  model.rows = [
    ...ahead.slice(0, showAhead).reverse().map(toRow), // farthest ahead on top
    {
      carId: focus.id,
      position: positions.get(focus.id) || 0,
      driver: focus.driver,
      model: focus.model,
      tint: tintOf(focus.model),
      gap: 0,
      estimated: false,
      isFocus: true,
      inPit: focus.inPitLane || focus.inPitBox,
      lapDelta: 0,
      lastLapMs: focus.lastLapMs,
      bestLapMs: focus.bestLapMs,
    },
    ...behind.slice(0, showBehind).map(toRow),
  ];
  return model;
}

/** Signed time gap from the focused car to `car`. */
function gapTo(car, d, focus, tracker, snapshot) {
  const isAhead = d > 0;
  // The gap is always measured as "how long ago was the leading car of the
  // pair where the trailing car is now".
  const measured = isAhead
    ? tracker.timeSince(car.id, focus.spline, snapshot.time)
    : tracker.timeSince(focus.id, car.spline, snapshot.time);
  if (measured !== null) return { gap: isAhead ? measured : -measured, estimated: false };

  // No history yet (session just started, car just left the pits):
  // fall back to distance over speed.
  const trackLength = snapshot.session.trackLength;
  if (!(trackLength > 0)) return { gap: null, estimated: true };
  const trailing = isAhead ? focus : car;
  const speed = Math.max(trailing.speedMs, MIN_REFERENCE_SPEED);
  return { gap: (d * trackLength) / speed, estimated: true };
}

/**
 * Whole laps `car` is ahead (+) or behind (-) of the focused car in the race.
 * Drives the "lapping you" / "being lapped" colouring.
 */
function lapDelta(car, focus, d, positions) {
  const delta = Math.round(totalDistance(car) - totalDistance(focus) - d);
  if (delta === 0) return 0;

  // Lap counters are unreliable until everyone has crossed the line after
  // the start. A car that is genuinely laps ahead must also be classified
  // ahead (and vice versa); otherwise ignore the counter.
  const carPos = positions.get(car.id);
  const focusPos = positions.get(focus.id);
  if (delta > 0 && carPos > focusPos) return 0;
  if (delta < 0 && carPos < focusPos) return 0;
  return delta;
}

module.exports = { buildRelative, relativeSpline };
