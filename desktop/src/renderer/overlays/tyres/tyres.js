import { startOverlay } from '/shared/overlay-client.js';
import { setText } from '/shared/format.js';

/** Wheel order in the data: front-left, front-right, rear-left, rear-right. */
const SIDES = ['left', 'right', 'left', 'right'];
/** Colour scale for temperatures (°C): blue when cold, green in the middle, red when hot. */
const COLD = 50;
const IDEAL = 85;
const HOT = 120;

/** Shown while arranging the overlay with no telemetry available. */
const PLACEHOLDER = {
  tyres: {
    available: true,
    wheels: [
      { pressure: 27.4, wear: 96, core: 84, inner: 88, middle: 84, outer: 79 },
      { pressure: 27.8, wear: 94, core: 91, inner: 97, middle: 91, outer: 85 },
      { pressure: 26.9, wear: 97, core: 80, inner: 83, middle: 80, outer: 76 },
      { pressure: 27.1, wear: 95, core: 86, inner: 90, middle: 86, outer: 81 },
    ],
  },
};

const wheelsEl = document.getElementById('wheels');
const cards = SIDES.map(buildCard);

startOverlay({
  root: document.getElementById('overlay'),
  topics: ['tyres'],
  placeholder: PLACEHOLDER,
  // A car the game has no tyre model for shows nothing.
  isEmpty: ({ tyres }) => !tyres.available,
  render: ({ tyres }) => tyres.wheels.forEach((wheel, index) => renderWheel(cards[index], wheel)),
});

function buildCard(side) {
  const root = document.createElement('div');
  root.className = `wheel ${side}`;

  const tread = document.createElement('div');
  tread.className = 'tread';
  const bands = [0, 1, 2].map(() => {
    const band = document.createElement('div');
    band.className = 'band';
    tread.append(band);
    return band;
  });

  const text = document.createElement('div');
  const core = document.createElement('div');
  core.className = 'core';
  const coreValue = document.createElement('span');
  const unit = document.createElement('small');
  unit.textContent = '°';
  core.append(coreValue, unit);
  const pressure = document.createElement('div');
  pressure.className = 'detail';
  const wear = document.createElement('div');
  wear.className = 'detail';
  text.append(core, pressure, wear);

  root.append(tread, text);
  wheelsEl.append(root);
  // Seen from behind the car, the outer shoulder is on the left for
  // left-hand wheels and on the right for right-hand wheels.
  const [first, middle, last] = bands;
  return {
    outer: side === 'left' ? first : last,
    middle,
    inner: side === 'left' ? last : first,
    coreValue, pressure, wear,
  };
}

function renderWheel(card, wheel) {
  card.outer.style.background = temperatureColor(wheel.outer);
  card.middle.style.background = temperatureColor(wheel.middle);
  card.inner.style.background = temperatureColor(wheel.inner);
  card.coreValue.style.color = temperatureColor(wheel.core);
  setText(card.coreValue, String(Math.round(wheel.core)));
  setText(card.pressure, `${wheel.pressure.toFixed(1)} psi`);
  setText(card.wear, `${Math.round(wheel.wear)}% life`); // the game's wear figure: 100 is a new tyre
}

/** Blue (cold) through green to red (hot); the same generic scale for every compound. */
function temperatureColor(celsius) {
  const t = Math.min(HOT, Math.max(COLD, celsius));
  const hue = t <= IDEAL
    ? 215 - ((t - COLD) / (IDEAL - COLD)) * 85 // 215 (blue) -> 130 (green)
    : 130 - ((t - IDEAL) / (HOT - IDEAL)) * 130; // 130 (green) -> 0 (red)
  return `hsl(${hue.toFixed(0)} 75% 58%)`;
}
