'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { AcNativeSource } = require('../src/main/telemetry/acNativeSource');

/** The game's three pages, as buffers the test can write into. */
function setup() {
  const pages = { graphics: Buffer.alloc(4096), static: Buffer.alloc(4096), physics: Buffer.alloc(4096) };
  const reader = (page) => ({
    isOpen: false,
    size: page.length,
    open() { this.isOpen = true; return true; },
    close() { this.isOpen = false; },
    read(target) { page.copy(target, 0, 0, target.length); return true; },
  });
  let now = 0;
  const source = new AcNativeSource({
    readers: { graphics: reader(pages.graphics), static: reader(pages.static), physics: reader(pages.physics) },
    now: () => now,
  });
  pages.graphics.writeInt32LE(1, 0); // packet id
  pages.graphics.writeInt32LE(2, 4); // status: live
  return { pages, poll: () => { now += 5000; return source.poll(); } }; // far enough apart to re-read the static page
}

test('a car without a hybrid system has no ers', () => {
  const { poll } = setup();
  assert.equal(poll().ers, null);
});

test('reads battery, deployment and modes of a car with ERS', () => {
  const { pages, poll } = setup();
  // Values seen on a live car: 4 MJ a lap, four delivery profiles.
  pages.static.writeInt32LE(1, 500); // hasERS
  pages.static.writeInt32LE(4, 516); // ersPowerControllerCount
  pages.static.writeFloatLE(4000000, 592); // ersMaxJ
  pages.physics.writeFloatLE(0.6875, 256); // kersCharge
  pages.physics.writeFloatLE(0.625, 260); // kersInput
  pages.physics.writeInt32LE(5, 320); // ersRecoveryLevel
  pages.physics.writeInt32LE(3, 324); // ersPowerLevel
  pages.physics.writeInt32LE(1, 328); // ersHeatCharging
  pages.physics.writeInt32LE(0, 332); // ersIsCharging
  pages.physics.writeFloatLE(2706.5, 336); // kersCurrentKJ
  assert.deepEqual(poll().ers, {
    charge: 0.6875, input: 0.625, charging: false, lapKJ: 2706.5, lapMaxKJ: 4000,
    modes: { recovery: 5, power: 3, powerCount: 4, heatCharging: true },
  });
});

test('a plain KERS has a charge and a limit, but no modes', () => {
  const { pages, poll } = setup();
  pages.static.writeInt32LE(1, 504); // hasKERS
  pages.static.writeFloatLE(400000, 508); // kersMaxJ
  pages.physics.writeFloatLE(1, 256);
  const { ers } = poll();
  assert.equal(ers.lapMaxKJ, 400);
  assert.equal(ers.modes, null);
});
