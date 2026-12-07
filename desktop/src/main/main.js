'use strict';

const path = require('node:path');
const {
  app, BrowserWindow, Menu, Tray, clipboard, dialog, globalShortcut, ipcMain, nativeImage,
} = require('electron');

const registry = require('./overlays/registry');
const { LayoutStore, SESSION_TYPES } = require('./layouts/layoutStore');
const { pickLayout } = require('./layouts/autoSwitch');
const { OverlayServer } = require('./server/overlayServer');
const { OverlayManager } = require('./windows/overlayManager');
const { Pipeline } = require('./pipeline');
const { TrackStore } = require('./core/trackOutline');
const { Settings } = require('./settings');
const { TelemetryHub } = require('./telemetry/telemetryHub');
const { PluginSource } = require('./telemetry/pluginSource');
const { AcNativeSource } = require('./telemetry/acNativeSource');
const { DemoSource } = require('./telemetry/demoSource');
const acInstall = require('./plugin/acInstall');
const { watchSources } = require('./sourceWatcher');

const SERVER_PORT = 8377;
const SHORTCUT_EDIT = 'Control+Shift+E';
const SHORTCUT_HIDE = 'Control+Shift+H';
const TELEMETRY_SUMMARY_INTERVAL_MS = 1000;

const RENDERER_DIR = path.join(__dirname, '..', 'renderer');
const ASSETS_DIR = path.join(__dirname, '..', '..', 'assets');
const BUNDLED_PLUGIN_DIR = app.isPackaged
  ? path.join(process.resourcesPath, 'plugin', acInstall.PLUGIN_NAME)
  : path.join(__dirname, '..', '..', '..', 'plugin', acInstall.PLUGIN_NAME);

/** Everything created at startup; null until the app is ready. */
let ctx = null;
let quitting = false;

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => showControlWindow());
  app.whenReady().then(start).catch((error) => {
    dialog.showErrorBox('SimRaceOverlays could not start', String(error && error.stack || error));
    app.quit();
  });
}

// Overlays and the tray keep the app alive with no window open.
app.on('window-all-closed', () => {});
app.on('before-quit', () => { quitting = true; });
app.on('will-quit', () => {
  globalShortcut.unregisterAll();
  if (!ctx) return;
  ctx.layouts.flush();
  ctx.hub.stop();
  ctx.overlays.destroy();
  ctx.server.stop();
});

async function start() {
  const userData = app.getPath('userData');
  const settings = new Settings(path.join(userData, 'settings.json'));
  const layouts = new LayoutStore(path.join(userData, 'layouts.json')).load();

  const server = new OverlayServer({ rootDir: RENDERER_DIR, port: SERVER_PORT });
  await server.start();

  const hub = new TelemetryHub({
    plugin: new PluginSource(),
    native: new AcNativeSource(),
    demo: new DemoSource(),
  });
  hub.on('error', (error) => console.error('[telemetry]', error));

  const overlays = new OverlayManager({
    baseUrl: server.url,
    preloadPath: path.join(__dirname, 'preload', 'overlayPreload.js'),
    onPlacementChange: (overlayId, patch) =>
      layouts.updateOverlay(layouts.activeLayout.id, overlayId, patch),
    onEditDone: () => setEditMode(false),
  });

  const pipeline = new Pipeline({
    hub,
    server,
    getSettings: (overlayId) => layouts.activeLayout.overlays[overlayId].settings,
    trackStore: new TrackStore(path.join(userData, 'tracks')),
  });

  ctx = {
    settings, layouts, server, hub, overlays, pipeline,
    controlWindow: null,
    tray: null,
    editMode: false,
    overlaysHidden: false,
    acDir: resolveAcDir(settings),
    plugin: null,
    telemetry: emptyTelemetrySummary(),
    contextKey: '',
    statePushQueued: false,
    lastSummaryAt: -Infinity,
    // True once the app's own files changed on disk (running from source).
    updateReady: false,
    // Whether each global shortcut could be registered (another program may own it).
    shortcutsAvailable: { edit: false, hide: false },
  };

  if (!app.isPackaged) {
    // Running from the source folder: new versions arrive as changed files,
    // so offer a restart instead of making the user reinstall.
    watchSources([path.join(__dirname, '..'), ASSETS_DIR, BUNDLED_PLUGIN_DIR], () => {
      ctx.updateReady = true;
      refreshPluginStatus();
      refreshTray();
      pushState();
    });
  }

  layouts.on('change', () => {
    overlays.apply(layouts.activeLayout);
    pipeline.refresh();
    pushState();
  });
  hub.on('state', (state) => {
    overlays.setTelemetryActive(state === 'live' || state === 'demo');
    if (state !== 'live' && state !== 'demo') {
      ctx.telemetry = emptyTelemetrySummary();
      ctx.contextKey = '';
    }
    pushState();
  });
  hub.on('snapshot', onSnapshot);

  refreshPluginStatus();
  registerIpc();
  registerShortcuts();
  createTray();
  overlays.apply(layouts.activeLayout);
  hub.start();
  // "--hidden" starts in the tray, so launching while a race is running does
  // not put a window over the game or take its keyboard focus.
  if (!process.argv.includes('--hidden')) showControlWindow();

  if (process.env.SRO_DEMO === '1') setDemo(true);
  if (process.env.SRO_EDIT === '1') setEditMode(true);
  if (process.env.SRO_CAPTURE_DIR) require('./devCapture').start(ctx, process.env.SRO_CAPTURE_DIR);
}

