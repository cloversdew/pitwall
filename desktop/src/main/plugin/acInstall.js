'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

/**
 * Finds Assetto Corsa and installs / enables the telemetry plugin, so the
 * end user never has to copy folders by hand.
 */

const PLUGIN_NAME = 'SimRaceOverlays';
const AC_FOLDER = path.join('steamapps', 'common', 'assettocorsa');
const VERSION_FILE = path.join('simraceoverlays_core', '__init__.py');

/** @returns {string[]} Steam library roots, most likely first */
function findSteamLibraries() {
  const roots = new Set();
  for (const key of ['HKCU\\Software\\Valve\\Steam', 'HKLM\\SOFTWARE\\WOW6432Node\\Valve\\Steam']) {
    const value = key.startsWith('HKCU') ? 'SteamPath' : 'InstallPath';
    try {
      const output = execFileSync('reg', ['query', key, '/v', value],
        { encoding: 'utf8', windowsHide: true, timeout: 5000, stdio: ['ignore', 'pipe', 'ignore'] });
      const match = output.match(/REG_SZ\s+(.+)/);
      if (match) roots.add(path.normalize(match[1].trim()));
    } catch { /* key absent */ }
  }
  roots.add('C:\\Program Files (x86)\\Steam');

  for (const root of [...roots]) {
    try {
      const vdf = fs.readFileSync(path.join(root, 'steamapps', 'libraryfolders.vdf'), 'utf8');
      for (const match of vdf.matchAll(/"path"\s+"([^"]+)"/g)) {
        roots.add(path.normalize(match[1].replace(/\\\\/g, '\\')));
      }
    } catch { /* not a Steam root */ }
  }
  return [...roots];
}

function isAcDir(dir) {
  return Boolean(dir) && fs.existsSync(path.join(dir, 'acs.exe')) &&
    fs.existsSync(path.join(dir, 'apps', 'python'));
}

/** @returns {string|null} the game folder, or null when it cannot be found */
function findAcInstall() {
  for (const library of findSteamLibraries()) {
    const candidate = path.join(library, AC_FOLDER);
    if (isAcDir(candidate)) return candidate;
  }
  return null;
}

function readPluginVersion(pluginDir) {
  try {
    const source = fs.readFileSync(path.join(pluginDir, VERSION_FILE), 'utf8');
    const match = source.match(/__version__\s*=\s*["']([^"']+)["']/);
    return match ? match[1] : null;
  } catch {
    return null;
  }
}

function pythonIniPath(documentsDir) {
  return path.join(documentsDir, 'Assetto Corsa', 'cfg', 'python.ini');
}

/**
 * Returns `text` (the contents of python.ini) with the app's section set to
 * ACTIVE=1, leaving everything else untouched. AC names the section after
 * the app folder in upper case.
 */
function enableInPythonIni(text, appName = PLUGIN_NAME) {
  const section = `[${appName.toUpperCase()}]`;
  const eol = text.includes('\r\n') ? '\r\n' : '\n';
  const lines = text.length ? text.split(/\r?\n/) : [];

  const start = lines.findIndex((line) => line.trim().toUpperCase() === section);
  if (start < 0) {
    while (lines.length && lines[lines.length - 1].trim() === '') lines.pop();
    if (lines.length) lines.push('');
    lines.push(section, 'ACTIVE=1', '');
    return lines.join(eol);
  }

  let end = lines.findIndex((line, index) => index > start && line.trim().startsWith('['));
  if (end < 0) end = lines.length;
  const active = lines.findIndex(
    (line, index) => index > start && index < end && /^\s*ACTIVE\s*=/i.test(line));
  if (active >= 0) lines[active] = 'ACTIVE=1';
  else lines.splice(start + 1, 0, 'ACTIVE=1');
  return lines.join(eol);
}

function isEnabledInPythonIni(text, appName = PLUGIN_NAME) {
  const pattern = new RegExp(
    `\\[${appName.toUpperCase()}\\][^\\[]*?^\\s*ACTIVE\\s*=\\s*1\\s*$`, 'im');
  return pattern.test(text);
}

/**
 * @param {string|null} acDir
 * @param {string} bundledDir the plugin folder shipped with the app
 * @param {string} documentsDir the user's Documents folder
 */
function getPluginStatus(acDir, bundledDir, documentsDir) {
  const bundledVersion = readPluginVersion(bundledDir);
  if (!isAcDir(acDir)) {
    return { acDir: null, installed: false, enabled: false, installedVersion: null, bundledVersion, upToDate: false };
  }
  const installedVersion = readPluginVersion(path.join(acDir, 'apps', 'python', PLUGIN_NAME));
  let enabled = false;
  try {
    enabled = isEnabledInPythonIni(fs.readFileSync(pythonIniPath(documentsDir), 'utf8'));
  } catch { /* file not created yet */ }
  return {
    acDir,
    installed: installedVersion !== null,
    enabled,
    installedVersion,
    bundledVersion,
    upToDate: installedVersion !== null && installedVersion === bundledVersion,
  };
}

/**
 * Copies the plugin into the game and enables it in python.ini.
 * The user's config.ini is preserved across upgrades.
 * @throws when the game folder is invalid or files cannot be written
 */
function installPlugin(acDir, bundledDir, documentsDir) {
  if (!isAcDir(acDir)) throw new Error('That folder does not contain Assetto Corsa (acs.exe not found).');
  if (!readPluginVersion(bundledDir)) throw new Error('The bundled plugin files are missing.');

  const target = path.join(acDir, 'apps', 'python', PLUGIN_NAME);
  const keepConfig = fs.existsSync(path.join(target, 'config.ini'));

  // Remove the code of a previous version so deleted modules do not linger.
  fs.rmSync(path.join(target, 'simraceoverlays_core'), { recursive: true, force: true });
  fs.cpSync(bundledDir, target, {
    recursive: true,
    filter: (source) => {
      const name = path.basename(source);
      if (name === '__pycache__') return false;
      if (name === 'config.ini' && keepConfig) return false;
      return true;
    },
  });

  const iniPath = pythonIniPath(documentsDir);
  let ini = '';
  try {
    ini = fs.readFileSync(iniPath, 'utf8');
  } catch { /* created below */ }
  const updated = enableInPythonIni(ini);
  if (updated !== ini) {
    fs.mkdirSync(path.dirname(iniPath), { recursive: true });
    fs.writeFileSync(iniPath, updated);
  }
  return getPluginStatus(acDir, bundledDir, documentsDir);
}

module.exports = {
  PLUGIN_NAME,
  findAcInstall,
  isAcDir,
  getPluginStatus,
  installPlugin,
  enableInPythonIni,
  isEnabledInPythonIni,
};
