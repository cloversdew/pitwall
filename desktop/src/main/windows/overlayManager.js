'use strict';

const { BrowserWindow, ipcMain, screen } = require('electron');
const registry = require('../overlays/registry');

const DRAG_POLL_MS = 8;
const DRAG_TIMEOUT_MS = 60000;
const TOPMOST_REFRESH_MS = 2000;
const MIN_VISIBLE_PX = 48;
const MAX_SIZE_PX = 4000;
const SCALE_STEP = 0.05;

/**
 * Owns one transparent, click-through, always-on-top window per enabled
 * overlay of the active layout.
 *
 * Windows are never focusable, so they cannot take keyboard focus away from
 * the game. Outside edit mode they ignore the mouse entirely; in edit mode
 * they accept it so they can be dragged and scaled.
 *
 * Scale and opacity are applied by the page itself (CSS), not by the window:
 * that keeps overlays pixel-identical in OBS and avoids Chromium's
 * per-origin zoom, which would scale every overlay at once.
 */
class OverlayManager {
  /**
   * @param {object} options
   * @param {string} options.baseUrl overlay server origin, e.g. http://127.0.0.1:8377
   * @param {string} options.preloadPath
   * @param {(overlayId: string, patch: object) => void} options.onPlacementChange
   *   called when the user moves or scales an overlay
   * @param {() => void} [options.onEditDone]
   *   called when the user presses "Done" on an overlay while editing
   */
  constructor({ baseUrl, preloadPath, onPlacementChange, onEditDone = () => {} }) {
    this._baseUrl = baseUrl;
    this._preloadPath = preloadPath;
    this._onPlacementChange = onPlacementChange;
    this._onEditDone = onEditDone;
    /** @type {Map<string, object>} overlay id -> entry */
    this._entries = new Map();
    this._editMode = false;
    this._telemetryActive = false;
    this._hidden = false;

    this._ipc = {
      'overlay:ready': (entry) => this._sendPresentation(entry),
      'overlay:size': (entry, size) => this._onSize(entry, size),
      'overlay:drag-start': (entry) => this._startDrag(entry),
      'overlay:drag-end': (entry) => this._endDrag(entry),
      'overlay:wheel': (entry, deltaY) => this._onWheel(entry, deltaY),
      'overlay:edit-done': () => { if (this._editMode) this._onEditDone(); },
    };
    for (const [channel, handler] of Object.entries(this._ipc)) {
      ipcMain.on(channel, (event, payload) => {
        // Only our own overlay windows may talk on these channels.
        const entry = this._entryFor(event.sender);
        if (entry) handler(entry, payload);
      });
    }

    this._topmostTimer = setInterval(() => this._refreshTopmost(), TOPMOST_REFRESH_MS);
  }

  /** Makes the open windows match `layout`. */
  apply(layout) {
    for (const definition of registry.OVERLAYS) {
      const placement = layout.overlays[definition.id];
      const entry = this._entries.get(definition.id);

      if (!placement || !placement.enabled) {
        if (entry) this._destroyEntry(entry);
        continue;
      }
      if (!entry) {
        this._createEntry(definition, placement);
        continue;
      }
      entry.placement = placement;
      if (!entry.drag) this._applyBounds(entry);
      this._sendPresentation(entry);
    }
  }

  setEditMode(enabled) {
    this._editMode = Boolean(enabled);
    for (const entry of this._entries.values()) {
      if (!this._editMode) this._endDrag(entry);
      entry.win.setIgnoreMouseEvents(!this._editMode);
      this._sendPresentation(entry);
      this._updateVisibility(entry);
    }
  }

  /** Whether there is telemetry to show (overlays hide themselves otherwise). */
  setTelemetryActive(active) {
    this._telemetryActive = Boolean(active);
    for (const entry of this._entries.values()) this._updateVisibility(entry);
  }

  setHidden(hidden) {
    this._hidden = Boolean(hidden);
    for (const entry of this._entries.values()) this._updateVisibility(entry);
  }

  destroy() {
    clearInterval(this._topmostTimer);
    for (const channel of Object.keys(this._ipc)) ipcMain.removeAllListeners(channel);
    for (const entry of [...this._entries.values()]) this._destroyEntry(entry);
  }

  // -- window lifecycle ----------------------------------------------------

  _createEntry(definition, placement) {
    const win = new BrowserWindow({
      x: placement.x,
      y: placement.y,
      width: 320,
      height: 200,
      show: false,
      frame: false,
      thickFrame: false,
      transparent: true,
      backgroundColor: '#00000000',
      hasShadow: false,
      resizable: false,
      minimizable: false,
      maximizable: false,
      fullscreenable: false,
      skipTaskbar: true,
      focusable: false,
      alwaysOnTop: true,
      title: `${definition.name} overlay`,
      webPreferences: {
        preload: this._preloadPath,
        contextIsolation: true,
        sandbox: true,
        nodeIntegration: false,
        // Overlay windows are never focused; without this Chromium would
        // throttle their timers and rendering.
        backgroundThrottling: false,
      },
    });

    const entry = { id: definition.id, definition, placement, win, size: null, drag: null };
    this._entries.set(definition.id, entry);

    // 'screen-saver' is the highest z-order level: above borderless games.
    win.setAlwaysOnTop(true, 'screen-saver');
    win.setIgnoreMouseEvents(!this._editMode);
    win.setMenu(null);

    // Overlay pages have no reason to navigate or open windows.
    win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
    win.webContents.on('will-navigate', (event) => event.preventDefault());
    win.webContents.on('did-finish-load', () => this._sendPresentation(entry));
    win.on('closed', () => {
      this._stopDragTimer(entry);
      if (this._entries.get(entry.id) === entry) this._entries.delete(entry.id);
    });

    win.loadURL(this._baseUrl + definition.path);
    return entry;
  }

