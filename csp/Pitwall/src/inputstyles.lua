-- The styles of the Inputs overlay built around a filled graph. Each has its
-- size and a function that draws it; the parts are switched in `settings`.

local draw = require('draw')
local theme = require('theme')
local pedals = require('pedals')

local regular, semi = draw.fonts.regular, draw.fonts.semi
local ink = draw.rgb(16, 14, 8) -- figures on a lit bar or plate

local function figure(share)
  return tostring(pedals.percent(share))
end

-- ---------------------------------------------------------------------------
-- Card: nearly square, for a corner of the screen.

local card = { width = 236, height = 146 }

function card.draw(car, settings)
  local width, height = card.width, card.height
  theme.panelBox(width, height)
  local gas, brake = pedals.gasColor(car, settings), pedals.brakeColor(car, settings)

  draw.text(pedals.gear(car), 52, 8, 6, 60, 66, draw.CENTER, theme.accent, semi)
  draw.figures(pedals.speed(car), 36, 64, 8, width - 13, 46, draw.RIGHT, theme.text, semi)
  if settings.inputsPercent then
    draw.figures(figure(car.brake), 13, 96, 46, width - 56, 64, draw.RIGHT, car.brake > 0.005 and brake or theme.faint, semi)
    draw.figures(figure(car.gas), 13, 140, 46, width - 14, 64, draw.RIGHT, car.gas > 0.005 and gas or theme.faint, semi)
  else
    draw.text('km/h', 12, 64, 46, width - 15, 64, draw.RIGHT, theme.dim, regular)
  end

  draw.line(1, 69.5, width - 1, 69.5, theme.line, 1)
  pedals.graph(settings, 1, 77, width - 1, height - 15, 0.62, 0.06)

  -- Brake grows to the left from the middle, throttle to the right.
  local y1, y2, middle = height - 11, height - 5, width / 2
  theme.well(10, y1, middle - 1, y2, 2)
  theme.well(middle + 1, y1, width - 10, y2, 2)
  local reach = middle - 11
  if car.brake > 0.005 then theme.fill(middle - 1 - reach * math.min(1, car.brake), y1, middle - 1, y2, brake, 2) end
  if car.gas > 0.005 then theme.fill(middle + 1, y1, middle + 1 + reach * math.min(1, car.gas), y2, gas, 2) end
  if settings.inputsRevs then pedals.revLight(car, theme.radius, 0, width - theme.radius, 3) end
end

-- ---------------------------------------------------------------------------
-- Slanted: low and long, cut at an angle, with the gear on a gold plate.

local LEAN = 12
local slanted = { width = 470, height = 60 }
local slabTop, slabBottom = draw.rgb(30, 31, 36), draw.rgb(9, 10, 12)
local pitTop, pitBottom = draw.rgb(2, 2, 3), draw.rgb(12, 13, 15)
local goldTop, goldBottom = draw.rgb(255, 214, 84), draw.rgb(226, 168, 14)
local plate = draw.rgb(20, 21, 25)
local plateLit = rgbm(0, 0, 0, 1)

--- A plate of the full height, from x1 to x2 along its bottom.
local function slab(x1, x2, top, bottom)
  draw.quadGradient(x1 + LEAN, 0, x2 + LEAN, 0, x2, slanted.height, x1, slanted.height, top, bottom)
end

--- Half a plate that lights up in a pedal's colour as it is pressed.
local function pedalPlate(x1, x2, y1, y2, share, color, settings)
  local height = slanted.height
  local top, bottom = LEAN * (1 - y1 / height), LEAN * (1 - y2 / height)
  local lit = share > 0.005 and 0.25 + 0.75 * math.min(1, share) or 0
  plateLit.r = plate.r + (color.r - plate.r) * lit
  plateLit.g = plate.g + (color.g - plate.g) * lit
  plateLit.b = plate.b + (color.b - plate.b) * lit
  draw.quad(x1 + top, y1, x2 + top, y1, x2 + bottom, y2, x1 + bottom, y2, plateLit)
  if settings.inputsPercent then
    local shift = (top + bottom) / 2
    draw.figures(figure(share), 15, x1 + shift, y1, x2 + shift, y2, draw.CENTER,
      lit == 0 and theme.faint or share > 0.45 and ink or theme.text, semi)
  end
end

function slanted.draw(car, settings)
  local width, height = slanted.width, slanted.height
  local right = width - LEAN -- the bottom right corner
  local graph1, graph2 = 132, right - (settings.inputsPercent and 52 or 15)
  draw.slantedShadow(0, right, LEAN, height, 14, 0.55, 3)
  slab(0, right, slabTop, slabBottom)
  slab(graph1, graph2, pitTop, pitBottom)
  pedals.graph(settings, graph1, 8, graph2 + LEAN, height - 1.5, 0.75, 0.2)
  -- The plates on either side also cut the graph off at an angle.
  slab(54, graph1, slabTop, slabBottom)
  slab(graph2, right, slabTop, slabBottom)

  slab(0, 56, goldTop, goldBottom)
  draw.text(pedals.gear(car), 46, 4, 0, 64, height, draw.CENTER, ink, semi)
  draw.figures(pedals.speed(car), 24, 62, 6, 140, 38, draw.CENTER, theme.text, semi)
  draw.text('km/h', 11, 60, 35, 134, 52, draw.CENTER, theme.dim, regular)

  local half = height / 2
  pedalPlate(graph2 + 3, right, 0, half - 1, car.gas, pedals.gasColor(car, settings), settings)
  pedalPlate(graph2 + 3, right, half + 1, height, car.brake, pedals.brakeColor(car, settings), settings)
  if settings.inputsRevs then pedals.revLight(car, 56 + LEAN, 0, graph2 + LEAN, 4) end
