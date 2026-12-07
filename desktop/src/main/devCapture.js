'use strict';

/**
 * Development aid, loaded only when SRO_CAPTURE_DIR is set: after a short
 * warm-up it saves a PNG of every app window into that directory and quits.
 * Used to check rendering without a human at the screen.
 *
 *   SRO_DEMO=1 SRO_CAPTURE_DIR=C:/tmp/shots npm start
 *
 * With SRO_CAPTURE_SCRIPT=edit it first exercises edit mode with synthetic
 * input on the first overlay: a click-drag-release and four wheel notches,
 * so the report shows whether placement changes reach the layout store.
 */
const fs = require('node:fs');
const path = require('node:path');
const { app, BrowserWindow } = require('electron');

const WARM_UP_MS = Number(process.env.SRO_CAPTURE_DELAY_MS) || 6000;

function start(ctx, directory) {
  // Renderer errors would otherwise be invisible in an unattended run.
  const consoleLines = [];
  const watch = (win) => {
    win.webContents.on('console-message', (details) => {
      consoleLines.push(`[${win.getTitle()}] ${details.level}: ${details.message}`);
    });
  };
  BrowserWindow.getAllWindows().forEach(watch);
  app.on('browser-window-created', (_event, win) => watch(win));

  if (process.env.SRO_CAPTURE_SCRIPT === 'edit') {
    setTimeout(() => {
      const overlay = BrowserWindow.getAllWindows().find((win) => !win.isFocusable());
      if (!overlay) return;
      const send = (event) => overlay.webContents.sendInputEvent(event);
      send({ type: 'mouseDown', x: 60, y: 60, button: 'left', clickCount: 1 });
      send({ type: 'mouseUp', x: 60, y: 60, button: 'left', clickCount: 1 });
      for (let i = 0; i < 4; i++) {
        send({ type: 'mouseWheel', x: 60, y: 60, deltaX: 0, deltaY: 120 });
      }
    }, WARM_UP_MS / 2);
  }

  setTimeout(async () => {
    fs.mkdirSync(directory, { recursive: true });
    const report = [];
    for (const win of BrowserWindow.getAllWindows()) {
      const name = win.getTitle().replace(/[^a-z0-9]+/gi, '-').toLowerCase() || `window-${win.id}`;
      const image = await win.webContents.capturePage();
      fs.writeFileSync(path.join(directory, `${name}.png`), image.toPNG());
      report.push({
        name,
        bounds: win.getBounds(),
        visible: win.isVisible(),
        focusable: win.isFocusable(),
        alwaysOnTop: win.isAlwaysOnTop(),
      });
    }
    fs.writeFileSync(path.join(directory, 'report.json'), JSON.stringify({
      telemetry: ctx.hub.state,
      editMode: ctx.editMode,
      windows: report,
      console: consoleLines,
      activeLayout: ctx.layouts.activeLayout,
    }, null, 2));
    app.quit();
  }, WARM_UP_MS);
}

module.exports = { start };
