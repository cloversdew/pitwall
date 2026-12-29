'use strict';
// Usage: node run.js <app folder> <output folder>
// 1. Checks every .lua file of the app parses as LuaJIT-compatible Lua.
// 2. Runs the app against the mock in runner.lua and writes SVGs of what it drew.
// The race, the styles and the settings run side by side, each in a process
// of its own; PITWALL_PART=race, styles or settings runs only that one.
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const luaparse = require('luaparse');
const { lua, lauxlib, lualib, to_luastring } = require('fengari');

const app = path.resolve(process.argv[2]).replace(/\\/g, '/');
const out = path.resolve(process.argv[3]).replace(/\\/g, '/');
fs.mkdirSync(out, { recursive: true });

const files = [path.join(app, 'Pitwall.lua'), ...fs.readdirSync(path.join(app, 'src')).map((f) => path.join(app, 'src', f))];
let bad = 0;
for (const file of files) {
  try {
    luaparse.parse(fs.readFileSync(file, 'utf8'), { luaVersion: 'LuaJIT' });
  } catch (error) {
    bad += 1;
    console.log(`SYNTAX ${path.basename(file)}: ${error.message}`);
  }
}
console.log(`${files.length} files parsed, ${bad} with syntax errors`);
if (bad) process.exit(1);

const part = process.env.PITWALL_PART;
if (part) {
  runPart(part);
} else {
  // On a track with other sectors the race is all there is to test.
  for (const name of process.env.PITWALL_SECTORS ? ['race'] : ['race', 'styles', 'settings']) {
    const child = spawn(process.execPath, process.argv.slice(1), { env: { ...process.env, PITWALL_PART: name } });
    let said = '';
    child.stdout.on('data', (data) => { said += data; });
    child.stderr.on('data', (data) => { said += data; });
    child.on('close', (code) => {
      console.log(`${name}:\n${said}`);
      if (code !== 0) process.exitCode = 1;
    });
  }
}

function runPart(part) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  lua.lua_pushstring(L, to_luastring(app));
  lua.lua_setglobal(L, to_luastring('APP'));
  lua.lua_pushstring(L, to_luastring(out));
  lua.lua_setglobal(L, to_luastring('OUT'));
  // Optional: PITWALL_SECTORS=0,0.2,0.5 (the start line, then where sectors end), for a track with other sectors.
  if (process.env.PITWALL_SECTORS) {
    const list = process.env.PITWALL_SECTORS.split(',').map(Number);
    lua.lua_createtable(L, list.length, 0);
    list.forEach((at, k) => {
      lua.lua_pushnumber(L, at);
      lua.lua_rawseti(L, -2, k + 1);
    });
    lua.lua_setglobal(L, to_luastring('SECTOR_ENDS'));
  }
  lua.lua_pushstring(L, to_luastring(part));
  lua.lua_setglobal(L, to_luastring('PART'));
  // Optional: PITWALL_SIZE=<size of every overlay, 1 = 100%>, to see them all at one size.
  if (process.env.PITWALL_SIZE) {
    lua.lua_pushnumber(L, Number(process.env.PITWALL_SIZE));
    lua.lua_setglobal(L, to_luastring('SIZE'));
  }
  lua.lua_pushjsfunction(L, (state) => {
    fs.writeFileSync(lua.lua_tojsstring(state, 1), Buffer.from(lua.lua_tostring(state, 2)));
    return 0;
  });
  lua.lua_setglobal(L, to_luastring('WRITE'));
  if (lauxlib.luaL_dofile(L, to_luastring(path.join(__dirname, 'runner.lua').replace(/\\/g, '/'))) !== lua.LUA_OK) {
    console.log('RUNNER FAILED: ' + lua.lua_tojsstring(L, -1));
    process.exit(1);
  }
}
