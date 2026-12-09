import { startOverlay } from '/shared/overlay-client.js';
import { setText } from '/shared/format.js';
import { Timeline, lerp } from '/shared/timeline.js';

const SVG_NS = 'http://www.w3.org/2000/svg';
const SIZE = 240; // the SVG's view box
const MARGIN = 20; // room for the car dots at the edges
const DOT_RADIUS = 7;
const FOCUS_RADIUS = 8.5;
/** Below this share of the lap the outline is too patchy to scale a map from. */
const MIN_COVERAGE = 0.1;
/** A car further than this from where it just was (metres) has been moved, not driven: no gliding. */
const TELEPORT = 60;

/** Shown while arranging the overlay with no telemetry available: an oval with a kink. */
const PLACEHOLDER = (() => {
  const points = [];
  for (let i = 0; i < 180; i++) {
    const a = (i / 180) * Math.PI * 2;
    const r = 1 + 0.18 * Math.sin(a * 3);
    points.push([Math.round(900 * r * Math.cos(a)), Math.round(560 * r * Math.sin(a))]);
  }
  const at = (index) => ({ x: points[index][0], z: points[index][1] });
  return {
    'trackmap-outline': { key: 'placeholder', complete: true, coverage: 1, points },
    trackmap: {
      cars: [
        { id: 1, position: 1, tint: 1, ...at(20) }, { id: 2, position: 2, tint: 2, ...at(12) },
        { id: 0, position: 3, tint: 0, isFocus: true, ...at(5) }, { id: 3, position: 4, tint: 1, ...at(170) },
        { id: 4, position: 5, tint: 3, ...at(120) }, { id: 5, position: 6, tint: 2, inPit: true, ...at(95) },
      ],
    },
  };
})();

const rotor = document.getElementById('rotor');
const outlineEl = document.getElementById('outline');
const outlineEdgeEl = document.getElementById('outline-edge');
const carsEl = document.getElementById('cars');
const noteEl = document.getElementById('note');

/** World -> view box mapping of the outline currently drawn. */
let projection = null;
let drawnOutline = null;
let drawnRotation = null;
let drawnStacking = '';
/** @type {Map<number, {group: SVGGElement, circle: SVGCircleElement, text: SVGTextElement, cache: object}>} */
const dots = new Map();

/** Car positions over time; the dots glide between the samples. */
const timeline = new Timeline();
let rotation = 0;
/** Per sample: the cars by id, and the order to paint them in. */
const lookups = new WeakMap();

startOverlay({
  root: document.getElementById('overlay'),
  topics: ['trackmap', 'trackmap-outline'],
  placeholder: PLACEHOLDER,
  render: (data, settings) => {
    rotation = Number.isFinite(settings.rotation) ? settings.rotation : 0;
    drawOutline(data['trackmap-outline'], rotation);
    timeline.push(data.trackmap.t, data.trackmap.cars);
  },
  animate: (now) => {
    const moment = timeline.next(now);
    if (moment) drawCars(moment, rotation);
  },
});

function drawOutline(outline, rotation) {
  if (outline === drawnOutline && rotation === drawnRotation) return;
  drawnOutline = outline;
  drawnRotation = rotation;

  const known = outline.points.filter(Boolean);
  if (outline.coverage < MIN_COVERAGE || known.length < 2) {
    projection = null;
    outlineEl.setAttribute('d', '');
    outlineEdgeEl.setAttribute('d', '');
    setText(noteEl, `Mapping the track… ${Math.round(outline.coverage * 100)}%`);
    return;
  }
  setText(noteEl, outline.complete ? '' : `Mapping the track… ${Math.round(outline.coverage * 100)}%`);

  projection = fit(known, rotation);
  const d = pathData(outline.points, outline.complete);
  outlineEl.setAttribute('d', d);
  outlineEdgeEl.setAttribute('d', d);
  // The whole drawing turns; labels are turned back in drawCars.
  rotor.setAttribute('transform', `rotate(${rotation} ${SIZE / 2} ${SIZE / 2})`);
}

/**
 * Scales the circuit to fill the view box. The rotation is applied by the
 * SVG, so the fit has to use the size the circuit has once turned.
 */
