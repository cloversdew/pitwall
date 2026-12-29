-- Track map: the circuit from above with every car on it, numbered by
-- position. The outline comes from the track's own racing line, so it is
-- there from the first metre. The turns are numbered along it, and a line
-- under it says which corner comes next and how far off it is.
--
-- Seen from above, the world's +x points right and +z points down, which is
-- how a screen counts too: no flipping needed.

local draw = require('draw')
local theme = require('theme')
local state = require('state')
local corners = require('corners')

local SIZE = 240
local MARGIN = 26 -- room for the car dots and turn numbers at the edges
local STRIP = 32 -- the line with the next corner
local MOST_NUMBERS = 32 -- a hill climb with 180 turns would be all numbers
local DOT = 8
local FOCUS_DOT = 10

local background = draw.rgb(34, 36, 42, 0.86)
local roadEdge = draw.rgb(255, 255, 255, 0.9)
local road = draw.rgb(23, 24, 27)
local dotEdge = draw.rgb(16, 19, 26)
local dotText = draw.rgb(16, 19, 26)
local numberColor = draw.rgb(214, 217, 223)
local stripColor = draw.rgb(8, 9, 11, 0.55)

local outline = nil -- { xs = {}, ys = {}, count = n, closed = bool } in design pixels
local outlineFor = nil
local minX, minZ, mapScale, offsetX, offsetY = 0, 0, 1, 0, 0
local numbers = {} -- where the turn numbers go: { x, y, corner }

local function buildOutline()
  local sim = ac.getSim()
  outline = nil
  if not ac.hasTrackSpline() then return end

  local count = math.floor(math.min(360, math.max(120, sim.trackLengthM / 12)))
  local xs, zs = {}, {}
  local maxX, maxZ = -math.huge, -math.huge
  minX, minZ = math.huge, math.huge
  for k = 1, count do
    local point = ac.trackProgressToWorldCoordinate((k - 1) / count)
    xs[k], zs[k] = point.x, point.z
    minX, maxX = math.min(minX, point.x), math.max(maxX, point.x)
    minZ, maxZ = math.min(minZ, point.z), math.max(maxZ, point.z)
  end

  local spanX, spanZ = math.max(maxX - minX, 1), math.max(maxZ - minZ, 1)
  local room = SIZE - MARGIN * 2
  mapScale = math.min(room / spanX, room / spanZ)
  offsetX = (SIZE - spanX * mapScale) / 2
  offsetY = (SIZE - spanZ * mapScale) / 2
  for k = 1, count do
    xs[k] = offsetX + (xs[k] - minX) * mapScale
    zs[k] = offsetY + (zs[k] - minZ) * mapScale
  end
  outline = { xs = xs, ys = zs, count = count, closed = not sim.isTrackOpen }
end

