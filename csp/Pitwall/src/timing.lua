-- Lap timing: the lap being driven, its sectors, and the lap your best
-- sectors would add up to.

local draw = require('draw')
local theme = require('theme')
local state = require('state')
local sectors = require('sectors')

local WIDTH, HEIGHT = 420, 154
local STRIP = 84    -- the top of the sectors
local BOTTOM = 122  -- the line over the best possible lap

local function lapOr(ms)
  return ms > 0 and state.lapText(ms) or '-'
end

return function(dt, settings)
  state.touch()
  local car = ac.getCar(state.focus)
  if not car then return theme.noCar(settings.scale, WIDTH, HEIGHT) end

  draw.begin(settings.scale, WIDTH, HEIGHT)
  theme.panelBox(WIDTH, HEIGHT)
  local valid = car.isLapValid
  if not valid then
    theme.header(WIDTH, 'Lap timing', 'Lap does not count', true)
  elseif state.session.isRace and state.session.totalLaps > 0 then
    theme.header(WIDTH, 'Lap timing', state.session.progress)
  else
    theme.header(WIDTH, 'Lap timing', 'Lap ' .. (car.lapCount + 1))
  end

  draw.figures(state.runningLapText(car.lapTimeMs), 30, 12, 38, 220, 78, draw.LEFT, valid and theme.text or theme.dim, draw.fonts.semi)
  draw.text('Best', 12, 270, 39, 320, 57, draw.LEFT, theme.dim)
  draw.figures(lapOr(car.bestLapTimeMs), 14, 310, 39, WIDTH - 12, 57, draw.RIGHT, theme.text, draw.fonts.semi)
  draw.text('Last', 12, 270, 58, 320, 76, draw.LEFT, theme.dim)
  draw.figures(lapOr(car.previousLapTimeMs), 14, 310, 58, WIDTH - 12, 76, draw.RIGHT, theme.text, draw.fonts.semi)

  sectors.strip(car, 12, WIDTH - 12, STRIP)

  draw.line(1, BOTTOM + 0.5, WIDTH - 1, BOTTOM + 0.5, theme.line, 1)
  draw.text('Best possible', 12, 12, BOTTOM, 200, HEIGHT, draw.LEFT, theme.dim)
  draw.figures(lapOr(sectors.ideal), 14, 200, BOTTOM, WIDTH - 12, HEIGHT, draw.RIGHT,
    sectors.ideal > 0 and theme.throttle or theme.dim, draw.fonts.semi)
end
