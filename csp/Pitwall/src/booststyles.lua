-- The styles of Boost besides the classic one, and the arrowheads that run
-- through a bar while energy flows. Each style has size(view), as a car may
-- have no allowance per lap or no settings to show, and draw(view). What is
-- in the view is listed in boost.lua.

local draw = require('draw')
local theme = require('theme')
local state = require('state')
local parts = require('parts')

local regular, semi = draw.fonts.regular, draw.fonts.semi
local LEFT, CENTER, RIGHT = draw.LEFT, draw.CENTER, draw.RIGHT
local ink = parts.ink
local inkSoft = draw.alpha(ink, 0.7)
local mark = draw.rgb(255, 255, 255, 0.9) -- where it stood when the last lap ended

local styles = {}

-- ---------------------------------------------------------------------------
-- Arrowheads run through a bar while energy flows: towards the empty end
-- (direction -1) or the full end (1). Each fades in at one end and out at the
-- other, so nothing needs cutting off.

local FLOW_SPACING, FLOW_SPEED = 18, 36 -- from one to the next, and design pixels a second
local FLOW_LEAD, FLOW_THICKNESS = 7, 4 -- how far the point leads the arms, and the stroke
local FLOW_REACH = FLOW_LEAD + FLOW_THICKNESS
local flowColor = rgbm(0, 0, 0, 0) -- reused: only its opacity changes

--- Through a bar from x1 to x2 at its bottom, its top shifted to the right by `lean`.
function styles.flowAcross(x1, x2, y1, y2, direction, lean)
  local span = x2 - x1
  if span < FLOW_REACH + 4 then return end
  lean = lean or 0
  local tall = y2 - y1
  local upper, middle, lower = y1 + 3, y1 + tall / 2, y2 - 3
  local top, half, foot = lean * (y2 - upper) / tall, lean / 2, lean * (y2 - lower) / tall
  local lead = FLOW_LEAD * direction
  local offset = (state.clock * FLOW_SPEED * direction) % FLOW_SPACING
  for start = x1 + offset - FLOW_SPACING, x2, FLOW_SPACING do
    -- `start` is the left edge of the arms' ends; the point leads them by `lead`.
    local left = direction > 0 and start or start + lead
    if left >= x1 + 1 and left + FLOW_REACH <= x2 - 1 then
      flowColor.mult = 0.42 * math.sin(math.pi * (left + FLOW_REACH / 2 - x1) / span)
      local tip = start + lead + half
      draw.quad(start + top, upper, start + top + FLOW_THICKNESS, upper, tip + FLOW_THICKNESS, middle, tip, middle, flowColor)
      draw.quad(tip, middle, tip + FLOW_THICKNESS, middle, start + foot + FLOW_THICKNESS, lower, start + foot, lower, flowColor)
    end
  end
end

--- Through an upright bar from y1 down to y2, around the middle at `x`.
local function flowUpright(x, y1, y2, direction)
  local span = y2 - y1
  if span < FLOW_REACH + 4 then return end
  local offset = (-state.clock * FLOW_SPEED * direction) % FLOW_SPACING
  for top = y1 + offset - FLOW_SPACING, y2, FLOW_SPACING do
    if top >= y1 + 1 and top + FLOW_REACH <= y2 - 3 then
      flowColor.mult = 0.42 * math.sin(math.pi * (top + FLOW_REACH / 2 - y1) / span)
      local arms, tip = direction > 0 and top + FLOW_LEAD or top, direction > 0 and top or top + FLOW_LEAD
      draw.quad(x - 13, arms, x, tip, x, tip + FLOW_THICKNESS, x - 13, arms + FLOW_THICKNESS, flowColor)
      draw.quad(x, tip, x + 13, arms, x + 13, arms + FLOW_THICKNESS, x, tip + FLOW_THICKNESS, flowColor)
    end
  end
end

-- ---------------------------------------------------------------------------

--- A share as a whole number of percent. The sign stands on the same line as
--- the number.
local function percent(share, size, x1, y1, x2, y2, align, color, signColor)
  local small = math.max(11, size * 0.5)
  local room, low = small * 0.9 + 2, (size - small) * 0.35
  local after = draw.figures(string.format('%d', math.floor(share * 100 + 0.5)), size, x1, y1,
    align == LEFT and x2 or x2 - room, y2, align, color, semi)
  draw.text('%', small, after + 1, y1 + low, after + room + 4, y2 + low, LEFT, signColor or theme.dim, regular)
