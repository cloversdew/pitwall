-- The settings window: a line per overlay with a switch and its size, and
-- under it what only that overlay has. Drawn like the overlays; what can be
-- clicked is an invisible button of the game's under the picture. Dragging
-- anywhere else moves the window.

local draw = require('draw')
local theme = require('theme')
local inputs = require('inputs')
local delta = require('delta')
local standings = require('standings')
local tyres = require('tyres')
local boost = require('boost')

local WIDTH = 400
local ROW, EXTRA_ROW, EXTRA_END = 34, 28, 4 -- an overlay, a line of its own settings, the room after those
local PADDING = 6
local FOOTER = 54
local SIZE_MIN, SIZE_MAX, SIZE_STEP = 60, 200, 5 -- percent

-- Columns: the switch, the name, then the slider and its figure. The first
-- of an overlay's own settings starts where the sliders do, a second one
-- ends where the figures do.
local LEFT, NAME, CONTROL, CONTROL_END, RIGHT = 12, 52, 154, 332, 388
local SECOND_LABEL = 240
local SWITCH = 30
local STEPPER, STEPPER_BUTTON = 72, 24

-- What only one overlay has, two to a line: the label, the key it is stored
-- under, and for a number its range and how it is written. Without a range it
-- is a switch; with a list of names it is a choice, which takes a whole line.
-- Lines with a `when` are only there while it holds.
local function hasParts(config) return config.inputsStyle > 1 end
local function isClassicDelta(config) return config.deltaStyle == 1 end
local function isFloatingDelta(config) return config.deltaStyle == 5 end
local EXTRAS = {
  relative = {
    { { 'Cars ahead', 'relativeAhead', 1, 6, '%d' }, { 'Cars behind', 'relativeBehind', 1, 6, '%d' } },
  },
  trackmap = { { { 'Turn numbers', 'mapNumbers' }, { 'Next corner', 'mapCorner' } } },
  standings = {
    { { 'Style', 'standingsStyle', names = standings.NAMES } },
    { { 'Rows', 'standingsRows', 3, 30, '%d' } },
  },
  boost = { { { 'Style', 'boostStyle', names = boost.NAMES } } },
  tyres = { { { 'Style', 'tyresStyle', names = tyres.NAMES } } },
  inputs = {
    { { 'Style', 'inputsStyle', names = inputs.NAMES } },
    { { 'Percentages', 'inputsPercent' }, { 'ABS and TC', 'inputsAssists' }, when = hasParts },
    { { 'Rev light', 'inputsRevs' }, { 'Steering', 'inputsSteering' }, when = hasParts },
    { { 'Clutch', 'inputsClutch' }, when = hasParts },
  },
  delta = {
    { { 'Style', 'deltaStyle', names = delta.NAMES } },
    { { 'Bar range', 'deltaRange', 1, 5, '±%d s' }, { 'Sectors', 'deltaSectors' }, when = isClassicDelta },
    { { 'Bar range', 'deltaRange', 1, 5, '±%d s' }, when = isFloatingDelta },
  },
}

local HINT = {
  'Drag an overlay to move it. Boost, Radar and Flags show up only',
  'when needed: hover over their place to see an outline.',
}

local offEdge, hoverEdge = draw.rgb(255, 255, 255, 0.16), draw.rgb(255, 255, 255, 0.4)
local offKnob, onKnob = draw.rgb(141, 145, 154), draw.rgb(20, 20, 20)
local offName = draw.rgb(150, 154, 163)
local offTrack, trackEdge = draw.rgb(102, 106, 114), draw.rgb(255, 255, 255, 0.08)
local spent = draw.rgb(255, 255, 255, 0.2) -- a minus or plus at the end of its range

local function clamp(value, min, max)
  return math.max(min, math.min(max, value))
end

-- Where every switch's knob is, from 0 (off) to 1 (on): it slides across.
local SLIDE = 0.12 -- seconds
local knobs = {}

local function switch(id, x1, y, open, hovered, dt)
  local at = knobs[id] or (open and 1 or 0)
  at = open and math.min(1, at + dt / SLIDE) or math.max(0, at - dt / SLIDE)
  knobs[id] = at

  local y1, x2, y2 = y - 8, x1 + SWITCH, y + 8
  if open then theme.fill(x1, y1, x2, y2, theme.accent, 8) else theme.well(x1, y1, x2, y2, 8) end
  if hovered or not open then draw.frame(x1, y1, x2, y2, hovered and hoverEdge or offEdge, 8, 1) end
  draw.disc(x1 + 8 + 14 * at, y, 5, open and onKnob or offKnob)
