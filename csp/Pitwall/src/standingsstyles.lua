-- The styles of the Standings besides the classic one. They share how rows
-- move: a car that gains or loses a place slides to its new one. Each style
-- has its measures and a function that draws one row.

local draw = require('draw')
local theme = require('theme')
local state = require('state')
local parts = require('parts')

local regular, semi = draw.fonts.regular, draw.fonts.semi
local LEFT, CENTER, RIGHT = draw.LEFT, draw.CENTER, draw.RIGHT
local ink = parts.ink
local inkCell = draw.rgb(0, 0, 0, 0.16)
local gone = draw.rgb(255, 255, 255, 0.4) -- the name of a car in the pits

--- The gap at the right of a row, or what stands there instead of one. On
--- the gold row an estimate is not dimmed, or it could not be read.
local function gap(row, size, x1, y1, x2, y2, color, isGold)
  if row.inPit then
    return draw.text('Pit', size, x1, y1, x2, y2, RIGHT, isGold and color or theme.accent, semi)
  end
  if row.gap == '' then
    return draw.figures(row.lead, size, x1, y1, x2, y2, RIGHT, color, regular)
  end
  draw.figures(row.gap, size, x1, y1, x2, y2, RIGHT, row.estimated and not isGold and theme.dim or color,
    row.estimated and regular or semi)
end

local function nameColor(row, color)
  return row.inPit and not row.isFocus and gone or color
end

-- ---------------------------------------------------------------------------
-- Tower: position, three letters and the gap, as narrow as it goes.

local tower = { width = 186, top = 31, row = 26, bottom = 5, space = 6 }

function tower.back(height)
  theme.panelBox(tower.width, height)
  theme.header(tower.width, state.session.progress ~= '' and state.session.progress or state.session.title)
end

function tower.draw(row, y)
  local x2, y2 = tower.width - 1, y + tower.row
  local color = row.isFocus and ink or theme.text
  if row.isFocus then
    draw.gradient(1, y, x2, y2, parts.goldTop, parts.goldBottom)
    draw.rect(1, y, 34, y2, inkCell)
  else
    draw.rect(1, y, x2, y2, theme.row)
    draw.rect(1, y, 34, y2, theme.cell)
    draw.rect(34, y + 4, 38, y2 - 4, theme.tints[row.tint])
    draw.line(1, y2 - 0.5, x2, y2 - 0.5, theme.line, 1)
  end
  draw.text(row.position, 13, 1, y, 34, y2, CENTER, color, semi)
  draw.text(row.code, 15, 48, y, 104, y2, LEFT, nameColor(row, color), semi)
  gap(row, 13, 96, y, tower.width - 12, y2, color, row.isFocus)
end

-- ---------------------------------------------------------------------------
-- Slanted: every car a plate of its own.

local LEAN = 6
local slanted = { width = 330, top = 0, row = 30, bottom = 0, space = 8, name = { 15, 168 } }
local plateTop, plateBottom = draw.rgb(32, 33, 38), draw.rgb(17, 18, 21)
local cellTop, cellBottom = draw.rgb(5, 6, 7), draw.rgb(8, 9, 10)
local cast = draw.rgb(0, 0, 0, 0.3)

function slanted.draw(row, y)
  local right, y2 = slanted.width - LEAN, y + slanted.row - 3
  draw.quad(LEAN + 1, y + 3, slanted.width + 2, y + 3, right + 2, y2 + 4, -1, y2 + 4, cast)
  local color = row.isFocus and ink or theme.text
  if row.isFocus then
    parts.slab(0, right, y, y2, LEAN, parts.goldTop, parts.goldBottom)
    draw.quad(LEAN, y, 36 + LEAN, y, 36, y2, 0, y2, inkCell)
  else
    parts.slab(0, right, y, y2, LEAN, plateTop, plateBottom)
    parts.slab(0, 36, y, y2, LEAN, cellTop, cellBottom)
    draw.quad(38 + LEAN, y, 42 + LEAN, y, 42, y2, 38, y2, theme.tints[row.tint])
  end
  draw.text(row.position, 14, 3, y, 39, y2, CENTER, color, semi)
  draw.text(row.name, 15, 54, y, 226, y2, LEFT, nameColor(row, color), semi)
  gap(row, 14, 220, y, slanted.width - 18, y2, color, row.isFocus)
