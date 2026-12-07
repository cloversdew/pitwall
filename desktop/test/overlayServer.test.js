'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const path = require('node:path');
const WebSocket = require('ws');
const { OverlayServer } = require('../src/main/server/overlayServer');

const ROOT = path.join(__dirname, '..', 'src', 'renderer');
// Away from the app's default port so tests can run while the app is open.
const TEST_PORT = 18377;

async function startServer(t) {
  const server = new OverlayServer({ rootDir: ROOT, port: TEST_PORT });
  await server.start();
  t.after(() => server.stop());
  return server;
}

function get(server, urlPath, headers = {}) {
  return new Promise((resolve, reject) => {
    const request = http.request(
      { host: '127.0.0.1', port: server.port, path: urlPath, headers },
      (response) => {
        let body = '';
        response.on('data', (chunk) => { body += chunk; });
        response.on('end', () => resolve({ status: response.statusCode, headers: response.headers, body }));
      });
    request.on('error', reject);
    request.end();
  });
}

function connect(server, options = {}) {
  return new WebSocket(`ws://127.0.0.1:${server.port}/ws`, options);
}

function nextMessage(socket) {
  return new Promise((resolve, reject) => {
    socket.once('message', (data) => resolve(JSON.parse(data.toString())));
    socket.once('error', reject);
  });
}

test('serves overlay pages and their assets', async (t) => {
  const server = await startServer(t);
  const page = await get(server, '/overlays/relative/');
  assert.equal(page.status, 200);
  assert.match(page.headers['content-type'], /text\/html/);
  assert.match(page.body, /<title>Relative<\/title>/);

  const script = await get(server, '/shared/overlay-client.js');
  assert.equal(script.status, 200);
  assert.match(script.headers['content-type'], /javascript/);
});

test('refuses to serve anything outside its root', async (t) => {
  const server = await startServer(t);
  for (const urlPath of ['/../main/main.js', '/..%2f..%2fpackage.json', '/%2e%2e/%2e%2e/package.json']) {
    const response = await get(server, urlPath);
    assert.ok([403, 404].includes(response.status), `${urlPath} -> ${response.status}`);
    assert.doesNotMatch(response.body, /simraceoverlays|require\(/);
  }
  assert.equal((await get(server, '/overlays/missing.html')).status, 404);
});

test('rejects requests addressed to another host name (DNS rebinding)', async (t) => {
  const server = await startServer(t);
  const response = await get(server, '/overlays/relative/', { Host: 'evil.example' });
  assert.equal(response.status, 403);
});

test('replays the last message to new subscribers and streams updates', async (t) => {
  const server = await startServer(t);
  server.publish('relative', { rows: [1] });
  server.publish('other', { ignored: true });

  const socket = connect(server);
  t.after(() => socket.terminate());
  await new Promise((resolve) => socket.once('open', resolve));

  const replay = nextMessage(socket);
  socket.send(JSON.stringify({ type: 'subscribe', topics: ['relative'] }));
  assert.deepEqual(await replay, { type: 'data', topic: 'relative', payload: { rows: [1] } });

  const update = nextMessage(socket);
  server.publish('other', { stillIgnored: true });
  server.publish('relative', { rows: [2] });
  assert.deepEqual(await update, { type: 'data', topic: 'relative', payload: { rows: [2] } });
});

test('survives malformed client messages', async (t) => {
  const server = await startServer(t);
  const socket = connect(server);
  t.after(() => socket.terminate());
  await new Promise((resolve) => socket.once('open', resolve));

  socket.send('not json');
  socket.send(JSON.stringify({ type: 'subscribe', topics: 'relative' }));
  socket.send(JSON.stringify({ type: 'subscribe', topics: [42, null, 'status'] }));

  const message = nextMessage(socket);
  server.publish('status', { state: 'live' });
  assert.deepEqual(await message, { type: 'data', topic: 'status', payload: { state: 'live' } });
});

test('refuses WebSocket connections from other web origins', async (t) => {
  const server = await startServer(t);
  const socket = connect(server, { origin: 'https://evil.example' });
  const outcome = await new Promise((resolve) => {
    socket.once('open', () => resolve('open'));
    socket.once('error', () => resolve('refused'));
  });
  socket.terminate();
  assert.equal(outcome, 'refused');

  const own = connect(server, { origin: `http://127.0.0.1:${server.port}` });
  t.after(() => own.terminate());
  assert.equal(await new Promise((resolve) => {
    own.once('open', () => resolve('open'));
    own.once('error', () => resolve('refused'));
  }), 'open');
});

test('moves to the next port when the preferred one is taken', async (t) => {
  const first = await startServer(t);
  const second = await startServer(t);
  assert.equal(first.port, TEST_PORT);
  assert.equal(second.port, TEST_PORT + 1);
});
