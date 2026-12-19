-- Boost: the hybrid system as two bars. The upper one is what is left of this
-- lap's deployment allowance, the lower one the battery. The tick on each bar
-- and the figures at the right are where it stood when the last lap ended.
-- Under the bars, the system's settings. While energy is being spent the bars
-- fade to red, and while it comes back the battery turns green. Nothing for a
-- car without a hybrid system.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH = 340
local HEAD = 28 -- the line with the title, above the bars
local BAR_X, BAR_W, BAR_H = 68, 152, 20
local ROW = 28 -- from the top of one bar to the top of the next
local NOW_X2, LAST_X2 = 272, WIDTH - 12 -- right edges of the two columns of figures
local RULE_X = 282 -- between what is now and what was last lap
local NOTES = 24 -- height of the line with the settings

local batteryColor = draw.rgb(255, 166, 33)
local barEdge = draw.rgb(255, 255, 255, 0.1)
local tick = draw.rgb(255, 255, 255, 0.85)

-- Arrowheads run through a bar while energy flows.
local FLOW_SPACING, FLOW_SPEED = 18, 36 -- from one to the next, and design pixels a second
local FLOW_LEAD, FLOW_THICKNESS = 7, 4 -- how far the point leads the arms, and the stroke
local flowColor = rgbm(0, 0, 0, 0) -- reused: only its opacity changes

-- How far the bars have turned red (energy being spent) and green (energy
-- coming back), each from 0 to 1. They follow what the system does over a
-- third of a second, so a colour fades in and out instead of jumping.
local FADE = 0.35
local spending, gaining = 0, 0
local lapShade, batteryShade = rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1) -- reused: the bars' colours of the moment

local function approach(value, target, dt)
  local step = dt / FADE
  if value < target then return math.min(target, value + step) end
  return math.max(target, value - step)
end

--- Sets `target` to a colour between two others. The share is eased, so the
--- change starts and ends gently.
local function blend(target, from, to, share)
  share = share * share * (3 - 2 * share)
  target.r = from.r + (to.r - from.r) * share
  target.g = from.g + (to.g - from.g) * share
  target.b = from.b + (to.b - from.b) * share
  return target
end

-- Where the two bars stood when the last lap ended, and what was seen on the
-- frame before this one, to notice a new lap.
local last = { lap = nil, battery = nil }
local seen = { car = -1, session = -1, laps = 0, lap = nil, battery = nil }

--- True when the car has a hybrid system worth showing.
local function hasHybrid(car)
  return car.kersPresent or car.kersMaxKJ > 0
end

--- What is left of this lap's allowance (nil for a car without one) and the
--- charge of the battery, both as shares of 1. The game gives the allowance
--- in kJ and counts up what was deployed since the lap began.
local function shares(car)
  local lap = nil
  if car.kersMaxKJ > 0 then lap = math.max(0, math.min(1, 1 - car.kersCurrentKJ / car.kersMaxKJ)) end
  return lap, math.max(0, math.min(1, car.kersCharge))
end

--- Arrowheads moving through a bar from x1 to x2: towards the empty end
--- (direction -1) or the full end (1). Each fades in at one end and out at
--- the other, so nothing needs cutting off.
local function drawFlow(x1, x2, top, direction)
  local span = x2 - x1
  local reach = FLOW_LEAD + FLOW_THICKNESS
  if span < reach + 4 then return end
  local upper, middle, lower = top + 3, top + BAR_H / 2, top + BAR_H - 3
  local lead = FLOW_LEAD * direction
  local offset = (state.clock * FLOW_SPEED * direction) % FLOW_SPACING
  for start = x1 + offset - FLOW_SPACING, x2, FLOW_SPACING do
    -- `start` is the left edge of the arms' ends; the point leads them by `lead`.
    local left = direction > 0 and start or start + lead
    if left >= x1 + 1 and left + reach <= x2 - 1 then
      flowColor.mult = 0.42 * math.sin(math.pi * (left + reach / 2 - x1) / span)
      draw.quad(start, upper, start + FLOW_THICKNESS, upper, start + lead + FLOW_THICKNESS, middle,
        start + lead, middle, flowColor)
      draw.quad(start + lead, middle, start + lead + FLOW_THICKNESS, middle, start + FLOW_THICKNESS, lower,
        start, lower, flowColor)
    end
  end
end

--- A share as a whole number of percent, its right edge at x2.
local function percent(share, size, x2, top, color, font)
  draw.text('%', 11, x2 - 10, top + 1, x2, top + BAR_H, draw.LEFT, theme.dim, draw.fonts.regular)
  draw.figures(string.format('%d', math.floor(share * 100 + 0.5)), size, x2 - 48, top, x2 - 11, top + BAR_H,
    draw.RIGHT, color, font)
end