  _destroyEntry(entry) {
    this._stopDragTimer(entry);
    this._entries.delete(entry.id);
    if (!entry.win.isDestroyed()) entry.win.destroy();
  }

  _entryFor(webContents) {
    for (const entry of this._entries.values()) {
      if (!entry.win.isDestroyed() && entry.win.webContents === webContents) return entry;
    }
    return null;
  }

  // -- presentation --------------------------------------------------------

  _sendPresentation(entry) {
    if (entry.win.isDestroyed()) return;
    entry.win.webContents.send('overlay:presentation', {
      name: entry.definition.name,
      scale: entry.placement.scale,
      opacity: entry.placement.opacity,
      settings: entry.placement.settings,
      editMode: this._editMode,
    });
  }

  _onSize(entry, size) {
    if (!size || typeof size !== 'object') return;
    const width = Math.ceil(Number(size.width));
    const height = Math.ceil(Number(size.height));
    if (!(width > 0 && height > 0) || width > MAX_SIZE_PX || height > MAX_SIZE_PX) return;
    entry.size = { width, height };
    this._applyBounds(entry);
    this._updateVisibility(entry);
  }

  _applyBounds(entry) {
    if (entry.win.isDestroyed() || !entry.size) return;
    const { width, height } = entry.size;
    const { x, y } = keepOnScreen(entry.placement.x, entry.placement.y, width, height);
    entry.win.setBounds({ x, y, width, height });
  }

  _updateVisibility(entry) {
    if (entry.win.isDestroyed()) return;
    const show = Boolean(entry.size) && !this._hidden && (this._editMode || this._telemetryActive);
    if (show && !entry.win.isVisible()) {
      entry.win.showInactive(); // never activates, so the game keeps focus
      entry.win.setAlwaysOnTop(true, 'screen-saver');
    } else if (!show && entry.win.isVisible()) {
      entry.win.hide();
    }
  }

  /**
   * Some games re-assert their own z-order; keep overlays above them. An
   * overlay can also be minimized from outside ("show desktop", window
   * managers); it has no taskbar button, so bring it back ourselves.
   */
  _refreshTopmost() {
    for (const entry of this._entries.values()) {
      if (entry.win.isDestroyed()) continue;
      // Checked first: Electron reports a minimized window as not visible.
      if (entry.win.isMinimized()) {
        entry.win.showInactive(); // restore() would activate it and take focus from the game
        this._applyBounds(entry);
        this._updateVisibility(entry); // hides it again if it should not be showing
      }
      if (entry.win.isVisible()) entry.win.setAlwaysOnTop(true, 'screen-saver');
    }
  }

  // -- edit mode: drag and scale -------------------------------------------

  _startDrag(entry) {
    if (!this._editMode || entry.drag || entry.win.isDestroyed()) return;
    const cursor = screen.getCursorScreenPoint();
    const [x, y] = entry.win.getPosition();
    entry.drag = {
      offsetX: x - cursor.x,
      offsetY: y - cursor.y,
      startedAt: Date.now(),
      // The main process follows the cursor itself: a renderer-driven drag
      // loses the pointer whenever the window lags behind the mouse.
      timer: setInterval(() => this._dragTick(entry), DRAG_POLL_MS),
    };
  }

  _dragTick(entry) {
    const drag = entry.drag;
    if (!drag || entry.win.isDestroyed()) return;
    if (Date.now() - drag.startedAt > DRAG_TIMEOUT_MS) {
      this._endDrag(entry); // the renderer never told us the button was released
      return;
    }
    const cursor = screen.getCursorScreenPoint();
    entry.win.setPosition(cursor.x + drag.offsetX, cursor.y + drag.offsetY);
  }

  _endDrag(entry) {
    if (!entry.drag) return;
    this._stopDragTimer(entry);
    if (entry.win.isDestroyed()) return;
    const [x, y] = entry.win.getPosition();
    this._onPlacementChange(entry.id, { x, y });
  }

  _stopDragTimer(entry) {
    if (!entry.drag) return;
    clearInterval(entry.drag.timer);
    entry.drag = null;
  }

  _onWheel(entry, deltaY) {
    if (!this._editMode || typeof deltaY !== 'number' || deltaY === 0) return;
    const step = deltaY < 0 ? SCALE_STEP : -SCALE_STEP;
    const scale = Math.min(registry.SCALE_MAX,
      Math.max(registry.SCALE_MIN, entry.placement.scale + step));
    if (scale !== entry.placement.scale) this._onPlacementChange(entry.id, { scale });
  }
}

/**
 * Nudges a window rectangle so a usable part of it is on a connected
 * display (monitors get unplugged; saved positions should survive that).
 */
function keepOnScreen(x, y, width, height) {
  const area = screen.getDisplayMatching({ x, y, width, height }).workArea;
  const clampedX = Math.min(Math.max(x, area.x - width + MIN_VISIBLE_PX),
    area.x + area.width - MIN_VISIBLE_PX);
  const clampedY = Math.min(Math.max(y, area.y), area.y + area.height - MIN_VISIBLE_PX);
  return { x: Math.round(clampedX), y: Math.round(clampedY) };
}

module.exports = { OverlayManager };
