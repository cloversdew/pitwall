'use strict';

/**
 * Chooses the layout that best matches the current car and session.
 *
 * A layout's `activation` lists the cars and/or session types it is meant
 * for; an empty list means "any". A layout that names the car beats one that
 * only names the session, which beats a layout with no rules at all.
 *
 * @param {{id: string, activation: {cars: string[], sessions: string[]}}[]} layouts
 * @param {{carModel: string, sessionType: string}} context
 * @param {string} [currentId] kept when it ties for best, to avoid needless switching
 * @returns {string|null} layout id, or null if no layout matches
 */
function pickLayout(layouts, context, currentId) {
  let bestScore = -1;
  let best = [];

  for (const layout of layouts) {
    const { cars, sessions } = layout.activation;
    if (cars.length > 0 && !cars.includes(context.carModel)) continue;
    if (sessions.length > 0 && !sessions.includes(context.sessionType)) continue;

    const score = (cars.length > 0 ? 2 : 0) + (sessions.length > 0 ? 1 : 0);
    if (score > bestScore) {
      bestScore = score;
      best = [layout];
    } else if (score === bestScore) {
      best.push(layout);
    }
  }

  if (best.length === 0) return null;
  const current = best.find((layout) => layout.id === currentId);
  return (current || best[0]).id;
}

module.exports = { pickLayout };
