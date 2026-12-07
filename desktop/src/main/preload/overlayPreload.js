'use strict';

/**
 * Bridge between an overlay page and the desktop app. Only present inside
 * the app's own overlay windows; in OBS `window.overlayHost` is undefined
 * and the page falls back to URL parameters.
 */
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('overlayHost', {
  /** Asks the app to (re)send the current presentation. */
  ready: () => ipcRenderer.send('overlay:ready'),

  /** @param {(p: {name: string, scale: number, opacity: number, editMode: boolean}) => void} callback */
  onPresentation: (callback) => {
    ipcRenderer.on('overlay:presentation', (_event, presentation) => callback(presentation));
  },

  /** Reports the overlay's rendered size so the window can hug it. */
  reportSize: (width, height) => ipcRenderer.send('overlay:size', { width, height }),

  dragStart: () => ipcRenderer.send('overlay:drag-start'),
  dragEnd: () => ipcRenderer.send('overlay:drag-end'),
  wheel: (deltaY) => ipcRenderer.send('overlay:wheel', deltaY),

  /** The user pressed "Done" on the overlay: lock all overlays again. */
  editDone: () => ipcRenderer.send('overlay:edit-done'),
});
