-- Input telemetry: a graph of throttle and brake with what each pedal reads
-- now in its corner, gear, speed and the steering wheel. A car with a hybrid
-- system gets a strip along the bottom: the battery and its settings.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH = 468
local HEIGHT = 96
local STRIP = 24 -- height of the hybrid strip
local HYBRID_HEIGHT = 112 -- the panel with the strip under the rest
local TRACE_W, TRACE_H = 240, 72
local SAMPLES = 240 -- four seconds at 60 a second
local SAMPLE_INTERVAL = 1 / 60

local wheelColor = draw.rgb(183, 186, 193)
local barEdge = draw.rgb(255, 255, 255, 0.1)
local grid = draw.rgb(255, 255, 255, 0.08)
local rule = draw.rgb(255, 255, 255, 0.1)
local chip = draw.rgb(15, 16, 18, 0.82)

-- The battery bar, and the arrowheads that run through it while energy flows.
local BATTERY_X, BATTERY_W, BATTERY_H = 92, 164, 10
local FLOW_SPACING = 12 -- from one arrowhead to the next
local FLOW_SPEED = 30 -- design pixels a second
local FLOW_LEAD, FLOW_THICKNESS = 4, 3 -- how far the point leads the arms, and the stroke
local flowColor = rgbm(1, 1, 1, 0) -- reused: only its opacity changes
-- The part of the charge that can still be deployed this lap is drawn dark.
local usableFill = draw.rgb(20, 92, 108)
local usableFillCharging = draw.rgb(21, 100, 40)
local usableInk = draw.alpha(theme.text, 0.5) -- the usable share, written beside the charge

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

local function strokeTrace(values, x, y, color)
  if filled < 2 then return end
  local step = TRACE_W / (SAMPLES - 1)
  local startX = x + TRACE_W - (filled - 1) * step
  local index = (head - filled) % SAMPLES + 1 -- the oldest sample
  for k = 0, filled - 1 do
    draw.point(startX + k * step, y + TRACE_H - 2 - values[index] * (TRACE_H - 4))
    index = index % SAMPLES + 1
  end
  draw.stroke(color, false, 2)
end

--- What a pedal reads now, in its line's colour.
local function drawReading(x, y, share, color)
  local percent = math.floor(share * 100 + 0.5)
  local ink = percent > 0 and color or draw.alpha(color, 0.45)
  draw.figures(tostring(percent), 11, x, y, x + 20, y + 16, draw.RIGHT, ink, draw.fonts.semi)
  draw.text('%', 11, x + 21, y, x + 30, y + 16, draw.LEFT, ink, draw.fonts.regular)
end

local function drawTrace(x, y, car)
  draw.rect(x, y, x + TRACE_W, y + TRACE_H, theme.raised, 4)
  for k = 1, 3 do
    local lineY = y + TRACE_H * k / 4
    draw.line(x, lineY, x + TRACE_W, lineY, grid, 1)
  end
  for k = 1, 3 do
    local lineX = x + TRACE_W * k / 4
    draw.line(lineX, y, lineX, y + TRACE_H, grid, 1)
  end
  strokeTrace(brake, x, y, theme.brake)
  strokeTrace(throttle, x, y, theme.throttle)

  -- The readings sit in the corner the oldest part of the lines runs through,
  -- on a plate so a line passing behind does not cut through the numbers.
  draw.rect(x + 4, y + 4, x + 76, y + 20, chip, 4)
  drawReading(x + 8, y + 4, car.gas, theme.throttle)
  drawReading(x + 42, y + 4, car.brake, theme.brake)
end

--- True when the car has a hybrid system worth showing.
local function hasHybrid(car)
  return car.kersPresent or car.kersMaxKJ > 0
end

--- Arrowheads moving through part of the battery bar, from x1 to x2: towards
--- the empty end while the car deploys (direction -1), towards the full end
--- while it charges (1). Each fades in at one end and out at the other, so
--- nothing needs cutting off.
local function drawFlow(x1, x2, top, direction)
  local span = x2 - x1
  local reach = FLOW_LEAD + FLOW_THICKNESS
  if span < reach + 4 then return end
  local upper, middle, lower = top + 2, top + BATTERY_H / 2, top + BATTERY_H - 2
  local lead = FLOW_LEAD * direction
  local offset = (state.clock * FLOW_SPEED * direction) % FLOW_SPACING
  for start = x1 + offset - FLOW_SPACING, x2, FLOW_SPACING do
    -- `start` is the left edge of the arms' ends; the point leads them by `lead`.
    local left = direction > 0 and start or start + lead
    if left >= x1 + 1 and left + reach <= x2 - 1 then
      flowColor.mult = 0.55 * math.sin(math.pi * (left + reach / 2 - x1) / span)
      draw.quad(start, upper, start + FLOW_THICKNESS, upper, start + lead + FLOW_THICKNESS, middle,
        start + lead, middle, flowColor)
      draw.quad(start + lead, middle, start + lead + FLOW_THICKNESS, middle, start + FLOW_THICKNESS, lower,
        start, lower, flowColor)
    end
  end
