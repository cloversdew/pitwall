import { startOverlay } from '/shared/overlay-client.js';
import { setText } from '/shared/format.js';
import { Timeline, lerp } from '/shared/timeline.js';

/** Shown while arranging the overlay with no telemetry available. */
const PLACEHOLDER = {
  inputs: {
    throttle: 0.72, brake: 0, clutch: 0, steerDeg: -38, gear: 4, rpm: 6200, speedKmh: 148,
    // Shown while arranging, so the overlay has the width it has in a hybrid car.
    ers: {
      charge: 0.71, deploy: 0.6, state: 'deploy', lapLeft: 0.42,
      modes: { recovery: 5, power: 3, powerCount: 4, heatCharging: true },
    },
  },
};
const STATE_LABELS = { deploy: 'DEPLOY', charge: 'CHARGE', idle: '' };

const $ = (id) => document.getElementById(id);
const canvas = $('trace');
const ctx = canvas.getContext('2d');
const colors = {
  throttle: cssColor('--throttle'),
  brake: cssColor('--brake'),
  grid: 'rgba(255, 255, 255, 0.16)',
};

// Draw at the display's pixel density so the lines stay crisp when scaled.
const CSS_WIDTH = canvas.width;
const CSS_HEIGHT = canvas.height;
const density = Math.max(1, Math.min(3, window.devicePixelRatio || 1));
canvas.width = Math.round(CSS_WIDTH * density);
canvas.height = Math.round(CSS_HEIGHT * density);
ctx.scale(density, density);

/**
 * The inputs over time. The trace is drawn from this history and scrolls
 * with the clock rather than with the arrival of samples; bars and wheel
 * glide between the two samples around the moment drawn.
 */
const timeline = new Timeline({ keep: 7 });
let seconds = 6;

startOverlay({
  root: $('overlay'),
  topics: ['inputs'],
  placeholder: PLACEHOLDER,
  render: (data, settings) => {
    seconds = settings.traceSeconds > 0 ? settings.traceSeconds : 6;
    timeline.keep = seconds + 1;
    if (data === PLACEHOLDER) timeline.freeze(sampleHistory(seconds));
    else timeline.push(data.inputs.t, data.inputs);
    // Digits do not glide.
    setText($('gear'), gearLabel(data.inputs.gear));
    setText($('speed'), String(Math.round(data.inputs.speedKmh)));
    for (const pedal of ['throttle', 'brake', 'clutch']) {
      const percent = Math.round(data.inputs[pedal] * 100);
      const number = $(`num-${pedal}`);
      setText(number, String(percent));
      number.classList.toggle('on', percent > 0);
    }
    renderErs(data.inputs.ers);
  },
  animate: (now) => {
    const moment = timeline.next(now);
    if (!moment) return;
    drawTrace(moment);
    drawControls(moment);
  },
});

function drawControls({ a, b, k }) {
  for (const pedal of ['throttle', 'brake', 'clutch']) {
    $(`bar-${pedal}`).style.transform = `scaleY(${lerp(a[pedal], b[pedal], k).toFixed(4)})`;
  }
  $('wheel-mark').style.transform = `rotate(${lerp(a.steerDeg, b.steerDeg, k).toFixed(2)}deg)`;

  if (b.ers) {
    // A car that has only just got its hybrid data has nothing to glide from.
    const from = a.ers || b.ers;
    $('bar-battery').style.transform = `scaleY(${lerp(from.charge, b.ers.charge, k).toFixed(4)})`;
    const lapLeft = b.ers.lapLeft === null ? 0 : lerp(from.lapLeft === null ? b.ers.lapLeft : from.lapLeft, b.ers.lapLeft, k);
    $('bar-lap').style.transform = `scaleY(${lapLeft.toFixed(4)})`;
  }
}