--- One bar with its name, what it reads now and what it read last lap.
local function row(top, label, share, color, lastShare, flow)
  draw.text(label, 11, 12, top, BAR_X - 4, top + BAR_H, draw.LEFT, theme.dim, draw.fonts.regular)
  local x1, x2 = BAR_X, BAR_X + BAR_W
  local fill = x1 + BAR_W * share
  theme.well(x1, top, x2, top + BAR_H, 3)
  if share > 0.005 then theme.fill(x1, top, math.max(fill, x1 + 4), top + BAR_H, color, 3) end
  if flow then drawFlow(x1, fill, top, flow) end
  draw.frame(x1, top, x2, top + BAR_H, barEdge, 3, 1)
  percent(share, 15, NOW_X2, top, theme.text, draw.fonts.semi)
  if lastShare then
    local x = math.max(x1 + 1, math.min(x2 - 1, x1 + BAR_W * lastShare))
    draw.line(x, top - 3, x, top + BAR_H + 3, tick, 2)
    percent(lastShare, 13, LAST_X2, top, theme.dim, draw.fonts.semi)
  else
    draw.text('-', 13, RULE_X, top, LAST_X2 - 11, top + BAR_H, draw.RIGHT, theme.dim, draw.fonts.regular)
  end
end

local overlay = {}

--- Called every frame whether or not the overlay is drawn, so the end of a
--- lap is not missed while it is switched off.
function overlay.update(dt)
  local car = ac.getCar(state.focus)
  if not car then return end
  local session = ac.getSim().currentSessionIndex
  if car.index ~= seen.car or session ~= seen.session or car.lapCount < seen.laps then
    last.lap, last.battery = nil, nil -- another car or session: nothing to compare with
  elseif car.lapCount > seen.laps then
    last.lap, last.battery = seen.lap, seen.battery
  end
  seen.car, seen.session, seen.laps = car.index, session, car.lapCount
  seen.lap, seen.battery = shares(car)
end

function overlay.draw(dt, settings)
  state.touch()
  local car = ac.getCar(state.focus)
  if not car or not hasHybrid(car) then
    draw.begin(settings.scale, WIDTH, HEAD + ROW * 2 + 4)
    if ui.windowHovered() then theme.placeholder(WIDTH, HEAD + ROW * 2 + 4, 'Boost') end
    return
  end

  local lap, battery = shares(car)
  local deploying = car.kersInput >= 0.02
  local charging = car.kersCharging and not deploying
  local settingsLine = car.mgukDeliveryCount > 0
  spending = approach(spending, deploying and 1 or 0, dt)
  gaining = approach(gaining, charging and 1 or 0, dt)
  local bottom = HEAD + (lap and ROW or 0) + BAR_H -- of the last bar
  local height = bottom + (settingsLine and 8 + NOTES or 12)

  draw.begin(settings.scale, WIDTH, height)
  theme.panelBox(WIDTH, height)
  draw.text('Boost', 13, 12, 2, 56, HEAD, draw.LEFT, theme.text, draw.fonts.semi)
  if deploying then
    draw.text('Deploying', 11, 62, 3, 170, HEAD, draw.LEFT, theme.brake, draw.fonts.regular)
  elseif charging then
    draw.text('Charging', 11, 62, 3, 170, HEAD, draw.LEFT, theme.throttle, draw.fonts.regular)
  end
  draw.text('Last lap', 11, RULE_X, 3, LAST_X2, HEAD, draw.RIGHT, theme.dim, draw.fonts.regular)

  local top = HEAD
  if lap then
    row(top, 'This lap', lap, blend(lapShade, theme.ers, theme.brake, spending), last.lap, deploying and -1 or nil)
    top = top + ROW
  end
  blend(batteryShade, batteryColor, theme.brake, spending)
  blend(batteryShade, batteryShade, theme.throttle, gaining)
  row(top, 'Battery', battery, batteryShade, last.battery, deploying and -1 or charging and 1 or nil)
  draw.line(RULE_X, HEAD, RULE_X, bottom, theme.line, 1)

  if settingsLine then
    local y = bottom + 8
    draw.line(1, y, WIDTH - 1, y, theme.line, 1)
    draw.text(string.format('Deploy %d', car.mgukDelivery), 11, 12, y, 68, y + NOTES, draw.LEFT, theme.dim,
      draw.fonts.regular)
    draw.text(string.format('Regen %d', car.mgukRecovery), 11, 68, y, 124, y + NOTES, draw.LEFT, theme.dim,
      draw.fonts.regular)
    draw.text(car.mguhChargingBatteries and 'MGU-H battery' or 'MGU-H motor', 11, 124, y, WIDTH - 12, y + NOTES,
      draw.LEFT, theme.dim, draw.fonts.regular)
  end
end

return overlay
