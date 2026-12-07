'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const acInstall = require('../src/main/plugin/acInstall');

const BUNDLED = path.join(__dirname, '..', '..', 'plugin', 'SimRaceOverlays');

/** A minimal fake game folder + Documents folder. */
function fakeInstall(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'sro-ac-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const acDir = path.join(root, 'assettocorsa');
  const documents = path.join(root, 'Documents');
  fs.mkdirSync(path.join(acDir, 'apps', 'python'), { recursive: true });
  fs.writeFileSync(path.join(acDir, 'acs.exe'), '');
  fs.mkdirSync(documents);
  return { acDir, documents, ini: path.join(documents, 'Assetto Corsa', 'cfg', 'python.ini') };
}

test('adds the section to an existing python.ini without touching the rest', () => {
  const before = '[CHAT]\r\nACTIVE=1\r\n\r\n[GMETER]\r\nACTIVE=0\r\n';
  const after = acInstall.enableInPythonIni(before);
  assert.equal(after, '[CHAT]\r\nACTIVE=1\r\n\r\n[GMETER]\r\nACTIVE=0\r\n\r\n[SIMRACEOVERLAYS]\r\nACTIVE=1\r\n');
  assert.equal(acInstall.isEnabledInPythonIni(after), true);
});

test('flips an existing disabled section and is idempotent', () => {
  const before = '[SIMRACEOVERLAYS]\nACTIVE=0\n\n[CHAT]\nACTIVE=0\n';
  const after = acInstall.enableInPythonIni(before);
  assert.equal(after, '[SIMRACEOVERLAYS]\nACTIVE=1\n\n[CHAT]\nACTIVE=0\n');
  assert.equal(acInstall.enableInPythonIni(after), after);
  assert.equal(acInstall.isEnabledInPythonIni(before), false);
  assert.equal(acInstall.isEnabledInPythonIni(after), true);
});

test('handles an empty file and a section with no ACTIVE line', () => {
  assert.equal(acInstall.enableInPythonIni(''), '[SIMRACEOVERLAYS]\nACTIVE=1\n');
  assert.equal(
    acInstall.enableInPythonIni('[simraceoverlays]\n[CHAT]\nACTIVE=1\n'),
    '[simraceoverlays]\nACTIVE=1\n[CHAT]\nACTIVE=1\n');
});

test('another app being active does not count as ours being enabled', () => {
  assert.equal(acInstall.isEnabledInPythonIni('[SIMRACEOVERLAYS]\nACTIVE=0\n[CHAT]\nACTIVE=1\n'), false);
});

test('reports a missing game and a missing plugin', (t) => {
  const { acDir, documents } = fakeInstall(t);
  const missingGame = acInstall.getPluginStatus(path.join(acDir, 'nope'), BUNDLED, documents);
  assert.equal(missingGame.acDir, null);
  assert.equal(missingGame.installed, false);

  const notInstalled = acInstall.getPluginStatus(acDir, BUNDLED, documents);
  assert.equal(notInstalled.acDir, acDir);
  assert.equal(notInstalled.installed, false);
  assert.match(notInstalled.bundledVersion, /^\d+\.\d+\.\d+$/);
});

test('installs the plugin, enables it, and reports it up to date', (t) => {
  const { acDir, documents, ini } = fakeInstall(t);
  const status = acInstall.installPlugin(acDir, BUNDLED, documents);
  assert.deepEqual(
    { installed: status.installed, enabled: status.enabled, upToDate: status.upToDate },
    { installed: true, enabled: true, upToDate: true });

  const target = path.join(acDir, 'apps', 'python', 'SimRaceOverlays');
  for (const file of ['SimRaceOverlays.py', 'config.ini',
    path.join('simraceoverlays_core', 'bridge.py'), path.join('simraceoverlays_core', 'protocol.py')]) {
    assert.ok(fs.existsSync(path.join(target, file)), `${file} copied`);
  }
  assert.equal(fs.existsSync(path.join(target, 'simraceoverlays_core', '__pycache__')), false);
  assert.match(fs.readFileSync(ini, 'utf8'), /\[SIMRACEOVERLAYS\]\nACTIVE=1/);
});

test('upgrading keeps the user\'s config.ini and drops stale modules', (t) => {
  const { acDir, documents } = fakeInstall(t);
  acInstall.installPlugin(acDir, BUNDLED, documents);
  const target = path.join(acDir, 'apps', 'python', 'SimRaceOverlays');
  fs.writeFileSync(path.join(target, 'config.ini'), '[GENERAL]\nRATE_HZ=60\n');
  fs.writeFileSync(path.join(target, 'simraceoverlays_core', 'removed_in_new_version.py'), '');

  acInstall.installPlugin(acDir, BUNDLED, documents);
  assert.equal(fs.readFileSync(path.join(target, 'config.ini'), 'utf8'), '[GENERAL]\nRATE_HZ=60\n');
  assert.equal(fs.existsSync(path.join(target, 'simraceoverlays_core', 'removed_in_new_version.py')), false);
});

test('refuses to install into a folder that is not the game', (t) => {
  const { documents } = fakeInstall(t);
  assert.throws(() => acInstall.installPlugin(os.tmpdir(), BUNDLED, documents), /acs\.exe/);
});
