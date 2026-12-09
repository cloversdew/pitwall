-- Track map: the circuit from above with every car on it, numbered by
-- position. The outline comes from the track's own racing line, so it is
-- there from the first metre.
--
-- Seen from above, the world's +x points right and +z points down, which is
-- how a screen counts too: no flipping needed.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local SIZE = 240
local MARGIN = 20 -- room for the car dots at the edges
local DOT = 8
local FOCUS_DOT = 10

local background = draw.rgb(72, 74, 80, 0.62)
local roadEdge = draw.rgb(255, 255, 255, 0.9)
local road = draw.rgb(23, 24, 27)
local dotEdge = draw.rgb(16, 19, 26)
local dotText = draw.rgb(16, 19, 26)

local outline = nil -- { xs = {}, ys = {}, count = n, closed = bool } in design pixels
local outlineFor = nil
local minX, minZ, mapScale, offsetX, offsetY = 0, 0, 1, 0, 0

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

return function(dt, settings)
  state.touch()
  local trackId = ac.getTrackFullID('/')
  if outlineFor ~= trackId then
    outlineFor = trackId
    buildOutline()
  end

  draw.begin(settings.scale, SIZE, SIZE)
  theme.panelBox(SIZE, SIZE, background)
  if not outline then
    draw.text('No map for this track', 13, 0, 0, SIZE, SIZE, draw.CENTER, theme.dim, draw.fonts.regular)
    return
  end

  strokeOutline(roadEdge, 8)
  strokeOutline(road, 6)

  -- Last place first, so the leaders end up on top; the watched car over all.
  for position = #state.order, 1, -1 do
    local index = state.order[position]
    if index ~= state.focus then drawCar(index, false) end
  end
  drawCar(state.focus, true)
end
