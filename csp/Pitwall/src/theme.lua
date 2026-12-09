-- Colours of the overlays: charcoal panels with a hairline edge, white type,
-- and colour only where it means something.

local draw = require('draw')
local rgb = draw.rgb

local theme = {
  panel = rgb(27, 28, 31, 0.95),
  panelEdge = rgb(255, 255, 255, 0.1),
  raised = rgb(45, 46, 51),          -- header and footer strips
  row = rgb(24, 25, 28),             -- a line of a table
  cell = rgb(15, 16, 18),            -- the darkest cells: positions, readouts
  timing = rgb(59, 61, 67),          -- the block that holds times
  line = rgb(255, 255, 255, 0.08),
  text = rgb(255, 255, 255),
  dim = rgb(163, 167, 175),
  faint = rgb(255, 255, 255, 0.28),
  accent = rgb(246, 193, 47),        -- the player
  gauge = rgb(237, 237, 240),        -- the filled part of a level bar
  aheadLap = rgb(255, 107, 127),
  behindLap = rgb(92, 196, 255),
  throttle = rgb(43, 217, 74),
  brake = rgb(243, 43, 55),
  ers = rgb(53, 217, 245),
  fastest = rgb(199, 125, 255),
  player = rgb(140, 118, 48),        -- the row of the car you are watching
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
    rgb(246, 193, 47), rgb(255, 79, 123), rgb(53, 195, 245),
    rgb(98, 214, 107), rgb(255, 139, 61), rgb(182, 140, 255),
  },
  radius = 8,
  headerHeight = 32,                 -- height of the strip at the top of a panel
}

--- The panel every overlay sits on.
function theme.panelBox(width, height, color)
  draw.rect(0, 0, width, height, color or theme.panel, theme.radius)
  draw.frame(0, 0, width, height, theme.panelEdge, theme.radius, 1)
end

--- The strip at the top of a panel, with a title at the left and a note at
--- the right. A quiet note is a legend, not a reading.
function theme.header(width, title, note, quiet)
  draw.rect(1, 1, width - 1, theme.headerHeight, theme.raised, theme.radius - 1, ui.CornerFlags.Top)
  draw.text(title, 13, 12, 0, width - 12, theme.headerHeight, draw.LEFT, theme.text, draw.fonts.semi)
  if note and note ~= '' then
    draw.text(note, quiet and 11 or 13, 12, 0, width - 12, theme.headerHeight, draw.RIGHT, quiet and theme.dim or theme.text,
      draw.fonts.regular)
  end
end

--- The gold row of the car you are watching.
function theme.playerRow(x1, y1, x2, y2)
  draw.rect(x1, y1, x2, y2, theme.player)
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
