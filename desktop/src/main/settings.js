'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** Small JSON key/value file for app-level preferences (not layouts). */
class Settings {
  constructor(filePath) {
    this._filePath = filePath;
    this._values = {};
    try {
      const parsed = JSON.parse(fs.readFileSync(filePath, 'utf8'));
      if (parsed && typeof parsed === 'object') this._values = parsed;
    } catch { /* first run or unreadable: start empty */ }
  }

  get(key, fallback) {
    return key in this._values ? this._values[key] : fallback;
  }

  set(key, value) {
    this._values[key] = value;
    try {
      fs.mkdirSync(path.dirname(this._filePath), { recursive: true });
      fs.writeFileSync(this._filePath, JSON.stringify(this._values, null, 2));
    } catch { /* preferences are best-effort */ }
  }
}

module.exports = { Settings };
