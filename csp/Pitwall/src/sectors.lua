-- Sector times of the watched car: what it did in each sector of this lap,
-- how that compares with its best, and how fast anyone has been there.
-- Shared by the Lap timing overlay and the Delta.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local sectors = {
  count = 0, -- in a lap of this track
  ideal = 0, -- the best sectors added up, in ms; 0 until there is one of each
}

local SHOWN = 3            -- cells side by side; a longer list follows the car
local HOLD_MS = 6000       -- how long a finished lap's sectors stay up
local FIELD_INTERVAL = 0.5 -- how often everybody's best sectors are looked through
local FIGURE_INTERVAL = 0.066

-- Everything below counts sectors from 1; the game's lists count from 0.
local own, field = {}, {}         -- best times before the lap being driven: the car's, and anyone's
local results, held = {}, {}      -- this lap's finished sectors, and the lap's before it
local ends = {}                   -- where each sector but the last ends, as a share of the lap
local seen = { car = -1, session = -1, done = 0, time = 0, laps = 0 }
local waiting = false             -- a lap has just finished and its last sector is yet to be read
local current = 1
local sinceField, sinceFigure = 1, 1

local COLORS = {
  field = { theme.fastest, draw.alpha(theme.fastest, 0.5) },
  own = { theme.throttle, draw.alpha(theme.throttle, 0.5) },
  slower = { theme.accent, draw.alpha(theme.accent, 0.5) },
}

-- For the styles of the Delta: better or worse than the car's best.
local MARKS = {
  field = COLORS.field,
  faster = COLORS.own,
  slower = { theme.brake, draw.alpha(theme.brake, 0.5) },
}

local cells = {}
for k = 1, SHOWN do cells[k] = { label = '', time = '', delta = '', small = false, color = nil, running = false } end
local cellCount = 0

--- 28.344, or 1:12.345 from a minute up.
local function timeText(ms)
  if ms >= 60000 then return state.lapText(ms) end
  return string.format('%.3f', ms / 1000)
end

local function runningText(ms)
  if ms >= 60000 then return state.runningLapText(ms) end
  return string.format('%.1f', math.max(0, math.floor(ms / 100) / 10))
end

local function readOwn(car)
  local ideal = 0
  for k = 1, sectors.count do
    own[k] = car.bestSplits[k - 1] or 0
    if ideal and own[k] > 0 then ideal = ideal + own[k] else ideal = nil end
  end
  sectors.ideal = ideal or 0
end

local function readField()
  for k = 1, sectors.count do field[k] = 0 end
  for _, index in ipairs(state.cars) do
    local car = ac.getCar(index)
    local splits = car and car.bestSplits
    if splits and #splits == sectors.count then
      for k = 1, sectors.count do
        local time = splits[k - 1]
        if time > 0 and (field[k] == 0 or time < field[k]) then field[k] = time end
      end
    end
  end
end

--- What a finished sector is worth. A sector from before we were watching
--- has no comparison: its best may already be itself.
local function judge(k, time, valid, watched)
  local best = own[k]
  local rank = 'slower'
  if field[k] == 0 or time <= field[k] then rank = 'field' elseif best == 0 or time <= best then rank = 'own' end
  return { time = time, rank = rank, valid = valid, delta = watched and best > 0 and time - best or nil }
end

