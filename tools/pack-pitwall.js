'use strict';
// Packs the in-game app for a release: dist/Pitwall-<version>.zip, holding
// apps/lua/Pitwall/..., so that extracting it into the Assetto Corsa folder
// puts the app where the game looks for it.
//
// Usage: node tools/pack-pitwall.js
//
// The zip is written here, without a dependency: every file deflated, with
// the plain (non-zip64) format, which is plenty for a few small text files.
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

const root = path.resolve(__dirname, '..');
const app = path.join(root, 'csp', 'Pitwall');
const insideZip = 'apps/lua/Pitwall';

function readVersion() {
  const manifest = fs.readFileSync(path.join(app, 'manifest.ini'), 'utf8');
  const match = /^VERSION\s*=\s*(\d+\.\d+\.\d+)\s*$/m.exec(manifest);
  if (!match) throw new Error('No VERSION = x.y.z line in csp/Pitwall/manifest.ini');
  return match[1];
}

/** Every file under a folder, as paths relative to it with forward slashes, sorted. */
function listFiles(folder, prefix = '') {
  const found = [];
  for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
    const relative = prefix ? `${prefix}/${entry.name}` : entry.name;
    if (entry.isDirectory()) found.push(...listFiles(path.join(folder, entry.name), relative));
    else found.push(relative);
  }
  return found.sort();
}

/** A file's time in the two 16-bit fields a zip uses. */
function dosTime(date) {
  const time = (date.getHours() << 11) | (date.getMinutes() << 5) | (date.getSeconds() >> 1);
  const day = ((date.getFullYear() - 1980) << 9) | ((date.getMonth() + 1) << 5) | date.getDate();
  return { time, day };
}

function buildZip(entries) {
  const parts = [];
  const directory = [];
  let offset = 0;
  for (const { name, data, modified } of entries) {
    const nameBytes = Buffer.from(name, 'utf8');
    const packed = zlib.deflateRawSync(data, { level: 9 });
    const crc = zlib.crc32(data);
    const { time, day } = dosTime(modified);

    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0); // local file header
    local.writeUInt16LE(20, 4); // version needed: 2.0
    local.writeUInt16LE(0x0800, 6); // names are UTF-8
    local.writeUInt16LE(8, 8); // deflate
    local.writeUInt16LE(time, 10);
    local.writeUInt16LE(day, 12);
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(packed.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBytes.length, 26);
    parts.push(local, nameBytes, packed);

    const central = Buffer.alloc(46);
    central.writeUInt32LE(0x02014b50, 0); // central directory entry
    central.writeUInt16LE(20, 4); // made by: 2.0
    central.writeUInt16LE(20, 6);
    central.writeUInt16LE(0x0800, 8);
    central.writeUInt16LE(8, 10);
    central.writeUInt16LE(time, 12);
    central.writeUInt16LE(day, 14);
    central.writeUInt32LE(crc, 16);
    central.writeUInt32LE(packed.length, 20);
    central.writeUInt32LE(data.length, 24);
    central.writeUInt16LE(nameBytes.length, 28);
    central.writeUInt32LE(offset, 42); // where its local header starts
    directory.push(central, nameBytes);

    offset += local.length + nameBytes.length + packed.length;
  }

  const directorySize = directory.reduce((sum, part) => sum + part.length, 0);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); // end of central directory
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(directorySize, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...parts, ...directory, end]);
}

const version = readVersion();
const entries = listFiles(app).map((relative) => {
  const file = path.join(app, relative);
  return { name: `${insideZip}/${relative}`, data: fs.readFileSync(file), modified: fs.statSync(file).mtime };
});

const out = path.join(root, 'dist');
fs.mkdirSync(out, { recursive: true });
const target = path.join(out, `Pitwall-${version}.zip`);
fs.writeFileSync(target, buildZip(entries));
console.log(`${path.relative(root, target)}  (${entries.length} files, ${fs.statSync(target).size} bytes)`);
