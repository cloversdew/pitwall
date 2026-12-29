-- Boost: the hybrid system as two bars. The upper one is what is left of this
-- lap's deployment allowance, the lower one the battery. The tick on each bar
-- and the figures at the right are where it stood when the last lap ended.
-- Under the bars, the system's settings. While energy is being spent the bars
-- fade to red, and while it comes back the battery turns green. Nothing for a
-- car without a hybrid system. That is the classic style; the others are in
-- booststyles.lua.

local draw = require('draw')
local theme = require('theme')
local state = require('state')
local styles = require('booststyles')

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
  if flow then styles.flowAcross(x1, fill, top, top + BAR_H, flow) end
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

-- What a style draws from: `lap` (nil for a car without an allowance) and
-- `battery` as shares of 1 with their colours of the moment, `lastLap` and
-- `lastBattery` as they stood when the last lap ended (nil before that),
-- `flow` (-1 while energy is spent, 1 while it comes back, or nil) with its
-- `word` and `wordColor`, and the system's settings if `hasSettings`.
local view = { lapColor = lapShade, batteryColor = batteryShade }

local classic = {}

local function lastBar() return HEAD + (view.lap and ROW or 0) + BAR_H end

function classic.size()
  return WIDTH, lastBar() + (view.hasSettings and 8 + NOTES or 12)
end

function classic.draw()
  local bottom = lastBar()
  theme.panelBox(classic.size())
  draw.text('Boost', 13, 12, 2, 56, HEAD, draw.LEFT, theme.text, draw.fonts.semi)
  if view.word then
    draw.text(view.word, 11, 62, 3, 170, HEAD, draw.LEFT, view.wordColor, draw.fonts.regular)
  end
  draw.text('Last lap', 11, RULE_X, 3, LAST_X2, HEAD, draw.RIGHT, theme.dim, draw.fonts.regular)

  local top = HEAD
  if view.lap then
    row(top, 'This lap', view.lap, view.lapColor, view.lastLap, view.flow == -1 and -1 or nil)
    top = top + ROW
  end
  row(top, 'Battery', view.battery, view.batteryColor, view.lastBattery, view.flow)
  draw.line(RULE_X, HEAD, RULE_X, bottom, theme.line, 1)

  if view.hasSettings then
    local y = bottom + 8
    draw.line(1, y, WIDTH - 1, y, theme.line, 1)
    draw.text('Deploy ' .. view.deploy, 11, 12, y, 68, y + NOTES, draw.LEFT, theme.dim, draw.fonts.regular)
    draw.text('Regen ' .. view.regen, 11, 68, y, 124, y + NOTES, draw.LEFT, theme.dim, draw.fonts.regular)
    draw.text(view.heat, 11, 124, y, WIDTH - 12, y + NOTES, draw.LEFT, theme.dim, draw.fonts.regular)
  end
end

-- In the order of overlay.NAMES. The setting is kept as a number, so a new
-- style goes at the end.
local STYLES = { classic, styles.card, styles.slanted, styles.floating, styles.bars, styles.dial }

local overlay = {}
overlay.NAMES = { 'Classic', 'Card', 'Slanted', 'Floating', 'Into the bars', 'Dial' }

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
  local style = STYLES[settings.boostStyle] or classic
  local car = ac.getCar(state.focus)
  if not car or not hasHybrid(car) then
    view.lap, view.hasSettings = 1, false -- the place it takes is that of a usual hybrid car
    local width, height = style.size(view)
    draw.begin(settings.scale, width, height)
    if ui.windowHovered() then theme.placeholder(width, height, 'Boost') end
    return
  end

  view.lap, view.battery = shares(car)
  view.lastLap, view.lastBattery = last.lap, last.battery
  local deploying = car.kersInput >= 0.02
  local charging = car.kersCharging and not deploying
  view.flow = deploying and -1 or charging and 1 or nil
  view.word = deploying and 'Deploying' or charging and 'Charging' or nil
  view.wordColor = deploying and theme.brake or charging and theme.throttle or nil
  view.hasSettings = car.mgukDeliveryCount > 0
  view.deploy, view.regen = tostring(car.mgukDelivery), tostring(car.mgukRecovery)
  view.heat = car.mguhChargingBatteries and 'MGU-H battery' or 'MGU-H motor'

  spending = approach(spending, deploying and 1 or 0, dt)
  gaining = approach(gaining, charging and 1 or 0, dt)
  blend(lapShade, theme.ers, theme.brake, spending)
  blend(batteryShade, batteryColor, theme.brake, spending)
  blend(batteryShade, batteryShade, theme.throttle, gaining)

  draw.begin(settings.scale, style.size(view))
  style.draw(view)
end

return overlay
