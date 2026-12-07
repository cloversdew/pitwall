import { startOverlay } from '/shared/overlay-client.js';
import { Timeline, lerp, lerpAngle } from '/shared/timeline.js';

const SVG_NS = 'http://www.w3.org/2000/svg';
/** Generic footprint in metres; the game does not report car dimensions. */
const CAR_LENGTH = 4.7;
const CAR_WIDTH = 1.9;

/** Shown while arranging the overlay with no telemetry available. */
const PLACEHOLDER = {
  radar: {
    ready: true, left: false, right: true,
    cars: [
      { id: 1, side: 2.6, ahead: 1.4, angle: -3, alongside: true },
      { id: 2, side: -0.4, ahead: -8.6, angle: 2, alongside: false },
    ],
  },
};

const panel = document.getElementById('radar');
const carsEl = document.getElementById('cars');
/** @type {Map<number, SVGRectElement>} */
const rects = new Map();
/** The cars around us over time; they glide between the samples. */
const timeline = new Timeline();
/** Per sample: its cars by id. */
const lookups = new WeakMap();

startOverlay({
  root: document.getElementById('overlay'),
  topics: ['radar'],
  placeholder: PLACEHOLDER,
  // Nobody near: the radar gets out of the way.
  isEmpty: ({ radar }) => !radar.ready || radar.cars.length === 0,
  render: ({ radar }) => {
    // The warnings are not delayed by the animation: they show at once.
    panel.classList.toggle('car-left', radar.left);
    panel.classList.toggle('car-right', radar.right);
    timeline.push(radar.t, radar.cars);
  },
  animate: (now) => {
    const moment = timeline.next(now);
    if (moment) drawCars(moment);
  },
});

function byId(cars) {
  let map = lookups.get(cars);
  if (!map) {
    map = new Map(cars.map((car) => [car.id, car]));
    lookups.set(cars, map);
  }
  return map;
}

/** Draws the cars of sample `b`, placed `k` of the way from where sample `a` had them. */
function drawCars({ a, b, k }) {
  const before = a === b ? null : byId(a);
  const seen = new Set();
  for (const car of b) {
    seen.add(car.id);
    let rect = rects.get(car.id);
    if (!rect) {
      rect = document.createElementNS(SVG_NS, 'rect');
      rect.setAttribute('x', -CAR_WIDTH / 2);
      rect.setAttribute('y', -CAR_LENGTH / 2);
      rect.setAttribute('width', CAR_WIDTH);
      rect.setAttribute('height', CAR_LENGTH);
      rect.setAttribute('rx', 0.4);
      rects.set(car.id, rect);
      carsEl.append(rect);
    }
    // A car that has just come into range has no earlier place to glide from.
    const was = before && before.get(car.id);
    const side = was ? lerp(was.side, car.side, k) : car.side;
    const ahead = was ? lerp(was.ahead, car.ahead, k) : car.ahead;
    const angle = was ? lerpAngle(was.angle, car.angle, k) : car.angle;
    // Ahead is up the screen, which is negative y in SVG.
    rect.setAttribute('transform',
      `translate(${side.toFixed(3)} ${(-ahead).toFixed(3)}) rotate(${angle.toFixed(1)})`);
    const className = car.alongside ? 'car alongside' : 'car';
    if (rect.getAttribute('class') !== className) rect.setAttribute('class', className);
  }
  for (const [id, rect] of rects) {
    if (seen.has(id)) continue;
    rect.remove();
    rects.delete(id);
  }
}
