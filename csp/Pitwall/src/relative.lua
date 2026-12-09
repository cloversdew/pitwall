-- Relative: the cars around you on the road, nearest in the middle, with
-- time gaps. Positive gap = ahead of you, negative = behind.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH = 512
local HEADER = theme.headerHeight
local ROW = 32
local PAD = 4
local POSITION = 36 -- width of the cell with the position
local REFRESH = 0.1 -- seconds between recalculations; the text would only flicker faster

local rows = {}
local rowCount = 0
local since = 1

local function fillRow(slot, car, d, focus, trackLength)
  local row = rows[slot]
  if not row then
    row = {}
    rows[slot] = row
  end
  local info = state.info[car.index] or {}
  local isFocus = car.index == focus.index
  row.position = tostring(state.positionOf[car.index] or '')
  row.name = draw.fit(info.name or '', 15, 158, draw.fonts.semi)
  row.model = draw.fit(info.model or '', 13, 122, draw.fonts.regular)
  row.tint = info.tint or 1
  row.isFocus = isFocus
  row.inPit = car.isInPitlane or car.isInPit
  row.lap = car.previousLapTimeMs > 0 and state.lapText(car.previousLapTimeMs) or ''
  row.lapDelta = 0
  row.estimated = false

  if isFocus then
    row.gap = '0.0'
    return
  end

  local gap, estimated = state.gapBetween(car, focus, d, trackLength)
  row.estimated = estimated
  row.gap = gap and string.format('%+.1f', gap) or ''

  if state.session.isRace then
    -- Whole laps this car is ahead (+) or behind (-) of you in the race. Lap
    -- counters cannot be trusted until everyone has crossed the line once,
    -- so a car "laps ahead" must also be classified ahead, and vice versa.
    local delta = math.floor(state.distance(car) - state.distance(focus) - d + 0.5)
    local carPos, focusPos = state.positionOf[car.index] or 0, state.positionOf[focus.index] or 0
    if (delta > 0 and carPos > focusPos) or (delta < 0 and carPos < focusPos) then delta = 0 end
    row.lapDelta = delta
  end
end

local ahead, behind = {}, {}
local function nearestFirstAhead(a, b) return a.d < b.d end
local function nearestFirstBehind(a, b) return a.d > b.d end

local function rebuild(settings)
  local focus = ac.getCar(state.focus)
  rowCount = 0
  if not focus then return end

  local aheadCount, behindCount = 0, 0
  for _, index in ipairs(state.cars) do
    local car = ac.getCar(index)
    -- A car parked in its pit box is not traffic.
    if car and index ~= focus.index and not car.isInPit then
      local d = state.relativeSpline(car.splinePosition, focus.splinePosition)
      if d > 0 then
        aheadCount = aheadCount + 1
        local item = ahead[aheadCount] or {}
        item.car, item.d = car, d
        ahead[aheadCount] = item
      else
        behindCount = behindCount + 1
        local item = behind[behindCount] or {}
        item.car, item.d = car, d
        behind[behindCount] = item
      end
    end
  end
  for k = #ahead, aheadCount + 1, -1 do ahead[k] = nil end
  for k = #behind, behindCount + 1, -1 do behind[k] = nil end
  table.sort(ahead, nearestFirstAhead)
  table.sort(behind, nearestFirstBehind)

  -- Rows one side cannot use go to the other.
  local wantAhead, wantBehind = settings.relativeAhead, settings.relativeBehind
  local showAhead = math.min(aheadCount, wantAhead + math.max(0, wantBehind - behindCount))
  local showBehind = math.min(behindCount, wantBehind + math.max(0, wantAhead - aheadCount))
  local trackLength = ac.getSim().trackLengthM

  for k = showAhead, 1, -1 do -- farthest ahead on top
    rowCount = rowCount + 1
    fillRow(rowCount, ahead[k].car, ahead[k].d, focus, trackLength)
  end
  rowCount = rowCount + 1
  fillRow(rowCount, focus, 0, focus, trackLength)
  for k = 1, showBehind do
    rowCount = rowCount + 1
    fillRow(rowCount, behind[k].car, behind[k].d, focus, trackLength)
  end
end

local function drawRow(row, y, isLast)
  local x1, x2 = PAD, WIDTH - PAD
  local y2 = y + ROW
  local dimmed = row.inPit and 0.45 or 1

  if row.isFocus then
    theme.playerRow(x1, y, x2, y2)
    draw.rect(x1, y, x1 + POSITION, y2, theme.shade)
  else
    draw.rect(x1, y, x2, y2, theme.row)
    draw.rect(x1, y, x1 + POSITION, y2, theme.cell)
  end
  if not isLast then draw.line(x1, y2 - 0.5, x2, y2 - 0.5, theme.line, 1) end

  local text = dimmed < 1 and draw.alpha(theme.text, dimmed) or theme.text
  local quiet = row.isFocus and draw.alpha(theme.text, 0.75 * dimmed) or draw.alpha(theme.dim, dimmed)
  draw.text(row.position, 13, x1, y, x1 + POSITION, y2, draw.CENTER, text, draw.fonts.semi)
  theme.mark(52, y + ROW / 2, 16, theme.tints[row.tint])

  local nameColor = text
  if row.lapDelta > 0 then nameColor = theme.aheadLap elseif row.lapDelta < 0 then nameColor = theme.behindLap end
  draw.text(row.name, 15, 64, y, 224, y2, draw.LEFT, nameColor, draw.fonts.semi)
  draw.text(row.model, 13, 232, y, 356, y2, draw.LEFT, quiet, draw.fonts.regular)

  if row.inPit then
    draw.text('Pit', 13, 364, y, 432, y2, draw.RIGHT, theme.accent, draw.fonts.semi)
  elseif row.lap ~= '' then
    draw.figures(row.lap, 13, 364, y, 432, y2, draw.RIGHT, quiet, draw.fonts.regular)
  end

  if row.estimated then
    draw.figures(row.gap, 15, 440, y, 496, y2, draw.RIGHT, draw.alpha(theme.dim, dimmed), draw.fonts.regular)
  else
    draw.figures(row.gap, 15, 440, y, 496, y2, draw.RIGHT, text, draw.fonts.semi)
  end
end

return function(dt, settings)
  state.touch()
  since = since + dt
  if since >= REFRESH then
    since = 0
    rebuild(settings)
  end

  local height = HEADER + PAD + math.max(rowCount, 1) * ROW + PAD
  draw.begin(settings.scale, WIDTH, height)
  theme.panelBox(WIDTH, height)
  theme.header(WIDTH, state.session.title, state.session.progress)
  local flag = state.session.flag and theme.flags[state.session.flag]
  if flag then draw.rect(1, HEADER - 4, WIDTH - 1, HEADER, flag) end

  if rowCount == 0 then
    draw.text('No car to show', 13, PAD, HEADER + PAD, WIDTH - PAD, HEADER + PAD + ROW, draw.CENTER, theme.dim)
  end
  for slot = 1, rowCount do
    drawRow(rows[slot], HEADER + PAD + (slot - 1) * ROW, slot == rowCount)
  end
end
