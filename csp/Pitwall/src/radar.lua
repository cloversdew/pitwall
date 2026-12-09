-- Radar: the cars within about two car lengths, drawn around yours, with a
-- red edge on the side where one is alongside. Nothing when nobody is near.
--
-- Seen from above, the world's +x points right and +z points down, so a car
-- heading along (hx, hz) has its right-hand side along (-hz, hx).

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH, HEIGHT = 160, 216
local RANGE_AHEAD = 12 -- metres shown ahead of and behind your car
local RANGE_SIDE = 9 -- metres shown to each side
local PX = WIDTH / (RANGE_SIDE * 2) -- design pixels per metre
local HALF_LENGTH, HALF_WIDTH = 2.35, 0.95 -- every car is drawn as the same box
local ALONGSIDE_LENGTH = 4.7
local ALONGSIDE_SIDE = 5.5
local SAME_LANE = 1.0

local guide = draw.rgb(255, 255, 255, 0.08)
local other = draw.rgb(233, 235, 239)

--- A car-sized box at (side, ahead) metres from the middle, turned by the
--- heading (cos, sin) relative to straight up.
local function carBox(side, ahead, cos, sin, color)
  local cx, cy = WIDTH / 2 + side * PX, HEIGHT / 2 - ahead * PX
  local lx, ly = sin * HALF_LENGTH * PX, -cos * HALF_LENGTH * PX -- towards the nose
  local wx, wy = cos * HALF_WIDTH * PX, sin * HALF_WIDTH * PX -- towards the right side
  draw.quad(
    cx + lx - wx, cy + ly - wy,
    cx + lx + wx, cy + ly + wy,
    cx - lx + wx, cy - ly + wy,
    cx - lx - wx, cy - ly - wy,
    color)
end

return function(dt, settings)
  state.touch()
  local focus = ac.getCar(state.focus)
  if not focus then return end
  draw.begin(settings.scale, WIDTH, HEIGHT)

  -- Your heading on the ground.
  local hx, hz = focus.look.x, focus.look.z
  local length = math.sqrt(hx * hx + hz * hz)
  if length < 0.001 then return end
  hx, hz = hx / length, hz / length

  local near, left, right = 0, false, false
  for _, index in ipairs(state.cars) do
    local car = ac.getCar(index)
    -- Cars parked in their pit box are scenery, not traffic.
    if car and index ~= focus.index and not car.isInPit then
      local dx, dz = car.position.x - focus.position.x, car.position.z - focus.position.z
      local ahead = dx * hx + dz * hz
      local side = -dx * hz + dz * hx
      if math.abs(ahead) <= RANGE_AHEAD and math.abs(side) <= RANGE_SIDE then
        if near == 0 then
          theme.panelBox(WIDTH, HEIGHT)
          draw.line(0, HEIGHT / 2, WIDTH, HEIGHT / 2, guide, 1)
          draw.line(WIDTH / 2, 0, WIDTH / 2, HEIGHT, guide, 1)
        end
        near = near + 1
        local alongside = math.abs(ahead) < ALONGSIDE_LENGTH and math.abs(side) >= SAME_LANE
          and math.abs(side) <= ALONGSIDE_SIDE
        if alongside and side > 0 then right = true end
        if alongside and side < 0 then left = true end

        -- Their heading in your frame: cos along your nose, sin towards your right.
        local ox, oz = car.look.x, car.look.z
        local cos = ox * hx + oz * hz
        local sin = -ox * hz + oz * hx
        carBox(side, ahead, cos, sin, alongside and theme.brake or other)
      end
    end
  end

  if near == 0 then
    -- Nobody near: stay out of the way, but show where the radar is when the
    -- mouse is over it so it can be moved.
    if ui.windowHovered() then theme.placeholder(WIDTH, HEIGHT, 'Radar') end
    return
  end

  carBox(0, 0, 1, 0, theme.accent)
  if left then draw.rect(0, 0, 8, HEIGHT, theme.brake, theme.radius, ui.CornerFlags.Left) end
  if right then draw.rect(WIDTH - 8, 0, WIDTH, HEIGHT, theme.brake, theme.radius, ui.CornerFlags.Right) end
  draw.frame(0, 0, WIDTH, HEIGHT, theme.panelEdge, theme.radius, 1)
end
