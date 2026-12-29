-- The styles of the Delta besides the classic one. Each has its size and a
-- function that draws it from a `view`: the car, the texts of its delta and
-- predicted lap, and the colour the delta has now.

local draw = require('draw')
local theme = require('theme')
local parts = require('parts')
local sectors = require('sectors')
local lapgraph = require('lapgraph')

local regular, semi = draw.fonts.regular, draw.fonts.semi
local ink = parts.ink
local idleTop, idleBottom = draw.rgb(66, 69, 78), draw.rgb(40, 42, 49)

local function label(text, x1, y1, x2, y2, align, color)
  draw.text(text, 11, x1, y1, x2, y2, align or draw.CENTER, color or theme.dim, regular)
end

--- The lines where a sector ends, over a box that stands for the whole lap.
local divider = draw.rgb(255, 255, 255, 0.14)
local zero = draw.rgb(255, 255, 255, 0.3)
local function lapLines(x1, y1, x2, y2)
  for k = 1, sectors.count - 1 do
    local _, finish = sectors.span(k)
    if finish then
      local x = x1 + (x2 - x1) * finish
      draw.line(x, y1, x, y2, divider, 1)
    end
  end
  local middle = (y1 + y2) / 2
  draw.line(x1, middle, x2, middle, zero, 1)
end

--- What a cell says: how a finished sector compares, or else its time.
local function reading(cell)
  return cell.done and cell.delta ~= '' and cell.delta or cell.time
end

-- ---------------------------------------------------------------------------
-- Card: small, with the lap as a graph under the number.

local card = { width = 236, height = 152 }

function card.draw(view)
  local width, height = card.width, card.height
  theme.panelBox(width, height)
  draw.figures(view.figure, 36, 11, 8, width - 8, 54, draw.LEFT, view.shown, semi)
  if view.valid then
    label('Predicted', 13, 54, 90, 72, draw.LEFT)
    draw.figures(view.predicted, 14, 90, 54, width - 13, 72, draw.RIGHT, theme.text, semi)
  else
    label('Lap does not count', 13, 54, width - 13, 72, draw.LEFT)
  end
  draw.line(1, 78.5, width - 1, 78.5, theme.line, 1)
  lapLines(1, 84, width - 1, height - 5)
  local x, y = lapgraph.draw(1, 84, width - 1, height - 5)
  if x then parts.liveDot(x, y, view.color) end
end

-- ---------------------------------------------------------------------------
-- Slanted: a plate in the colour of the delta, then the sectors.

local LEAN = 11
local slanted = { width = 500, height = 56, lean = LEAN }
local waitTop, waitBottom = draw.rgb(19, 20, 24), draw.rgb(12, 13, 15)
local liveTop, liveBottom = draw.rgb(48, 50, 58), draw.rgb(30, 32, 37)
local PLATE, CELLS_FROM, CELLS_TO = 132, 137, 386
local doneShade = rgbm(0, 0, 0, 1)

function slanted.draw(view)
  local width, height = slanted.width, slanted.height
  local right = width - LEAN
  draw.slantedShadow(0, right, LEAN, height, 14, 0.55, 3)
  parts.slab(0, right, 0, height, LEAN, parts.slabTop, parts.slabBottom)

  local lit = view.delta ~= nil and view.valid
  if lit then
    parts.slab(0, PLATE, 0, height, LEAN, theme.shades(view.color))
  else
    parts.slab(0, PLATE, 0, height, LEAN, idleTop, idleBottom)
  end
  draw.figures(view.figure, 26, 4, 0, PLATE + 7, height, draw.CENTER, lit and ink or view.shown, semi)

  local cells, count = sectors.cells()
  local wide = (CELLS_TO - CELLS_FROM + 3) / math.max(1, count) - 3
  for slot = 1, count do
    local cell = cells[slot]
    local x = CELLS_FROM + (slot - 1) * (wide + 3)
    if cell.done then
      parts.slab(x, x + wide, 0, height, LEAN, waitTop, waitBottom)
      doneShade.r, doneShade.g, doneShade.b, doneShade.mult = cell.mark.r, cell.mark.g, cell.mark.b, 0.2 * cell.mark.mult
      draw.quad(x + LEAN, 0, x + wide + LEAN, 0, x + wide, height, x, height, doneShade)
    elseif cell.running then
      parts.slab(x, x + wide, 0, height, LEAN, liveTop, liveBottom)
      local reach, lean = wide * sectors.progress(view.car), LEAN * 4 / height
      draw.quad(x + lean, height - 4, x + reach + lean, height - 4, x + reach, height, x, height, theme.accent)
    else
      parts.slab(x, x + wide, 0, height, LEAN, waitTop, waitBottom)
    end
    label(cell.label, x + 6, 6, x + wide + 6, 21, draw.CENTER, cell.running and theme.text or theme.dim)
    draw.figures(reading(cell), cell.small and 12 or 16, x + 3, 20, x + wide + 3, 46, draw.CENTER,
      cell.done and cell.mark or cell.running and theme.text or theme.dim, semi)
  end

  label(view.valid and 'Predicted' or 'Does not count', CELLS_TO + 6, 6, right + 6, 21)
  draw.figures(view.predicted, 17, CELLS_TO + 3, 20, right + 3, 46, draw.CENTER, view.valid and theme.text or theme.faint, semi)