end

-- ---------------------------------------------------------------------------
-- Floating: no panel, rows that fade away to the right.

local floating = { width = 270, top = 0, row = 25, bottom = 0, space = 8, name = { 14, 140 } }
local veil, veilEnd = draw.rgb(0, 0, 0, 0.66), draw.rgb(0, 0, 0, 0.14)
local glow, glowEnd = draw.rgb(255, 200, 36, 0.62), draw.rgb(255, 200, 36, 0.1)

function floating.draw(row, y)
  local width, y2 = floating.width, y + floating.row - 1
  if row.isFocus then draw.fade(0, y, width, y2, glow, glowEnd) else draw.fade(0, y, width, y2, veil, veilEnd) end
  draw.rect(0, y, 3, y2, theme.tints[row.tint])
  parts.shadowed(draw.text, row.position, 14, 6, y, 34, y2, CENTER, theme.text)
  parts.shadowed(draw.text, row.name, 14, 42, y, 186, y2, LEFT, nameColor(row, theme.text))
  if row.inPit then
    parts.shadowed(draw.text, 'Pit', 14, 180, y, width - 6, y2, RIGHT, theme.accent)
  else
    parts.shadowed(draw.figures, row.gap ~= '' and row.gap or row.lead, 14, 180, y, width - 6, y2, RIGHT, theme.text)
  end
end

-- ---------------------------------------------------------------------------
-- Your row opens: slim rows, and a tall one for the car you are watching.

local open = { width = 320, top = 31, row = 24, focusRow = 58, bottom = 6, space = 6, name = { 14, 140 } }
local openTop, openBottom = draw.rgb(196, 154, 30), draw.rgb(120, 92, 14)
local under, caption = draw.rgb(0, 0, 0, 0.3), draw.rgb(255, 255, 255, 0.75)

function open.back(height)
  theme.panelBox(open.width, height)
  theme.header(open.width, state.session.title, state.session.progress)
end

local function timed(name, value, x1, x2, y1, y2)
  draw.text(name, 11, x1, y1, x2, y2, LEFT, caption, regular)
  draw.figures(value ~= '' and value or '-', 13, x1, y1, x2, y2, RIGHT, theme.text, semi)
end

--- A triangle that points at the car ahead (up) or behind, and the gap to it.
local function neighbour(isAhead, value, x1, x2, y1, y2)
  local middle = (y1 + y2) / 2
  if isAhead then
    draw.quad(x1 + 4, middle - 4, x1 + 4, middle - 4, x1 + 8, middle + 3, x1, middle + 3, caption)
  else
    draw.quad(x1, middle - 3, x1 + 8, middle - 3, x1 + 4, middle + 4, x1 + 4, middle + 4, caption)
  end
  draw.figures(value ~= '' and value or '-', 13, x1, y1, x2, y2, RIGHT, theme.text, semi)
end

function open.draw(row, y)
  local x2 = open.width - 1
  local line = y + (row.isFocus and 31 or open.row)
  if row.isFocus then
    local y2 = y + open.focusRow
    draw.gradient(1, y, x2, y2, openTop, openBottom)
    draw.rect(1, line, x2, y2, under)
    timed('Last', row.last, 12, 105, line, y2)
    timed('Best', row.best, 116, 211, line, y2)
    neighbour(true, row.ahead or '', 222, 262, line, y2)
    neighbour(false, row.behind or '', 270, 310, line, y2)
  else
    draw.rect(1, y, x2, line, theme.row)
    draw.line(1, line - 0.5, x2, line - 0.5, theme.line, 1)
  end
  draw.text(row.position, row.isFocus and 17 or 13, 1, y, 38, line, CENTER, theme.text, semi)
  theme.mark(45, (y + line) / 2, 14, theme.tints[row.tint])
  draw.text(row.name, row.isFocus and 15 or 14, 58, y, 206, line, LEFT, nameColor(row, theme.text), semi)
  gap(row, row.isFocus and 15 or 13, 200, y, open.width - 12, line, theme.text, row.isFocus)
end

