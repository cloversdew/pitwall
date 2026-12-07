/**
 * Runtime shared by every overlay page.
 *
 * - connectTelemetry(): WebSocket subscription with automatic reconnect.
 * - startOverlay(): the life cycle of a page, built on the two below.
 * - createOverlayFrame(): scale / opacity / edit-mode handling. Inside the
 *   desktop app these come from the host window (window.overlayHost); in an
 *   OBS browser source they come from URL parameters, e.g.
 *       http://127.0.0.1:8377/overlays/relative/?scale=1.25&opacity=0.9
 */

const RECONNECT_MIN_MS = 500;
const RECONNECT_MAX_MS = 5000;
/**
 * Most animation frames an overlay draws per second. Every frame drawn is
 * composited over the game by the graphics card the game is using: at the
 * 300 Hz of a fast monitor the overlays measurably took frames from the
 * game. Sixty is as smooth as the data (30 to 60 samples a second) can use.
 */
const MAX_ANIMATION_FPS = 60;

/**
 * @param {object} options
 * @param {string[]} options.topics
 * @param {(topic: string, payload: any) => void} options.onData
 * @param {(connected: boolean) => void} [options.onConnection]
 */
export function connectTelemetry({ topics, onData, onConnection }) {
  let delay = RECONNECT_MIN_MS;

  const open = () => {
    const socket = new WebSocket(`ws://${location.host}/ws`);

    socket.addEventListener('open', () => {
      delay = RECONNECT_MIN_MS;
      socket.send(JSON.stringify({ type: 'subscribe', topics }));
      if (onConnection) onConnection(true);
    });
    socket.addEventListener('message', (event) => {
      let message;
      try {
        message = JSON.parse(event.data);
      } catch {
        return;
      }
      if (message && message.type === 'data') onData(message.topic, message.payload);
    });
    socket.addEventListener('close', () => {
      if (onConnection) onConnection(false);
      setTimeout(open, delay);
      delay = Math.min(delay * 2, RECONNECT_MAX_MS);
    });
    // 'close' always follows 'error'; nothing else to do here.
    socket.addEventListener('error', () => {});
  };
  open();
}

/**
 * Wires an overlay's root element to its presentation (scale, opacity,
 * edit mode) and keeps the host window sized to the content.
 *
 * @param {HTMLElement} root the element that wraps the whole overlay
 * @param {object} [options]
 * @param {(editMode: boolean) => void} [options.onEditMode]
 * @param {(settings: Object<string, number>) => void} [options.onSettings]
 *   called when the overlay's own settings (see the registry) change
 * @returns {{ readonly editMode: boolean, readonly hosted: boolean,
 *             readonly settings: Object<string, number> }}
 */
export function createOverlayFrame(root, { onEditMode, onSettings } = {}) {
  const host = window.overlayHost || null;
  const params = new URLSearchParams(location.search);
  const state = {
    scale: clamp(Number(params.get('scale')) || 1, 0.25, 4),
    opacity: clamp(params.has('opacity') ? Number(params.get('opacity')) : 1, 0, 1),
    editMode: false,
    name: document.title,
    // In OBS every other numeric URL parameter is an overlay setting.
    settings: Object.fromEntries([...params]
      .filter(([key, value]) => key !== 'scale' && key !== 'opacity' && value !== '' && Number.isFinite(Number(value)))
      .map(([key, value]) => [key, Number(value)])),
  };

  // Edit-mode bar: says what to do, and has a button to lock again so the
  // user does not have to remember the shortcut or go back to the app.
  const label = document.createElement('div');
  label.className = 'edit-label';
  const labelText = document.createElement('span');
  labelText.className = 'edit-label-text';
  const done = document.createElement('button');
  done.type = 'button';
  done.className = 'edit-done';
  done.textContent = 'Done';
  label.append(labelText, done);
  root.prepend(label);

  const reportSize = () => {
    if (!host) return;
    // offsetWidth/Height ignore the CSS transform, so scale explicitly.
    host.reportSize(root.offsetWidth * state.scale, root.offsetHeight * state.scale);
  };

  const apply = () => {
    root.style.transform = state.scale === 1 ? '' : `scale(${state.scale})`;
    root.style.opacity = String(state.opacity);
    document.body.classList.toggle('edit-mode', state.editMode);
    labelText.textContent = `${state.name} · ${Math.round(state.scale * 100)}% — drag to move, scroll to resize`;
    reportSize();
  };

  if (host) {
    host.onPresentation((presentation) => {
      const wasEditing = state.editMode;
      const settingsBefore = JSON.stringify(state.settings);
      Object.assign(state, presentation);
      if (!state.settings || typeof state.settings !== 'object') state.settings = {};
      apply();
      if (onSettings && JSON.stringify(state.settings) !== settingsBefore) onSettings(state.settings);
      if (wasEditing !== state.editMode && onEditMode) onEditMode(state.editMode);
    });

    // Dragging: the pointer is captured so the release is seen even when
    // the cursor outruns the window; the app moves the window itself.
    // Pressing "Done" must not start a drag.
    done.addEventListener('pointerdown', (event) => event.stopPropagation());
    done.addEventListener('click', () => host.editDone());

    root.addEventListener('pointerdown', (event) => {
      if (!state.editMode || event.button !== 0) return;
      root.setPointerCapture(event.pointerId);
      host.dragStart();
    });
    const endDrag = () => host.dragEnd();
    root.addEventListener('pointerup', endDrag);
    root.addEventListener('pointercancel', endDrag);
    root.addEventListener('lostpointercapture', endDrag);

    root.addEventListener('wheel', (event) => {
      if (!state.editMode) return;
      event.preventDefault();
      host.wheel(event.deltaY);
    }, { passive: false });

    new ResizeObserver(reportSize).observe(root);
    host.ready();
  }

  apply();
  return {
    get editMode() { return state.editMode; },
    get hosted() { return host !== null; },
    get settings() { return state.settings; },
  };
}