--- Finds every turn number a place beside the road: on the outside of the
--- turn if it is free there, else on the inside or a touch further off. One
--- that fits nowhere is left out rather than drawn over another.
local function placeNumbers()
  numbers = {}
  local list = corners.all()
  if not outline or #list > MOST_NUMBERS then return end
  local xs, ys, count = outline.xs, outline.ys, outline.count

  local function free(x, y, half)
    if x - half < 4 or x + half > SIZE - 4 or y < 9 or y > SIZE - 9 then return false end
    for k = 1, count do
      if math.abs(xs[k] - x) < half + 5 and math.abs(ys[k] - y) < 10 then return false end
    end
    for _, other in ipairs(numbers) do
      if math.abs(other.x - x) < half + other.half + 1 and math.abs(other.y - y) < 11 then return false end
    end
    return true
  end

  for _, corner in ipairs(list) do
    if corner.number then
      local half = #corner.label * 3.6
      local k = math.floor(corner.at * count + 0.5) % count + 1
      local before, after = (k - 4) % count + 1, (k + 2) % count + 1
      local x, y = xs[k], ys[k]
      local dx, dy = xs[after] - xs[before], ys[after] - ys[before]
      local long = math.max(0.01, math.sqrt(dx * dx + dy * dy))
      local outX, outY = -dy / long, dx / long
      -- The middle of a straight line across the turn lies on its inside.
      if ((xs[before] + xs[after]) / 2 - x) * outX + ((ys[before] + ys[after]) / 2 - y) * outY > 0 then outX, outY = -outX, -outY end
      for _, away in ipairs({ 13, -13, 17, -17 }) do
        local px, py = x + outX * away, y + outY * away
        if free(px, py, half) then
          numbers[#numbers + 1] = { x = px, y = py, half = half, corner = corner }
          break
        end
      end
    end
  end
end

local function strokeOutline(color, thickness)
  local xs, ys = outline.xs, outline.ys
  for k = 1, outline.count do draw.point(xs[k], ys[k]) end
  draw.stroke(color, outline.closed, thickness)
end

local function drawCar(index, isFocus)
  local car = ac.getCar(index)
  if not car or car.isHidingLabels then return end
  local x = offsetX + (car.position.x - minX) * mapScale
  local y = offsetY + (car.position.z - minZ) * mapScale
  local info = state.info[index]
  local color = theme.tints[info and info.tint or 1]
  local inPit = car.isInPit or car.isInPitlane
  if inPit then color = draw.alpha(color, 0.45) end
  local radius = isFocus and FOCUS_DOT or DOT

  draw.disc(x, y, radius, color, 18)
  if isFocus then
    draw.ring(x, y, radius, theme.text, 2, 24)
  else
    draw.ring(x, y, radius, dotEdge, 1, 18)
  end
  draw.text(tostring(state.positionOf[index] or ''), 11, x - radius, y - radius, x + radius, y + radius,
    draw.CENTER, dotText, draw.fonts.semi)
end

--- The corner coming up: its number, its name and the metres to it.
local function drawNext(corner, distance)
  draw.gradient(1, SIZE, SIZE - 1, SIZE + STRIP - 1, stripColor, stripColor, theme.radius - 1, ui.CornerFlags.Bottom)
  draw.line(1, SIZE, SIZE - 1, SIZE, theme.line, 1)
  if not corner then return end
  local y2, left = SIZE + STRIP, 12
  if corner.number then
    draw.text(corner.label, 15, 8, SIZE, 36, y2, draw.CENTER, theme.accent, draw.fonts.semi)
    left = 40
  end
  draw.text(draw.fit(corner.name, 13, SIZE - 60 - left, draw.fonts.semi), 13, left, SIZE, SIZE - 58, y2, draw.LEFT, theme.text,
    draw.fonts.semi)
  local far = distance >= 1000 and string.format('%.1f km', distance / 1000) or string.format('%d m', math.floor(distance / 10 + 0.5) * 10)
  draw.text(far, 13, SIZE - 62, SIZE, SIZE - 12, y2, draw.RIGHT, theme.dim, draw.fonts.regular)
end

return function(dt, settings)
  state.touch()
  local trackId = ac.getTrackFullID('/')
  if outlineFor ~= trackId then
    outlineFor = trackId
    buildOutline()
    placeNumbers()
  end

  local car = ac.getCar(state.focus)
  local showsNext = settings.mapCorner and outline ~= nil and #corners.all() > 0
  local height = SIZE + (showsNext and STRIP or 0)
  local upcoming, distance
  if car and #corners.all() > 0 then upcoming, distance = corners.next(car.splinePosition) end

  draw.begin(settings.scale, SIZE, height)
  theme.panelBox(SIZE, height, background)
  if not outline then
    draw.text('No map for this track', 13, 0, 0, SIZE, SIZE, draw.CENTER, theme.dim, draw.fonts.regular)
    return
  end

  strokeOutline(roadEdge, 8)
  strokeOutline(road, 6)
  if settings.mapNumbers then
    for _, number in ipairs(numbers) do
      local isNext = number.corner == upcoming
      draw.text(number.corner.label, 11, number.x - 12, number.y - 7, number.x + 12, number.y + 7, draw.CENTER,
        isNext and theme.accent or numberColor, isNext and draw.fonts.semi or draw.fonts.regular)
    end
  end
  if showsNext then drawNext(upcoming, distance) end

  -- Last place first, so the leaders end up on top; the watched car over all.
  for position = #state.order, 1, -1 do
    local index = state.order[position]
    if index ~= state.focus then drawCar(index, false) end
  end
  drawCar(state.focus, true)
end
