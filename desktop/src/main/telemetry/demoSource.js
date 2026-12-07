'use strict';

/**
 * Synthetic telemetry for arranging layouts without the game running.
 * Produces the same shapes as PluginSource (`frame`) and AcNativeSource
 * (`native`), so everything downstream is exercised for real.
 */

const DRIVERS = [
  'You', 'Marta Vidal', 'Kenji Arakawa', 'Ole Brandt', 'Priya Nair', 'Tomás Herrera',
  'Lucie Fontaine', 'Dario Conti', 'Sven Åkesson', 'Amara Okafor', 'Jack Whitlock',
  'Mei Tanaka', 'Rafael Souza', 'Nikolai Petrov', 'Hana Kobayashi', 'Elias Lindqvist',
  'Zoë Marchand', 'Callum Reid', 'Ines Carvalho', 'Viktor Halász',
];
const MODELS = [
  'ks_ferrari_488_gt3', 'ks_porsche_911_gt3_r_2016', 'ks_mclaren_650_gt3',
  'ks_audi_r8_lms_2016', 'ks_lamborghini_huracan_gt3',
];
const TRACK_LENGTH = 5793;
const RACE_LAPS = 12;

class DemoSource {
  constructor({ cars = 20 } = {}) {
    this._carCount = cars;
    this.reset();
  }

  reset() {
    this._time = 0;
    this._cars = [];
    for (let i = 0; i < this._carCount; i++) {
      // Car 0 starts mid-pack and laps slightly slower than the leaders,
      // so the relative shows traffic both ways and the odd lapped car.
      const slot = i === 0 ? 9 : i <= 9 ? i - 1 : i;
      this._cars.push({
        id: i,
        baseLap: i === 0 ? 105.4 : 103.6 + ((i * 7) % 11) * 0.5,
        spline: (1 - 0.006 * slot) % 1,
        // Laps travelled since the start (negative on the grid): race order.
        progress: i === this._carCount - 1 ? -1 : -0.006 * slot,
        lapCount: 0,
        lapTime: 0,
        lastLapMs: 0,
        bestLapMs: 0,
        speedMs: 0,
        pit: i === this._carCount - 1,
      });
    }
    this._static = {
      plugin: 'demo',
      track: 'monza',
      layout: '',
      trackLength: TRACK_LENGTH,
      server: '',
      cars: this._cars.map((c) => ({
        id: c.id,
        driver: DRIVERS[c.id % DRIVERS.length],
        model: MODELS[c.id % MODELS.length],
      })),
    };
  }

