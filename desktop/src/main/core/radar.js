'use strict';

/**
 * Proximity radar: where the cars right around the focused car are, in that
 * car's own frame (metres to the right, metres ahead).
 *
 * The game gives world positions but no orientation for opponents, so each
 * car's heading is taken from the direction it is moving in.
 *
 * World axes, checked against the racing lines of six circuits whose
 * direction is known: looking down on the track, +x is right and +z is
 * down. A car heading along (hx, hz) therefore has its right-hand side
 * along (-hz, hx).
 */

/** A car must move this far before its direction of travel is trusted (metres). */
const HEADING_STEP = 1;
/** A jump this long in one update is a teleport, not driving (metres). */
const TELEPORT_STEP = 40;

const RANGE_AHEAD = 12; // metres shown ahead of and behind the focused car
const RANGE_SIDE = 9; // metres shown to each side
/** Generic car footprint: the API has no dimensions. */
const CAR_LENGTH = 4.7;
const CAR_WIDTH = 1.9;
/** A car within this much of being level, nose to tail, counts as alongside (metres). */
const ALONGSIDE_LENGTH = CAR_LENGTH;
/** ...if it is also no further than this to the side, centre to centre (metres). */
const ALONGSIDE_SIDE = 5.5;
/** Closer than this side to side is the same lane: ahead or behind, not alongside. */
const SAME_LANE = 1.0;

class Radar {
  constructor() {
    /** @type {Map<number, {x: number, z: number, hx: number, hz: number, known: boolean}>} */
    this._cars = new Map();
  }

  reset() {
    this._cars.clear();
  }

  /**
   * Feeds the current world positions; call for every snapshot.
   * @param {{id: number, x: number, z: number}[]} cars
   */
  update(cars) {
    const seen = new Set();
    for (const car of cars) {
      if (!Number.isFinite(car.x) || !Number.isFinite(car.z)) continue;
      seen.add(car.id);
      const state = this._cars.get(car.id);
      if (!state) {
        this._cars.set(car.id, { x: car.x, z: car.z, hx: 0, hz: 0, known: false });
        continue;
      }
      const dx = car.x - state.x;
      const dz = car.z - state.z;
      const moved = Math.hypot(dx, dz);
      if (moved >= TELEPORT_STEP) {
        // Back to the pits or onto the grid: the old direction means nothing.
        Object.assign(state, { x: car.x, z: car.z, known: false });
      } else if (moved >= HEADING_STEP) {
        Object.assign(state, { x: car.x, z: car.z, hx: dx / moved, hz: dz / moved, known: true });
      }
    }
    for (const id of this._cars.keys()) if (!seen.has(id)) this._cars.delete(id);
  }

  /**
   * @param {import('../telemetry/telemetryHub').Snapshot} snapshot
   * @param {(spline: number) => [number, number]|null} [trackDirection]
   *   direction of the track at a lap position, used until the focused car has moved
   * @returns {{ready: boolean, left: boolean, right: boolean,
   *            cars: {id: number, side: number, ahead: number, angle: number, alongside: boolean}[]}}
   *   `side` > 0 is to the right, `ahead` > 0 is in front, `angle` is the
   *   other car's heading relative to ours in degrees (clockwise),
   *   `alongside` marks a car level with ours in the next lane
   */
  view(snapshot, trackDirection = null) {
    const empty = { ready: false, left: false, right: false, cars: [] };
    const focus = snapshot.cars.find((car) => car.id === snapshot.focusedCarId) || snapshot.cars[0];
    if (!focus || !Number.isFinite(focus.x) || !Number.isFinite(focus.z)) return empty;

    const own = this._heading(focus, trackDirection);
    if (!own) return empty; // not moved yet and no map: the frame is unknown

    const [hx, hz] = own;
    const view = { ready: true, left: false, right: false, cars: [] };
    for (const car of snapshot.cars) {
      // Cars parked in their pit box are scenery, not traffic.
      if (car.id === focus.id || car.inPitBox) continue;
      if (!Number.isFinite(car.x) || !Number.isFinite(car.z)) continue;
      const dx = car.x - focus.x;
      const dz = car.z - focus.z;
      const ahead = dx * hx + dz * hz;
      const side = -dx * hz + dz * hx;
      if (Math.abs(ahead) > RANGE_AHEAD || Math.abs(side) > RANGE_SIDE) continue;

      const other = this._heading(car, trackDirection) || own;
      // Clockwise angle from our heading to theirs, seen from above.
      const angle = Math.atan2(hx * other[1] - hz * other[0], hx * other[0] + hz * other[1]) * (180 / Math.PI);
      const alongside = Math.abs(ahead) < ALONGSIDE_LENGTH &&
        Math.abs(side) >= SAME_LANE && Math.abs(side) <= ALONGSIDE_SIDE;
      view.cars.push({
        id: car.id, side: round2(side), ahead: round2(ahead), angle: Math.round(angle), alongside,
      });
      if (alongside && side > 0) view.right = true;
      if (alongside && side < 0) view.left = true;
    }
    return view;
  }

  _heading(car, trackDirection) {
    const state = this._cars.get(car.id);
    if (state && state.known) return [state.hx, state.hz];
    return trackDirection ? trackDirection(car.spline) : null;
  }
}

function round2(value) {
  return Math.round(value * 100) / 100 + 0;
}

module.exports = { Radar, RANGE_AHEAD, RANGE_SIDE, CAR_LENGTH, CAR_WIDTH };