end

-- ---------------------------------------------------------------------------
-- Lap graph: the whole lap from left to right, split at the sectors.

local graph = { width = 460, height = 100 }
local side = draw.rgb(8, 9, 11, 0.55)

function graph.draw(view)
  local width, height = graph.width, graph.height
  local right = width - 98
  theme.panelBox(width, height)
  lapLines(1, 1, right, height - 1)
  local x, y = lapgraph.draw(1, 20, right, height - 20)

  local cells, count = sectors.cells()
  for slot = 1, count do
    local cell = cells[slot]
    local from, to = sectors.span(cell.sector)
    if from and (to - from) * right > 26 then
      local x1, x2 = 1 + from * (right - 1), 1 + to * (right - 1)
      label(cell.label, x1 + 6, 4, x2, 19, draw.LEFT, cell.running and theme.text or theme.dim)
      if cell.done and cell.delta ~= '' and x2 - x1 > 72 then
        draw.figures(cell.delta, 12, x1 + 20, 4, x2 - 6, 19, draw.RIGHT, cell.mark, regular)
      end
    end
  end

  draw.gradient(right, 1, width - 1, height - 1, side, side, theme.radius - 1, ui.CornerFlags.Right)
  draw.line(right, 1, right, height - 1, theme.line, 1)
  if x then parts.liveDot(x, y, view.color) end
  draw.figures(view.figure, 22, right, 10, width, 42, draw.CENTER, view.shown, semi)
  label(view.valid and 'Predicted' or 'Does not count', right, 49, width, 63)
  draw.figures(view.predicted, 16, right, 63, width, 87, draw.CENTER, view.valid and theme.text or theme.faint, semi)
end

-- ---------------------------------------------------------------------------
-- Floating: no panel, only the number, a thin bar and the predicted lap.

local floating = { width = 300, height = 74 }
local clear, veil = draw.rgb(0, 0, 0, 0), draw.rgb(0, 0, 0, 0.6)

function floating.draw(view, settings)
  local width = floating.width
  local middle = width / 2
  parts.lifted(draw.figures, view.figure, 34, 0, 0, width, 40, draw.CENTER, view.shown)
  draw.fade(0, 45, middle, 50, clear, veil)
  draw.fade(middle, 45, width, 50, veil, clear)
  if view.delta then
    local reach = math.min(1, math.abs(view.delta) / math.max(settings.deltaRange, 0.1)) * middle
    if reach > 0.5 then
      local ahead = view.delta <= 0
      theme.fill(ahead and middle or middle - reach, 45, ahead and middle + reach or middle, 50, view.shown, 2)
    end
  end
  draw.line(middle, 42, middle, 53, theme.text, 2)
  if view.valid then
    parts.lifted(draw.figures, view.predicted, 14, 0, 54, width, 72, draw.CENTER, theme.text)
  else
    parts.lifted(draw.text, 'Lap does not count', 12, 0, 54, width, 72, draw.CENTER, theme.text)
  end
end

-- ---------------------------------------------------------------------------
-- Sector blocks: a block for each, that fills and then takes its colour.