/** The figures of the hybrid system; the block is absent for a car without one. */
function renderErs(ers) {
  const block = $('ers');
  if (block.hidden !== !ers) block.hidden = !ers;
  if (!ers) return;

  if (block.dataset.state !== ers.state) block.dataset.state = ers.state;
  setText($('ers-charge'), String(Math.round(ers.charge * 100)));
  setText($('ers-state'), STATE_LABELS[ers.state] || '');

  // What is left of this lap's deployment allowance; nothing for a car without a limit.
  const lapBar = $('bar-lap').parentElement;
  if (lapBar.hidden !== (ers.lapLeft === null)) lapBar.hidden = ers.lapLeft === null;
  setHtml($('ers-lap'), ers.lapLeft === null ? '' : `Lap <b>${Math.round(ers.lapLeft * 100)}%</b> left`);

  const modes = ers.modes;
  setHtml($('ers-modes'), modes ? `Deploy <b>${modes.power}</b> · Regen <b>${modes.recovery}</b>` : '');
  setHtml($('ers-heat'), modes ? `MGU-H <b>${modes.heatCharging ? 'battery' : 'motor'}</b>` : '');
}

/** Only numbers and fixed words are ever put in: no text from the game. */
function setHtml(el, html) {
  if (el.dataset.html !== html) {
    el.dataset.html = html;
    el.innerHTML = html;
  }
}

/** The game counts 0 = reverse, 1 = neutral, 2 = first gear. */
function gearLabel(gear) {
  if (gear <= 0) return 'R';
  if (gear === 1) return 'N';
  return String(gear - 1);
}

/** Draws the last `seconds` up to the moment `time`, which lies `k` of the way from sample `a` to `b`. */
function drawTrace({ a, b, k, time }) {
  const w = CSS_WIDTH;
  const h = CSS_HEIGHT;
  ctx.clearRect(0, 0, w, h);

  // A fixed grid behind the traces: quarters of the pedal and of the time shown.
  ctx.strokeStyle = colors.grid;
  ctx.lineWidth = 1;
  ctx.setLineDash([4, 4]);
  ctx.beginPath();
  for (const level of [0.25, 0.5, 0.75]) {
    const y = Math.round(h * level) + 0.5;
    ctx.moveTo(0, y);
    ctx.lineTo(w, y);
    const x = Math.round(w * level) + 0.5;
    ctx.moveTo(x, 0);
    ctx.lineTo(x, h);
  }
  ctx.stroke();
  ctx.setLineDash([]);

  const pad = 2; // keeps a full-throttle line inside the canvas
  const yOf = (value) => pad + (1 - value) * (h - 2 * pad);
  for (const channel of ['throttle', 'brake']) {
    ctx.strokeStyle = colors[channel];
    ctx.lineWidth = 2;
    ctx.lineJoin = 'round';
    ctx.beginPath();
    let started = false;
    for (const sample of timeline.samples) {
      if (sample.t >= time) break;
      const x = w - ((time - sample.t) / seconds) * w;
      const y = yOf(sample.value[channel]);
      if (started) ctx.lineTo(x, y);
      else ctx.moveTo(x, y);
      started = true;
    }
    // The right-hand end is the moment being drawn, between two samples.
    const y = yOf(lerp(a[channel], b[channel], k));
    if (started) ctx.lineTo(w, y);
    else ctx.moveTo(w, y);
    ctx.stroke();
  }
}

/** A plausible lap fragment: braking into a corner, then back on the power. */
function sampleHistory(span) {
  const samples = [];
  for (let i = 0; i <= 120; i++) {
    const phase = i / 120;
    const wave = Math.cos(phase * Math.PI * 4);
    samples.push({
      t: (phase - 1) * span,
      value: {
        ...PLACEHOLDER.inputs,
        throttle: Math.max(0, Math.min(1, 0.55 + 0.9 * wave)),
        brake: Math.max(0, Math.min(1, (-wave - 0.55) * 2.4)),
      },
    });
  }
  return samples;
}

function cssColor(name) {
  return getComputedStyle(document.documentElement).getPropertyValue(name).trim() || '#fff';
}
