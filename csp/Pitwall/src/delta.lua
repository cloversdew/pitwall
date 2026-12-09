-- Delta: a dial with the time ahead of (green) or behind (red) your best lap
-- of the session, and a strip with this lap, the best and the last.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH, HEIGHT = 420, 104
local CENTER = 52
local RING = 44
local TOP = -math.pi / 2
local FIGURE_INTERVAL = 0.066 -- the number changes 15 times a second, the arc every frame

local dialFill = draw.rgb(19, 20, 23)
local ringTrack = draw.rgb(255, 255, 255, 0.1)
local stripFill = draw.rgb(13, 14, 16)
local black = draw.rgb(0, 0, 0)

local figure, sinceFigure = '', 1

return function(dt, settings)
  state.touch()
  local car = ac.getCar(state.focus)
  if not car then return theme.noCar(settings.scale, WIDTH, HEIGHT) end

  -- The game's meter is negative when you are ahead of your best lap.
  local delta = car.bestLapTimeMs > 0 and car.performanceMeter or nil
  local valid = car.isLapValid

  draw.begin(settings.scale, WIDTH, HEIGHT)

  -- The strip of lap times grows out of the side of the dial.
  draw.rect(80, 24, WIDTH, 80, stripFill, 8, ui.CornerFlags.Right)
  draw.frame(80, 24, WIDTH, 80, theme.panelEdge, 8, 1)
  local function time(x, value, label)
    draw.figures(value, 18, x, 28, x + 80, 52, draw.RIGHT, theme.text, draw.fonts.semi)
    draw.text(label, 11, x, 54, x + 80, 70, draw.RIGHT, theme.dim, draw.fonts.regular)
  end
  time(124, state.runningLapText(car.lapTimeMs), 'This lap')
  time(224, car.bestLapTimeMs > 0 and state.lapText(car.bestLapTimeMs) or '-', 'Best')
  time(324, car.previousLapTimeMs > 0 and state.lapText(car.previousLapTimeMs) or '-', 'Last')

  draw.disc(CENTER, CENTER, 52, dialFill, 48)
  draw.ring(CENTER, CENTER, 51.5, theme.panelEdge, 1, 48)
  draw.ring(CENTER, CENTER, RING, ringTrack, 5, 48)

  local color = theme.dim
  if delta then
    local share = math.min(1, math.abs(delta) / math.max(settings.deltaRange, 0.1))
    color = delta <= 0 and theme.throttle or theme.brake
    if share > 0.002 then
      -- Half the dial is the full range: clockwise when faster, the other way when slower.
      local turn = share * math.pi * (delta <= 0 and 1 or -1)
      draw.arc(CENTER, CENTER, RING, TOP, TOP + turn, 32)
      draw.stroke(color, false, 5)
    end
  end
  draw.line(CENTER, 2, CENTER, 12, theme.text, 2)

  sinceFigure = sinceFigure + dt
  if sinceFigure >= FIGURE_INTERVAL then
    sinceFigure = 0
    figure = delta and string.format('%+.3f', delta) or '-.---'
  end
  draw.text('Delta', 11, 0, 20, 104, 36, draw.CENTER, theme.dim, draw.fonts.regular)
  draw.rect(8, 40, 96, 68, black, 4)
  -- A lap that no longer counts (a cut corner) keeps its number, dimmed.
  draw.figures(figure, 18, 8, 40, 96, 68, draw.CENTER, valid and color or draw.alpha(color, 0.5), draw.fonts.semi)
end
