'use strict';

const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const registry = require('../overlays/registry');

const FILE_VERSION = 1;
const SAVE_DEBOUNCE_MS = 400;
const SESSION_TYPES = ['practice', 'qualify', 'race', 'hotlap', 'timeattack', 'drift', 'drag'];
const NAME_MAX = 40;

/**
 * @typedef {object} OverlayPlacement
 * @property {boolean} enabled
 * @property {number} x        screen position of the top-left corner (DIP)
 * @property {number} y
 * @property {number} scale
 * @property {number} opacity
 * @property {Object<string, number>} settings
 *
 * @typedef {object} Layout
 * @property {string} id
 * @property {string} name
 * @property {{cars: string[], sessions: string[]}} activation
 * @property {Object<string, OverlayPlacement>} overlays keyed by overlay id
 */

/**
 * Persists layouts as JSON. Everything read from disk is sanitised against
 * the overlay registry, so a hand-edited or outdated file can never put the
 * app in a broken state. Emits 'change' after every mutation.
 */
class LayoutStore extends EventEmitter {
  /** @param {string} filePath */
  constructor(filePath) {
    super();
    this._filePath = filePath;
    this._saveTimer = null;
    this._data = defaultData();
  }

  load() {
    let raw = null;
    try {
      raw = JSON.parse(fs.readFileSync(this._filePath, 'utf8'));
    } catch (error) {
      if (error.code !== 'ENOENT') {
        // Keep the unreadable file for the user instead of overwriting it.
        try {
          fs.renameSync(this._filePath, `${this._filePath}.corrupt-${Date.now()}`);
        } catch { /* nothing more we can do */ }
      }
    }
    this._data = sanitiseData(raw);
    return this;
  }

  /** Writes pending changes immediately (call before quitting). */
  flush() {
    if (!this._saveTimer) return;
    clearTimeout(this._saveTimer);
    this._saveTimer = null;
    this._write();
  }

  // -- queries -------------------------------------------------------------

  /** Deep copy, safe to hand to IPC. */
  getState() {
    return structuredClone(this._data);
  }

  get autoSwitch() {
    return this._data.autoSwitch;
  }

  get layouts() {
    return this._data.layouts;
  }

  /** @returns {Layout} */
  get activeLayout() {
    return this._find(this._data.activeLayoutId) || this._data.layouts[0];
  }

  // -- mutations -----------------------------------------------------------

  setActive(id) {
    if (!this._find(id) || this._data.activeLayoutId === id) return false;
    this._data.activeLayoutId = id;
    this._changed();
    return true;
  }

  setAutoSwitch(enabled) {
    this._data.autoSwitch = Boolean(enabled);
    this._changed();
  }

  /** Creates a layout, optionally as a copy of `fromId`. Returns its id. */
  createLayout(name, fromId) {
    const source = this._find(fromId);
    const layout = sanitiseLayout({
      id: crypto.randomUUID(),
      name: cleanName(name) || 'New layout',
      // Rules are not copied: two layouts with identical rules would be ambiguous.
      overlays: source ? structuredClone(source.overlays) : undefined,
    });
    this._data.layouts.push(layout);
    this._data.activeLayoutId = layout.id;
    this._changed();
    return layout.id;
  }

  deleteLayout(id) {
    if (this._data.layouts.length <= 1) return false;
    const index = this._data.layouts.findIndex((layout) => layout.id === id);
    if (index < 0) return false;
    this._data.layouts.splice(index, 1);
    if (this._data.activeLayoutId === id) this._data.activeLayoutId = this._data.layouts[0].id;
    this._changed();
    return true;
  }

  renameLayout(id, name) {
    const layout = this._find(id);
    const cleaned = cleanName(name);
    if (!layout || !cleaned) return false;
    layout.name = cleaned;
    this._changed();
    return true;
  }

  setActivation(id, activation) {
    const layout = this._find(id);
    if (!layout) return false;
    layout.activation = sanitiseActivation(activation);
    this._changed();
    return true;
  }

  /**
   * Applies a partial update to one overlay of one layout.
   * @param {string} layoutId
   * @param {string} overlayId
   * @param {Partial<OverlayPlacement>} patch
   */
  updateOverlay(layoutId, overlayId, patch) {
    const layout = this._find(layoutId);
    const definition = registry.getOverlay(overlayId);
    if (!layout || !definition || !patch || typeof patch !== 'object') return false;
    const current = layout.overlays[overlayId];
    layout.overlays[overlayId] = sanitisePlacement(definition, {
      ...current,
      ...patch,
      settings: { ...current.settings, ...(patch.settings || {}) },
    });
    this._changed();
    return true;
  }

