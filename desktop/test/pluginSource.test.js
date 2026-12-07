'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const protocol = require('../src/main/telemetry/protocol');
const { PluginSource } = require('../src/main/telemetry/pluginSource');
const { buildPage } = require('./helpers/page');

const STATIC = JSON.stringify({ track: 'monza', cars: [{ id: 0, driver: 'A', model: 'car' }] });

/** In-memory stand-in for SharedMemoryReader. */
class FakeReader {
  constructor(page) {
    this.page = page;
    this.isOpen = false;
    this.exists = true;
    this.size = protocol.MAP_SIZE;
    /** Called before each read; lets a test mutate the page mid-copy. */
    this.beforeRead = null;
    this.reads = 0;
  }

  open() {
    this.isOpen = this.exists;
    return this.isOpen;
  }

  read(target, offset = 0, length = target.length) {
    if (!this.isOpen) return false;
    this.reads += 1;
    if (this.beforeRead) this.beforeRead(this.reads, offset);
    this.page.copy(target, 0, offset, offset + length);
    return true;
  }

  close() {
    this.isOpen = false;
  }
}

function setup() {
  const page = buildPage({ cars: 1, staticJson: STATIC });
  const reader = new FakeReader(page);
  const clock = { now: 0 };
  const source = new PluginSource({ reader, now: () => clock.now });
  const beat = () => page.writeUInt32LE(page.readUInt32LE(12) + 1, 12);
  return { page, reader, clock, source, beat };
}

test('reports waiting until the page exists, then live frames', () => {
  const { reader, clock, source } = setup();
  reader.exists = false;
  assert.equal(source.poll().state, 'waiting');

  reader.exists = true;
  clock.now = 500; // inside the retry back-off
  assert.equal(source.poll().state, 'waiting');

  clock.now = 1500;
  const { state, frame } = source.poll();
  assert.equal(state, 'live');
  assert.equal(frame.static.track, 'monza');
  assert.equal(frame.cars.length, 1);
  assert.equal(frame.focusedCar, 1);
});

test('retries when the writer is mid-update (odd sequence)', () => {
  const { page, reader, source } = setup();
  page.writeUInt32LE(5, 8); // odd: write in progress
  reader.beforeRead = (count) => {
    if (count === 2) page.writeUInt32LE(6, 8); // writer finishes
  };
  const { state, frame } = source.poll();
  assert.equal(state, 'live');
  assert.ok(frame);
});

test('retries when the page changes while it is being copied', () => {
  const { page, reader, source } = setup();
  let bumped = false;
  reader.beforeRead = (_count, offset) => {
    // First sequence re-check: pretend a whole write happened in between.
    if (offset === 8 && !bumped) {
      bumped = true;
      page.writeUInt32LE(6, 8);
      page.writeDoubleLE(99, 16);
    }
  };
  const { frame } = source.poll();
  assert.equal(frame.clock, 99, 'must return the second, consistent copy');
});

test('goes stale when the heartbeat stops and recovers when it resumes', () => {
  const { clock, source, beat } = setup();
  assert.equal(source.poll().state, 'live');

  clock.now = 1000;
  assert.equal(source.poll().state, 'live', 'still within the grace period');

  clock.now = 2500;
  const stale = source.poll();
  assert.equal(stale.state, 'stale');
  assert.equal(stale.frame, null);

  beat();
  clock.now = 2600;
  assert.equal(source.poll().state, 'live');
});

test('releases its handle while stale so a closed game is noticed', () => {
  const { reader, clock, source } = setup();
  source.poll();
  clock.now = 4000;
  assert.equal(source.poll().state, 'stale');
  assert.equal(reader.isOpen, false, 'handle released');

  reader.exists = false; // the game has exited
  clock.now = 6000;
  assert.equal(source.poll().state, 'waiting');
});

test('treats a cleared magic as a clean plugin shutdown', () => {
  const { page, reader, source } = setup();
  assert.equal(source.poll().state, 'live');
  page.writeUInt32LE(0, 0);
  assert.equal(source.poll().state, 'waiting');
  assert.equal(reader.isOpen, false);
});

test('ignores a mapping that is too small to be ours', () => {
  const { reader, source } = setup();
  reader.size = 4096;
  assert.equal(source.poll().state, 'waiting');
  assert.equal(reader.isOpen, false);
});

test('re-reads the static block only when its revision changes', () => {
  const { page, source, beat } = setup();
  const first = source.poll().frame;

  beat();
  const second = source.poll().frame;
  assert.equal(second.static, first.static, 'same parsed object reused');

  const updated = JSON.stringify({ track: 'spa', cars: [] });
  page.write(updated, protocol.STATIC_OFFSET, 'utf8');
  page.writeUInt32LE(Buffer.byteLength(updated), 28);
  page.writeUInt32LE(10, 24);
  beat();
  assert.equal(source.poll().frame.static.track, 'spa');
});
