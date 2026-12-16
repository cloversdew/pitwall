-- Flags: the flag that is out as a block of its colour at the left of a
-- panel, with what it asks of you beside it. Nothing otherwise.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH, HEIGHT = 396, 68
local FOOT = 72                -- width of the flag along the bottom edge
local LEAN = HEIGHT * 0.25     -- how far its top reaches past its foot: the lean of the stripes on the tables
local STRAIGHT = 40            -- up to here the flag is a plain rectangle with the panel's round corners
local GAP, STRIPE = 8, 6       -- a narrow stripe follows the flag
local TEXT = FOOT + LEAN + GAP + STRIPE + 13
local ROWS, COLUMNS = 4, 4     -- squares of the chequered flag

local MESSAGES = {
  yellow = { 'Yellow flag', 'Incident ahead: no overtaking' },
  blue = { 'Blue flag', 'A faster car is behind: let it by' },
  white = { 'White flag', 'Last lap' },
  black = { 'Black flag', 'Return to the pits' },
  penalty = { 'Penalty', 'Serve your penalty in the pits' },
  checkered = { 'Chequered flag', 'Session over' },
}

local body = draw.rgb(27, 28, 31)
local black = draw.rgb(0, 0, 0)
local dark = draw.rgb(15, 16, 18) -- the dark squares of the chequered flag

--- Where a line leaning like the flag's edge is at height y, if it meets the bottom edge at x.
local function lean(x, y)
  return x + (HEIGHT - y) * LEAN / HEIGHT
end

--- The flag: a block with a leaning right edge, round at the panel's corners.
local function block(color)
  draw.rect(0, 0, STRAIGHT, HEIGHT, color, theme.radius, ui.CornerFlags.Left)
  draw.quad(STRAIGHT - 1, 0, lean(FOOT, 0), 0, FOOT, HEIGHT, STRAIGHT - 1, HEIGHT, color)
end

--- The dark squares of the chequered flag, leaning with it.
local function squares()
  local rowHeight, columnWidth = HEIGHT / ROWS, FOOT / COLUMNS
  for row = 0, ROWS - 1 do
    local top, bottom = row * rowHeight, (row + 1) * rowHeight
    for column = (row + 1) % 2, COLUMNS - 1, 2 do
      local left, right = column * columnWidth, (column + 1) * columnWidth
      if column == 0 then
        -- The first column starts at the panel's straight left edge.
        local corner = row == 0 and ui.CornerFlags.TopLeft or row == ROWS - 1 and ui.CornerFlags.BottomLeft or nil
        draw.rect(0, top, 10, bottom, dark, corner and theme.radius or 0, corner)
        draw.quad(9, top, lean(right, top), top, lean(right, bottom), bottom, 9, bottom, dark)
      else
        draw.quad(lean(left, top), top, lean(right, top), top, lean(right, bottom), bottom, lean(left, bottom), bottom, dark)
      end
    end
  end
end

return function(dt, settings)
  state.touch()
  draw.begin(settings.scale, WIDTH, HEIGHT)
  local flag = state.session.flag
  local message = flag and MESSAGES[flag]
  if not message then
    if ui.windowHovered() then theme.placeholder(WIDTH, HEIGHT, 'Flags') end
    return
  end

  local color = flag == 'black' and black or theme.flags[flag]
  -- A black flag would vanish into the panel: a white stripe gives it its edge.
  local stripe = flag == 'black' and theme.flags.white or color
  if flag == 'yellow' then
    -- A yellow asks for attention: it dims and brightens slowly.
    local level = 0.85 + 0.15 * math.cos(state.clock * math.pi / 0.6)
    color = rgbm(body.r + (color.r - body.r) * level, body.g + (color.g - body.g) * level,
      body.b + (color.b - body.b) * level, 1)
    stripe = color
  end

  draw.rect(0, 0, WIDTH, HEIGHT, body, theme.radius)
  block(color)
  if flag == 'checkered' then squares() end
  local stripeFoot = FOOT + GAP
  draw.quad(lean(stripeFoot, 0), 0, lean(stripeFoot + STRIPE, 0), 0, stripeFoot + STRIPE, HEIGHT, stripeFoot, HEIGHT, stripe)
  draw.frame(0, 0, WIDTH, HEIGHT, theme.panelEdge, theme.radius, 1)
  draw.text(message[1], 18, TEXT, 13, WIDTH - 16, 37, draw.LEFT, theme.text, draw.fonts.semi)
  draw.text(message[2], 13, TEXT, 37, WIDTH - 16, 53, draw.LEFT, theme.dim, draw.fonts.regular)
end
