-- The delta along the lap being driven, as a filled graph from the start
-- line to where the car is: up and green where it is ahead of the best lap,
-- down and red where it is behind.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local STEPS = 200          -- readings kept, evenly along the lap
local SMALLEST_RANGE = 0.5 -- seconds from the middle to an edge, at least
local HIGH, LOW = 0.7, 0.1 -- how solid the graph is at its edge and at the middle

local lapgraph = {}

local values = {}      -- by step, from `first` to `last`
local first, last      -- nothing is kept while these are nil
local at, now = 0, 0   -- where the car is, and its delta
local largest, range = 0, SMALLEST_RANGE
local seenCar, seenSession = -1, -1

local function clear()
  first, last, largest = nil, nil, 0
end

--- Called every frame, drawn or not, so the graph has no hole when it is switched on.
function lapgraph.update(dt)
  local car = ac.getCar(state.focus)
  local session = ac.getSim().currentSessionIndex
  if not car then return clear() end
  if car.index ~= seenCar or session ~= seenSession then
    seenCar, seenSession = car.index, session
    clear()
  end
  -- For a moment after the line the reading is still that of the lap before.
  if car.bestLapTimeMs <= 0 or car.lapTimeMs < 500 then return clear() end

  local place, delta = state.wrapForward(car.splinePosition), car.performanceMeter
  local moved = place - at
  local step = math.floor(place * STEPS)
  -- A new lap, a return to the pits, or the first reading: start over from here.
  if first and (moved < -0.01 or moved > 0.05) then clear() end
  if not first then
    first, last = step, step
    values[step] = delta
  elseif step > last then
    for k = last + 1, step do
      values[k] = now + (delta - now) * math.max(0, math.min(1, (k / STEPS - at) / math.max(moved, 1e-6)))
    end
    last = step
  end
  at, now = place, delta
  largest = math.max(largest, math.abs(delta))
  range = range + (math.max(SMALLEST_RANGE, largest * 1.15) - range) * math.min(1, dt * 6)
end

--- The delta at a share of the lap that has been driven.
local function valueAt(share)
  local place = math.max(first, share * STEPS)
  local step = math.floor(place)
  if step >= last then
    local from, span = last / STEPS, at - last / STEPS
    local before = values[last]
    return span > 1e-6 and before + (now - before) * math.max(0, math.min(1, (share - from) / span)) or now
  end
  return values[step] + (values[step + 1] - values[step]) * (place - step)
end

-- Changed for every column instead of made anew.
local edge, middle = rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1)

local function tint(target, color, alpha)
  target.r, target.g, target.b, target.mult = color.r, color.g, color.b, alpha
  return target
end

--- Draws the graph into a box that stands for the whole lap. Returns where
--- its live end is, or nothing before there is any.
function lapgraph.draw(x1, y1, x2, y2)
  if not first then return end
  local wide, half, centre = x2 - x1, (y2 - y1) / 2, (y1 + y2) / 2
  local width, tall = draw.unit(), draw.pixels(half)
  local function share(value) return math.max(-1, math.min(1, value / range)) end

  -- Columns a pixel wide that meet without overlapping; a stretch at one
  -- height is one column.
  local from, level, height = nil, 0, 0
  local function column(to)
    if not from or level == 0 then return end
    local color = height < 0 and theme.throttle or theme.brake
    tint(edge, color, LOW + (HIGH - LOW) * math.abs(height))
    tint(middle, color, LOW)
    if height < 0 then
      draw.patch(from, centre + height * half, to, centre, edge, edge, middle, middle)
    else
      draw.patch(from, centre, to, centre + height * half, middle, middle, edge, edge)
    end
  end
  local x, live = x1 + first / STEPS * wide, x1 + at * wide
  while x < live do
    local value = share(valueAt((x + width / 2 - x1) / wide))
    local rows = math.floor(value * tall + 0.5)
    if rows ~= level or not from then
      column(x)
      from, level, height = x, rows, value
    end
    x = x + width
  end
  column(live)

  -- The line on top changes colour where it crosses the middle.
  local lastX, lastValue = x1 + first / STEPS * wide, share(values[first])
  local behind = lastValue > 0
  local count = 1
  draw.point(lastX, centre + lastValue * half)
  local function go(nextX, value)
    if (value > 0) ~= behind then
      local cross = lastX + (nextX - lastX) * (lastValue / (lastValue - value))
      draw.point(cross, centre)
      draw.stroke(behind and theme.brake or theme.throttle, false, 2.25)
      draw.point(cross, centre)
      behind = value > 0
    end
    draw.point(nextX, centre + value * half)
    lastX, lastValue, count = nextX, value, count + 1
  end
  for k = first + 1, last do go(x1 + k / STEPS * wide, share(values[k])) end
  go(math.max(live, lastX), share(now))
  draw.stroke(behind and theme.brake or theme.throttle, false, 2.25)
  return live, centre + share(now) * half
end

return lapgraph