/**
 * The life cycle every overlay page shares: subscribe, show live data, hide
 * when there is none, and show a placeholder while the user arranges
 * overlays without the game.
 *
 * @param {object} options
 * @param {HTMLElement} options.root the element that wraps the whole overlay
 * @param {string[]} options.topics data topics; `render` waits for all of them
 * @param {Object<string, any>} options.placeholder sample data keyed by topic, for edit mode
 * @param {(data: Object<string, any>, settings: Object<string, number>) => void} options.render
 * @param {(data: Object<string, any>) => boolean} [options.isEmpty]
 *   live data that should show nothing (e.g. no flag out)
 * @param {(now: number, settings: Object<string, number>) => void} [options.animate]
 *   called on every display frame while the overlay shows something, for
 *   pages that move between samples (see timeline.js). `render` then only
 *   takes the data in; the drawing of moving parts happens here.
 */
export function startOverlay({ root, topics, placeholder, render, isEmpty, animate }) {
  let live = false;
  let data = {};
  let frame = null;
  let animation = 0;
  let nextDrawAt = 0;

  const step = (now) => {
    animation = requestAnimationFrame(step);
    // The display may refresh far more often than is worth drawing: wait
    // for the next slot (half a millisecond early counts as on time).
    if (now < nextDrawAt - 0.5) return;
    const interval = 1000 / MAX_ANIMATION_FPS;
    // Slots stay on an even grid; after a stall the grid starts again from now.
    nextDrawAt = now - nextDrawAt > interval ? now + interval : nextDrawAt + interval;
    animate(now, frame.settings);
  };

  const refresh = () => {
    if (!frame) return;
    const ready = live && topics.every((topic) => data[topic] !== undefined);
    const visible = ready && !(isEmpty && isEmpty(data));
    document.body.classList.toggle('idle', !visible);
    if (visible) render(data, frame.settings);
    else if (frame.editMode) render(placeholder, frame.settings);

    if (!animate) return;
    // Nothing on screen, nothing to animate: a hidden overlay costs no frames.
    const showing = visible || frame.editMode;
    if (showing && !animation) {
      animation = requestAnimationFrame(step);
    } else if (!showing && animation) {
      cancelAnimationFrame(animation);
      animation = 0;
    }
  };

  frame = createOverlayFrame(root, { onEditMode: refresh, onSettings: refresh });
  connectTelemetry({
    topics: ['status', ...topics],
    onData: (topic, payload) => {
      if (topic === 'status') {
        live = payload.state === 'live' || payload.state === 'demo';
        if (!live) data = {};
      } else {
        data[topic] = payload;
      }
      refresh();
    },
    onConnection: (connected) => {
      if (connected) return;
      live = false;
      data = {};
      refresh();
    },
  });
  refresh();
  return frame;
}

function clamp(value, min, max) {
  return Number.isFinite(value) ? Math.min(max, Math.max(min, value)) : min;
}
