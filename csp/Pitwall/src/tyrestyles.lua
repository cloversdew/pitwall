-- The styles of the Tyres besides the classic one. Each has its size and a
-- function that draws it from the wheels' colours and texts. Wheels count
-- from 0: front left, front right, rear left, rear right.

local draw = require('draw')
local theme = require('theme')
local parts = require('parts')

local regular, semi = draw.fonts.regular, draw.fonts.semi
local LEFT, CENTER, RIGHT = draw.LEFT, draw.CENTER, draw.RIGHT
local ink = parts.ink
local NAMES = { [0] = 'FL', 'FR', 'RL', 'RR' }
local seam = draw.rgb(0, 0, 0, 0.32)

--- A tyre from above, in the colours of its three bands.
local function tread(wheel, x1, y1, x2, y2, rounding)
  local band = (x2 - x1) / 3
  theme.fill(x1, y1, x1 + band, y2, wheel.bands[1], rounding, ui.CornerFlags.Left)
  theme.fill(x1 + band, y1, x2 - band, y2, wheel.bands[2])
  theme.fill(x2 - band, y1, x2, y2, wheel.bands[3], rounding, ui.CornerFlags.Right)
  draw.line(x1 + band, y1, x1 + band, y2, seam, 1)
  draw.line(x2 - band, y1, x2 - band, y2, seam, 1)
end

--- A temperature with its degree sign, both in the middle of the box or at its left.
local function degrees(text, size, x1, y1, x2, y2, align, color)
  local sign = size * 0.4
  local after = draw.figures(text, size, x1, y1, align == CENTER and x2 - sign or x2, y2, align, color, semi)
  draw.text('°', size, after, y1, after + sign + 4, y2, LEFT, color, semi)
end

-- ---------------------------------------------------------------------------
-- Car from above: the tyres where they are on the car.

local car = { width = 230, height = 200 }
local body, cockpit, rim = draw.rgb(38, 40, 46), draw.rgb(9, 10, 12), draw.rgb(255, 255, 255, 0.18)
-- Half of the car's outline, from the nose down: out from the middle, and down.
local SHAPE = { { 7, 13 }, { 12, 20 }, { 17, 70 }, { 20, 96 }, { 22, 178 }, { 18, 184 } }