  /** Advances the simulation by `dt` seconds and returns the current data. */
  step(dt) {
    this._time += dt;
    for (const car of this._cars) {
      if (car.pit) {
        car.spline = 0.015;
        car.speedMs = 0;
        continue;
      }
      const wobble = 1 + 0.35 * Math.sin(car.spline * Math.PI * 6 + car.id);
      const rate = wobble / car.baseLap;
      car.speedMs = rate * TRACK_LENGTH;
      car.spline += rate * dt;
      car.progress += rate * dt;
      car.lapTime += dt;
      if (car.spline >= 1) {
        car.spline -= 1;
        if (car.lapTime > car.baseLap * 0.5) {
          car.lapCount += 1;
          car.lastLapMs = Math.round(car.lapTime * 1000);
          if (!car.bestLapMs || car.lastLapMs < car.bestLapMs) car.bestLapMs = car.lastLapMs;
        }
        car.lapTime = 0;
      }
    }

    const order = [...this._cars].sort((a, b) => b.progress - a.progress);
    const me = this._cars[0];
    const angle = (s) => s * Math.PI * 2;

    const frame = {
      clock: this._time,
      focusedCar: 0,
      staticRev: 1,
      static: this._static,
      cars: this._cars.map((c) => ({
        id: c.id,
        spline: c.spline,
        speedMs: c.speedMs,
        // Three lanes, so cars pass alongside each other and the radar has work to do.
        x: (900 + laneOffset(c.id)) * Math.cos(angle(c.spline)),
        y: 0,
        z: (520 + laneOffset(c.id)) * Math.sin(angle(c.spline)),
        lapCount: c.lapCount,
        lapTimeMs: Math.round(c.lapTime * 1000),
        lastLapMs: c.lastLapMs,
        bestLapMs: c.bestLapMs,
        leaderboardPos: order.indexOf(c) + 1,
        realtimePos: order.indexOf(c),
        connected: true,
        inPitLane: c.pit,
        inPitBox: c.pit,
        lapInvalid: false,
        finished: false,
      })),
      player: {
        gas: Math.max(0, Math.min(1, 0.5 + 0.8 * Math.cos(me.spline * Math.PI * 6))),
        brake: Math.max(0, Math.min(1, (-Math.cos(me.spline * Math.PI * 6) - 0.6) * 2.5)),
        clutch: 1,
        steerDeg: 90 * Math.sin(me.spline * Math.PI * 12),
        gear: 2 + Math.floor(me.speedMs / 14),
        rpm: 4000 + (me.speedMs % 14) * 280,
        speedMs: me.speedMs,
        performanceMeter: 0.25 * Math.sin(this._time * 0.2),
        turboBoost: 0,
      },
    };

    const native = {
      fresh: true,
      status: 'live',
      sessionType: 'race',
      flag: demoFlag(this._time),
      completedLaps: me.lapCount,
      position: order.indexOf(me) + 1,
      timeLeftMs: -1,
      totalLaps: RACE_LAPS,
      fuel: Math.max(0, 60 - this._time * 0.03),
      maxFuel: 110,
      tyres: demoTyres(this._time, me.spline),
      ers: demoErs(this._time, frame.player),
      carModel: MODELS[0],
      track: 'monza',
      trackLength: TRACK_LENGTH,
      numCars: this._carCount,
    };

    return { frame, native };
  }
}

/** Metres from the middle of the road: the player in the middle lane. */
function laneOffset(id) {
  return (((id + 1) % 3) - 1) * 3.4;
}

/** Tyres that warm up over the first minutes and breathe with the corners. */
function demoTyres(time, spline) {
  const warm = 55 + 30 * (1 - Math.exp(-time / 90));
  return [0, 1, 2, 3].map((index) => {
    const front = index < 2;
    const loaded = Math.sin(spline * Math.PI * 6 + (index % 2 ? Math.PI : 0)); // left and right take turns
    const core = warm + (front ? 4 : 0) + 3 * loaded;
    return {
      pressure: 26 + (core - 55) * 0.05,
      wear: Math.max(70, 100 - time * 0.004 * (front ? 1.2 : 1)),
      core,
      inner: core + 5 + 2 * loaded,
      middle: core + 1,
      outer: core - 4 - 2 * loaded,
    };
  });
}

/**
 * A hybrid system, so the ERS block of the Input Telemetry can be seen and
 * arranged: the battery drains on the throttle and fills on the brakes, and
 * the lap's allowance runs down over about a lap.
 */
function demoErs(time, player) {
  const lapMaxKJ = 4000;
  const deploying = player.gas > 0.9;
  return {
    charge: 0.55 + 0.35 * Math.sin(time * 0.11),
    input: deploying ? 0.6 + 0.4 * Math.sin(time * 0.7) ** 2 : 0,
    charging: !deploying && player.brake > 0.1,
    lapKJ: (time * 38) % lapMaxKJ,
    lapMaxKJ,
    modes: { recovery: 5, power: 3, powerCount: 4, heatCharging: true },
  };
}

/** A yellow and a blue flag every 45 seconds, so the Flags overlay can be seen. */
function demoFlag(time) {
  const t = time % 45;
  if (t >= 12 && t < 18) return 'yellow';
  if (t >= 30 && t < 34) return 'blue';
  return 'none';
}

module.exports = { DemoSource };