end

--- The same with a dark rim, for over the track.
local rim = draw.rgb(0, 0, 0, 0.4)
local function liftedPercent(share, size, x1, y1, x2, y2, align, color)
  for side = -1, 1, 2 do
    percent(share, size, x1 + side, y1 + 1, x2 + side, y2 + 1, align, rim, rim)
    percent(share, size, x1, y1 + 1 + side, x2, y2 + 1 + side, align, rim, rim)
  end
  percent(share, size, x1, y1, x2, y2, align, color, theme.text)
end

--- A lying bar with the mark of the last lap across it.
local function bar(x1, y1, x2, y2, share, color, last, rounding, past)
  if share > 0.005 then theme.fill(x1, y1, x1 + (x2 - x1) * share, y2, color, rounding) end
  if last then
    local x = math.max(x1 + 1, math.min(x2 - 1, x1 + (x2 - x1) * last))
    draw.line(x, y1 - past, x, y2 + past, mark, 2)
  end
end

-- ---------------------------------------------------------------------------
-- Card: small, for a corner. The battery is ten cells under a large number.

local card = {}
local CARD, CELLS, CELL_LEAN, CELL_GAP = 210, 10, 5, 3

function card.size(view)
  return CARD, view.lap and 132 or 96
end

function card.draw(view)
  local width, height = card.size(view)
  theme.panelBox(width, height)
  percent(view.battery, 40, 13, 8, 150, 52, LEFT, view.batteryColor)
  draw.text('Battery', 11, 110, 12, width - 13, 28, RIGHT, theme.dim, regular)
  if view.word then draw.text(view.word, 11, 110, 30, width - 13, 46, RIGHT, view.wordColor, regular) end

  local y1, y2 = 60, 84
  local span = width - 24 - CELL_LEAN
  local wide = (span - (CELLS - 1) * CELL_GAP) / CELLS
  for k = 0, CELLS - 1 do
    local x = 12 + k * (wide + CELL_GAP)
    parts.slab(x, x + wide, y1, y2, CELL_LEAN, parts.pitTop, parts.pitBottom)
    local full = parts.clamp(view.battery * CELLS - k)
    if full > 0.02 then parts.slab(x, x + wide * full, y1, y2, CELL_LEAN, theme.shades(view.batteryColor, 0.2, 0.2)) end
  end
  if view.lastBattery then
    -- Whole cells and the gaps before them, so the mark is where the cells would end.
    local cells = view.lastBattery * CELLS
    local x = 12 + CELL_LEAN / 2 + cells * wide + math.min(CELLS - 1, math.floor(cells)) * CELL_GAP
    draw.line(x, y1 - 3, x, y2 + 3, mark, 2)
  end

  if view.lap then
    draw.line(1, 95, width - 1, 95, theme.line, 1)
    draw.text('This lap', 11, 12, 102, 68, 122, LEFT, theme.dim, regular)
    theme.well(68, 108, width - 60, 116, 3)
    bar(68, 108, width - 60, 116, view.lap, view.lapColor, view.lastLap, 3, 3)
    percent(view.lap, 14, width - 60, 102, width - 11, 122, RIGHT, theme.text)
  end
end

-- ---------------------------------------------------------------------------
-- Slanted: low and long. The battery is on a plate in its colour, the two
-- bars run beside it, and the settings are at the end.

local slanted = {}
local LEAN, TALL = 11, 56
local PLATE, BARS1, BARS2, NOTES2 = 96, 99, 372, 459 -- right edges at the bottom, BARS1 a left one

function slanted.size(view)
  return (view.hasSettings and NOTES2 or BARS2) + LEAN, TALL
end

--- How far a slanted edge is shifted to the right at a height.
local function shift(y) return LEAN * (TALL - y) / TALL end

