-- Input telemetry: gear, speed and the steering wheel, a graph of throttle
-- and brake, and a bar for each pedal with what it reads now.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH, HEIGHT = 468, 96
local TRACE_X, TRACE_Y, TRACE_W, TRACE_H = 184, 12, 188, 72
local SAMPLES = 240 -- four seconds at 60 a second
local SAMPLE_INTERVAL = 1 / 60
local BAR_X, BAR_W, BAR_GAP = 382, 22, 4 -- the first pedal bar, and from one to the next
local BAR_TOP, BAR_BOTTOM = 28, 84

local wheelColor = draw.rgb(183, 186, 193)
local barEdge = draw.rgb(255, 255, 255, 0.1)
local grid = draw.rgb(255, 255, 255, 0.08)
local rule = draw.rgb(255, 255, 255, 0.1)

-- Ring buffers of what the pedals did.
local throttle, brake = {}, {}
local head, filled = 0, 0
local sinceSample = 0
for k = 1, SAMPLES do throttle[k], brake[k] = 0, 0 end

--- Called every frame whether or not the overlay is drawn, so the trace has
--- no hole when it is switched on.
local function sample(car, dt)
  sinceSample = sinceSample + dt
  if sinceSample < SAMPLE_INTERVAL then return end
  sinceSample = math.min(sinceSample - SAMPLE_INTERVAL, SAMPLE_INTERVAL)
  head = head % SAMPLES + 1
  throttle[head], brake[head] = car.gas, car.brake
  if filled < SAMPLES then filled = filled + 1 end
end

local function strokeTrace(values, color)
  if filled < 2 then return end
  local step = TRACE_W / (SAMPLES - 1)
  local startX = TRACE_X + TRACE_W - (filled - 1) * step
  local index = (head - filled) % SAMPLES + 1 -- the oldest sample
  for k = 0, filled - 1 do
    draw.point(startX + k * step, TRACE_Y + TRACE_H - 2 - values[index] * (TRACE_H - 4))
    index = index % SAMPLES + 1
  end
  draw.stroke(color, false, 2)
end

local function drawTrace()
  local x, y = TRACE_X, TRACE_Y
  draw.rect(x, y, x + TRACE_W, y + TRACE_H, theme.raised, 4)
  for k = 1, 3 do
    local lineY = y + TRACE_H * k / 4
    draw.line(x, lineY, x + TRACE_W, lineY, grid, 1)
  end
  for k = 1, 3 do
    local lineX = x + TRACE_W * k / 4
    draw.line(lineX, y, lineX, y + TRACE_H, grid, 1)
  end
  strokeTrace(brake, theme.brake)
  strokeTrace(throttle, theme.throttle)
end

--- One pedal: how far it is pressed as a number, over a bar that fills from
--- the bottom.
local function drawPedal(slot, share, color)
  share = math.max(0, math.min(1, share))
  local x = BAR_X + slot * (BAR_W + BAR_GAP)
  local percent = math.floor(share * 100 + 0.5)
  draw.figures(tostring(percent), 11, x, 10, x + BAR_W, 26, draw.CENTER, percent > 0 and theme.text or theme.faint,
    draw.fonts.semi)
  draw.rect(x, BAR_TOP, x + BAR_W, BAR_BOTTOM, theme.cell, 3)
  if share > 0.005 then
    draw.rect(x, math.min(BAR_BOTTOM - (BAR_BOTTOM - BAR_TOP) * share, BAR_BOTTOM - 4), x + BAR_W, BAR_BOTTOM, color, 3)
  end
  draw.frame(x, BAR_TOP, x + BAR_W, BAR_BOTTOM, barEdge, 3, 1)
end

local function gearText(gear)
  if gear == 0 then return 'N' end
  if gear < 0 then return 'R' end
  return tostring(gear)
end

local function drawWheel(centerX, centerY, degrees)
  local radius = 28
  draw.ring(centerX, centerY, radius, wheelColor, 6, 40)
  local angle = math.rad(degrees)
  local cos, sin = math.cos(angle), math.sin(angle)
  -- Spokes to the left, right and bottom of the hub, turned with the wheel.
  local function spoke(dx, dy)
    draw.line(centerX, centerY, centerX + (dx * cos - dy * sin) * radius, centerY + (dx * sin + dy * cos) * radius,
      wheelColor, 5)
  end
  spoke(-1, 0)
  spoke(1, 0)
  spoke(0, 1)
  draw.disc(centerX, centerY, 6, wheelColor, 16)
  -- The gold mark at the top of the rim shows how far the wheel is turned.
  local markX, markY = centerX + sin * radius, centerY - cos * radius
  draw.disc(markX, markY, 4, theme.accent, 12)
end

local overlay = {}

function overlay.update(dt)
  local car = ac.getCar(state.focus)
  if car then sample(car, dt) end
end

function overlay.draw(dt, settings)
  state.touch()
  local car = ac.getCar(state.focus)
  if not car then return theme.noCar(settings.scale, WIDTH, HEIGHT) end

  draw.begin(settings.scale, WIDTH, HEIGHT)
  theme.panelBox(WIDTH, HEIGHT)

  draw.text(gearText(car.gear), 56, 12, 16, 56, 80, draw.CENTER, theme.accent, draw.fonts.semi)
  draw.figures(tostring(math.floor(car.speedKmh + 0.5)), 22, 56, 24, 108, 48, draw.CENTER, theme.text, draw.fonts.semi)
  draw.line(64, 52, 100, 52, rule, 1)
  draw.text('km/h', 11, 56, 56, 108, 72, draw.CENTER, theme.dim, draw.fonts.regular)
  drawWheel(142, HEIGHT / 2, car.steer)

  drawTrace()

  -- The game's clutch reading is 1 with the pedal up and 0 with it down.
  drawPedal(0, 1 - car.clutch, theme.behindLap)
  drawPedal(1, car.brake, theme.brake)
  drawPedal(2, car.gas, theme.throttle)
end

return overlay