local blocks = { width = 340, height = 118 }

function blocks.draw(view)
  local width, height = blocks.width, blocks.height
  theme.panelBox(width, height)
  draw.figures(view.figure, 30, 11, 6, 190, 48, draw.LEFT, view.shown, semi)
  label(view.valid and 'Predicted' or 'Lap does not count', 170, 9, width - 13, 23, draw.RIGHT)
  draw.figures(view.predicted, 17, 170, 22, width - 12, 46, draw.RIGHT, view.valid and theme.text or theme.faint, semi)

  local cells, count = sectors.cells()
  local wide = (width - 24 - 6 * (count - 1)) / math.max(1, count)
  local top, bottom = 54, height - 10
  for slot = 1, count do
    local cell = cells[slot]
    local x = 12 + (slot - 1) * (wide + 6)
    theme.well(x, top, x + wide, bottom, 5)
    if cell.done then
      theme.fill(x, top, x + wide, bottom, cell.mark, 5)
    elseif cell.running then
      local reach = wide * sectors.progress(view.car)
      if reach > 6 then
        draw.gradient(x, top, x + reach, bottom, idleTop, idleBottom, 5, ui.CornerFlags.Left)
        draw.rect(x + reach - 2, top, x + reach, bottom, theme.accent)
      end
    end
    draw.frame(x, top, x + wide, bottom, theme.panelEdge, 5, 1)
    local color = cell.done and ink or cell.running and theme.text or theme.dim
    label(cell.label, x + 9, top + 4, x + wide, top + 19, draw.LEFT, color)
    draw.figures(reading(cell), cell.small and 15 or 19, x, top + 19, x + wide, bottom - 3, draw.CENTER, color, semi)
  end
end

-- ---------------------------------------------------------------------------
-- The banner for a faster lap: it opens from the middle over the whole
-- style, and closes again.

local OPEN, CLOSE = 0.45, 0.45
local faded = draw.rgb(16, 14, 8)
local glint = draw.rgb(255, 255, 255, 0.5)

local function banner(style, flash)
  local width, height, lean = style.width, style.height, style.lean or 0
  local left = flash.hold - flash.age
  local share = left < CLOSE and parts.easeBoth(left / CLOSE) or parts.easeOut(flash.age / OPEN)
  local middle, reach = (width - lean) / 2, (width - lean) / 2 * share
  if reach < 1 then return end
  if lean > 0 then
    parts.slab(middle - reach, middle + reach, 0, height, lean, theme.shades(flash.color))
  else
    theme.fill(middle - reach, 0, middle + reach, height, flash.color, theme.radius)
  end

  local across = (flash.age - OPEN - 0.1) / 0.8
  if across > 0 and across < 1 then
    draw.glint(-90 + (width + 90) * across, 90, 10, 1, height - 1, lean + 6, width - lean - 6, glint)
  end

  faded.mult = parts.clamp(math.min((flash.age - 0.3) / 0.2, (left - 0.3) / 0.15))
  if faded.mult <= 0 then return end
  if height > 90 then
    local centre = height / 2
    draw.text(flash.title, 15, 0, centre - 46, width, centre - 22, draw.CENTER, faded, semi)
    draw.figures(flash.lap, 32, 0, centre - 22, width, centre + 20, draw.CENTER, faded, semi)
    draw.figures(flash.gain, 16, 0, centre + 20, width, centre + 44, draw.CENTER, faded, semi)
  elseif width > 400 then
    draw.text(flash.title, 16, lean + 12, 0, 180, height, draw.LEFT, faded, semi)
    draw.figures(flash.lap, 25, 0, 0, width, height, draw.CENTER, faded, semi)
    draw.figures(flash.gain, 16, width - 160, 0, width - lean - 14, height, draw.RIGHT, faded, semi)
  else
    draw.text(flash.title, 14, 14, 6, width - 90, 28, draw.LEFT, faded, semi)
    draw.figures(flash.gain, 14, width - 90, 6, width - 14, 28, draw.RIGHT, faded, semi)
    draw.figures(flash.lap, 28, 0, 27, width, height - 5, draw.CENTER, faded, semi)
  end
end

return { card = card, slanted = slanted, graph = graph, floating = floating, blocks = blocks, banner = banner }