local function slantedBar(y1, y2, label, share, color, last, flow, flowEnd)
  local top, foot = shift(y1), shift(y2)
  local function piece(x1, x2, light, dark)
    draw.quadGradient(x1 + top, y1, x2 + top, y1, x2 + foot, y2, x1 + foot, y2, light, dark)
  end
  piece(BARS1, BARS2, parts.pitTop, parts.pitBottom)
  local fill = BARS1 + (BARS2 - BARS1) * share
  if share > 0.005 then piece(BARS1, fill, theme.shades(color, 0.18, 0.2)) end
  if flow then -- after the name, and as far as the bar is filled; no taller than in the usual two bars
    local over = math.max(0, y2 - y1 - 33) / 2
    local below = shift(y2 - over)
    styles.flowAcross(BARS1 + 66 + below, math.min(fill, flowEnd) + below, y1 + over, y2 - over, flow, shift(y1 + over) - below)
  end
  if last then
    local x = math.max(BARS1 + 1, math.min(BARS2 - 1, BARS1 + (BARS2 - BARS1) * last))
    draw.quad(x - 1 + top, y1, x + 1 + top, y1, x + 1 + foot, y2, x - 1 + foot, y2, mark)
  end
  local middle = (top + foot) / 2
  parts.shadowed(draw.text, label, 12, BARS1 + 9 + middle, y1, BARS1 + 90, y2, LEFT, theme.text)
end

function slanted.draw(view)
  local width, height = slanted.size(view)
  local right = width - LEAN
  draw.slantedShadow(0, right, LEAN, height, 14, 0.55, 3)
  parts.slab(0, right, 0, height, LEAN, parts.slabTop, parts.slabBottom)
  parts.slab(0, PLATE, 0, height, LEAN, theme.shades(view.batteryColor))
  percent(view.battery, 28, LEAN / 2, 0, PLATE + LEAN / 2, height, CENTER, ink, inkSoft)

  slantedBar(0, view.lap and 33 or height, 'Battery', view.battery, view.batteryColor, view.lastBattery, view.flow, BARS2)
  if view.lap then
    slantedBar(36, height, 'This lap', view.lap, view.lapColor, view.lastLap, view.flow == -1 and -1 or nil, BARS2 - 50)
    liftedPercent(view.lap, 14, BARS2 - 60, 36, BARS2 - 3, height, RIGHT, theme.text) -- over the bar when it is full
  end

  if view.hasSettings then
    draw.text('Deploy', 11, BARS2 + 23, 5, right, 28, LEFT, theme.dim, regular)
    draw.figures(view.deploy, 14, right - 40, 5, right + 2, 28, RIGHT, theme.text, semi)
    draw.text('Regen', 11, BARS2 + 18, 28, right, 51, LEFT, theme.dim, regular)
    draw.figures(view.regen, 14, right - 45, 28, right - 3, 51, RIGHT, theme.text, semi)
  end
end

-- ---------------------------------------------------------------------------
-- Floating: no panel, two thin lines over the track.

local floating = {}
local FLOATING = 290
local under1, under2 = draw.rgb(0, 0, 0, 0.62), draw.rgb(0, 0, 0, 0.3)

function floating.size(view)
  return FLOATING, view.lap and 56 or 48
end

function floating.draw(view)
  local width = FLOATING
  liftedPercent(view.battery, 26, 0, 0, 120, 32, LEFT, view.batteryColor)
  if view.word then parts.lifted(draw.text, view.word, 13, 82, 4, 170, 32, LEFT, view.wordColor) end
  draw.fade(0, 37, width, 45, under1, under2)
  bar(0, 37, width, 45, view.battery, view.batteryColor, view.lastBattery, 1, 3)
  if view.lap then
    parts.lifted(draw.text, 'This lap', 12, 150, 6, width - 50, 32, RIGHT, theme.text)
    liftedPercent(view.lap, 16, width - 70, 4, width, 32, RIGHT, theme.text)
    draw.fade(0, 50, width, 54, under1, under2)
    bar(0, 50, width, 54, view.lap, view.lapColor, view.lastLap, 1, 2)
  end
end

-- ---------------------------------------------------------------------------
-- Into the bars: two upright bars with the number inside.

local bars = {}
local BAR_W, BAR_GAP, BARS_H = 59, 8, 164

