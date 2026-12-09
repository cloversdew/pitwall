/** Text formatting shared by the overlay pages. */

export const SESSION_NAMES = {
  practice: 'Practice',
  qualify: 'Qualifying',
  race: 'Race',
  hotlap: 'Hotlap',
  timeattack: 'Time Attack',
  drift: 'Drift',
  drag: 'Drag',
};

/** 104512 -> "1:44.512"; empty when there is no time. */
export function lapTime(ms) {
  if (!(ms > 0)) return '';
  const minutes = Math.floor(ms / 60000);
  const seconds = (ms % 60000) / 1000;
  return `${minutes}:${seconds.toFixed(3).padStart(6, '0')}`;
}

/** "ks_ferrari_488_gt3" -> "FERRARI 488 GT3" (folder names are all AC gives us). */
export function carLabel(model) {
  return (model || '').replace(/^ks_/, '').replace(/_/g, ' ').toUpperCase();
}

/** "Lap 4 / 12" in a lap race, "12:30 left" in a timed session. */
export function sessionProgress(session) {
  if (session.type === 'race' && session.totalLaps > 0) {
    const lap = Math.min(session.completedLaps + 1, session.totalLaps);
    return `Lap ${lap} / ${session.totalLaps}`;
  }
  if (session.timeLeftMs > 0) {
    const total = Math.floor(session.timeLeftMs / 1000);
    const hours = Math.floor(total / 3600);
    const minutes = Math.floor((total % 3600) / 60);
    const seconds = String(total % 60).padStart(2, '0');
    return hours > 0
      ? `${hours}:${String(minutes).padStart(2, '0')}:${seconds} left`
      : `${minutes}:${seconds} left`;
  }
  return '';
}

/** Sets text only when it changed, so idle frames do not touch the DOM. */
export function setText(el, text) {
  if (el.textContent !== text) el.textContent = text;
}

/** Sets a data attribute only when it changed (attributes drive the styling). */
export function setData(el, name, value) {
  const text = String(value);
  if (el.dataset[name] !== text) el.dataset[name] = text;
}