// -- telemetry -> app state --------------------------------------------------

function emptyTelemetrySummary() {
  return { track: '', layout: '', sessionType: '', carModel: '', driver: '', carCount: 0 };
}

function onSnapshot(snapshot) {
  const focus = snapshot.cars.find((car) => car.id === snapshot.focusedCarId) || snapshot.cars[0];
  const carModel = focus ? focus.model : '';
  const sessionType = snapshot.session.type;

  // Auto-switch only when the car or session actually changes, so a layout
  // the user picked by hand stays until the situation changes.
  const contextKey = `${carModel}|${sessionType}`;
  if (contextKey !== ctx.contextKey) {
    ctx.contextKey = contextKey;
    if (ctx.layouts.autoSwitch) {
      const id = pickLayout(ctx.layouts.layouts, { carModel, sessionType }, ctx.layouts.activeLayout.id);
      if (id) ctx.layouts.setActive(id);
    }
  }

  const now = performance.now();
  if (now - ctx.lastSummaryAt < TELEMETRY_SUMMARY_INTERVAL_MS) return;
  ctx.lastSummaryAt = now;
  const summary = {
    track: snapshot.session.track,
    layout: snapshot.session.layout,
    sessionType,
    carModel,
    driver: focus ? focus.driver : '',
    carCount: snapshot.cars.length,
  };
  if (JSON.stringify(summary) !== JSON.stringify(ctx.telemetry)) {
    ctx.telemetry = summary;
    pushState();
  }
}

// -- app actions -------------------------------------------------------------

/** Restarts with the same arguments (a tray start stays in the tray). */
function restartApp() {
  app.relaunch();
  app.quit();
}

function setEditMode(enabled) {
  ctx.editMode = Boolean(enabled);
  ctx.overlays.setEditMode(ctx.editMode);
  refreshTray();
  pushState();
}

function setOverlaysHidden(hidden) {
  ctx.overlaysHidden = Boolean(hidden);
  ctx.overlays.setHidden(ctx.overlaysHidden);
  refreshTray();
  pushState();
}

function setDemo(enabled) {
  ctx.hub.setDemo(enabled);
  pushState();
}

function resolveAcDir(settings) {
  const saved = settings.get('acDir', null);
  if (acInstall.isAcDir(saved)) return saved;
  return acInstall.findAcInstall();
}

/** Re-reads the plugin's install state from disk (cached between calls). */
function refreshPluginStatus() {
  ctx.plugin = acInstall.getPluginStatus(ctx.acDir, BUNDLED_PLUGIN_DIR, app.getPath('documents'));
}

function buildState() {
  return {
    telemetry: { state: ctx.hub.state, ...ctx.telemetry },
    demo: ctx.hub.demoEnabled,
    editMode: ctx.editMode,
    overlaysHidden: ctx.overlaysHidden,
    layouts: ctx.layouts.getState(),
    overlays: registry.OVERLAYS,
    limits: {
      scaleMin: registry.SCALE_MIN, scaleMax: registry.SCALE_MAX,
      opacityMin: registry.OPACITY_MIN, opacityMax: registry.OPACITY_MAX,
    },
    sessionTypes: SESSION_TYPES,
    serverUrl: ctx.server.url,
    plugin: ctx.plugin,
    updateReady: ctx.updateReady,
    shortcuts: {
      edit: 'Ctrl+Shift+E',
      hide: 'Ctrl+Shift+H',
      editAvailable: ctx.shortcutsAvailable.edit,
      hideAvailable: ctx.shortcutsAvailable.hide,
    },
    // Make it obvious which copy is running: an installed build only changes
    // when reinstalled, a source run always has the latest code.
    version: app.isPackaged ? `${app.getVersion()} (installed)` : `${app.getVersion()} (live from source)`,
  };
}

/** Coalesces bursts of changes into one update of the control panel. */
function pushState() {
  if (!ctx || ctx.statePushQueued) return;
  ctx.statePushQueued = true;
  setImmediate(() => {
    ctx.statePushQueued = false;
    const win = ctx.controlWindow;
    if (win && !win.isDestroyed()) win.webContents.send('control:state', buildState());
  });
}

// -- IPC from the control panel ----------------------------------------------

