-- Standings: the classification with the gap to the leader, best and last
-- laps. When the field does not fit: the leaders, then the cars around you.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH = 612
local HEADER = theme.headerHeight
local HEAD = 24 -- the line of column names
local ROW = 28
local PAD = 4
local POSITION = 36 -- width of the cell with the position
local TIMING = 380 -- where the block of times begins
local LEADERS_KEPT = 3
local SEPARATION = 8
local REFRESH = 0.5

local rows = {}
local rowCount = 0
local since = 1

--- Time or whole laps behind the race leader.
local function raceGap(car, leader, trackLength)
  if car.index == leader.index then return '', false end
  local d = state.wrapForward(leader.splinePosition - car.splinePosition)
  -- Rounding absorbs the first lap, where the game's lap counter is 0 for
  -- every car on both sides of the start line.
  local laps = math.max(0, math.floor(state.distance(leader) - state.distance(car) - d + 0.5))
  if laps >= 1 then return string.format('+%d lap%s', laps, laps > 1 and 's' or ''), false end

  local measured = state.timeSince(leader.index, car.splinePosition, state.clock)
  if measured then return string.format('+%.1f', measured), false end
  if not (trackLength > 0) then return '', true end
  return string.format('+%.1f', d * trackLength / math.max(car.speedMs, 20)), true
end

local function fillRow(slot, position, focusIndex, leader, trackLength)
  local index = state.order[position]
  local car = ac.getCar(index)
  local row = rows[slot]
  if not row then
    row = {}
    rows[slot] = row
  end
  local info = state.info[index] or {}
  row.position = tostring(position)
  row.name = draw.fit(info.name or '', 15, 170, draw.fonts.semi)
  row.model = draw.fit(info.model or '', 13, 126, draw.fonts.regular)
  row.tint = info.tint or 1
  row.isFocus = index == focusIndex
  row.inPit = car.isInPitlane or car.isInPit
  row.best = state.lapText(car.bestLapTimeMs)
  row.last = state.lapText(car.previousLapTimeMs)
  row.isFastest = state.fastestMs > 0 and car.bestLapTimeMs == state.fastestMs
  row.separated = false
  row.estimated = false

  if state.session.isRace then
    row.gap, row.estimated = raceGap(car, leader, trackLength)
  elseif car.bestLapTimeMs > state.fastestMs and state.fastestMs > 0 then
    row.gap = string.format('+%.3f', (car.bestLapTimeMs - state.fastestMs) / 1000)
  else
    row.gap = ''
  end
  return row
end

local function rebuild(settings)
  rowCount = 0
  local total = #state.order
  if total == 0 then return end
  -- The order is a moment old: if a car in it has just gone, wait for the next one.
  for position = 1, total do
    if not ac.getCar(state.order[position]) then return end
  end
  local leader = ac.getCar(state.order[1])
  local trackLength = ac.getSim().trackLengthM
  local focusPosition = state.positionOf[state.focus] or 1
  local limit = math.max(1, math.floor(settings.standingsRows))

  local function add(position)
    rowCount = rowCount + 1
    return fillRow(rowCount, position, state.focus, leader, trackLength)
  end

  if total <= limit then
    for position = 1, total do add(position) end
    return
  end

  local kept = limit > LEADERS_KEPT + 2 and LEADERS_KEPT or math.min(1, limit - 1)
  local window = limit - kept
  if focusPosition <= limit - math.floor(window / 2) then
    for position = 1, limit do add(position) end
    return
  end
  -- 1-based start of the window around the watched car.
  local start = math.min(math.max(kept + 1, focusPosition - math.floor((window - 1) / 2)), total - window + 1)
  for position = 1, kept do add(position) end
  for position = start, start + window - 1 do
    local row = add(position)
    if position == start and start > kept + 1 then row.separated = true end
  end
end

