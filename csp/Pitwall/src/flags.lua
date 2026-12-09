-- Flags: a marshal's light panel in the colour of the flag while one is out.
-- Nothing otherwise.

local draw = require('draw')
local theme = require('theme')
local state = require('state')

local WIDTH, HEIGHT = 396, 68
local PITCH = 8 -- distance between lamps
local LAMP = 4
local EDGE = 4 -- from the edge of the panel to the first lamp

local MESSAGES = {
  yellow = { 'Yellow flag', 'Incident ahead: no overtaking' },
  blue = { 'Blue flag', 'A faster car is behind: let it by' },
  white = { 'White flag', 'Last lap' },
  black = { 'Black flag', 'Return to the pits' },
  penalty = { 'Penalty', 'Serve your penalty in the pits' },
  checkered = { 'Chequered flag', 'Session over' },
}

local body = draw.rgb(8, 9, 10)
local darkLamp = draw.rgb(42, 42, 42)

--- The lamps: two rows all round the message and a block at the left.
local function lamps(color, pulse, chequered)
  local lit = pulse < 1 and draw.alpha(color, pulse) or color
  local columns = math.floor((WIDTH - EDGE * 2 - LAMP) / PITCH) + 1
  local lines = math.floor((HEIGHT - EDGE * 2 - LAMP) / PITCH) + 1
  for column = 0, columns - 1 do
    for line = 0, lines - 1 do
      local inWindow = column >= 11 and column < columns - 2 and line >= 2 and line < lines - 2
      if not inWindow then
        local lampColor = lit
        if chequered and (math.floor(column / 2) + math.floor(line / 2)) % 2 == 1 then lampColor = darkLamp end
        local x, y = EDGE + column * PITCH, EDGE + line * PITCH
        draw.rect(x, y, x + LAMP, y + LAMP, lampColor, 2)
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

  local color = theme.flags[flag]
  draw.rect(0, 0, WIDTH, HEIGHT, body, theme.radius)
  -- A yellow asks for attention: the lamps pulse slowly.
  local pulse = flag == 'yellow' and 0.7 + 0.3 * math.cos(state.clock * math.pi / 0.6) or 1
  lamps(color, pulse, flag == 'checkered')
  draw.frame(0, 0, WIDTH, HEIGHT, theme.panelEdge, theme.radius, 1)
  draw.text(message[1], 18, 100, 16, WIDTH - 24, 36, draw.LEFT, color, draw.fonts.semi)
  draw.text(message[2], 13, 100, 36, WIDTH - 24, 52, draw.LEFT, theme.dim, draw.fonts.regular)
end
