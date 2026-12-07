import { startOverlay } from '/shared/overlay-client.js';
import { setText } from '/shared/format.js';

const FLAGS = {
  yellow: ['YELLOW FLAG', 'Incident ahead: no overtaking'],
  blue: ['BLUE FLAG', 'Faster car behind: let it through'],
  white: ['WHITE FLAG', 'Slow car on track'],
  black: ['BLACK FLAG', 'Disqualified: return to the pits'],
  penalty: ['PENALTY', 'You have a penalty to serve'],
  checkered: ['CHEQUERED FLAG', 'Session finished'],
};

const panel = document.getElementById('flag');
const titleEl = document.getElementById('flag-title');
const detailEl = document.getElementById('flag-detail');

startOverlay({
  root: document.getElementById('overlay'),
  topics: ['flags'],
  placeholder: { flags: { flag: 'yellow' } },
  // No flag out: the overlay shows nothing at all.
  isEmpty: ({ flags }) => !FLAGS[flags.flag],
  render: ({ flags }) => {
    const [title, detail] = FLAGS[flags.flag] || FLAGS.yellow;
    if (panel.dataset.flag !== flags.flag) panel.dataset.flag = flags.flag;
    setText(titleEl, title);
    setText(detailEl, detail);
  },
});
