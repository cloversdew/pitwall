'use strict';

/**
 * The overlays the app knows about. Adding an overlay means: a page under
 * src/renderer/overlays/<id>/, an entry here, and a publisher for its topic
 * in src/main/pipeline.js.
 *
 * `settings` describes per-layout options: { default, min, max } integers.
 * Settings reach the page with its presentation (and, in OBS, as URL
 * parameters of the same name); the pipeline reads the ones it needs.
 *
 * Default positions are laid out for a 1920x1080 screen without overlaps;
 * the window manager pulls them back on screen on smaller displays.
 */
const OVERLAYS = [
  {
    id: 'relative',
    name: 'Relative',
    description: 'Cars around you on track with live time gaps',
    path: '/overlays/relative/',
    defaults: { enabled: true, x: 48, y: 260, scale: 1, opacity: 1 },
    settings: {
      rowsAhead: { label: 'Cars ahead', default: 3, min: 1, max: 8 },
      rowsBehind: { label: 'Cars behind', default: 3, min: 1, max: 8 },
    },
  },
  {
    id: 'standings',
    name: 'Standings',
    description: 'Classification with gap to the leader, best and last laps',
    path: '/overlays/standings/',
    defaults: { enabled: true, x: 1340, y: 180, scale: 1, opacity: 1 },
    settings: {
      rows: { label: 'Rows shown', default: 12, min: 3, max: 40 },
    },
  },
  {
    id: 'trackmap',
    name: 'Track Map',
    description: 'The circuit with every car on it; draws itself on the first lap of a new track',
    path: '/overlays/trackmap/',
    defaults: { enabled: true, x: 48, y: 24, scale: 1, opacity: 1 },
    settings: {
      rotation: { label: 'Rotation (degrees)', default: 0, min: 0, max: 359 },
    },
  },
  {
    id: 'inputs',
    name: 'Input Telemetry',
    description: 'Throttle, brake, clutch and steering with gear and speed, plus battery and ERS on hybrid cars',
    path: '/overlays/inputs/',
    defaults: { enabled: true, x: 730, y: 940, scale: 1, opacity: 1 },
    settings: {
      traceSeconds: { label: 'Trace length (seconds)', default: 6, min: 2, max: 20 },
    },
  },
  {
    id: 'fuel',
    name: 'Fuel Calculator',
    description: 'Fuel per lap, laps of fuel left and what the race still needs',
    path: '/overlays/fuel/',
    defaults: { enabled: true, x: 48, y: 830, scale: 1, opacity: 1 },
    settings: {},
  },
  {
    id: 'flags',
    name: 'Flags',
    description: 'A banner whenever a flag is shown; hidden otherwise',
    path: '/overlays/flags/',
    defaults: { enabled: true, x: 760, y: 70, scale: 1, opacity: 1 },
    settings: {},
  },
  {
    id: 'delta',
    name: 'Delta Bar',
    description: 'How far ahead of or behind your best lap you are, live',
    path: '/overlays/delta/',
    defaults: { enabled: true, x: 760, y: 150, scale: 1, opacity: 1 },
    settings: {
      range: { label: 'Bar range (seconds)', default: 2, min: 1, max: 5 },
    },
  },
  {
    id: 'radar',
    name: 'Radar',
    description: 'Cars right around you, with a warning when one is alongside; hidden when clear',
    path: '/overlays/radar/',
    defaults: { enabled: true, x: 879, y: 600, scale: 1, opacity: 1 },
    settings: {},
  },
  {
    id: 'tyres',
    name: 'Tyres',
    description: 'Temperature across each tyre, pressure and wear',
    path: '/overlays/tyres/',
    defaults: { enabled: true, x: 1596, y: 780, scale: 1, opacity: 1 },
    settings: {},
  },
];

const SCALE_MIN = 0.5;
const SCALE_MAX = 2.5;
const OPACITY_MIN = 0.2;
const OPACITY_MAX = 1;

function getOverlay(id) {
  return OVERLAYS.find((overlay) => overlay.id === id) || null;
}

module.exports = { OVERLAYS, getOverlay, SCALE_MIN, SCALE_MAX, OPACITY_MIN, OPACITY_MAX };
