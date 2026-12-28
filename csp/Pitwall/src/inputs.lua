-- Input telemetry: gear, speed and what the pedals did over the last few
-- seconds, in one of several styles. The classic one is here, the ones built
-- around a filled graph are in inputstyles.lua.

local draw = require('draw')
local theme = require('theme')
local state = require('state')
local pedals = require('pedals')
local styles = require('inputstyles')

local classic = { width = 468, height = 96 }
local TRACE_X, TRACE_Y, TRACE_W, TRACE_H = 184, 12, 188, 72
local BAR_X, BAR_W, BAR_GAP = 382, 22, 4 -- the first pedal bar, and from one to the next
local BAR_TOP, BAR_BOTTOM = 28, 84

local wheelColor = draw.rgb(183, 186, 193)
local barEdge = draw.rgb(255, 255, 255, 0.1)
local grid = draw.rgb(255, 255, 255, 0.08)
local rule = draw.rgb(255, 255, 255, 0.1)

local function drawTrace()
  local x, y = TRACE_X, TRACE_Y
  theme.well(x, y, x + TRACE_W, y + TRACE_H, 4)
  for k = 1, 3 do
    local lineY = y + TRACE_H * k / 4
    draw.line(x, lineY, x + TRACE_W, lineY, grid, 1)
  end
  for k = 1, 3 do
    local lineX = x + TRACE_W * k / 4
    draw.line(lineX, y, lineX, y + TRACE_H, grid, 1)
  end
  pedals.traces(x, y + 2, x + TRACE_W, y + TRACE_H - 2)
end

--- One pedal: how far it is pressed as a number, over a bar that fills from
--- the bottom.
local function drawPedal(slot, share, color)
  share = math.max(0, math.min(1, share))
  local x = BAR_X + slot * (BAR_W + BAR_GAP)
  local percent = pedals.percent(share)
  draw.figures(tostring(percent), 11, x, 10, x + BAR_W, 26, draw.CENTER, percent > 0 and theme.text or theme.faint,
    draw.fonts.semi)
  theme.well(x, BAR_TOP, x + BAR_W, BAR_BOTTOM, 3)
  if share > 0.005 then
    theme.fill(x, math.min(BAR_BOTTOM - (BAR_BOTTOM - BAR_TOP) * share, BAR_BOTTOM - 4), x + BAR_W, BAR_BOTTOM, color, 3)
  end
  draw.frame(x, BAR_TOP, x + BAR_W, BAR_BOTTOM, barEdge, 3, 1)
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

function classic.draw(car)
  theme.panelBox(classic.width, classic.height)
  draw.text(pedals.gear(car), 56, 12, 16, 56, 80, draw.CENTER, theme.accent, draw.fonts.semi)
  draw.figures(pedals.speed(car), 22, 56, 24, 108, 48, draw.CENTER, theme.text, draw.fonts.semi)
  draw.line(64, 52, 100, 52, rule, 1)
  draw.text('km/h', 11, 56, 56, 108, 72, draw.CENTER, theme.dim, draw.fonts.regular)
  drawWheel(142, classic.height / 2, car.steer)
  drawTrace()
  drawPedal(0, pedals.clutch(car), theme.behindLap)
  drawPedal(1, car.brake, theme.brake)
  drawPedal(2, car.gas, theme.throttle)
end

-- In the order of overlay.NAMES. The setting is kept as a number, so a new
-- style goes at the end.
local STYLES = { classic, styles.card, styles.slanted, styles.bars, styles.floating }

local overlay = {}
overlay.NAMES = { 'Classic', 'Card', 'Slanted', 'Into the bars', 'Floating' }

function overlay.update(dt)
  local car = ac.getCar(state.focus)
  if car then pedals.update(car, dt) end
end

function overlay.draw(dt, settings)
  state.touch()
  local style = STYLES[settings.inputsStyle] or classic
  local car = ac.getCar(state.focus)
  if not car then return theme.noCar(settings.scale, style.width, style.height) end

  draw.begin(settings.scale, style.width, style.height)
  style.draw(car, settings)
end

return overlay
