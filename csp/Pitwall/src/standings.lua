-- Standings: the classification with the gap to the leader, best and last
-- laps. When the field does not fit: the leaders, then the cars around you.
-- The classic style is here, the others are in standingsstyles.lua.

local draw = require('draw')
local theme = require('theme')
local state = require('state')
local styles = require('standingsstyles')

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

-- In the order of overlay.NAMES, the classic one first. The setting is kept
-- as a number, so a new style goes at the end.
local STYLES = { false, styles.tower, styles.slanted, styles.floating, styles.open, styles.bars }
local shownStyle = nil -- the one the rows were made for

--- The first three letters of the last name, as on television. Capitals of
--- the accented letters of western Europe lie 32 below the small ones.
local function shortName(name)
  local function letters(text)
    local out, count = '', 0
    for letter in text:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
      if #letter > 1 or letter:match('%w') then
        out, count = out .. letter, count + 1
        if count == 3 then break end
      end
    end
    return out, count
  end
  local short, count = letters(name:match('(%S+)%s*$') or '')
  if count < 3 then
    local whole, more = letters(name)
    if more > count then short = whole end
  end
  return (short:upper():gsub('\195([\160-\182\184-\190])', function(byte) return '\195' .. string.char(byte:byte() - 32) end))
end

--- Time or whole laps behind the race leader, or any other car ahead: the
--- text, whether it is an estimate, and the seconds.
local function raceGap(car, leader, trackLength)
  if car.index == leader.index then return '', false end
  local d = state.wrapForward(leader.splinePosition - car.splinePosition)
  -- Rounding absorbs the first lap, where the game's lap counter is 0 for
  -- every car on both sides of the start line.
  local laps = math.max(0, math.floor(state.distance(leader) - state.distance(car) - d + 0.5))
  if laps >= 1 then return string.format('+%d lap%s', laps, laps > 1 and 's' or ''), false end

  local measured = state.timeSince(leader.index, car.splinePosition, state.clock)
  if measured then return string.format('+%.1f', measured), false, measured end
  if not (trackLength > 0) then return '', true end
  local seconds = d * trackLength / math.max(car.speedMs, 20)
  return string.format('+%.1f', seconds), true, seconds
end

--- The gap from a car to the one just ahead of it, without the plus.
local function between(front, back, trackLength)
  if not front or not back then return '' end
  if state.session.isRace then return (raceGap(back, front, trackLength):gsub('^%+', ''):gsub(' laps?$', 'L')) end
  if front.bestLapTimeMs <= 0 or back.bestLapTimeMs <= 0 then return '' end
  return string.format('%.1f', (back.bestLapTimeMs - front.bestLapTimeMs) / 1000)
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
  local fit = shownStyle and shownStyle.name
  row.index = index
  row.name = draw.fit(info.name or '', fit and fit[1] or 15, fit and fit[2] or 170, draw.fonts.semi)
  if row.codeOf ~= info.name then row.codeOf, row.code = info.name, shortName(info.name or '') end
  row.model = draw.fit(info.model or '', 13, 126, draw.fonts.regular)
  row.tint = info.tint or 1
  row.isFocus = index == focusIndex
  row.inPit = car.isInPitlane or car.isInPit
  row.best = state.lapText(car.bestLapTimeMs)
  row.last = state.lapText(car.previousLapTimeMs)
  row.isFastest = state.fastestMs > 0 and car.bestLapTimeMs == state.fastestMs
  row.separated = false
  row.estimated = false
  row.seconds = nil
  row.lead = state.session.isRace and position == 1 and 'Leader' or row.best

  if state.session.isRace then
    row.gap, row.estimated, row.seconds = raceGap(car, leader, trackLength)
  elseif car.bestLapTimeMs > state.fastestMs and state.fastestMs > 0 then
    row.seconds = (car.bestLapTimeMs - state.fastestMs) / 1000
    row.gap = string.format('+%.3f', row.seconds)
  else
    row.gap = ''
  end
  if row.isFocus and shownStyle == styles.open then
    local front, back = state.order[position - 1], state.order[position + 1]
    row.ahead = between(front and ac.getCar(front), car, trackLength)
    row.behind = between(car, back and ac.getCar(back), trackLength)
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

local overlay = {}
overlay.NAMES = { 'Classic', 'Tower', 'Slanted', 'Floating', 'Your row opens', 'Gap bars' }

function overlay.draw(dt, settings)
  state.touch()
  local style = STYLES[settings.standingsStyle] or false
  since = since + dt
  if since >= REFRESH or style ~= shownStyle then
    since, shownStyle = 0, style
    rebuild(settings)
  end
  if style then return styles.show(style, rows, rowCount, dt, settings.scale) end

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

return overlay
