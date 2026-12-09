-- What the overlays share: who is in the session, in what order, how far
-- apart in time, and what the session is. Everything here is worked out a
-- few times a second at most; the overlays draw from it on every frame.

local state = {
  clock = 0,          -- seconds of running game time (stands still while paused)
  focus = 0,          -- index of the car being watched
  cars = {},          -- indices of the cars taking part
  order = {},         -- the same cars, classified first to last
  positionOf = {},    -- car index -> position, 1 for the leader
  info = {},          -- car index -> { name, model, id, tint }
  session = { type = 'practice', title = 'Practice', progress = '', flag = nil, isRace = false,
              totalLaps = 0, timeLeftMs = 0 },
  fastestMs = 0,
}

local TINT_COUNT = 6
local MIN_REFERENCE_SPEED = 20 -- m/s; floor for the distance-over-speed fallback

-- ---------------------------------------------------------------------------
-- Time gaps, measured the way timing systems do: remember when each car
-- passed each point of the lap. The lap is cut into BUCKETS slices and every
-- car has the time it entered each slice (-1 = not known).

local BUCKETS = 512
local MAX_STEP_FRACTION = 0.25 -- a bigger move in one update is a teleport
local MAX_LAPS_PER_SECOND = 0.1 -- and so is anything faster than this
local MAX_GAP_SECONDS = 900

local tracks = {}

local function wrapForward(delta)
  if delta ~= delta then return 0 end
  local d = delta - math.floor(delta)
  if d >= 1 then return 0 end
  return d
end

local function clearTimes(times)
  for k = 1, BUCKETS do times[k] = -1 end
end

local function trackCar(index, rawSpline, time)
  local spline = wrapForward(rawSpline)
  local st = tracks[index]
  if not st then
    st = { times = {}, spline = spline, time = time }
    clearTimes(st.times)
    tracks[index] = st
    return
  end

  local moved = wrapForward(spline - st.spline)
  if moved == 0 then
    st.time = time
    return
  end
  if moved > 1 - MAX_STEP_FRACTION then
    -- Rolling backwards: the history in front of the car is still good.
    st.spline, st.time = spline, time
    return
  end
  local dt = time - st.time
  if moved > MAX_STEP_FRACTION or (dt > 0 and moved / dt > MAX_LAPS_PER_SECOND) then
    -- Back to the pits or onto the grid: the history means nothing now.
    clearTimes(st.times)
    st.spline, st.time = spline, time
    return
  end

  -- Stamp every slice boundary crossed since the last update.
  local from = st.spline * BUCKETS
  local to = from + moved * BUCKETS
  for boundary = math.floor(from) + 1, math.floor(to) do
    local fraction = (boundary - from) / (to - from)
    st.times[boundary % BUCKETS + 1] = st.time + dt * fraction
  end
  st.spline, st.time = spline, time
end

--- How long ago car `ahead` was at lap position `spline`: the time gap from
--- that car to something there now. Nil when there is no history to tell.
function state.timeSince(ahead, spline, now)
  local st = tracks[ahead]
  if not st then return nil end
  local p = wrapForward(spline) * BUCKETS
  local index = math.floor(p)
  if index >= BUCKETS then index = BUCKETS - 1 end
  local within = p - index
  local entered = st.times[index + 1]
  if entered < 0 then return nil end

  local at
  local aheadP = st.spline * BUCKETS
  if math.floor(aheadP) == index and aheadP - index >= within then
    -- The car ahead is still inside this slice.
    local span = aheadP - index
    at = span > 0 and entered + (st.time - entered) * (within / span) or entered
  else
    local left = st.times[(index + 1) % BUCKETS + 1]
    at = (left < 0 or left < entered) and entered or entered + (left - entered) * within
  end
  local gap = now - at
  if not (gap >= 0) or gap > MAX_GAP_SECONDS then return nil end
  return gap
end

