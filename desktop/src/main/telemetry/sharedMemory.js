'use strict';

/**
 * Read-only access to Windows named shared memory (file mappings).
 *
 * Electron forbids external ArrayBuffers (V8 sandbox), so a mapped view can
 * not be exposed to JavaScript directly. Instead the view is copied into an
 * ordinary Buffer with RtlMoveMemory on every read, which costs microseconds
 * for the page sizes involved.
 */

const FILE_MAP_READ = 0x0004;
const MEMORY_BASIC_INFORMATION_SIZE = 48; // x64
const REGION_SIZE_OFFSET = 24;

let win32 = null;

/** Binds the kernel32 functions lazily so non-Windows tooling can load this file. */
function api() {
  if (win32) return win32;
  if (process.platform !== 'win32') {
    throw new Error('Shared-memory telemetry is only available on Windows');
  }
  const koffi = require('koffi');
  const kernel32 = koffi.load('kernel32.dll');
  // Handles and addresses are declared as uintptr_t so they stay plain
  // numbers and offsets can be added without pointer objects.
  win32 = {
    OpenFileMappingW: kernel32.func(
      'uintptr_t OpenFileMappingW(uint32_t access, int inherit, str16 name)'),
    MapViewOfFile: kernel32.func(
      'uintptr_t MapViewOfFile(uintptr_t mapping, uint32_t access, uint32_t offsetHigh, uint32_t offsetLow, uintptr_t bytes)'),
    UnmapViewOfFile: kernel32.func('int UnmapViewOfFile(uintptr_t address)'),
    CloseHandle: kernel32.func('int CloseHandle(uintptr_t handle)'),
    VirtualQuery: kernel32.func(
      'uintptr_t VirtualQuery(uintptr_t address, void *info, uintptr_t length)'),
    RtlMoveMemory: kernel32.func(
      'void RtlMoveMemory(void *destination, uintptr_t source, uintptr_t length)'),
  };
  return win32;
}

class SharedMemoryReader {
  /** @param {string} name e.g. "Local\\acpmf_graphics" */
  constructor(name) {
    this.name = name;
    this._handle = 0;
    this._address = 0;
    this._size = 0;
  }

  get isOpen() {
    return this._address !== 0;
  }

  /** Number of readable bytes in the mapped view (0 when closed). */
  get size() {
    return this._size;
  }

  /**
   * Opens the mapping if it exists.
   * @returns {boolean} true when the mapping is open
   */
  open() {
    if (this.isOpen) return true;
    const k = api();

    const handle = Number(k.OpenFileMappingW(FILE_MAP_READ, 0, this.name));
    if (!handle) return false;

    const address = Number(k.MapViewOfFile(handle, FILE_MAP_READ, 0, 0, 0));
    if (!address) {
      k.CloseHandle(handle);
      return false;
    }

    // Ask the OS how large the view really is; the creator decides the
    // size, and reading past the end would crash the whole app.
    const info = Buffer.alloc(MEMORY_BASIC_INFORMATION_SIZE);
    const written = Number(k.VirtualQuery(address, info, info.length));
    const size = written >= MEMORY_BASIC_INFORMATION_SIZE
      ? Number(info.readBigUInt64LE(REGION_SIZE_OFFSET))
      : 0;
    if (!size) {
      k.UnmapViewOfFile(address);
      k.CloseHandle(handle);
      return false;
    }

    this._handle = handle;
    this._address = address;
    this._size = size;
    return true;
  }

  /**
   * Copies `length` bytes starting at `offset` of the mapping into `target`.
   * @returns {boolean} false if closed or the range is outside the mapping
   */
  read(target, offset = 0, length = target.length) {
    if (!this.isOpen) return false;
    if (offset < 0 || length < 0 || length > target.length || offset + length > this._size) {
      return false;
    }
    api().RtlMoveMemory(target, this._address + offset, length);
    return true;
  }

  close() {
    if (!this._handle && !this._address) return;
    const k = api();
    if (this._address) k.UnmapViewOfFile(this._address);
    if (this._handle) k.CloseHandle(this._handle);
    this._handle = 0;
    this._address = 0;
    this._size = 0;
  }
}

module.exports = { SharedMemoryReader };
