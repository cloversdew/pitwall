-- What the pedals and the wheel did over the last four seconds, and the
-- pieces the styles of the Inputs overlay are made of: the filled graph, its
-- lines and the rev light.

local draw = require('draw')
local theme = require('theme')

local SAMPLES = 240 -- four seconds at 60 a second
local SAMPLE_INTERVAL = 1 / 60
local FLAT = 0.004 -- a pedal pressed less than this is up
local HALF_LOCK = 180 -- degrees of steering from the middle of the graph to its edge

-- Ring buffers, all written at the same place.
local history = { gas = {}, brake = {}, clutch = {}, steer = {}, abs = {}, tc = {} }
local head, filled = 0, 0
local sinceSample = 0
local clock = 0 -- seconds, for what blinks
for k = 1, SAMPLES do
  history.gas[k], history.brake[k], history.clutch[k], history.steer[k] = 0, 0, 0, 0.5
  history.abs[k], history.tc[k] = false, false
end

local pedals = {}

local function clamp(value)
  return math.max(0, math.min(1, value))
end

--- The game's clutch reading is 1 with the pedal up and 0 with it down.
function pedals.clutch(car)
  return clamp(1 - car.clutch)
end

--- Called every frame whether or not the overlay is drawn, so the graph has
--- no hole when it is switched on.
function pedals.update(car, dt)
  clock = clock + dt
  sinceSample = sinceSample + dt
  if sinceSample < SAMPLE_INTERVAL then return end
  sinceSample = math.min(sinceSample - SAMPLE_INTERVAL, SAMPLE_INTERVAL)
  head = head % SAMPLES + 1
  history.gas[head], history.brake[head], history.clutch[head] = clamp(car.gas), clamp(car.brake), pedals.clutch(car)
  history.steer[head] = clamp(0.5 + car.steer / (HALF_LOCK * 2))
  history.abs[head], history.tc[head] = car.absInAction == true, car.tractionControlInAction == true
  if filled < SAMPLES then filled = filled + 1 end
end

--- The colour of a pedal now: gold while ABS or traction control is at work,
--- if that is wanted.
function pedals.brakeColor(car, settings)
  return settings.inputsAssists and car.absInAction == true and theme.accent or theme.brake
end

function pedals.gasColor(car, settings)
  return settings.inputsAssists and car.tractionControlInAction == true and theme.accent or theme.throttle
end

-- Changed for every column and stretch of line instead of made anew.
local topLeft, topRight = rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1)
local bottomLeft, bottomRight = rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1)
local shade = rgbm(0, 0, 0, 1)

local function tint(target, color, alpha)
  target.r, target.g, target.b, target.mult = color.r, color.g, color.b, alpha
  return target
end

--- How visible a graph that fades in from `x1` to `fadeTo` is at x.
local function visible(x, x1, fadeTo)
  return fadeTo and clamp((x - x1) / (fadeTo - x1)) or 1
end

--- The filled area under one pedal: strongest where it is pressed hardest
--- (`high`), faint at the bottom (`low`). Drawn as columns a pixel wide that
--- meet without overlapping; a stretch at one height is one column.
function pedals.area(values, x1, y1, x2, y2, color, high, low, fadeTo)
  if filled < 2 then return end
  local step = (x2 - x1) / (SAMPLES - 1)
  local width, tall = draw.unit(), draw.pixels(y2 - y1)
  local from, level, share = nil, 0, 0

  local function column(to)
    if not from or level == 0 then return end
    local near, far = visible(from, x1, fadeTo), visible(to, x1, fadeTo)
    local top = low + (high - low) * share
    draw.patch(from, y2 - share * (y2 - y1), to, y2, tint(topLeft, color, top * near), tint(topRight, color, top * far),
      tint(bottomRight, color, low * far), tint(bottomLeft, color, low * near))
  end

  local x = math.max(x1, x2 - (filled - 1) * step)
  while x < x2 do
    -- The reading in the middle of this column, between two samples.
    local back = math.max(0, (x2 - x - width / 2) / step)
    local whole = math.floor(back)
    local later = values[(head - whole - 1) % SAMPLES + 1]
    local earlier = whole + 1 < filled and values[(head - whole - 2) % SAMPLES + 1] or later
    local value = later + (earlier - later) * (back - whole)
    local rows = math.floor(value * tall + 0.5)
    if rows ~= level or not from then
      column(x)
      from, level, share = x, rows, value
    end
    x = x + width
  end
  column(x2)
end

local FADE_STEPS = 12