function car.draw(wheels)
  local width, height = car.width, car.height
  local middle = width / 2
  theme.panelBox(width, height)
  for k = 2, #SHAPE do
    local above, below = SHAPE[k - 1], SHAPE[k]
    -- A touch of overlap, or the joints would show.
    draw.quad(middle - above[1], above[2], middle + above[1], above[2], middle + below[1], below[2] + 0.5, middle - below[1],
      below[2] + 0.5, body)
  end
  for k = 1, #SHAPE do draw.point(middle + SHAPE[k][1], SHAPE[k][2]) end
  for k = #SHAPE, 1, -1 do draw.point(middle - SHAPE[k][1], SHAPE[k][2]) end
  draw.stroke(rim, true, 1)
  draw.rect(middle - 11, 74, middle + 11, 97, cockpit, 5)
  draw.rect(middle - 12, 130, middle + 12, 146, cockpit, 4)

  for k = 0, 3 do
    local wheel, isLeft = wheels[k], k % 2 == 0
    local x, y = isLeft and middle - 64 or middle + 28, k < 2 and 26 or 112
    tread(wheel, x, y, x + 36, y + 62, 7)
    draw.figures(wheel.temperature, #wheel.temperature > 2 and 14 or 16, x, y, x + 36, y + 62, CENTER, ink, semi)
    local x1, x2, align = isLeft and 4 or x + 43, isLeft and x - 7 or width - 4, isLeft and RIGHT or LEFT
    draw.figures(wheel.psi, 13, x1, y + 12, x2, y + 31, align, theme.text, semi)
    draw.text(wheel.percent, 11, x1, y + 32, x2, y + 48, align, theme.dim, regular)
  end
end

-- ---------------------------------------------------------------------------
-- Slanted: four plates in one low row.

local LEAN = 11
local slanted = { width = 420, height = 58 }
local small = draw.rgb(16, 14, 8, 0.8)

function slanted.draw(wheels)
  local width, height = slanted.width, slanted.height
  local right, foot = width - LEAN, height - 7 -- the strip with the life begins at the foot
  local wide = (right - 9) / 4
  draw.slantedShadow(0, right, LEAN, height, 14, 0.55, 3)
  parts.slab(0, right, 0, height, LEAN, parts.pitTop, parts.pitBottom)
  local rise = LEAN * (height - foot) / height -- how far the plates are shifted at the foot
  local stripTop = LEAN * (height - foot - 2) / height
  for k = 0, 3 do
    local wheel, x = wheels[k], k * (wide + 3)
    local band = wide / 3
    for b = 1, 3 do
      local x1 = x + (b - 1) * band
      -- A touch of overlap, or the joints would show.
      parts.slab(x1 + rise, x1 + band + rise + (b < 3 and 0.5 or 0), 0, foot, LEAN - rise, theme.shades(wheel.bands[b], 0.12, 0.25))
    end
    local reach = wide * wheel.left
    if reach > 1 then
      draw.quad(x + stripTop, foot + 2, x + reach + stripTop, foot + 2, x + reach, height, x, height, theme.gauge)
    end
    draw.text(NAMES[k], 11, x + LEAN + 7, 3, x + 60, 18, LEFT, small, semi)
    draw.figures(wheel.psi, 11, x + 40, 3, x + wide + 5, 18, RIGHT, small, semi)
    degrees(wheel.temperature, 25, x + 7, 15, x + wide + 7, foot, CENTER, ink)
  end
end

-- ---------------------------------------------------------------------------
-- Filled graphs: the last minute of every tyre, in the colour of its
-- temperature at the time.

local graphs = { width = 320, height = 152 }
local LOWEST, HIGHEST = -34, 32 -- degrees off the best temperature, at the bottom and the top
local FADE = 80                 -- the oldest part fades in over this
local STROKE = 5                -- seconds of line in one colour
local cross = draw.rgb(255, 255, 255, 0.16)
local colorL, colorR = rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1)
local footL, footR = rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1)

local function graph(list, past, colorOff, x1, y1, x2, y2)
  if past.filled < 2 then return end
  local step = (x2 - x1) / (past.seconds - 1)
  local slide = past.since * step -- the readings move left until the next one
  local function height(off) return y2 - parts.clamp((off - LOWEST) / (HIGHEST - LOWEST)) * (y2 - y1) end
  --- The reading a number of seconds back, the live one being 0.
  local function reading(back)
    if back <= past.since then return list.now + (list[1] - list.now) * (past.since > 0 and back / past.since or 1) end
    local place = back - past.since + 1
    local k = math.min(math.floor(place), past.filled)
    local older = list[k + 1] or list[k]
    return list[k] + (older - list[k]) * (place - k)
  end
  local function shown(x) return parts.clamp((x - x1) / FADE) end

  local oldest = math.max(x1, x2 - slide - (past.filled - 1) * step)
  local width = 2 * draw.unit()
  local x = oldest
  while x < x2 do
    local to = math.min(x2, x + width)
    local top = height(reading((x2 - (x + to) / 2) / step))
    colorOff(colorL, reading((x2 - x) / step))
    colorOff(colorR, reading((x2 - to) / step))
    footL.r, footL.g, footL.b, footL.mult = colorL.r, colorL.g, colorL.b, 0.3 * shown(x)
    footR.r, footR.g, footR.b, footR.mult = colorR.r, colorR.g, colorR.b, 0.3 * shown(to)
    colorL.mult, colorR.mult = 0.62 * shown(x), 0.62 * shown(to)
    draw.patch(x, top, to, y2, colorL, colorR, footR, footL)
    x = to
  end

  -- From the live end back, a few seconds of line at a time.
  local back, last = 0, (x2 - oldest) / step
  while back < last do
    local finish = math.min(last, back + STROKE)
    local at = back
    draw.point(x2 - at * step, height(reading(at)))
    while at < finish do
      at = math.min(finish, at + 1)
      draw.point(x2 - at * step, height(reading(at)))
    end
    local middle = (back + finish) / 2
    colorOff(colorL, reading(middle))
    colorL.mult = shown(x2 - middle * step)
    draw.stroke(colorL, false, 2.25)
    back = finish
  end