--- Signed distance along the track from `from` to `to` as a share of a lap,
--- in (-0.5, 0.5]: positive when `to` is ahead on the road.
function state.relativeSpline(to, from)
  local d = (to - from) % 1
  if d > 0.5 then d = d - 1 end
  return d
end

state.wrapForward = wrapForward

--- Signed time gap from the watched car to another: positive when that car
--- is ahead on the road. Second result is true when it is only an estimate.
function state.gapBetween(car, focus, d, trackLength)
  local isAhead = d > 0
  local measured
  if isAhead then
    measured = state.timeSince(car.index, focus.splinePosition, state.clock)
  else
    measured = state.timeSince(focus.index, car.splinePosition, state.clock)
  end
  if measured then return isAhead and measured or -measured, false end
  if not (trackLength > 0) then return nil, true end
  local trailing = isAhead and focus or car
  return d * trackLength / math.max(trailing.speedMs, MIN_REFERENCE_SPEED), true
end

--- Laps completed plus the share of the current one.
function state.distance(car)
  return car.lapCount + wrapForward(car.splinePosition)
end

-- ---------------------------------------------------------------------------
-- Who is here, and in what order.

local SESSION_NAMES = {
  [ac.SessionType.Practice] = { 'practice', 'Practice' },
  [ac.SessionType.Qualify] = { 'qualify', 'Qualifying' },
  [ac.SessionType.Race] = { 'race', 'Race' },
  [ac.SessionType.Hotlap] = { 'hotlap', 'Hotlap' },
  [ac.SessionType.TimeAttack] = { 'timeattack', 'Time attack' },
  [ac.SessionType.Drift] = { 'drift', 'Drift' },
  [ac.SessionType.Drag] = { 'drag', 'Drag' },
}

local FLAG_NAMES = {
  [ac.FlagType.Caution] = 'yellow',
  [ac.FlagType.FasterCar] = 'blue',
  [ac.FlagType.Stop] = 'black',
  [ac.FlagType.ReturnToPits] = 'penalty',
  [ac.FlagType.Finished] = 'checkered',
  [ac.FlagType.OneLapLeft] = 'white',
}

local knownCount = -1