local function drawRow(row, y, isLast)
  local x1, x2 = PAD, WIDTH - PAD
  local y2 = y + ROW
  local dimmed = row.inPit and 0.45 or 1
  local text = dimmed < 1 and draw.alpha(theme.text, dimmed) or theme.text
  local quiet = row.isFocus and draw.alpha(theme.text, 0.75 * dimmed) or draw.alpha(theme.dim, dimmed)

  if row.isFocus then
    theme.playerRow(x1, y, x2, y2)
    draw.rect(x1, y, x1 + POSITION, y2, theme.shade)
    draw.rect(TIMING, y, x2, y2, theme.shadeLight)
  else
    draw.rect(x1, y, x2, y2, theme.row)
    draw.rect(x1, y, x1 + POSITION, y2, theme.cell)
    draw.rect(TIMING, y, x2, y2, theme.timing)
  end
  -- The fastest lap of the session stands out on a dark cell.
  if row.isFastest then draw.rect(444, y, 524, y2, theme.cell) end
  if not isLast then draw.line(x1, y2 - 0.5, x2, y2 - 0.5, theme.line, 1) end

  draw.text(row.position, 13, x1, y, x1 + POSITION, y2, draw.CENTER, text, draw.fonts.semi)
  theme.mark(52, y + ROW / 2, 16, theme.tints[row.tint])
  draw.text(row.name, 15, 64, y, 236, y2, draw.LEFT, text, draw.fonts.semi)
  draw.text(row.model, 13, 244, y, 372, y2, draw.LEFT, quiet, draw.fonts.regular)

  if row.estimated then
    draw.figures(row.gap, 13, TIMING, y, 440, y2, draw.RIGHT, draw.alpha(theme.dim, dimmed), draw.fonts.regular)
  else
    draw.figures(row.gap, 13, TIMING, y, 440, y2, draw.RIGHT, text, draw.fonts.semi)
  end
  draw.figures(row.best, 13, 448, y, 520, y2, draw.RIGHT, row.isFastest and theme.fastest or text, draw.fonts.regular)
  if row.inPit then
    draw.text('Pit', 13, 528, y, 600, y2, draw.RIGHT, theme.accent, draw.fonts.semi)
  else
    draw.figures(row.last, 13, 528, y, 600, y2, draw.RIGHT, text, draw.fonts.regular)
  end
end

return function(dt, settings)
  state.touch()
  since = since + dt
  if since >= REFRESH then
    since = 0
    rebuild(settings)
  end

  local height = HEADER + HEAD + PAD + (rowCount == 0 and ROW or 0)
  for slot = 1, rowCount do
    height = height + ROW + (rows[slot].separated and SEPARATION or 0)
  end
  draw.begin(settings.scale, WIDTH, height)
  theme.panelBox(WIDTH, height)
  theme.header(WIDTH, state.session.title, state.session.progress)

  local y = HEADER
  draw.text('Driver', 11, 64, y, 236, y + HEAD, draw.LEFT, theme.dim, draw.fonts.regular)
  draw.text('Car', 11, 244, y, 372, y + HEAD, draw.LEFT, theme.dim, draw.fonts.regular)
  draw.text('Gap', 11, TIMING, y, 440, y + HEAD, draw.RIGHT, theme.dim, draw.fonts.regular)
  draw.text('Best', 11, 448, y, 520, y + HEAD, draw.RIGHT, theme.dim, draw.fonts.regular)
  draw.text('Last', 11, 528, y, 600, y + HEAD, draw.RIGHT, theme.dim, draw.fonts.regular)

  y = y + HEAD
  if rowCount == 0 then
    draw.text('No cars in the session', 13, PAD, y, WIDTH - PAD, y + ROW, draw.CENTER, theme.dim)
  end
  for slot = 1, rowCount do
    local row = rows[slot]
    if row.separated then y = y + SEPARATION end
    drawRow(row, y, slot == rowCount)
    y = y + ROW
  end
end
