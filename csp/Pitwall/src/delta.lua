-- Delta: the time ahead of (green) or behind (red) your best lap of the
-- session as a number over a bar that grows from its middle, and under it
-- the best lap, the last lap and the time this lap is heading for. With
-- sectors switched on, they and the running lap time join in. When a lap
-- beats your best, the bar grows into a banner with its time for a moment.
-- That is the classic style; the others are in deltastyles.lua.

local draw = require('draw')
local theme = require('theme')
local state = require('state')
local sectors = require('sectors')
local parts = require('parts')
local styles = require('deltastyles')
local lapgraph = require('lapgraph')

local WIDTH, HEIGHT = 420, 104
local SECTORS = 48 -- what the line of sectors adds to the height
local MIDDLE = WIDTH / 2
local BAR_X1, BAR_X2, BAR_Y1, BAR_Y2 = 12, WIDTH - 12, 46, 54
local CELLS_TOP = 62 -- the line over the three lap times
local FIGURE_INTERVAL = 0.066 -- the numbers change 15 times a second, the bar every frame

local barEdge = draw.rgb(255, 255, 255, 0.1)

local figure, predicted, sinceFigure = '', '-', 1

-- ---------------------------------------------------------------------------
-- The banner for a faster lap: the bar spreads to the full width, rises over
-- the top of the panel, and goes back the way it came.

local HOLD = 4.2                 -- seconds from the line to the bar as it was
local SPREAD, RISE = 0.35, 0.35  -- how long each step takes; the second starts just before the first is done
local TOP, BOTTOM = 1, 62        -- what the full banner covers

local seen = { car = -1, session = -1, best = 0 }
local beaten = 0                 -- the best lap before the one just driven, until that lap's time is in
local flash                      -- the banner on show: { age, color, title, lap, gain }
local ink = draw.rgb(12, 13, 15) -- reused: only its opacity changes
local glintLight = draw.rgb(255, 255, 255, 0.5)

local easeOut, easeBoth = parts.easeOut, parts.easeBoth

local function fastestOfAll(car)
  for _, index in ipairs(state.cars) do
    local other = index ~= car.index and ac.getCar(index)
    if other and other.bestLapTimeMs > 0 and other.bestLapTimeMs < car.bestLapTimeMs then return false end
  end
  return true
end

--- Notices a lap that beats an earlier one. The first lap of a session beats
--- nothing, and neither does looking at another car.
local function watch(car, dt)
  local best, session = car.bestLapTimeMs, ac.getSim().currentSessionIndex
  if car.index ~= seen.car or session ~= seen.session then
    seen.car, seen.session, seen.best = car.index, session, best
    beaten, flash = 0, nil
  end
  if best > 0 and best < seen.best then beaten = seen.best end
  seen.best = best

  if beaten > 0 then
    if car.lapTimeMs > HOLD * 1000 then
      beaten = 0 -- not from a lap just finished
    elseif car.previousLapTimeMs == best then
      local all = fastestOfAll(car)
      flash = {
        age = 0,
        hold = HOLD,
        color = all and theme.fastest or theme.throttle,
        title = all and 'Fastest lap' or 'Personal best',
        lap = state.lapText(best),
        gain = string.format('%+.3f', (best - beaten) / 1000),
      }
      beaten = 0
    end
  end

  if flash then
    flash.age = flash.age + dt
    if flash.age >= HOLD then flash = nil end
  end
end

local function banner()
  local age, left = flash.age, HOLD - flash.age
  local spread = left > HOLD / 2 and easeOut(age / SPREAD) or easeBoth(left / 0.45)
  local rise = left > HOLD / 2 and easeOut((age - SPREAD * 0.8) / RISE) or easeBoth((left - 0.35) / 0.4)
  local reach = (BAR_X2 - MIDDLE) * spread + (BAR_X1 - 1) * rise
  if reach < 1 then return end

  local y1, y2 = BAR_Y1 + (TOP - BAR_Y1) * rise, BAR_Y2 + (BOTTOM - BAR_Y2) * rise
  if rise > 0.5 then
    theme.fill(MIDDLE - reach, y1, MIDDLE + reach, y2, flash.color, theme.radius - 1, ui.CornerFlags.Top)
  else
    theme.fill(MIDDLE - reach, y1, MIDDLE + reach, y2, flash.color, 4)
  end

  local across = (age - SPREAD - RISE) / 0.8
  if across > 0 and across < 1 then draw.glint(-90 + 600 * across, 90, 10, TOP, BOTTOM, 8, WIDTH - 8, glintLight) end

  ink.mult = math.max(0, (rise - 0.6) / 0.4)
  if ink.mult > 0 then
    draw.text(flash.title, 16, 14, TOP, 170, BOTTOM, draw.LEFT, ink, draw.fonts.semi)
    draw.figures(flash.lap, 25, 160, TOP, 316, BOTTOM, draw.CENTER, ink, draw.fonts.semi)
    draw.figures(flash.gain, 16, 316, TOP, WIDTH - 14, BOTTOM, draw.RIGHT, ink, draw.fonts.semi)
  end
end

-- ---------------------------------------------------------------------------

