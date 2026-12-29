-- Colours of the overlays: near-black panels with a hairline edge, white
-- type, and strong colour only where it means something.

local draw = require('draw')
local rgb = draw.rgb

local theme = {
  panelEdge = rgb(255, 255, 255, 0.1),
  row = rgb(13, 14, 16),             -- a line of a table
  cell = rgb(5, 6, 7),               -- the darkest cells: positions, readouts
  timing = rgb(36, 38, 44),          -- the block that holds times
  line = rgb(255, 255, 255, 0.08),
  text = rgb(255, 255, 255),
  dim = rgb(176, 180, 188),
  faint = rgb(255, 255, 255, 0.28),
  accent = rgb(255, 200, 36),        -- the player
  gauge = rgb(237, 237, 240),        -- the filled part of a level bar
  aheadLap = rgb(255, 92, 118),
  behindLap = rgb(70, 186, 255),
  throttle = rgb(36, 232, 84),
  brake = rgb(255, 44, 60),
  ers = rgb(30, 226, 255),
  fastest = rgb(206, 116, 255),
  shade = rgb(0, 0, 0, 0.28),
  shadeLight = rgb(0, 0, 0, 0.12),
  flags = {
    yellow = rgb(247, 224, 23),
    blue = rgb(47, 141, 255),
    white = rgb(242, 242, 242),
    checkered = rgb(242, 242, 242),
    black = rgb(138, 138, 138),
    penalty = rgb(255, 122, 26),
  },
  -- One colour per car model; see state.lua.
  tints = {
    rgb(255, 200, 36), rgb(255, 64, 116), rgb(30, 196, 255),
    rgb(60, 228, 100), rgb(255, 128, 40), rgb(178, 124, 255),
  },
  radius = 8,
  headerHeight = 32,                 -- height of the strip at the top of a panel
}

-- ---------------------------------------------------------------------------
-- Depth: panels are shaded from top to bottom and cast a soft shadow, light
-- catches their top edge, bars shine and the dark cells sit a little deeper.

local SHADOW, SPREAD, DROP = 0.55, 14, 3
draw.margin = SPREAD + DROP -- room around every overlay for its shadow

local panelTop, panelBottom = rgb(27, 28, 32, 0.97), rgb(8, 9, 11, 0.97)
local headerTop, headerBottom = rgb(44, 45, 52), rgb(24, 25, 29)
local headerRule = rgb(0, 0, 0, 0.4)
local edgeLight = rgb(255, 255, 255, 0.1)
local wellTop, wellBottom = rgb(1, 1, 2), rgb(13, 14, 16)
local playerTop, playerBottom = rgb(196, 154, 30), rgb(128, 98, 16)
local playerLight, playerDark = rgb(255, 255, 255, 0.22), rgb(0, 0, 0, 0.25)
local GLOSS = 0.2 -- how much lighter the top of a bar is than its colour

-- Lighter and darker versions of a colour are worked out into these two, so
-- that shading a bar makes nothing new on every frame.
local lighter, darker = rgbm(0, 0, 0, 1), rgbm(0, 0, 0, 1)

local function tone(target, color, amount)
  if amount >= 0 then
    target.r = color.r + (1 - color.r) * amount
    target.g = color.g + (1 - color.g) * amount
    target.b = color.b + (1 - color.b) * amount
  else
    target.r, target.g, target.b = color.r * (1 + amount), color.g * (1 + amount), color.b * (1 + amount)
  end
  target.mult = color.mult
  return target
end

--- The panel every overlay sits on, in the usual colours or shaded from one given.
function theme.panelBox(width, height, color)
  draw.shadow(0, 0, width, height, theme.radius, SPREAD, SHADOW, DROP)
  if color then
    draw.gradient(0, 0, width, height, tone(lighter, color, 0.12), tone(darker, color, -0.3), theme.radius)
  else
    draw.gradient(0, 0, width, height, panelTop, panelBottom, theme.radius)
  end
  draw.frame(0, 0, width, height, theme.panelEdge, theme.radius, 1)
  draw.line(theme.radius, 1.5, width - theme.radius, 1.5, edgeLight, 1)
end

--- The strip at the top of a panel, with a title at the left and a note at
--- the right. A quiet note is a legend, not a reading.
function theme.header(width, title, note, quiet)
  draw.gradient(1, 1, width - 1, theme.headerHeight, headerTop, headerBottom, theme.radius - 1, ui.CornerFlags.Top)
  draw.line(theme.radius, 1.5, width - theme.radius, 1.5, edgeLight, 1)
  draw.line(1, theme.headerHeight + 0.5, width - 1, theme.headerHeight + 0.5, headerRule, 1)
  draw.text(title, 13, 12, 0, width - 12, theme.headerHeight, draw.LEFT, theme.text, draw.fonts.semi)
  if note and note ~= '' then
    draw.text(note, quiet and 11 or 13, 12, 0, width - 12, theme.headerHeight, draw.RIGHT, quiet and theme.dim or theme.text,
      draw.fonts.regular)
  end
end

--- A dark cell set into the panel: the empty part of a bar, a readout.
function theme.well(x1, y1, x2, y2, rounding, corners)
  draw.gradient(x1, y1, x2, y2, wellTop, wellBottom, rounding, corners)
end

--- The filled part of a bar, lit from above.
function theme.fill(x1, y1, x2, y2, color, rounding, corners)
  draw.gradient(x1, y1, x2, y2, tone(lighter, color, GLOSS), tone(darker, color, -GLOSS * 0.9), rounding, corners)
end

--- A colour a little lighter and a little darker, to shade a plate with. Good
--- until the next bar or plate is drawn.
function theme.shades(color, up, down)
  return tone(lighter, color, up or 0.18), tone(darker, color, -(down or 0.22))
end

--- The gold row of the car you are watching.
function theme.playerRow(x1, y1, x2, y2)
  draw.gradient(x1, y1, x2, y2, playerTop, playerBottom)
  draw.line(x1, y1 + 0.5, x2, y1 + 0.5, playerLight, 1)
  draw.line(x1, y2 - 0.5, x2, y2 - 0.5, playerDark, 1)
end

--- The slanted stripe in the colour of the car's model.
function theme.mark(centerX, centerY, height, color)
  local half = height / 2
  local lean = half * 0.25
  draw.quad(
    centerX - 3 + lean, centerY - half,
    centerX + 3 + lean, centerY - half,
    centerX + 3 - lean, centerY + half,
    centerX - 3 - lean, centerY + half,
    color)
end

--- Shown where an overlay has nothing to draw, so it can still be found and dragged.
function theme.placeholder(width, height, label)
  draw.rect(0, 0, width, height, rgb(27, 28, 31, 0.6), theme.radius)
  draw.frame(0, 0, width, height, theme.faint, theme.radius, 1)
  draw.text(label, 13, 8, 0, width - 8, height, draw.CENTER, theme.dim, draw.fonts.regular)
end

--- An overlay about one car when there is no car to read (between sessions,
--- or a replay without one): it keeps its place and says why it is empty.
function theme.noCar(scale, width, height)
  draw.begin(scale, width, height)
  theme.placeholder(width, height, 'No car to show')
end

return theme