function registerIpc() {
  const active = () => ctx.layouts.activeLayout.id;
  const handlers = {
    'control:get-state': () => {
      refreshPluginStatus(); // the user may have changed things in Content Manager
      return buildState();
    },
    'control:set-edit-mode': (enabled) => setEditMode(enabled),
    'control:set-overlays-hidden': (hidden) => setOverlaysHidden(hidden),
    'control:set-demo': (enabled) => setDemo(enabled),
    'control:copy-text': (text) => clipboard.writeText(String(text).slice(0, 2048)),
    'control:restart': () => restartApp(),

    'layout:select': (id) => ctx.layouts.setActive(id),
    'layout:create': ({ name, fromId } = {}) => ctx.layouts.createLayout(name, fromId),
    'layout:delete': (id) => ctx.layouts.deleteLayout(id),
    'layout:rename': ({ id, name } = {}) => ctx.layouts.renameLayout(id, name),
    'layout:set-activation': ({ id, activation } = {}) => ctx.layouts.setActivation(id, activation),
    'layout:set-auto-switch': (enabled) => ctx.layouts.setAutoSwitch(enabled),
    'layout:update-overlay': ({ overlayId, patch } = {}) =>
      ctx.layouts.updateOverlay(active(), overlayId, patch),

    'plugin:install': () => {
      try {
        acInstall.installPlugin(ctx.acDir, BUNDLED_PLUGIN_DIR, app.getPath('documents'));
        return { ok: true };
      } catch (error) {
        return { ok: false, error: error.message };
      } finally {
        refreshPluginStatus();
        pushState();
      }
    },
    'plugin:choose-folder': async () => {
      const result = await dialog.showOpenDialog(ctx.controlWindow, {
        title: 'Select the Assetto Corsa folder (contains acs.exe)',
        properties: ['openDirectory'],
      });
      if (result.canceled || !result.filePaths[0]) return { ok: false, cancelled: true };
      if (!acInstall.isAcDir(result.filePaths[0])) {
        return { ok: false, error: 'acs.exe was not found in that folder.' };
      }
      ctx.acDir = result.filePaths[0];
      ctx.settings.set('acDir', ctx.acDir);
      refreshPluginStatus();
      pushState();
      return { ok: true };
    },
  };

  for (const [channel, handler] of Object.entries(handlers)) {
    ipcMain.handle(channel, (event, payload) => {
      // Only the control panel may drive the app.
      if (!ctx.controlWindow || event.sender !== ctx.controlWindow.webContents) return undefined;
      return handler(payload);
    });
  }
}

// -- windows, tray, shortcuts ------------------------------------------------

function showControlWindow() {
  if (!ctx) return;
  if (ctx.controlWindow && !ctx.controlWindow.isDestroyed()) {
    if (ctx.controlWindow.isMinimized()) ctx.controlWindow.restore();
    ctx.controlWindow.show();
    ctx.controlWindow.focus();
    return;
  }

  const win = new BrowserWindow({
    width: 940,
    height: 660,
    minWidth: 780,
    minHeight: 540,
    show: false,
    title: 'SimRaceOverlays',
    backgroundColor: '#14161b',
    autoHideMenuBar: true,
    icon: path.join(ASSETS_DIR, 'icon.png'),
    webPreferences: {
      preload: path.join(__dirname, 'preload', 'controlPreload.js'),
      contextIsolation: true,
      sandbox: true,
      nodeIntegration: false,
    },
  });
  ctx.controlWindow = win;
  win.setMenu(null);
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('will-navigate', (event) => event.preventDefault());
  win.once('ready-to-show', () => win.show());
  win.on('close', (event) => {
    // Closing the panel keeps overlays running; quit from the tray.
    if (quitting) return;
    event.preventDefault();
    win.hide();
  });
  win.loadFile(path.join(RENDERER_DIR, 'control', 'index.html'));
}

function createTray() {
  const image = nativeImage.createFromPath(path.join(ASSETS_DIR, 'tray.png'));
  ctx.tray = new Tray(image);
  ctx.tray.setToolTip('SimRaceOverlays');
  ctx.tray.on('click', showControlWindow);
  refreshTray();
}

function refreshTray() {
  if (!ctx.tray) return;
  ctx.tray.setToolTip(ctx.updateReady ? 'SimRaceOverlays - update ready, restart to apply' : 'SimRaceOverlays');
  ctx.tray.setContextMenu(Menu.buildFromTemplate([
    ...(ctx.updateReady ? [{ label: 'Restart to update', click: restartApp }, { type: 'separator' }] : []),
    { label: 'Open SimRaceOverlays', click: showControlWindow },
    { type: 'separator' },
    {
      label: 'Move overlays', type: 'checkbox', checked: ctx.editMode,
      accelerator: SHORTCUT_EDIT, click: (item) => setEditMode(item.checked),
    },
    {
      label: 'Hide overlays', type: 'checkbox', checked: ctx.overlaysHidden,
      accelerator: SHORTCUT_HIDE, click: (item) => setOverlaysHidden(item.checked),
    },
    { type: 'separator' },
    { label: 'Quit', click: () => app.quit() },
  ]));
}

function registerShortcuts() {
  // Registration fails if another program owns the combination; the same
  // actions stay available from the tray and the control panel, which says
  // so instead of advertising a shortcut that does nothing.
  ctx.shortcutsAvailable = {
    edit: globalShortcut.register(SHORTCUT_EDIT, () => setEditMode(!ctx.editMode)),
    hide: globalShortcut.register(SHORTCUT_HIDE, () => setOverlaysHidden(!ctx.overlaysHidden)),
  };
}