--- A lap time with its name under it, in one of the `count` cells under `top`.
local function time(slot, count, top, value, label, color)
  local width = (WIDTH - 24) / count
  local x = 12 + slot * width
  draw.figures(value, count > 3 and 15 or 16, x, top + 4, x + width, top + 24, draw.CENTER, color, draw.fonts.semi)
  draw.text(label, 11, x, top + 22, x + width, top + 38, draw.CENTER, theme.dim, draw.fonts.regular)
  if slot > 0 then draw.line(x, top + 8, x, top + 34, theme.line, 1) end
end

local classic = {}

function classic.size(settings)
  return WIDTH, HEIGHT + (settings.deltaSectors and SECTORS or 0)
end

function classic.draw(view, settings)
  local car, delta, valid, shown = view.car, view.delta, view.valid, view.shown
  local _, height = classic.size(settings)
  theme.panelBox(WIDTH, height)

  draw.text('Delta', 13, 12, 8, 120, 38, draw.LEFT, theme.text, draw.fonts.semi)
  if not valid then
    draw.text('Lap does not count', 11, 280, 8, WIDTH - 12, 38, draw.RIGHT, theme.dim, draw.fonts.regular)
  end
  theme.well(MIDDLE - 52, 8, MIDDLE + 52, 38, 6)
  draw.figures(figure, 20, MIDDLE - 52, 8, MIDDLE + 52, 38, draw.CENTER, shown, draw.fonts.semi)

  -- The bar: half of it is the full range, to the right when faster, to the left when slower.
  theme.well(BAR_X1, BAR_Y1, BAR_X2, BAR_Y2, 4)
  if delta then
    local share = math.min(1, math.abs(delta) / math.max(settings.deltaRange, 0.1))
    local reach = share * (BAR_X2 - MIDDLE)
    if reach > 0.5 then
      if delta <= 0 then
        theme.fill(MIDDLE, BAR_Y1, MIDDLE + reach, BAR_Y2, shown, 4, ui.CornerFlags.Right)
      else
        theme.fill(MIDDLE - reach, BAR_Y1, MIDDLE, BAR_Y2, shown, 4, ui.CornerFlags.Left)
      end
    end
  end
  draw.frame(BAR_X1, BAR_Y1, BAR_X2, BAR_Y2, barEdge, 4, 1)
  draw.line(MIDDLE, BAR_Y1 - 3, MIDDLE, BAR_Y2 + 3, theme.text, 2)
  if flash then banner() end

  draw.line(1, CELLS_TOP, WIDTH - 1, CELLS_TOP, theme.line, 1)
  local top, slot, count = CELLS_TOP, 0, 3
  if settings.deltaSectors then
    sectors.strip(car, 12, WIDTH - 12, CELLS_TOP + 11)
    top, slot, count = CELLS_TOP + SECTORS, 1, 4
    draw.line(1, top, WIDTH - 1, top, theme.line, 1)
    time(0, count, top, state.runningLapText(car.lapTimeMs), 'This lap', theme.text)
  end
  time(slot, count, top, car.bestLapTimeMs > 0 and state.lapText(car.bestLapTimeMs) or '-', 'Best', flash and flash.color or theme.text)
  time(slot + 1, count, top, car.previousLapTimeMs > 0 and state.lapText(car.previousLapTimeMs) or '-', 'Last', theme.text)
  time(slot + 2, count, top, predicted, 'Predicted', delta and shown or theme.text)
end

-- ---------------------------------------------------------------------------

-- In the order of overlay.NAMES. The setting is kept as a number, so a new
-- style goes at the end.
local STYLES = { classic, styles.card, styles.slanted, styles.graph, styles.floating, styles.blocks }

local overlay = {}
overlay.NAMES = { 'Classic', 'Card', 'Slanted', 'Lap graph', 'Floating', 'Sector blocks' }

local view = {}

function overlay.update(dt)
  lapgraph.update(dt)
end

function overlay.draw(dt, settings)
  state.touch()
  local style = STYLES[settings.deltaStyle] or classic
  local width, height = style.width, style.height
  if style.size then width, height = style.size(settings) end
  local car = ac.getCar(state.focus)
  if not car then return theme.noCar(settings.scale, width, height) end
  watch(car, dt)

  -- The game's meter is negative when you are ahead of your best lap.
  local delta = car.bestLapTimeMs > 0 and car.performanceMeter or nil
  local color = theme.dim
  if delta then color = delta <= 0 and theme.throttle or theme.brake end
  view.car, view.delta, view.valid, view.color = car, delta, car.isLapValid, color
  -- A lap that no longer counts (a cut corner) keeps its numbers, dimmed.
  view.shown = car.isLapValid and color or draw.alpha(color, 0.5)

  sinceFigure = sinceFigure + dt
  if sinceFigure >= FIGURE_INTERVAL then
    sinceFigure = 0
    figure = delta and string.format('%+.3f', delta) or '-.---'
    predicted = delta and state.lapText(car.bestLapTimeMs + delta * 1000) or '-'
  end
  view.figure, view.predicted = figure, predicted

  draw.begin(settings.scale, width, height)
  style.draw(view, settings)
  if flash and style ~= classic then styles.banner(style, flash) end
end

return overlay
