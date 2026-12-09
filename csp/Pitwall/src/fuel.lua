-- Fuel: what a lap costs, how far the tank goes, and whether it reaches the
-- flag.
--
-- A lap counts towards the average only if it was driven start to finish on
-- track: laps with a pit visit or a refuel say nothing about normal use.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH, HEIGHT = 340, 168
local HEADER = theme.headerHeight
local WINDOW = 5 -- laps averaged
local REFUEL_STEP = 0.3 -- a rise of more than this between two samples is a refuel (litres)
local MIN_ESTIMATE_DISTANCE = 0.25 -- share of a lap to cover before a first-lap estimate
local REFRESH = 0.1

local tracker = {}

local function reset()
  tracker.car = nil
  tracker.lapCount = nil
  tracker.lapStartFuel = nil -- nil until a line crossing
  tracker.tainted = false
  tracker.prevFuel = nil
  tracker.prevSpline = nil
  tracker.laps = {} -- litres used on recent clean laps, oldest first
  tracker.travelled = 0 -- laps driven since tracking began, from track position alone
  tracker.first = nil -- { fuel, travelled } the early estimate is measured from
  tracker.beforeLine = false -- on the grid behind the start line
end
reset()

local view = { available = false }

local function lapsToGo(car)
  local session = state.session
  if not session.isRace then return nil end
  local spline = state.wrapForward(car.splinePosition)
  if session.totalLaps > 0 then
    local done = car.lapCount + spline - (tracker.beforeLine and 1 or 0)
    return math.max(0, session.totalLaps - done)
  end
  -- Timed race: the lap in progress when the clock runs out is completed.
  local reference = car.bestLapTimeMs > 0 and car.bestLapTimeMs or car.previousLapTimeMs
  if session.timeLeftMs > 0 and reference > 0 then
    return math.max(0, math.ceil(spline + session.timeLeftMs / reference) - spline)
  end
  return nil
end

local function track()
  local car = ac.getCar(state.focus)
  if not car or not (car.maxFuel > 0) then
    reset()
    view.available = false
    return
  end
  local fuel, spline = car.fuel, state.wrapForward(car.splinePosition)
  local inPits = car.isInPitlane or car.isInPit

  -- Another car, or the lap counter went back (session restart): start over.
  if car.index ~= tracker.car or (tracker.lapCount and car.lapCount < tracker.lapCount) then
    reset()
    tracker.car = car.index
  end

  if tracker.prevSpline then
    local moved = state.wrapForward(spline - tracker.prevSpline)
    if moved < 0.5 then tracker.travelled = tracker.travelled + moved end
  end
  if not tracker.first then
    tracker.first = { fuel = fuel, travelled = tracker.travelled }
    tracker.beforeLine = car.lapCount == 0 and spline > 0.5
  end

  local refuelled = tracker.prevFuel ~= nil and fuel > tracker.prevFuel + REFUEL_STEP
  if tracker.beforeLine and tracker.prevSpline and tracker.prevSpline > 0.8 and spline < 0.2 then
    -- Crossing the line at the start: the game does not count it, but lap 1 begins here.
    tracker.beforeLine = false
    tracker.lapStartFuel = fuel
    tracker.tainted = false
  end
  if refuelled then tracker.first = { fuel = fuel, travelled = tracker.travelled } end
  if refuelled or inPits then tracker.tainted = true end

  if tracker.lapCount and car.lapCount > tracker.lapCount then
    local used = tracker.lapStartFuel and tracker.lapStartFuel - fuel or 0
    if not tracker.tainted and used > 0 and car.lapCount == tracker.lapCount + 1 then
      table.insert(tracker.laps, used)
      if #tracker.laps > WINDOW then table.remove(tracker.laps, 1) end
    end
    tracker.lapStartFuel = fuel
    tracker.tainted = inPits
  end
  tracker.lapCount = car.lapCount
  tracker.prevFuel = fuel
  tracker.prevSpline = spline

  -- The view.
  local perLap, estimated = nil, false
  if #tracker.laps > 0 then
    local sum = 0
    for _, used in ipairs(tracker.laps) do sum = sum + used end
    perLap = sum / #tracker.laps
  else
    local covered = tracker.travelled - tracker.first.travelled
    local used = tracker.first.fuel - fuel
    if covered >= MIN_ESTIMATE_DISTANCE and used > 0 then
      perLap, estimated = used / covered, true
    end
  end
  local toGo = lapsToGo(car)
  local toFinish = (perLap and toGo) and perLap * toGo or nil

  view.available = true
  view.share = math.max(0, math.min(1, fuel / car.maxFuel))
  view.now = string.format('%.1f', fuel)
  view.max = string.format('%.0f L', car.maxFuel)
  view.perLap = perLap and string.format('%.2f', perLap) or '-'
  view.estimated = estimated
  view.last = #tracker.laps > 0 and string.format('%.2f', tracker.laps[#tracker.laps]) or '-'
  view.lapsLeft = perLap and string.format('%.1f', fuel / perLap) or '-'
  view.toGo = toGo and string.format('%.1f', toGo) or '-'
  if toFinish then
    local margin = fuel - toFinish
    view.ok = margin >= 0
    view.verdict = margin >= 0 and string.format('Enough to finish, %.1f L spare', margin)
      or string.format('Add %.1f L to finish', -margin)
  else
    view.ok = nil
    view.verdict = perLap and 'No race distance to plan for' or 'Drive a lap to measure fuel use'
  end
