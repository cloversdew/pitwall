'use strict';

/** Laps averaged for the consumption figure. */
const DEFAULT_WINDOW = 5;
/** A rise of more than this between two samples is a refuel, not sensor noise (litres). */
const REFUEL_STEP = 0.3;
/** Distance to cover before a first-lap estimate is shown (fraction of a lap). */
const MIN_ESTIMATE_DISTANCE = 0.25;

/**
 * Tracks the focused car's fuel use per lap and works out how far the fuel
 * goes and what the race still needs.
 *
 * A lap counts towards the average only if it was driven start to finish on
 * track: laps with a pit visit or a refuel are left out, since they say
 * nothing about normal consumption.
 */
class FuelTracker {
  constructor({ window = DEFAULT_WINDOW } = {}) {
    this._window = window;
    this.reset();
  }

  reset() {
    this._carId = null;
    this._lapCount = null;
    this._lapStartFuel = null; // fuel when the current lap began, null until a line crossing
    this._lapTainted = false;
    this._prevFuel = null;
    this._prevSpline = null;
    this._laps = []; // litres used on recent clean laps, oldest first
    // Laps driven since tracking began, counted from track position alone:
    // the game's lap counter cannot be used across the start of a race.
    this._travelled = 0;
    this._first = null; // { fuel, travelled } to measure the early estimate from
    this._beforeLine = false; // on the grid behind the start line, lap counter still 0
  }

  /**
   * @param {import('../telemetry/telemetryHub').Snapshot} snapshot
   * @returns {object} view model of the Fuel overlay
   */
  update(snapshot) {
    const car = snapshot.cars.find((c) => c.id === snapshot.focusedCarId) || snapshot.cars[0];
    const fuel = snapshot.player ? snapshot.player.fuel : 0;
    const maxFuel = snapshot.player ? snapshot.player.maxFuel : 0;
    if (!car || !(maxFuel > 0)) {
      this.reset();
      return emptyView();
    }

    // Another car, or the lap counter went back (session restart): start over.
    if (car.id !== this._carId || (this._lapCount !== null && car.lapCount < this._lapCount)) {
      this.reset();
      this._carId = car.id;
    }

    if (this._prevSpline !== null) {
      const moved = car.spline - this._prevSpline - Math.floor(car.spline - this._prevSpline);
      if (moved < 0.5) this._travelled += moved; // more is rolling backwards or a teleport
    }
    if (this._first === null) {
      this._first = { fuel, travelled: this._travelled };
      this._beforeLine = car.lapCount === 0 && car.spline > 0.5;
    }
    const refuelled = this._prevFuel !== null && fuel > this._prevFuel + REFUEL_STEP;
    if (this._beforeLine && this._prevSpline !== null && this._prevSpline > 0.8 && car.spline < 0.2) {
      // Crossing the line at the start. The game does not count this (its
      // lap counter stays 0 until lap 1 is complete), but lap 1 begins here.
      this._beforeLine = false;
      this._lapStartFuel = fuel;
      this._lapTainted = false;
    }
    if (refuelled) {
      // The early estimate measures from the first sample; restart it.
      this._first = { fuel, travelled: this._travelled };
    }
    if (refuelled || car.inPitLane || car.inPitBox) this._lapTainted = true;

    if (this._lapCount !== null && car.lapCount > this._lapCount) {
      const used = this._lapStartFuel === null ? 0 : this._lapStartFuel - fuel;
      if (!this._lapTainted && used > 0 && car.lapCount === this._lapCount + 1) {
        this._laps.push(used);
        if (this._laps.length > this._window) this._laps.shift();
      }
      this._lapStartFuel = fuel;
      this._lapTainted = car.inPitLane || car.inPitBox;
    }
    this._lapCount = car.lapCount;
    this._prevFuel = fuel;
    this._prevSpline = car.spline;

    return this._view(snapshot, car, fuel, maxFuel);
  }

  _view(snapshot, car, fuel, maxFuel) {
    let perLap = null;
    let estimated = false;
    if (this._laps.length > 0) {
      perLap = this._laps.reduce((sum, value) => sum + value, 0) / this._laps.length;
    } else {
      // No full lap yet: scale up what has been used so far.
      const covered = this._travelled - this._first.travelled;
      const used = this._first.fuel - fuel;
      if (covered >= MIN_ESTIMATE_DISTANCE && used > 0) {
        perLap = used / covered;
        estimated = true;
      }
    }

    const lapsToGo = this._lapsToGo(snapshot.session, car);
    const toFinish = perLap !== null && lapsToGo !== null ? perLap * lapsToGo : null;
    return {
      available: true,
      fuel,
      maxFuel,
      perLap,
      lastLap: this._laps.length > 0 ? this._laps[this._laps.length - 1] : null,
      estimated,
      lapsOfFuel: perLap !== null ? fuel / perLap : null,
      lapsToGo,
      toFinish,
      // Positive: fuel to spare at the flag. Negative: this much must be added.
      margin: toFinish !== null ? fuel - toFinish : null,
    };
  }

  /** Laps still to drive in a race (fractional), or null when unknown. */
  _lapsToGo(session, car) {
    if (session.type !== 'race') return null;
    if (session.totalLaps > 0) {
      const done = car.lapCount + car.spline - (this._beforeLine ? 1 : 0);
      return Math.max(0, session.totalLaps - done);
    }
    // Timed race: the lap in progress when the clock runs out is completed.
    const referenceMs = car.bestLapMs > 0 ? car.bestLapMs : car.lastLapMs;
    if (session.timeLeftMs > 0 && referenceMs > 0) {
      return Math.max(0, Math.ceil(car.spline + session.timeLeftMs / referenceMs) - car.spline);
    }
    return null;
  }
}

function emptyView() {
  return {
    available: false, fuel: 0, maxFuel: 0, perLap: null, lastLap: null, estimated: false,
    lapsOfFuel: null, lapsToGo: null, toFinish: null, margin: null,
  };
}

module.exports = { FuelTracker };
