'use strict';

/**
 * A colour slot for every car model on the grid, so the overlays can mark
 * cars of the same model alike (the game has no car classes to go by).
 *
 * Models are numbered in alphabetical order, which is the same in every
 * overlay and stable for as long as the grid does not change. There are
 * TINT_COUNT colours; a grid with more models than that reuses them.
 */

const TINT_COUNT = 6;

/**
 * @param {{model: string}[]} cars
 * @returns {(model: string) => number} slot 0..TINT_COUNT-1 of a model
 */
function carTints(cars) {
  const models = [...new Set(cars.map((car) => car.model || ''))].sort();
  const slots = new Map(models.map((model, index) => [model, index % TINT_COUNT]));
  return (model) => slots.get(model || '') || 0;
}

module.exports = { carTints, TINT_COUNT };