  // -- internals -----------------------------------------------------------

  _find(id) {
    return this._data.layouts.find((layout) => layout.id === id) || null;
  }

  _changed() {
    clearTimeout(this._saveTimer);
    this._saveTimer = setTimeout(() => {
      this._saveTimer = null;
      this._write();
    }, SAVE_DEBOUNCE_MS);
    this.emit('change');
  }

  _write() {
    // Write-then-rename so a crash mid-save cannot truncate the file.
    const tmp = `${this._filePath}.tmp`;
    try {
      fs.mkdirSync(path.dirname(this._filePath), { recursive: true });
      fs.writeFileSync(tmp, JSON.stringify(this._data, null, 2));
      fs.renameSync(tmp, this._filePath);
    } catch (error) {
      this.emit('save-error', error);
    }
  }
}

// -- sanitising ------------------------------------------------------------

function defaultData() {
  const layout = sanitiseLayout({ id: 'default', name: 'Default' });
  return { version: FILE_VERSION, activeLayoutId: layout.id, autoSwitch: true, layouts: [layout] };
}

function sanitiseData(raw) {
  if (!raw || typeof raw !== 'object' || !Array.isArray(raw.layouts)) return defaultData();

  const seen = new Set();
  const layouts = [];
  for (const entry of raw.layouts) {
    if (!entry || typeof entry !== 'object') continue;
    const layout = sanitiseLayout(entry);
    if (seen.has(layout.id)) continue;
    seen.add(layout.id);
    layouts.push(layout);
  }
  if (layouts.length === 0) return defaultData();

  return {
    version: FILE_VERSION,
    activeLayoutId: seen.has(raw.activeLayoutId) ? raw.activeLayoutId : layouts[0].id,
    autoSwitch: raw.autoSwitch !== false,
    layouts,
  };
}

function sanitiseLayout(raw) {
  const overlays = {};
  for (const definition of registry.OVERLAYS) {
    overlays[definition.id] = sanitisePlacement(definition, raw.overlays && raw.overlays[definition.id]);
  }
  return {
    id: typeof raw.id === 'string' && raw.id ? raw.id.slice(0, 64) : crypto.randomUUID(),
    name: cleanName(raw.name) || 'Layout',
    activation: sanitiseActivation(raw.activation),
    overlays,
  };
}

function sanitiseActivation(raw) {
  const list = (value, allowed) => {
    if (!Array.isArray(value)) return [];
    const cleaned = value
      .filter((item) => typeof item === 'string')
      .map((item) => item.trim().slice(0, 96))
      .filter((item) => item && (!allowed || allowed.includes(item)));
    return [...new Set(cleaned)].slice(0, 64);
  };
  return {
    cars: list(raw && raw.cars),
    sessions: list(raw && raw.sessions, SESSION_TYPES),
  };
}

function sanitisePlacement(definition, raw) {
  const source = raw && typeof raw === 'object' ? raw : {};
  const d = definition.defaults;
  const settings = {};
  for (const [key, spec] of Object.entries(definition.settings)) {
    const value = source.settings ? source.settings[key] : undefined;
    settings[key] = Math.round(clamp(value, spec.min, spec.max, spec.default));
  }
  return {
    enabled: typeof source.enabled === 'boolean' ? source.enabled : d.enabled,
    x: Math.round(clamp(source.x, -100000, 100000, d.x)),
    y: Math.round(clamp(source.y, -100000, 100000, d.y)),
    scale: round2(clamp(source.scale, registry.SCALE_MIN, registry.SCALE_MAX, d.scale)),
    opacity: round2(clamp(source.opacity, registry.OPACITY_MIN, registry.OPACITY_MAX, d.opacity)),
    settings,
  };
}

function clamp(value, min, max, fallback) {
  if (typeof value !== 'number' || !Number.isFinite(value)) return fallback;
  return Math.min(max, Math.max(min, value));
}

function round2(value) {
  return Math.round(value * 100) / 100;
}

function cleanName(name) {
  return typeof name === 'string' ? name.trim().slice(0, NAME_MAX) : '';
}

module.exports = { LayoutStore, SESSION_TYPES };