local function start(sim, car)
  seen.car, seen.session = car.index, sim.currentSessionIndex
  seen.done, seen.time, seen.laps = 0, car.lapTimeMs, car.lapCount
  results, held, waiting = {}, {}, false
  -- The list may hold the start line as well; only the points within the lap matter.
  ends = {}
  for k = 0, #sim.lapSplits - 1 do
    local at = sim.lapSplits[k]
    if at > 0.001 and at < 0.999 then ends[#ends + 1] = at end
  end
  table.sort(ends)
  readOwn(car)
  readField()
end

--- The label, time and comparison of every cell, a few times a second.
local function refreshCells(car)
  local count = sectors.count
  local holding = car.lapTimeMs < HOLD_MS and held[count] ~= nil
  cellCount = math.min(count, SHOWN)
  local first = math.max(1, math.min(current - 1, count - SHOWN + 1))
  if holding then first = count - cellCount + 1 end

  local running = car.lapTimeMs
  for k = 1, current - 1 do running = running - (results[k] and results[k].time or 0) end

  for slot = 1, cellCount do
    local cell, k = cells[slot], first + slot - 1
    local result = results[k]
    if not result and holding and (k > current or count == 1) then result = held[k] end
    cell.sector = k
    cell.label = 'S' .. k
    cell.delta = ''
    cell.running = false
    cell.done = result ~= nil
    local time = own[k]
    if result then
      time = result.time
      cell.time = timeText(time)
      cell.color = COLORS[result.rank][result.valid and 1 or 2]
      local mark = result.rank == 'field' and 'field' or (result.rank == 'own' and 'faster' or 'slower')
      cell.mark = MARKS[mark][result.valid and 1 or 2]
      if result.delta then
        cell.delta = string.format(math.abs(result.delta) < 9999.5 and '%+.3f' or '%+.1f', result.delta / 1000)
      end
    elseif k == current then
      time = running
      cell.time = runningText(time)
      cell.running = true
    else
      cell.time = time > 0 and timeText(time) or '-'
    end
    cell.small = time >= 60000
  end
end

function sectors.update(dt)
  local sim = ac.getSim()
  local car = ac.getCar(state.focus)
  if not car then
    seen.car = -1
    return
  end
  local count = math.max(1, #car.bestSplits)
  local watched = true
  if car.index ~= seen.car or sim.currentSessionIndex ~= seen.session or count ~= sectors.count then
    sectors.count = count
    start(sim, car)
    watched = false
  end

  -- A new lap: the list of finished sectors is empty again. With a single
  -- sector it always is, and the clock tells instead.
  local done = #car.currentSplits
  local newLap = done < seen.done
  if count == 1 then newLap = car.lapTimeMs < seen.time - 500 and car.lapCount ~= seen.laps end
  if newLap then
    held, results = results, {}
    waiting = held[count] == nil and (count == 1 or held[count - 1] ~= nil)
    seen.done = 0
  end
  seen.time, seen.laps = car.lapTimeMs, car.lapCount

  -- The last sector is only in the finished lap's list. That list belongs to
  -- an older lap if this one was cut short, by a return to the pits say.
  if waiting then
    local last = car.lastSplits
    if #last == count and last[count - 1] > 0 and (count == 1 or last[0] == held[1].time) then
      held[count] = judge(count, last[count - 1], car.isLastLapValid, true)
      waiting = false
    elseif car.lapTimeMs > HOLD_MS then
      waiting = false
    end
  end

  for k = seen.done + 1, math.min(done, count) do
    results[k] = judge(k, car.currentSplits[k - 1], car.isLapValid, watched)
  end
  seen.done = done
  current = math.min(done, count - 1) + 1

  -- Bests are read after the comparison, or a new one would be compared with itself.
  if not waiting then
    readOwn(car)
    sinceField = sinceField + dt
    if sinceField >= FIELD_INTERVAL then
      sinceField = 0
      readField()
    end
  end

  sinceFigure = sinceFigure + dt
  if sinceFigure >= FIGURE_INTERVAL or newLap or not watched then
    sinceFigure = 0
    refreshCells(car)
  end
end

--- How much of the sector being driven is behind the car.
local function progress(car)
  if #ends ~= sectors.count - 1 then
    -- No positions to go by: the time so far against the best.
    if own[current] <= 0 then return 0 end
    local before = 0
    for k = 1, current - 1 do before = before + (results[k] and results[k].time or 0) end
    return math.max(0, math.min(1, (car.lapTimeMs - before) / own[current]))
  end
  local from, to = ends[current - 1] or 0, ends[current] or 1
  local at = state.wrapForward(car.splinePosition)
  if at > to + 0.05 then return 0 end -- on the grid, short of the start line
  return math.max(0, math.min(1, (at - from) / (to - from)))
end

sectors.progress = progress

--- The sectors to show, up to three, and how many there are. A cell has its
--- `sector`, `label`, `time` and `delta` as text, whether it is `done` or
--- `running`, and for a done one its colour as a `mark`.
function sectors.cells()
  return cells, cellCount
end

--- Where a sector begins and ends along the lap, if the track says.
function sectors.span(k)
  if #ends ~= sectors.count - 1 then return end
  return ends[k - 1] or 0, ends[k] or 1
end

local GAP = 10
local barEdge = draw.rgb(255, 255, 255, 0.1)
sectors.HEIGHT = 32

--- The sectors side by side: a bar each, with the time and the comparison under it.
function sectors.strip(car, x1, x2, y)
  if cellCount == 0 then return end
  local width = (x2 - x1 - GAP * (cellCount - 1)) / cellCount
  for slot = 1, cellCount do
    local cell = cells[slot]
    local left = x1 + (slot - 1) * (width + GAP)
    local right = left + width
    theme.well(left, y, right, y + 6, 3)
    if cell.done then
      theme.fill(left, y, right, y + 6, cell.color, 3)
    elseif cell.running then
      local reach = width * progress(car)
      if reach > 1 then theme.fill(left, y, left + reach, y + 6, theme.gauge, 3) end
    end
    draw.frame(left, y, right, y + 6, barEdge, 3, 1)

    local top, bottom = y + 10, y + sectors.HEIGHT
    draw.text(cell.label, 11, left, top + 1, left + 28, bottom + 1, draw.LEFT, theme.dim)
    draw.figures(cell.time, cell.small and 13 or 15, left + (cell.sector > 9 and 26 or 19), top, right, bottom, draw.LEFT,
      (cell.done or cell.running) and theme.text or theme.faint, draw.fonts.semi)
    if cell.delta ~= '' then
      draw.figures(cell.delta, cell.small and 11 or 12, left, top, right, bottom, draw.RIGHT, cell.color, draw.fonts.semi)
    end
  end
end

return sectors