local function refreshInfo(sim)
  local ids, seen = {}, {}
  for index = 0, sim.carsCount - 1 do
    local entry = state.info[index]
    if not entry then
      entry = {}
      state.info[index] = entry
    end
    entry.name = ac.getDriverName(index) or ('Car ' .. (index + 1))
    entry.model = ac.getCarName(index) or ''
    entry.id = ac.getCarID(index) or ''
    if not seen[entry.id] then
      seen[entry.id] = true
      ids[#ids + 1] = entry.id
    end
  end
  -- One colour per car model, the same for everybody: models in name order.
  table.sort(ids)
  local slots = {}
  for slot, id in ipairs(ids) do slots[id] = (slot - 1) % TINT_COUNT + 1 end
  for index = 0, sim.carsCount - 1 do
    state.info[index].tint = slots[state.info[index].id] or 1
  end
  knownCount = sim.carsCount
end

local function byRace(a, b)
  local carA, carB = ac.getCar(a), ac.getCar(b)
  if carA.racePosition ~= carB.racePosition then return carA.racePosition < carB.racePosition end
  return a < b
end

local function byBestLap(a, b)
  local bestA, bestB = ac.getCar(a).bestLapTimeMs, ac.getCar(b).bestLapTimeMs
  local timedA, timedB = bestA > 0, bestB > 0
  if timedA and timedB and bestA ~= bestB then return bestA < bestB end
  if timedA ~= timedB then return timedA end
  return a < b
end

local function clockText(ms)
  local seconds = math.max(0, math.floor(ms / 1000))
  local hours = math.floor(seconds / 3600)
  local minutes = math.floor(seconds / 60) % 60
  if hours > 0 then return string.format('%d:%02d:%02d', hours, minutes, seconds % 60) end
  return string.format('%d:%02d', minutes, seconds % 60)
end

local function refreshSession(sim)
  local session = state.session
  local names = SESSION_NAMES[sim.raceSessionType] or SESSION_NAMES[ac.SessionType.Practice]
  session.type, session.title = names[1], names[2]
  session.isRace = sim.raceSessionType == ac.SessionType.Race
  session.flag = FLAG_NAMES[sim.raceFlagType]
  session.timeLeftMs = sim.sessionTimeLeft

  local info = ac.getSession(sim.currentSessionIndex)
  local timed = info ~= nil and info.isTimedRace
  session.totalLaps = (info ~= nil and session.isRace and not timed) and info.laps or 0

  local focus = ac.getCar(state.focus)
  if session.isRace and session.totalLaps > 0 and focus then
    session.progress = string.format('Lap %d / %d', math.min(focus.lapCount + 1, session.totalLaps), session.totalLaps)
  elseif sim.sessionTimeLeft > 0 then
    session.progress = clockText(sim.sessionTimeLeft)
  else
    session.progress = ''
  end
end

local function refreshOrder(sim)
  local cars, order = state.cars, state.order
  local count = 0
  for index = 0, sim.carsCount - 1 do
    local car = ac.getCar(index)
    if car and car.isConnected then
      count = count + 1
      cars[count] = index
      order[count] = index
    end
  end
  for k = #cars, count + 1, -1 do
    cars[k] = nil
    order[k] = nil
  end

  table.sort(order, state.session.isRace and byRace or byBestLap)
  local fastest = 0
  for position, index in ipairs(order) do
    state.positionOf[index] = position
    local best = ac.getCar(index).bestLapTimeMs
    if best > 0 and (fastest == 0 or best < fastest) then fastest = best end
  end
  state.fastestMs = fastest
end

-- ---------------------------------------------------------------------------

local TRACK_INTERVAL = 1 / 60
local ORDER_INTERVAL = 0.25
local INFO_INTERVAL = 3

local sinceTrack, sinceOrder, sinceInfo = 1, 1, 10
local lastSession = -1
local lastDrawnFrame = -1000

--- Every overlay calls this when it draws, so the work below stops when
--- nothing is on screen.
function state.touch()
  lastDrawnFrame = ac.getSim().frame
end

function state.update(dt)
  local sim = ac.getSim()
  state.clock = state.clock + sim.dt
  state.focus = sim.focusedCar >= 0 and sim.focusedCar or 0
  if sim.frame - lastDrawnFrame > 120 then return end

  if sim.currentSessionIndex ~= lastSession then
    lastSession = sim.currentSessionIndex
    tracks = {}
    sinceOrder, sinceInfo = 1, 10
  end

  sinceInfo = sinceInfo + dt
  if sinceInfo >= INFO_INTERVAL or knownCount ~= sim.carsCount then
    sinceInfo = 0
    refreshInfo(sim)
  end

  sinceOrder = sinceOrder + dt
  if sinceOrder >= ORDER_INTERVAL then
    sinceOrder = 0
    refreshSession(sim)
    refreshOrder(sim)
  end

  sinceTrack = sinceTrack + sim.dt
  if sinceTrack >= TRACK_INTERVAL then
    sinceTrack = 0
    for _, index in ipairs(state.cars) do
      -- The list is refreshed a few times a second: a car in it may have just gone.
      local car = ac.getCar(index)
      if car then trackCar(index, car.splinePosition, state.clock) end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Text.

--- 1:52.504, or a dash when there is no time.
function state.lapText(ms)
  if not (ms > 0) then return '' end
  local total = math.floor(ms + 0.5)
  return string.format('%d:%02d.%03d', math.floor(total / 60000), math.floor(total / 1000) % 60, total % 1000)
end

--- 0:43.4 for a lap in progress.
function state.runningLapText(ms)
  if not (ms > 0) then return '0:00.0' end
  return string.format('%d:%02d.%d', math.floor(ms / 60000), math.floor(ms / 1000) % 60, math.floor(ms / 100) % 10)
end

return state