end

--- One line of small text in the strip.
local function note(text, x1, x2, top)
  draw.text(text, 11, x1, top, x2, top + STRIP, draw.LEFT, theme.dim, draw.fonts.regular)
end

--- The hybrid strip: charge and how much of it is usable this lap, the
--- battery bar, then the system's settings, all on one line starting at `top`.
local function drawHybrid(car, top)
  local charging = car.kersCharging and car.kersInput < 0.02
  local deploying = car.kersInput >= 0.02
  local charge = math.max(0, math.min(1, car.kersCharge))
  draw.line(1, top, WIDTH - 1, top, theme.line, 1)

  -- One bar for two readings. The fill is the battery. Its dark part, from
  -- the empty end, is what can still be deployed this lap: the charge, or
  -- what is left of the lap's allowance if that is less. The game gives the
  -- allowance in kJ and the battery only as a share, so this takes a full
  -- battery to hold one lap's allowance, as the hybrid cars it ships with do.
  local lapLeft = nil
  local usable = charge
  if car.kersMaxKJ > 0 then
    lapLeft = math.max(0, math.min(1, 1 - car.kersCurrentKJ / car.kersMaxKJ))
    usable = math.min(charge, lapLeft)
  end

  -- The charge, then, fainter, how much of it can be used this lap.
  local percent = string.format('%d', math.floor(charge * 100 + 0.5))
  local after = draw.figures(percent, 15, 12, top, 40, top + STRIP, draw.LEFT, theme.text, draw.fonts.semi)
  draw.text('%', 11, after + 1, top + 1, after + 12, top + STRIP, draw.LEFT, theme.dim, draw.fonts.regular)
  percent = string.format('%d', math.floor(usable * 100 + 0.5))
  after = draw.figures(percent, 15, after + 16, top, after + 44, top + STRIP, draw.LEFT, usableInk, draw.fonts.semi)
  draw.text('%', 11, after + 1, top + 1, after + 12, top + STRIP, draw.LEFT, usableInk, draw.fonts.regular)

  local x1, x2 = BATTERY_X, BATTERY_X + BATTERY_W
  local y1 = top + (STRIP - BATTERY_H) / 2
  local y2 = y1 + BATTERY_H
  draw.rect(x1, y1, x2, y2, theme.cell, 2)
  if charge > 0.005 then
    draw.rect(x1, y1, x1 + BATTERY_W * charge, y2, charging and theme.throttle or theme.ers, 2)
  end
  if usable > 0.005 then
    draw.rect(x1, y1, x1 + BATTERY_W * usable, y2, charging and usableFillCharging or usableFill, 2)
  end
  draw.frame(x1, y1, x2, y2, barEdge, 2, 1)

  -- Arrowheads: out of the part being spent while deploying, into the battery while charging.
  if deploying then
    drawFlow(x1, x1 + BATTERY_W * usable, y1, -1)
  elseif charging then
    drawFlow(x1, x1 + BATTERY_W * charge, y1, 1)
  end

  -- The white mark is the lap's allowance itself, also when it is beyond the charge.
  if lapLeft then
    local markX = math.max(x1 + 1, math.min(x2 - 1, x1 + BATTERY_W * lapLeft))
    draw.line(markX, y1 - 2, markX, y2 + 2, theme.text, 2)
  end
  if car.mgukDeliveryCount > 0 then
    note(string.format('Deploy %d', car.mgukDelivery), 268, 320, top)
    note(string.format('Regen %d', car.mgukRecovery), 324, 374, top)
    note(car.mguhChargingBatteries and 'MGU-H battery' or 'MGU-H motor', 378, WIDTH - 12, top)
  end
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
  local hybrid = hasHybrid(car)
  local height = hybrid and HYBRID_HEIGHT or HEIGHT

  draw.begin(settings.scale, WIDTH, height)
  theme.panelBox(WIDTH, height)
  drawTrace(12, 12, car)
  if hybrid then drawHybrid(car, HYBRID_HEIGHT - STRIP) end

  local x = 268
  draw.text(gearText(car.gear), 56, x, 16, x + 44, 80, draw.CENTER, theme.accent, draw.fonts.semi)
  draw.figures(tostring(math.floor(car.speedKmh + 0.5)), 22, x + 48, 24, x + 104, 48, draw.CENTER, theme.text,
    draw.fonts.semi)
  draw.line(x + 56, 52, x + 96, 52, rule, 1)
  draw.text('km/h', 11, x + 48, 56, x + 104, 72, draw.CENTER, theme.dim, draw.fonts.regular)

  drawWheel(WIDTH - 48, HEIGHT / 2, car.steer)
end

return overlay
