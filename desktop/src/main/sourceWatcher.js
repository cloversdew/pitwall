'use strict';

const fs = require('node:fs');
const path = require('node:path');

const SETTLE_MS = 1500;
const IGNORED = /(^|[\\/])(__pycache__|node_modules)([\\/]|$)|\.pyc$|~$|\.tmp$/;

/**
 * Used only when the app runs straight from its source folder (not an
 * installed build): tells the app when its own files have changed, so the
 * user can restart into the new version instead of installing anything.
 *
 * @param {string[]} directories folders to watch, recursively
 * @param {() => void} onChange called once, after the edits have settled
 * @returns {() => void} stop watching
 */
function watchSources(directories, onChange) {
  const startedAt = Date.now();
  let timer = null;
  let fired = false;

  const watchers = directories.map((directory) => {
    try {
      return fs.watch(directory, { recursive: true }, (_event, file) => {
        if (fired || !file || IGNORED.test(file)) return;
        if (!changedSince(path.join(directory, file), startedAt)) return;
        // Several files usually change together; wait for the burst to end.
        clearTimeout(timer);
        timer = setTimeout(() => {
          fired = true;
          onChange();
        }, SETTLE_MS);
      });
    } catch {
      return null; // folder missing: nothing to watch
    }
  });

  return () => {
    clearTimeout(timer);
    for (const watcher of watchers) if (watcher) watcher.close();
  };
}

/**
 * Windows also reports events that change nothing we run (a virus scanner
 * or the search indexer touching a file's attributes). Only a file written
 * after the app started, or one that is gone, means there is a new version.
 */
function changedSince(file, since) {
  try {
    return fs.statSync(file).mtimeMs > since;
  } catch {
    return true; // deleted or renamed away
  }
}

module.exports = { watchSources };