function fit(points, rotation) {
  const rad = (rotation * Math.PI) / 180;
  const cos = Math.cos(rad);
  const sin = Math.sin(rad);
  let minRx = Infinity; let maxRx = -Infinity; let minRz = Infinity; let maxRz = -Infinity;
  for (const [x, z] of points) {
    const rx = x * cos - z * sin;
    const rz = x * sin + z * cos;
    minRx = Math.min(minRx, rx); maxRx = Math.max(maxRx, rx);
    minRz = Math.min(minRz, rz); maxRz = Math.max(maxRz, rz);
  }
  const extent = Math.max(maxRx - minRx, maxRz - minRz, 1);
  // Centre of the turned circuit, expressed in unturned world coordinates,
  // so that it lands on the centre the SVG rotates about.
  const midRx = (minRx + maxRx) / 2;
  const midRz = (minRz + maxRz) / 2;
  return {
    scale: (SIZE - 2 * MARGIN) / extent,
    centerX: midRx * cos + midRz * sin,
    centerZ: -midRx * sin + midRz * cos,
  };
}

function project(x, z) {
  return [
    SIZE / 2 + (x - projection.centerX) * projection.scale,
    SIZE / 2 + (z - projection.centerZ) * projection.scale,
  ];
}

/** One sub-path per run of known slices; gaps are simply not drawn. */
function pathData(points, complete) {
  let d = '';
  let drawing = false;
  for (const point of points) {
    if (!point) {
      drawing = false;
      continue;
    }
    const [x, y] = project(point[0], point[1]);
    d += `${drawing ? 'L' : 'M'}${x.toFixed(1)} ${y.toFixed(1)}`;
    drawing = true;
  }
  return complete && points[0] && points[points.length - 1] ? `${d}Z` : d;
}

function lookup(cars) {
  let entry = lookups.get(cars);
  if (!entry) {
    entry = {
      byId: new Map(cars.map((car) => [car.id, car])),
      // Drawn in order, so the focused car and the leaders end up on top.
      ordered: [...cars].sort((a, b) =>
        Number(Boolean(a.isFocus)) - Number(Boolean(b.isFocus)) || b.position - a.position),
    };
    lookups.set(cars, entry);
  }
  return entry;
}

/** Draws the cars of sample `b`, placed `k` of the way from where sample `a` had them. */
function drawCars({ a, b, k }, rotation) {
  const seen = new Set();
  if (projection) {
    const { ordered } = lookup(b);
    const before = a === b ? null : lookup(a).byId;
    for (const car of ordered) {
      seen.add(car.id);
      const dot = dots.get(car.id) || createDot(car.id);

      let { x, z } = car;
      const was = before && before.get(car.id);
      if (was && Math.hypot(x - was.x, z - was.z) < TELEPORT) {
        x = lerp(was.x, x, k);
        z = lerp(was.z, z, k);
      }
      const [px, py] = project(x, z);
      const transform = `translate(${px.toFixed(2)} ${py.toFixed(2)}) rotate(${-rotation})`;
      if (dot.cache.transform !== transform) {
        dot.cache.transform = transform;
        dot.group.setAttribute('transform', transform);
      }

      const className = ['car', car.isFocus && 'focus', car.inPit && 'in-pit'].filter(Boolean).join(' ');
      if (dot.cache.className !== className) {
        dot.cache.className = className;
        dot.group.setAttribute('class', className);
        dot.circle.setAttribute('r', car.isFocus ? FOCUS_RADIUS : DOT_RADIUS);
      }
      const tint = String(car.tint || 0);
      if (dot.cache.tint !== tint) {
        dot.cache.tint = tint;
        dot.group.setAttribute('data-tint', tint);
      }
      const label = car.position > 0 ? String(car.position) : '';
      if (dot.cache.label !== label) {
        dot.cache.label = label;
        dot.text.textContent = label;
      }
    }
    // Later elements paint on top; re-stack only when the order changed.
    const stacking = ordered.map((car) => car.id).join(',');
    if (stacking !== drawnStacking) {
      drawnStacking = stacking;
      for (const car of ordered) carsEl.append(dots.get(car.id).group);
    }
  }
  for (const [id, dot] of dots) {
    if (seen.has(id)) continue;
    dot.group.remove();
    dots.delete(id);
  }
}

function createDot(id) {
  const group = document.createElementNS(SVG_NS, 'g');
  const circle = document.createElementNS(SVG_NS, 'circle');
  const text = document.createElementNS(SVG_NS, 'text');
  group.append(circle, text);
  const dot = { group, circle, text, cache: {} };
  dots.set(id, dot);
  return dot;
}
