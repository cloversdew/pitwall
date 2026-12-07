'use strict';

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { WebSocketServer } = require('ws');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.woff2': 'font/woff2',
};
const PORT_ATTEMPTS = 10;
const PING_INTERVAL_MS = 15000;
const MAX_BUFFERED_BYTES = 1 << 20;

/**
 * Serves the overlay pages over HTTP and pushes telemetry to them over a
 * WebSocket. The app's own overlay windows and OBS browser sources load the
 * very same URLs, so there is one code path for both.
 *
 * Bound to the loopback interface only. Requests with a foreign Host header
 * and WebSocket handshakes from a foreign Origin are refused, so web pages
 * open in the user's browser cannot read the telemetry.
 *
 * WebSocket protocol (JSON text frames):
 *   client -> { "type": "subscribe", "topics": ["relative", "status"] }
 *   server -> { "type": "data", "topic": "relative", "payload": ... }
 */
class OverlayServer {
  /**
   * @param {object} options
   * @param {string} options.rootDir directory served at "/"
   * @param {number} options.port preferred port; the next free one is used if taken
   * @param {string} [options.host]
   */
  constructor({ rootDir, port, host = '127.0.0.1' }) {
    this._rootDir = path.resolve(rootDir);
    this._preferredPort = port;
    this._host = host;
    this._http = null;
    this._wss = null;
    this._pingTimer = null;
    /** topic -> serialised last message, replayed to new subscribers */
    this._last = new Map();
    /** Host header values we answer to (set once listening). */
    this._hosts = new Set();
    this.port = 0;
  }

  get url() {
    return `http://${this._host}:${this.port}`;
  }

  /** @returns {Promise<number>} the port actually bound */
  async start() {
    for (let i = 0; i < PORT_ATTEMPTS; i++) {
      const port = this._preferredPort + i;
      try {
        await this._listen(port);
        this.port = port;
        return port;
      } catch (error) {
        if (error.code !== 'EADDRINUSE') throw error;
      }
    }
    throw new Error(
      `No free port between ${this._preferredPort} and ${this._preferredPort + PORT_ATTEMPTS - 1}`);
  }

  async stop() {
    clearInterval(this._pingTimer);
    this._pingTimer = null;
    if (this._wss) {
      for (const client of this._wss.clients) client.terminate();
      this._wss.close();
      this._wss = null;
    }
    if (this._http) {
      await new Promise((resolve) => this._http.close(resolve));
      this._http = null;
    }
  }

  /** Sends `payload` to every client subscribed to `topic`. */
  publish(topic, payload) {
    const message = JSON.stringify({ type: 'data', topic, payload });
    this._last.set(topic, message);
    if (!this._wss) return;
    for (const client of this._wss.clients) {
      if (client.readyState !== client.OPEN || !client.topics.has(topic)) continue;
      // A stalled client (e.g. a suspended OBS source) just misses frames.
      if (client.bufferedAmount > MAX_BUFFERED_BYTES) continue;
      client.send(message);
    }
  }

  _listen(port) {
    return new Promise((resolve, reject) => {
      const server = http.createServer((req, res) => this._handleRequest(req, res));
      server.once('error', reject);
      server.listen(port, this._host, () => {
        server.removeListener('error', reject);
        this._http = server;
        this.port = port;
        this._hosts = new Set([`127.0.0.1:${port}`, `localhost:${port}`]);
        this._attachWebSocket(server);
        resolve();
      });
    });
  }

  _attachWebSocket(server) {
    const hosts = this._hosts;
    const origins = new Set([...hosts].map((host) => `http://${host}`));

    this._wss = new WebSocketServer({
      server,
      path: '/ws',
      maxPayload: 4096,
      verifyClient: ({ origin, req }) =>
        hosts.has(req.headers.host) && (!origin || origins.has(origin)),
    });

    this._wss.on('connection', (client) => {
      client.topics = new Set();
      client.alive = true;
      client.on('pong', () => { client.alive = true; });
      client.on('error', () => client.terminate());
      client.on('message', (data) => this._handleMessage(client, data));
    });

    this._pingTimer = setInterval(() => {
      for (const client of this._wss.clients) {
        if (!client.alive) {
          client.terminate();
          continue;
        }
        client.alive = false;
        client.ping();
      }
    }, PING_INTERVAL_MS);
  }

  _handleMessage(client, data) {
    let message;
    try {
      message = JSON.parse(data.toString());
    } catch {
      return;
    }
    if (!message || message.type !== 'subscribe' || !Array.isArray(message.topics)) return;
    for (const topic of message.topics.slice(0, 32)) {
      if (typeof topic !== 'string' || client.topics.has(topic)) continue;
      client.topics.add(topic);
      const last = this._last.get(topic);
      if (last) client.send(last);
    }
  }

  _handleRequest(req, res) {
    if (!this._hosts.has(req.headers.host)) {
      return send(res, 403, 'Forbidden');
    }
    if (req.method !== 'GET' && req.method !== 'HEAD') return send(res, 405, 'Method Not Allowed');

    let pathname;
    try {
      pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
    } catch {
      return send(res, 400, 'Bad Request');
    }
    if (pathname.endsWith('/')) pathname += 'index.html';

    const filePath = path.resolve(this._rootDir, '.' + pathname);
    if (filePath !== this._rootDir && !filePath.startsWith(this._rootDir + path.sep)) {
      return send(res, 403, 'Forbidden');
    }
    const type = MIME[path.extname(filePath).toLowerCase()];
    if (!type) return send(res, 404, 'Not Found');

    fs.readFile(filePath, (error, body) => {
      if (error) return send(res, 404, 'Not Found');
      res.writeHead(200, {
        'Content-Type': type,
        'Content-Length': body.length,
        'Cache-Control': 'no-cache',
        'X-Content-Type-Options': 'nosniff',
      });
      res.end(req.method === 'HEAD' ? undefined : body);
    });
  }
}

function send(res, status, text) {
  res.writeHead(status, { 'Content-Type': 'text/plain; charset=utf-8' });
  res.end(text);
}

module.exports = { OverlayServer };
