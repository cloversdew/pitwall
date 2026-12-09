import { startOverlay } from '/shared/overlay-client.js';
import { setText } from '/shared/format.js';

/** Shown while arranging the overlay with no telemetry available. */
const PLACEHOLDER = {
  fuel: {
    available: true, fuel: 41.6, maxFuel: 110, perLap: 3.12, lastLap: 3.08, estimated: false,
    lapsOfFuel: 13.3, lapsToGo: 8.4, toFinish: 26.2, margin: 15.4,
  },
};

const $ = (id) => document.getElementById(id);
const perLapEl = $('per-lap');

startOverlay({
  root: $('overlay'),
  topics: ['fuel'],
  placeholder: PLACEHOLDER,
  // Cars the game reports no tank for (some mods, spectating) show nothing.
  isEmpty: ({ fuel }) => !fuel.available,
  render: ({ fuel }) => render(fuel),
});

function render(f) {
  setText($('fuel-now'), `${litres(f.fuel)} L`);
  setText($('fuel-max'), `${Math.round(f.maxFuel)} L`);
  $('tank-fill').style.width = `${f.maxFuel > 0 ? Math.min(100, (f.fuel / f.maxFuel) * 100) : 0}%`;

  // Litres; the unit is in the tank figure above, the columns are narrow.
  setText(perLapEl, f.perLap === null ? '—' : f.perLap.toFixed(2));
  perLapEl.classList.toggle('estimated', Boolean(f.estimated));
  setText($('last-lap'), f.lastLap === null ? '—' : f.lastLap.toFixed(2));
  setText($('laps-of-fuel'), f.lapsOfFuel === null ? '—' : f.lapsOfFuel.toFixed(1));
  setText($('laps-to-go'), f.lapsToGo === null ? '—' : f.lapsToGo.toFixed(1));

  const verdict = $('verdict');
  let state = 'unknown';
  let text = f.lapsToGo === null ? 'No race distance in this session' : 'Drive a lap to measure consumption';
  if (f.margin !== null) {
    state = f.margin >= 0 ? 'ok' : 'short';
    text = f.margin >= 0
      ? `Enough to finish, ${litres(f.margin)} L spare`
      : `Add ${litres(-f.margin)} L to finish`;
  }
  if (verdict.dataset.state !== state) verdict.dataset.state = state;
  setText(verdict, text);
}

function litres(value) {
  return value.toFixed(1);
}