function bars.size(view)
  return 24 + BAR_W + (view.lap and BAR_GAP + BAR_W or 0), BARS_H
end

local function upright(x, label, share, color, last, flow)
  local y1, y2, right = 11, BARS_H - 25, x + BAR_W
  local top = y2 - (y2 - y1) * share
  theme.well(x, y1, right, y2, 5)
  if share > 0.005 then theme.fill(x, top, right, y2, color, math.min(5, (y2 - top) / 2)) end
  local isInside = y2 - top > 32
  if flow then flowUpright(x + BAR_W / 2, isInside and top + 24 or top, y2, flow) end
  if last then -- at the two sides only: the number may be at the same height
    local y = math.max(y1 + 1, math.min(y2 - 1, y2 - (y2 - y1) * last))
    draw.line(x - 3, y, x + 6, y, mark, 2)
    draw.line(right - 6, y, right + 3, y, mark, 2)
  end
  if isInside then
    percent(share, 18, x, top + 3, right, top + 25, CENTER, ink, inkSoft)
  else
    percent(share, 18, x, top - 25, right, top - 3, CENTER, theme.text)
  end
  draw.text(label, 11, x - 4, y2 + 4, right + 4, BARS_H - 4, CENTER, theme.dim, regular)
end

function bars.draw(view)
  theme.panelBox(bars.size(view))
  upright(12, 'Battery', view.battery, view.batteryColor, view.lastBattery, view.flow)
  if view.lap then
    upright(12 + BAR_W + BAR_GAP, 'This lap', view.lap, view.lapColor, view.lastLap, view.flow == -1 and -1 or nil)
  end
end

-- ---------------------------------------------------------------------------
-- Dial: the battery as a ring, and the lap as a thinner one inside it.

local dial = {}
local DIAL_W, DIAL_H, MIDDLE_X, MIDDLE_Y = 156, 140, 78, 78
local FROM, TO = math.rad(150), math.rad(390)
local track, shine = draw.rgb(3, 4, 5), draw.rgb(255, 255, 255, 0.18)

function dial.size() return DIAL_W, DIAL_H end

local function ring(radius, thickness, share, color, last)
  draw.arc(MIDDLE_X, MIDDLE_Y, radius, FROM, TO, 48)
  draw.stroke(track, false, thickness)
  if share > 0.005 then
    local to = FROM + (TO - FROM) * share
    local steps = math.max(4, math.ceil(48 * share))
    draw.arc(MIDDLE_X, MIDDLE_Y, radius, FROM, to, steps)
    draw.stroke(color, false, thickness)
    draw.arc(MIDDLE_X, MIDDLE_Y, radius + thickness / 2 - 1, FROM, to, steps) -- light along its outer edge
    draw.stroke(shine, false, 2)
  end
  if last then
    local angle = FROM + (TO - FROM) * last
    local across, down = math.cos(angle), math.sin(angle)
    local near, far = radius - thickness / 2 - 2.5, radius + thickness / 2 + 2.5
    draw.point(MIDDLE_X + across * near, MIDDLE_Y + down * near)
    draw.point(MIDDLE_X + across * far, MIDDLE_Y + down * far)
    draw.stroke(mark, false, 2)
  end
end

function dial.draw(view)
  theme.panelBox(DIAL_W, DIAL_H)
  ring(59, 13, view.battery, view.batteryColor, view.lastBattery)
  if view.lap then
    ring(45, 5, view.lap, view.lapColor, view.lastLap)
    percent(view.battery, 28, MIDDLE_X - 42, 54, MIDDLE_X + 42, 86, CENTER, theme.text)
    percent(view.lap, 14, MIDDLE_X - 40, 86, MIDDLE_X + 40, 105, CENTER, view.lapColor)
  else
    percent(view.battery, 28, MIDDLE_X - 42, 62, MIDDLE_X + 42, 94, CENTER, theme.text)
  end
  draw.text(view.word or 'Boost', 12, 0, DIAL_H - 26, DIAL_W, DIAL_H - 9, CENTER, view.wordColor or theme.dim, regular)
end

styles.card, styles.slanted, styles.floating, styles.bars, styles.dial = card, slanted, floating, bars, dial

return styles