end

--- The size slider. Returns the percentage it is dragged to, or nothing.
local function slider(overlay, y, percent, open)
  local _, hovered, held = draw.button(overlay.sliderId, CONTROL - 8, y - 12, CONTROL_END + 8, y + 12)
  local picked
  if held then
    local share = clamp((draw.mouseX() - CONTROL) / (CONTROL_END - CONTROL), 0, 1)
    percent = SIZE_MIN + math.floor(share * (SIZE_MAX - SIZE_MIN) / SIZE_STEP + 0.5) * SIZE_STEP
    picked = percent
  end

  local x = CONTROL + (CONTROL_END - CONTROL) * clamp((percent - SIZE_MIN) / (SIZE_MAX - SIZE_MIN), 0, 1)
  theme.well(CONTROL, y - 2, CONTROL_END, y + 2, 2)
  draw.frame(CONTROL - 1, y - 3, CONTROL_END + 1, y + 3, trackEdge, 3, 1)
  if x > CONTROL then theme.fill(CONTROL, y - 2, x, y + 2, open and theme.gauge or offTrack, 2) end
  draw.disc(x, y, (hovered or held) and 7 or 6, (open or hovered or held) and theme.text or offKnob)
  draw.text(string.format('%d%%', percent), 13, CONTROL_END + 8, y - 12, RIGHT, y + 12, draw.RIGHT,
    open and theme.text or offName, draw.fonts.semi)
  return picked
end

--- A value between a minus and a plus; holding one down keeps it going.
local function stepper(x, y, extra, config, set)
  local key, min, max = extra[2], extra[3], extra[4]
  local value = config[key]
  local top, bottom, right = y - 12, y + 12, x + STEPPER
  local less, lessHovered = draw.button(extra.lessId, x, top, x + STEPPER_BUTTON, bottom, ui.ButtonFlags.Repeat)
  local more, moreHovered = draw.button(extra.moreId, right - STEPPER_BUTTON, top, right, bottom, ui.ButtonFlags.Repeat)
  if less and value > min then set(key, value - 1) elseif more and value < max then set(key, value + 1) end

  theme.well(x, top, right, bottom, 5)
  draw.frame(x, top, right, bottom, theme.panelEdge, 5, 1)
  local minus = value <= min and spent or lessHovered and theme.text or theme.dim
  local plus = value >= max and spent or moreHovered and theme.text or theme.dim
  local minusX, plusX = x + 12, right - 12
  draw.rect(minusX - 4, y - 0.5, minusX + 4, y + 0.5, minus)
  draw.rect(plusX - 4, y - 0.5, plusX + 4, y + 0.5, plus)
  draw.rect(plusX - 0.5, y - 4, plusX + 0.5, y + 4, plus)
  draw.text(string.format(extra[5], config[key]), 13, x + 18, top, right - 18, bottom, draw.CENTER, theme.text, draw.fonts.semi)
end

--- One of a list of names, between two arrows. It goes round, and a click on
--- the name takes the next one too.
local function choice(x1, x2, y, extra, config, set)
  local key, names = extra[2], extra.names
  local top, bottom = y - 12, y + 12
  local back, backHovered = draw.button(extra.lessId, x1, top, x1 + STEPPER_BUTTON, bottom)
  local on, onHovered = draw.button(extra.moreId, x1 + STEPPER_BUTTON, top, x2, bottom)
  local value = names[config[key]] and config[key] or 1
  if back then value = (value - 2) % #names + 1 elseif on then value = value % #names + 1 end
  if value ~= config[key] then set(key, value) end

  theme.well(x1, top, x2, bottom, 5)
  draw.frame(x1, top, x2, bottom, theme.panelEdge, 5, 1)
  local function arrow(x, side, color)
    draw.point(x - 2 * side, y - 4)
    draw.point(x + 2 * side, y)
    draw.point(x - 2 * side, y + 4)
    draw.stroke(color, false, 1.5)
  end
  arrow(x1 + 13, -1, backHovered and theme.text or theme.dim)
  arrow(x2 - 13, 1, onHovered and theme.text or theme.dim)
  draw.text(names[value], 13, x1 + STEPPER_BUTTON, top, x2 - STEPPER_BUTTON, bottom, draw.CENTER, theme.text, draw.fonts.semi)
end