--- The line on top of a graph. Where the pedal is up there is none, unless
--- `always`. Stretches where `marks` is set are drawn in gold.
function pedals.line(values, x1, y1, x2, y2, color, width, always, marks, fadeTo)
  if filled < 2 then return end
  local step = (x2 - x1) / (SAMPLES - 1)
  local x = x2 - (filled - 1) * step
  local index = (head - filled) % SAMPLES + 1 -- the oldest sample
  local lastX, lastY, last
  local look = 0 -- of the stretch being drawn: 0 is not drawn, gold counts above the fade steps

  local function finish()
    if look == 0 then return end
    local gold = look > FADE_STEPS
    draw.stroke(tint(shade, gold and theme.accent or color, (gold and look - FADE_STEPS or look) / FADE_STEPS * color.mult),
      false, width)
  end

  for k = 1, filled do
    local value = values[index]
    local y = y2 - value * (y2 - y1)
    if k > 1 then
      local now = 0
      if always or value > FLAT or last > FLAT then
        now = math.ceil(visible(x, x1, fadeTo) * FADE_STEPS)
        if now > 0 and marks and marks[index] then now = now + FADE_STEPS end
      end
      if now ~= look then
        finish()
        look = now
        if look > 0 then draw.point(lastX, lastY) end
      end
      if look > 0 then draw.point(x, y) end
    end
    lastX, lastY, last = x, y, value
    x = x + step
    index = index % SAMPLES + 1
  end
  finish()
end

local steerColor = draw.rgb(235, 237, 242)

--- Throttle and brake as filled graphs, with steering and clutch as thin
--- lines if they are switched on.
function pedals.graph(settings, x1, y1, x2, y2, high, low, fadeTo)
  local assists = settings.inputsAssists
  if settings.inputsSteering then pedals.line(history.steer, x1, y1, x2, y2, steerColor, 1.5, true, nil, fadeTo) end
  pedals.area(history.gas, x1, y1, x2, y2, theme.throttle, high, low, fadeTo)
  pedals.line(history.gas, x1, y1, x2, y2, theme.throttle, 2.25, false, assists and history.tc or nil, fadeTo)
  pedals.area(history.brake, x1, y1, x2, y2, theme.brake, high, low, fadeTo)
  pedals.line(history.brake, x1, y1, x2, y2, theme.brake, 2.25, false, assists and history.abs or nil, fadeTo)
  if settings.inputsClutch then pedals.line(history.clutch, x1, y1, x2, y2, theme.behindLap, 1.5, false, nil, fadeTo) end
end

--- The bare lines of the classic style.
function pedals.traces(x1, y1, x2, y2)
  pedals.line(history.brake, x1, y1, x2, y2, theme.brake, 2, true)
  pedals.line(history.gas, x1, y1, x2, y2, theme.throttle, 2, true)
end

-- The rev light grows from 70% of the limiter, turns gold, then red, and
-- blinks at the limiter. Not every car states a limiter: then the highest
-- revs seen stand in for it.
local REV_FROM, REV_GOLD, REV_RED, REV_LIMIT = 0.7, 0.86, 0.94, 0.985
local BLINK = 0.07 -- seconds on, and off
local highest, highestCar = 0, nil
local revDark = rgbm(0, 0, 0, 1)

function pedals.revLight(car, x1, y1, x2, y2)
  if highestCar ~= car.index then highest, highestCar = 0, car.index end
  highest = math.max(highest, car.rpm)
  local limit = car.rpmLimiter and car.rpmLimiter > 0 and car.rpmLimiter or highest
  if limit <= 0 then return end
  local share = car.rpm / limit
  if share <= REV_FROM then return end
  if share >= REV_LIMIT and math.floor(clock / BLINK) % 2 == 1 then return end
  local color = share < REV_GOLD and theme.throttle or share < REV_RED and theme.accent or theme.brake
  revDark.r, revDark.g, revDark.b = color.r * 0.35, color.g * 0.35, color.b * 0.35
  draw.fade(x1, y1, x1 + (x2 - x1) * clamp((share - REV_FROM) / (REV_LIMIT - REV_FROM)), y2, revDark, color)
end

function pedals.percent(share)
  return math.floor(clamp(share) * 100 + 0.5)
end

function pedals.gear(car)
  if car.gear == 0 then return 'N' end
  if car.gear < 0 then return 'R' end
  return tostring(car.gear)
end

function pedals.speed(car)
  return tostring(math.floor(car.speedKmh + 0.5))
end

return pedals