end

local overlay = {}
local since = 1

--- Runs whether or not the overlay is shown, so laps are not missed.
function overlay.update(dt)
  since = since + dt
  if since >= REFRESH then
    since = 0
    track()
  end
end

local function figure(column, label, value, isEstimate)
  local x = 12 + (column - 1) * 80
  draw.text(label, 11, x, 88, x + 76, 104, draw.LEFT, theme.dim, draw.fonts.regular)
  if isEstimate then
    draw.figures(value, 18, x, 104, x + 76, 128, draw.LEFT, theme.dim, draw.fonts.regular)
  else
    draw.figures(value, 18, x, 104, x + 76, 128, draw.LEFT, theme.text, draw.fonts.semi)
  end
end

function overlay.draw(dt, settings)
  state.touch()
  draw.begin(settings.scale, WIDTH, HEIGHT)
  theme.panelBox(WIDTH, HEIGHT)
  theme.header(WIDTH, 'Fuel')
  if not view.available then
    draw.text('No fuel data for this car', 13, 0, HEADER, WIDTH, HEIGHT, draw.CENTER, theme.dim, draw.fonts.regular)
    return
  end

  -- The tank: a level bar, what is in it at the left and what it holds at the right.
  draw.rect(12, 44, WIDTH - 12, 52, theme.cell, 2)
  if view.share > 0 then draw.rect(12, 44, 12 + (WIDTH - 24) * view.share, 52, theme.gauge, 2) end
  local after = draw.figures(view.now, 15, 12, 56, 200, 76, draw.LEFT, theme.text, draw.fonts.semi)
  draw.text('L', 13, after + 3, 56, after + 20, 76, draw.LEFT, theme.dim, draw.fonts.regular)
  draw.text(view.max, 13, WIDTH - 100, 56, WIDTH - 12, 76, draw.RIGHT, theme.dim, draw.fonts.regular)

  draw.rect(1, 84, WIDTH - 1, 136, theme.row)
  draw.line(1, 84, WIDTH - 1, 84, theme.line, 1)
  draw.line(1, 136, WIDTH - 1, 136, theme.line, 1)
  figure(1, 'Per lap', view.perLap, view.estimated)
  figure(2, 'Last lap', view.last, false)
  figure(3, 'Laps left', view.lapsLeft, view.estimated)
  figure(4, 'Laps to go', view.toGo, false)

  local color = theme.dim
  if view.ok == true then color = theme.throttle elseif view.ok == false then color = theme.brake end
  draw.text(view.verdict, 13, 12, 136, WIDTH - 12, HEIGHT, draw.LEFT, color, draw.fonts.regular)
end

return overlay
