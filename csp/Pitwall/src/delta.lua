-- Delta: the time ahead of (green) or behind (red) your best lap of the
-- session as a number over a bar that grows from its middle, and under it
-- the best lap, the last lap and the time this lap is heading for.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH, HEIGHT = 420, 104
local MIDDLE = WIDTH / 2
local BAR_X1, BAR_X2, BAR_Y1, BAR_Y2 = 12, WIDTH - 12, 46, 54
local CELLS_TOP = 62 -- the line over the three lap times
local CELL_W = (WIDTH - 24) / 3
local FIGURE_INTERVAL = 0.066 -- the numbers change 15 times a second, the bar every frame

local black = draw.rgb(0, 0, 0)
local barEdge = draw.rgb(255, 255, 255, 0.1)

local figure, predicted, sinceFigure = '', '-', 1

--- A lap time with its name under it, in one of the three cells.
local function time(slot, value, label, color)
  local x = 12 + slot * CELL_W
  draw.figures(value, 16, x, CELLS_TOP + 4, x + CELL_W, CELLS_TOP + 24, draw.CENTER, color, draw.fonts.semi)
  draw.text(label, 11, x, CELLS_TOP + 22, x + CELL_W, CELLS_TOP + 38, draw.CENTER, theme.dim, draw.fonts.regular)
  if slot > 0 then draw.line(x, CELLS_TOP + 8, x, HEIGHT - 8, theme.line, 1) end
end

return function(dt, settings)
  state.touch()
  local car = ac.getCar(state.focus)
  if not car then return theme.noCar(settings.scale, WIDTH, HEIGHT) end

  -- The game's meter is negative when you are ahead of your best lap.
  local delta = car.bestLapTimeMs > 0 and car.performanceMeter or nil
  local valid = car.isLapValid

  draw.begin(settings.scale, WIDTH, HEIGHT)
  theme.panelBox(WIDTH, HEIGHT)

  local color = theme.dim
  if delta then color = delta <= 0 and theme.throttle or theme.brake end
  -- A lap that no longer counts (a cut corner) keeps its numbers, dimmed.
  local ink = valid and color or draw.alpha(color, 0.5)

  sinceFigure = sinceFigure + dt
  if sinceFigure >= FIGURE_INTERVAL then
    sinceFigure = 0
    figure = delta and string.format('%+.3f', delta) or '-.---'
    predicted = delta and state.lapText(car.bestLapTimeMs + delta * 1000) or '-'
  end

  draw.text('Delta', 13, 12, 8, 120, 38, draw.LEFT, theme.text, draw.fonts.semi)
  if not valid then
    draw.text('Lap does not count', 11, 280, 8, WIDTH - 12, 38, draw.RIGHT, theme.dim, draw.fonts.regular)
  end
  draw.rect(MIDDLE - 52, 8, MIDDLE + 52, 38, black, 6)
  draw.figures(figure, 20, MIDDLE - 52, 8, MIDDLE + 52, 38, draw.CENTER, ink, draw.fonts.semi)

  -- The bar: half of it is the full range, to the right when faster, to the left when slower.
  draw.rect(BAR_X1, BAR_Y1, BAR_X2, BAR_Y2, theme.cell, 4)
  if delta then
    local share = math.min(1, math.abs(delta) / math.max(settings.deltaRange, 0.1))
    local reach = share * (BAR_X2 - MIDDLE)
    if reach > 0.5 then
      if delta <= 0 then
        draw.rect(MIDDLE, BAR_Y1, MIDDLE + reach, BAR_Y2, ink, 4, ui.CornerFlags.Right)
      else
        draw.rect(MIDDLE - reach, BAR_Y1, MIDDLE, BAR_Y2, ink, 4, ui.CornerFlags.Left)
      end
    end
  end
  draw.frame(BAR_X1, BAR_Y1, BAR_X2, BAR_Y2, barEdge, 4, 1)
  draw.line(MIDDLE, BAR_Y1 - 3, MIDDLE, BAR_Y2 + 3, theme.text, 2)

  draw.line(1, CELLS_TOP, WIDTH - 1, CELLS_TOP, theme.line, 1)
  time(0, car.bestLapTimeMs > 0 and state.lapText(car.bestLapTimeMs) or '-', 'Best', theme.text)
  time(1, car.previousLapTimeMs > 0 and state.lapText(car.previousLapTimeMs) or '-', 'Last', theme.text)
  time(2, predicted, 'Predicted', delta and ink or theme.text)
end
