-- Tyres: temperature across each tread (inner, middle, outer), the core
-- temperature, pressure and how much of the tyre is left.
--
-- Colours are measured against the temperature the tyre works best at, which
-- the game knows per compound: blue well below it, green on it, red well above.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH = 280
local HEADER = theme.headerHeight
local CELL_W, CELL_H = 140, 80
local HEIGHT = HEADER + CELL_H * 2
local COLD_BELOW, HOT_ABOVE = 35, 35 -- degrees either side of the best temperature
local FALLBACK_BEST = 85
local REFRESH = 0.25
local DEGREE = 9 -- width of the degree sign after a temperature

local cold = { 74, 163, 255 }
local ideal = { 43, 217, 74 }
local hot = { 243, 43, 55 }
local bandLine = draw.rgb(0, 0, 0, 0.35)
local treadEdge = draw.rgb(255, 255, 255, 0.1)

-- Per wheel: three band colours, the core colour and the texts.
local wheels = {}
for k = 0, 3 do
  wheels[k] = { bands = { rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1) }, core = rgbm(0, 0, 0, 1),
                temperature = '', pressure = '', life = '' }
end

local function mix(target, from, to, k)
  target.r = (from[1] + (to[1] - from[1]) * k) / 255
  target.g = (from[2] + (to[2] - from[2]) * k) / 255
  target.b = (from[3] + (to[3] - from[3]) * k) / 255
  target.mult = 1
end

local function colorFor(target, temperature, best)
  local off = temperature - best
  if off <= 0 then
    mix(target, ideal, cold, math.min(1, -off / COLD_BELOW))
  else
    mix(target, ideal, hot, math.min(1, off / HOT_ABOVE))
  end
end

local function refresh(car)
  for k = 0, 3 do
    local wheel, out = car.wheels[k], wheels[k]
    local best = wheel.tyreOptimumTemperature > 0 and wheel.tyreOptimumTemperature or FALLBACK_BEST
    -- Left tyres have their inner edge on the right of the picture, right tyres on the left.
    local isLeft = k % 2 == 0
    colorFor(out.bands[1], isLeft and wheel.tyreOutsideTemperature or wheel.tyreInsideTemperature, best)
    colorFor(out.bands[2], wheel.tyreMiddleTemperature, best)
    colorFor(out.bands[3], isLeft and wheel.tyreInsideTemperature or wheel.tyreOutsideTemperature, best)
    colorFor(out.core, wheel.tyreCoreTemperature, best)
    out.temperature = string.format('%d', math.floor(wheel.tyreCoreTemperature + 0.5))
    out.pressure = string.format('%.1f psi', wheel.tyrePressure)
    out.life = string.format('%d%% life', math.floor(math.max(0, math.min(1, 1 - wheel.tyreWear)) * 100 + 0.5))
  end
end

local function drawWheel(k)
  local out = wheels[k]
  local isLeft = k % 2 == 0
  local x = isLeft and 0 or CELL_W
  local y = HEADER + (k >= 2 and CELL_H or 0)
  local treadX = isLeft and x + 12 or x + CELL_W - 12 - 36
  local treadY = y + 12

  draw.rect(treadX, treadY, treadX + 36, treadY + 56, theme.cell, 4)
  draw.rect(treadX, treadY, treadX + 12, treadY + 56, out.bands[1], 4, ui.CornerFlags.Left)
  draw.rect(treadX + 12, treadY, treadX + 24, treadY + 56, out.bands[2])
  draw.rect(treadX + 24, treadY, treadX + 36, treadY + 56, out.bands[3], 4, ui.CornerFlags.Right)
  draw.line(treadX + 12, treadY, treadX + 12, treadY + 56, bandLine, 1)
  draw.line(treadX + 24, treadY, treadX + 24, treadY + 56, bandLine, 1)
  draw.frame(treadX, treadY, treadX + 36, treadY + 56, treadEdge, 4, 1)

  local textX1 = isLeft and treadX + 48 or x + 8
  local textX2 = isLeft and x + CELL_W - 8 or treadX - 12
  local align = isLeft and draw.LEFT or draw.RIGHT
  -- The degree sign follows the number, whichever side the text hangs from.
  if isLeft then
    local after = draw.figures(out.temperature, 22, textX1, y + 10, textX2, y + 36, draw.LEFT, out.core, draw.fonts.semi)
    draw.text('°', 22, after, y + 10, after + DEGREE, y + 36, draw.LEFT, out.core, draw.fonts.semi)
  else
    draw.figures(out.temperature, 22, textX1, y + 10, textX2 - DEGREE, y + 36, draw.RIGHT, out.core, draw.fonts.semi)
    draw.text('°', 22, textX2 - DEGREE, y + 10, textX2, y + 36, draw.LEFT, out.core, draw.fonts.semi)
  end
  draw.text(out.pressure, 13, textX1, y + 38, textX2, y + 54, align, theme.dim, draw.fonts.regular)
  draw.text(out.life, 13, textX1, y + 54, textX2, y + 70, align, theme.dim, draw.fonts.regular)
end

local since = 1

return function(dt, settings)
  state.touch()
  local car = ac.getCar(state.focus)
  if not car then return theme.noCar(settings.scale, WIDTH, HEIGHT) end
  since = since + dt
  if since >= REFRESH then
    since = 0
    refresh(car)
  end

  draw.begin(settings.scale, WIDTH, HEIGHT)
  theme.panelBox(WIDTH, HEIGHT)
  theme.header(WIDTH, 'Tyres', '°C · psi · life', true)
  draw.line(CELL_W, HEADER, CELL_W, HEIGHT, theme.line, 1)
  draw.line(1, HEADER + CELL_H, WIDTH - 1, HEADER + CELL_H, theme.line, 1)
  for k = 0, 3 do drawWheel(k) end
end
