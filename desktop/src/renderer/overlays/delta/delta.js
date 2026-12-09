import { startOverlay } from '/shared/overlay-client.js';
import { lapTime, setText } from '/shared/format.js';
import { Timeline, lerp } from '/shared/timeline.js';

/** Shown while arranging the overlay with no telemetry available. */
const PLACEHOLDER = {
  delta: { delta: -0.342, lapTimeMs: 47300, bestLapMs: 104512, lastLapMs: 104873, invalid: false },
};

/** The figure changes at most this often (ms): faster than that, digits blur. */
const FIGURE_INTERVAL_MS = 66;

const $ = (id) => document.getElementById(id);
const panel = $('delta');
const arc = $('arc');
/** The delta over time; the bar glides between the samples. */
const timeline = new Timeline();
let range = 2;
let figureAt = -Infinity;

startOverlay({
  root: $('overlay'),
  topics: ['delta'],
  placeholder: PLACEHOLDER,
  render: ({ delta: d }, settings) => {
    range = settings.range > 0 ? settings.range : 2;
    timeline.push(d.t, d.delta);
    panel.classList.toggle('invalid', Boolean(d.invalid));
    // Tenths are enough for a running clock, and keep the digits readable.
    setText($('lap-time'), d.lapTimeMs > 0 ? lapTime(d.lapTimeMs).slice(0, -2) : '–');
    setText($('best-time'), lapTime(d.bestLapMs) || '–');
    setText($('last-time'), lapTime(d.lastLapMs) || '–');
  },
  animate: (now) => {
    const moment = timeline.next(now);
    if (moment) draw(moment, now);
  },
});

function draw({ a, b, k }, now) {
  // No best lap on either side of the moment: nothing to glide between.
  const delta = a === null || b === null ? b : lerp(a, b, k);
  const state = delta === null ? 'none' : delta < 0 ? 'faster' : 'slower';
  const stateChanged = panel.dataset.state !== state;
  if (stateChanged) panel.dataset.state = state;

  // Half the dial is the full range; beyond it the arc simply stays there.
  // (The circle's length is 100, so 50 is half of it.)
  const share = delta === null ? 0 : Math.min(1, Math.abs(delta) / range);
  arc.style.strokeDasharray = `${(share * 50).toFixed(2)} 100`;

  if (stateChanged || now - figureAt >= FIGURE_INTERVAL_MS) {
    figureAt = now;
    setText($('delta-value'), delta === null ? '–.–––' : signed(delta));
  }
}

/** "−0.342" / "+1.208", with a real minus sign so both are the same width. */
function signed(seconds) {
  const magnitude = Math.abs(seconds);
  const text = magnitude >= 99.95 ? '99.9' : magnitude.toFixed(magnitude >= 10 ? 1 : 3);
  return `${seconds < 0 ? '−' : '+'}${text}`;
}