end

-- ---------------------------------------------------------------------------
-- Into the bars: the graph runs into a live bar for each pedal.

local bars = { width = 440, height = 92 }
local BAR, BAR_GAP, TOP = 26, 3, 10

local function pedalBar(x, share, color, settings)
  share = math.max(0, math.min(1, share))
  local bottom = bars.height - 10
  theme.well(x, TOP, x + BAR, bottom, 3)
  if share <= 0.005 then return end
  local top = math.min(bottom - (bottom - TOP - 2) * share, bottom - 4)
  theme.fill(x, top, x + BAR, bottom, color, 3)
  if settings.inputsPercent then
    local inside = bottom - top > 18
    local y = inside and top + 2 or top - 17
    draw.figures(figure(share), 11, x - 4, y, x + BAR + 4, y + 14, draw.CENTER, inside and ink or theme.text, semi)
  end
end

function bars.draw(car, settings)
  local width, height = bars.width, bars.height
  theme.panelBox(width, height)
  local first = width - 88 - (settings.inputsClutch and 3 or 2) * (BAR + BAR_GAP)
  theme.well(10, TOP, first - BAR_GAP, height - 10, 3)
  pedals.graph(settings, 10, TOP + 2, first - BAR_GAP, height - 10, 0.5, 0.12)

  if settings.inputsClutch then
    pedalBar(first, pedals.clutch(car), theme.behindLap, settings)
    first = first + BAR + BAR_GAP
  end
  pedalBar(first, car.brake, pedals.brakeColor(car, settings), settings)
  pedalBar(first + BAR + BAR_GAP, car.gas, pedals.gasColor(car, settings), settings)

  draw.text(pedals.gear(car), 50, width - 80, 6, width - 8, 60, draw.CENTER, theme.accent, semi)
  draw.figures(pedals.speed(car), 20, width - 80, 60, width - 8, height - 10, draw.CENTER, theme.text, semi)
  if settings.inputsRevs then pedals.revLight(car, theme.radius, 0, width - theme.radius, 3) end
end

-- ---------------------------------------------------------------------------
-- Floating: no panel, only the graph and the figures over the track.

local floating = { width = 430, height = 88 }
local clear, veil = draw.rgb(0, 0, 0, 0), draw.rgb(0, 0, 0, 0.4)
local baseClear, base = draw.rgb(255, 255, 255, 0), draw.rgb(255, 255, 255, 0.75)
local outline = draw.rgb(0, 0, 0, 0.4)
local halo = rgbm(0, 0, 0, 1)

--- Text or a number with a dark rim, to be read against anything.
local function lifted(write, text, size, x1, y1, x2, y2, align, color)
  for side = -1, 1, 2 do
    write(text, size, x1 + side, y1 + 1, x2 + side, y2 + 1, align, outline, semi)
    write(text, size, x1, y1 + 1 + side, x2, y2 + 1 + side, align, outline, semi)
  end
  write(text, size, x1, y1, x2, y2, align, color, semi)
end

local function liveDot(x, y, color)
  halo.r, halo.g, halo.b, halo.mult = color.r, color.g, color.b, 0.3
  draw.disc(x, y, 6.5, halo)
  draw.disc(x, y, 3.6, color)
  draw.disc(x, y, 1.5, theme.text)
end

function floating.draw(car, settings)
  local width, height = floating.width, floating.height
  local right, top, bottom = width - 116, 12, height - 10
  draw.fade(0, top - 4, right / 2, bottom, clear, veil)
  draw.rect(right / 2, top - 4, right, bottom, veil)
  pedals.graph(settings, 0, top, right, bottom, 0.8, 0.2, right / 2)
  draw.fade(0, bottom, right, bottom + 1.5, baseClear, base)
  if settings.inputsRevs then pedals.revLight(car, 0, bottom + 4, right, bottom + 7) end

  -- The figures ride at the height of the lines, and make way for each other.
  local gas, brake = math.max(0, math.min(1, car.gas)), math.max(0, math.min(1, car.brake))
  local gasY, brakeY = bottom - gas * (bottom - top), bottom - brake * (bottom - top)
  local gasColor, brakeColor = pedals.gasColor(car, settings), pedals.brakeColor(car, settings)
  if gas > 0.005 then liveDot(right, gasY, gasColor) end
  if brake > 0.005 then liveDot(right, brakeY, brakeColor) end
  if settings.inputsPercent then
    if gas > 0.005 and brake > 0.005 and math.abs(gasY - brakeY) < 16 then
      local middle = math.max(top + 12, math.min(bottom - 14, (gasY + brakeY) / 2))
      local above = gasY <= brakeY and -8 or 8
      gasY, brakeY = middle + above, middle - above
    end
    gasY, brakeY = math.max(top + 4, math.min(bottom - 6, gasY)), math.max(top + 4, math.min(bottom - 6, brakeY))
    if gas > 0.005 then
      lifted(draw.figures, figure(gas), 15, right + 9, gasY - 10, right + 48, gasY + 10, draw.LEFT, gasColor)
    end
    if brake > 0.005 then
      lifted(draw.figures, figure(brake), 15, right + 9, brakeY - 10, right + 48, brakeY + 10, draw.LEFT, brakeColor)
    end
  end

  lifted(draw.text, pedals.gear(car), 58, width - 70, 0, width - 4, 60, draw.CENTER, theme.accent)
  lifted(draw.figures, pedals.speed(car), 20, width - 74, 60, width, 84, draw.CENTER, theme.text)
end

return { card = card, slanted = slanted, bars = bars, floating = floating }
