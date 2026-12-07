'use strict';

/** Bridge for the control panel: a fixed list of actions, nothing generic. */
const { contextBridge, ipcRenderer } = require('electron');

const ACTIONS = new Set([
  'control:get-state',
  'control:set-edit-mode',
  'control:set-overlays-hidden',
  'control:set-demo',
  'control:copy-text',
  'control:restart',
  'layout:select',
  'layout:create',
  'layout:delete',
  'layout:rename',
  'layout:set-activation',
  'layout:set-auto-switch',
  'layout:update-overlay',
  'plugin:install',
  'plugin:choose-folder',
]);

contextBridge.exposeInMainWorld('controlApi', {
  /** @returns {Promise<any>} */
  invoke: (action, payload) => {
    if (!ACTIONS.has(action)) return Promise.reject(new Error(`Unknown action: ${action}`));
    return ipcRenderer.invoke(action, payload);
  },
  /** @param {(state: object) => void} callback */
  onState: (callback) => {
    ipcRenderer.on('control:state', (_event, state) => callback(state));
  },
});