-- ---------------------------------------------------------------------------
-- Gap bars: a row is as long as the car is far behind the leader.

local bars = { width = 300, top = 31, row = 27, bottom = 5, space = 6, name = { 14, 150 } }
local pit = draw.rgb(10, 11, 13)
local barFrom, barTo = rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1)
local reach = 10 -- seconds that fill a row; follows the field

function bars.back(height)
  theme.panelBox(bars.width, height)
  theme.header(bars.width, state.session.isRace and 'Gap to leader' or 'Gap to fastest', state.session.progress)
end

--- How many seconds the longest bar stands for: the last car within a
--- minute, so that one far behind does not flatten all the others.
function bars.before(rows, count, dt)
  local furthest = state.session.isRace and 10 or 1
  for slot = 1, count do furthest = math.max(furthest, math.min(60, rows[slot].seconds or 0)) end
  reach = reach + (furthest - reach) * math.min(1, dt * 3)
end

function bars.draw(row, y)
  local x2, y2 = bars.width - 1, y + bars.row
  draw.rect(1, y, x2, y2, pit)
  local seconds = row.seconds or (row.gap ~= '' and math.huge or 0) -- whole laps behind: a full row
  local far = 35 + (bars.width - 35 - 66) * math.min(1, seconds / reach)
  if seconds > 0 and far > 36 then
    local color = row.isFocus and theme.accent or theme.tints[row.tint]
    barFrom.r, barFrom.g, barFrom.b, barFrom.mult = color.r, color.g, color.b, row.isFocus and 0.25 or 0.08
    barTo.r, barTo.g, barTo.b, barTo.mult = color.r, color.g, color.b, row.isFocus and 0.75 or 0.42
    draw.fade(35, y, far, y2 - 1, barFrom, barTo)
    draw.rect(far - 2.5, y, far, y2 - 1, color)
  end
  draw.line(1, y2 - 0.5, x2, y2 - 0.5, theme.line, 1)
  if row.isFocus then draw.gradient(1, y, 35, y2, parts.goldTop, parts.goldBottom) else draw.rect(1, y, 35, y2, theme.cell) end
  draw.text(row.position, 13, 1, y, 35, y2, CENTER, row.isFocus and ink or theme.text, semi)
  parts.shadowed(draw.text, row.name, 14, 46, y, 200, y2, LEFT, nameColor(row, theme.text))
  gap(row, 13, 200, y, bars.width - 12, y2, theme.text)
end

-- ---------------------------------------------------------------------------
-- Drawing all of them

local PULL = 9 -- how fast a row slides to its new place
local places, placesFor = {}, nil -- where each car's row is: { y, frame }
local frame = 0

--- Draws `count` rows in one of the styles above.
local function show(style, rows, count, dt, scale)
  if placesFor ~= style then places, placesFor = {}, style end
  frame = frame + 1

  local height = style.top
  for slot = 1, count do
    local row = rows[slot]
    if row.separated then height = height + style.space end
    row.y = height
    height = height + (row.isFocus and style.focusRow or style.row)
  end
  if count == 0 then height = height + style.row end
  height = height + style.bottom

  draw.begin(scale, style.width, height)
  if style.back then style.back(height) end
  if count == 0 then
    if not style.back then theme.placeholder(style.width, height, 'No cars in the session') return end
    draw.text('No cars in the session', 12, 0, style.top, style.width, style.top + style.row, CENTER, theme.dim, regular)
    return
  end
  if style.before then style.before(rows, count, dt) end

  local own
  for slot = 1, count do
    local row = rows[slot]
    local place = places[row.index]
    if not place then
      place = { y = row.y, frame = frame }
      places[row.index] = place
    end
    -- One that was not here a moment ago does not come sliding in.
    if place.frame < frame - 1 then place.y = row.y end
    place.y = place.y + (row.y - place.y) * math.min(1, dt * PULL)
    if math.abs(row.y - place.y) < 0.4 then place.y = row.y end
    place.frame = frame
    if row.isFocus then own = row else style.draw(row, place.y) end
  end
  if own then style.draw(own, places[own.index].y) end -- over the ones it passes
end

return { tower = tower, slanted = slanted, floating = floating, open = open, bars = bars, show = show }