--- One line of an overlay's own settings.
local function extraLine(line, middle, config, set, dt)
  for k, extra in ipairs(line) do
    local isSwitch = extra[3] == nil and not extra.names
    local label, control = k == 1 and NAME or SECOND_LABEL, k == 1 and CONTROL or RIGHT - (isSwitch and SWITCH or STEPPER)
    local lit = false
    if extra.names then
      choice(control, CONTROL_END, middle, extra, config, set)
    elseif isSwitch then
      local flipped, over = draw.button(extra.toggleId, label - 6, middle - 12, control + SWITCH + 6, middle + 12)
      if flipped then set(extra[2], not config[extra[2]]) end
      switch(extra.toggleId, control, middle, config[extra[2]], over, dt)
      lit = over
    else
      stepper(control, middle, extra, config, set)
    end
    draw.text(extra[1], 12, label, middle - 12, control - 4, middle + 12, draw.LEFT, lit and theme.text or theme.dim)
  end
end

--- How tall an overlay's own settings are now.
local function extrasHeight(lines, config)
  local height = EXTRA_END
  for _, line in ipairs(lines) do
    if not line.when or line.when(config) then height = height + EXTRA_ROW end
  end
  return height
end

local function closeButton()
  local size = theme.headerHeight
  local pressed, hovered = draw.button('close', WIDTH - size, 0, WIDTH, size)
  local x, y, color = WIDTH - size / 2 - 2, size / 2, hovered and theme.text or theme.dim
  draw.line(x - 4, y - 4, x + 4, y + 4, color, 1.5)
  draw.line(x - 4, y + 4, x + 4, y - 4, color, 1.5)
  return pressed
end

-- Names for the game's buttons, made once instead of on every frame.
for _, lines in pairs(EXTRAS) do
  for _, line in ipairs(lines) do
    for _, extra in ipairs(line) do
      extra.lessId, extra.moreId, extra.toggleId = 'less ' .. extra[2], 'more ' .. extra[2], 'toggle ' .. extra[2]
    end
  end
end

--- `overlays` are the app's windows, `set(key, value)` changes a setting in
--- `config` and keeps it.
return function(dt, config, set, overlays)
  local height = theme.headerHeight + PADDING * 2 + FOOTER
  for _, overlay in ipairs(overlays) do
    height = height + ROW + (EXTRAS[overlay.id] and extrasHeight(EXTRAS[overlay.id], config) or 0)
  end

  draw.begin(1, WIDTH, height)
  theme.panelBox(WIDTH, height)
  theme.header(WIDTH, '')
  theme.mark(17, theme.headerHeight / 2, 15, theme.accent)
  draw.text('Pitwall', 14, 29, 0, WIDTH - 40, theme.headerHeight, draw.LEFT, theme.text, draw.fonts.semi)
  if closeButton() then ac.setWindowOpen('main', false) end

  local y = theme.headerHeight + PADDING
  for _, overlay in ipairs(overlays) do
    overlay.switchId = overlay.switchId or 'switch ' .. overlay.id
    overlay.sliderId = overlay.sliderId or 'size ' .. overlay.id
    local middle = y + ROW / 2

    -- The name is part of the switch: a larger thing to hit from the driving seat.
    local open = ac.isWindowOpen(overlay.id)
    local pressed, hovered = draw.button(overlay.switchId, LEFT - 6, y + 1, CONTROL - 12, y + ROW - 1)
    if pressed then
      open = not open
      ac.setWindowOpen(overlay.id, open)
    end
    switch(overlay.switchId, LEFT, middle, open, hovered, dt)
    draw.text(overlay.name, 13, NAME, y, CONTROL - 12, y + ROW, draw.LEFT, (open or hovered) and theme.text or offName)

    local percent = slider(overlay, middle, math.floor(config[overlay.scaleKey] * 100 + 0.5), open)
    if percent and percent / 100 ~= config[overlay.scaleKey] then set(overlay.scaleKey, percent / 100) end
    y = y + ROW

    local lines = EXTRAS[overlay.id]
    if lines then
      -- Measured before anything is clicked: the window was sized for these lines.
      local below = y + extrasHeight(lines, config)
      for _, line in ipairs(lines) do
        if y + EXTRA_ROW < below and (not line.when or line.when(config)) then
          extraLine(line, y + 11, config, set, dt)
          y = y + EXTRA_ROW
        end
      end
      y = below
    end
  end

  y = y + PADDING
  draw.line(1, y + 0.5, WIDTH - 1, y + 0.5, theme.line, 1)
  for k, line in ipairs(HINT) do
    draw.text(line, 12, LEFT, y + 9 + (k - 1) * 17, WIDTH - 8, y + 26 + (k - 1) * 17, draw.LEFT, theme.dim)
  end
end
