'use strict';

/**
 * Classification of the field. Shared by the Relative (position column) and
 * the future Standings overlay.
 */

/** Laps completed plus progress around the current one. */
function totalDistance(car) {
  return car.lapCount + car.spline;
}

/**
 * @param {object[]} cars snapshot cars
 * @param {string} sessionType 'race' ranks by track order, anything else by best lap
 * @returns {Map<number, number>} car id -> position (1-based)
 */
function computePositions(cars, sessionType) {
  const sorted = [...cars];

  if (sessionType === 'race') {
    // Prefer the game's own real-time order: it handles the start (cars
    // still behind the line), finishers and penalties. Only its ordering is
    // used, so it does not matter whether the game counts from 0 or 1.
    sorted.sort((a, b) => {
      const aValid = a.realtimePos >= 0;
      const bValid = b.realtimePos >= 0;
      if (aValid && bValid && a.realtimePos !== b.realtimePos) return a.realtimePos - b.realtimePos;
      if (aValid !== bValid) return aValid ? -1 : 1;
      return totalDistance(b) - totalDistance(a) || a.id - b.id;
    });
  } else {
    sorted.sort((a, b) => {
      const aTimed = a.bestLapMs > 0;
      const bTimed = b.bestLapMs > 0;
      if (aTimed && bTimed && a.bestLapMs !== b.bestLapMs) return a.bestLapMs - b.bestLapMs;
      if (aTimed !== bTimed) return aTimed ? -1 : 1;
      return a.id - b.id;
    });
  }

  const positions = new Map();
  sorted.forEach((car, index) => positions.set(car.id, index + 1));
  return positions;
}

module.exports = { computePositions, totalDistance };