end

function graphs.draw(wheels, past, colorOff)
  local width, height = graphs.width, graphs.height
  local middle, half = width / 2, height / 2
  theme.panelBox(width, height)
  for k = 0, 3 do
    local wheel = wheels[k]
    local x1, y1 = k % 2 == 0 and 1 or middle, k < 2 and 1 or half
    local x2, y2 = k % 2 == 0 and middle or width - 1, k < 2 and half or height - 1
    graph(past[k], past, colorOff, x1, y1 + 20, x2, y2)
    local after = parts.lifted(draw.figures, wheel.temperature, 24, x1 + 11, y1 + 7, x2, y1 + 37, LEFT, theme.text)
    parts.lifted(draw.text, '°', 24, after, y1 + 7, after + 14, y1 + 37, LEFT, theme.text)
    parts.lifted(draw.figures, wheel.psi, 12, x1 + 60, y1 + 8, x2 - 10, y1 + 24, RIGHT, theme.text)
    parts.lifted(draw.text, wheel.percent, 12, x1 + 60, y1 + 24, x2 - 10, y1 + 40, RIGHT, theme.text)
  end
  draw.line(middle, 1, middle, height - 1, cross, 1)
  draw.line(1, half, width - 1, half, cross, 1)
end

-- ---------------------------------------------------------------------------
-- Floating: no panel, four tyres and what is left of them.

local floating = { width = 124, height = 142 }
local groove = draw.rgb(0, 0, 0, 0.65)

function floating.draw(wheels)
  for k = 0, 3 do
    local wheel = wheels[k]
    local x, y = k % 2 == 0 and 4 or floating.width - 54, k < 2 and 2 or 74
    draw.shadow(x, y, x + 50, y + 56, 9, 8, 0.6, 2)
    tread(wheel, x, y, x + 50, y + 56, 9)
    draw.figures(wheel.temperature, #wheel.temperature > 2 and 19 or 21, x, y, x + 50, y + 56, CENTER, ink, semi)
    draw.rect(x + 3, y + 60, x + 47, y + 64, groove, 2)
    if wheel.left > 0.05 then draw.rect(x + 3, y + 60, x + 3 + 44 * wheel.left, y + 64, theme.text, 2) end
  end
end

-- ---------------------------------------------------------------------------
-- Into the bars: as high as the tyre that is left, in its colours.

local bars = { width = 250, height = 128 }

function bars.draw(wheels)
  local width, height = bars.width, bars.height
  local WIDE, top, bottom = 48, 30, height - 24
  local step = (width - 24 - WIDE) / 3
  theme.panelBox(width, height)
  for k = 0, 3 do
    local wheel, x = wheels[k], 12 + k * step
    degrees(wheel.temperature, 18, x - 6, 5, x + WIDE + 6, 28, CENTER, theme.text)
    theme.well(x, top, x + WIDE, bottom, 4)
    local level = bottom - (bottom - top) * wheel.left
    if bottom - level > 5 then tread(wheel, x, level, x + WIDE, bottom, 4) end
    draw.frame(x, top, x + WIDE, bottom, theme.panelEdge, 4, 1)
    local inside = bottom - level > 22
    local y = inside and level + 3 or level - 19
    draw.text(wheel.percent, 12, x, y, x + WIDE, y + 16, CENTER, inside and ink or theme.text, semi)
    draw.text(NAMES[k], 11, x, bottom + 3, x + 20, height - 4, LEFT, theme.dim, regular)
    draw.text(wheel.psi, 11, x + 16, bottom + 3, x + WIDE, height - 4, RIGHT, theme.dim, regular)
  end
end

return { car = car, slanted = slanted, graphs = graphs, floating = floating, bars = bars }
