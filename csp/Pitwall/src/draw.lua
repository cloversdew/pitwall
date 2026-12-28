-- Drawing helpers shared by every overlay.
--
-- An overlay is designed on a fixed grid of "design pixels" and drawn at any
-- size: draw.begin() takes the scale and the design size, and every function
-- below takes design coordinates. Nothing here allocates per call, since all
-- of it runs on every frame of the game.

local draw = {}

local originX, originY, scale = 0, 0, 1
local p1, p2, p3, p4 = vec2(), vec2(), vec2(), vec2()
local floor = math.floor

-- Room kept around every overlay for its shadow, in design pixels.
draw.margin = 0

-- Type never gets smaller than this many real pixels, however small the
-- overlay: below it the letters close up.
local MIN_TEXT = 8

-- One family in two weights: Rubik, which comes with the app in fonts/ (see
-- OFL.txt there for its licence), so it looks the same on every PC.
--
-- The game normally rounds type sizes to a few steps, so that an overlay
-- drawn a little larger gets type of the old size in boxes of the new one.
-- Real sizes switch that off; sizes are whole pixels here (see textSize), so
-- the number of sizes the game has to keep stays small.
local FACE, FOLDER = 'Rubik', ac.dirname() .. '/fonts'
local Weight = ui.DWriteFont.Weight
draw.fonts = {
  regular = ui.DWriteFont(FACE, FOLDER):weight(Weight.Regular):allowRealSizes(true),
  semi = ui.DWriteFont(FACE, FOLDER):weight(Weight.SemiBold):allowRealSizes(true),
}

draw.LEFT = ui.Alignment.Start
draw.CENTER = ui.Alignment.Center
draw.RIGHT = ui.Alignment.End

--- Colour from 0..255 channels and an alpha of 0..1.
function draw.rgb(r, g, b, a)
  return rgbm(r / 255, g / 255, b / 255, a or 1)
end

--- The same colour with another alpha.
function draw.alpha(color, a)
  return rgbm(color.r, color.g, color.b, a)
end

-- Straight edges and type are put on whole pixels of the screen. Left where
-- the scale happens to put them, an edge between two pixels is drawn as a
-- grey smear over both, and letters go soft.
local function px(x) return originX + floor(x * scale + 0.5) end
local function py(y) return originY + floor(y * scale + 0.5) end

--- A hairline's width in real pixels: never thinner than one.
local function stroke(thickness)
  local width = floor((thickness or 1) * scale + 0.5)
  return width < 1 and 1 or width
end

--- Starts an overlay: reserves its space in the window and sets the grid.
function draw.begin(newScale, width, height)
  local cursor = ui.getCursor()
  scale = newScale
  local margin = floor(draw.margin * scale + 0.5)
  originX, originY = floor(cursor.x + 0.5) + margin, floor(cursor.y + 0.5) + margin
  ui.dummy(p1:set(floor(width * scale + 0.5) + margin * 2, floor(height * scale + 0.5) + margin * 2))
end

--- The corners of a box on whole pixels, at least one pixel each way.
local function box(x1, y1, x2, y2)
  local left, top, right, bottom = px(x1), py(y1), px(x2), py(y2)
  if right <= left and x2 > x1 then right = left + 1 end
  if bottom <= top and y2 > y1 then bottom = top + 1 end
  p1:set(left, top)
  p2:set(right, bottom)
end

function draw.rect(x1, y1, x2, y2, color, rounding, corners)
  box(x1, y1, x2, y2)
  ui.drawRectFilled(p1, p2, color, (rounding or 0) * scale, corners or ui.CornerFlags.All)
end

function draw.frame(x1, y1, x2, y2, color, rounding, thickness)
  box(x1, y1, x2, y2)
  ui.drawRect(p1, p2, color, (rounding or 0) * scale, ui.CornerFlags.All, stroke(thickness))
end

--- A rectangle fading from one colour at its left edge to another at its right.
function draw.fade(x1, y1, x2, y2, left, right)
  box(x1, y1, x2, y2)
  ui.drawRectFilledMultiColor(p1, p2, left, right, right, left)
end

--- A rectangle with a colour of its own in every corner. Boxes that share an
--- edge meet on the same pixel, and one that falls between two is left out,
--- so many side by side neither overlap nor leave a gap.
function draw.patch(x1, y1, x2, y2, topLeft, topRight, bottomRight, bottomLeft)
  p1:set(px(x1), py(y1))
  p2:set(px(x2), py(y2))
  if p2.x > p1.x and p2.y > p1.y then
    ui.drawRectFilledMultiColor(p1, p2, topLeft, topRight, bottomRight, bottomLeft)
  end
end

--- The width in design pixels of a column that is one real pixel wide, or
--- one design pixel in an overlay drawn larger than its design.
function draw.unit()
  return scale < 1 and 1 / scale or 1
end

--- A length in real pixels.
function draw.pixels(length)
  return length * scale
end

local white = rgbm(1, 1, 1, 1)

--- A rectangle, with round corners if wanted, shaded from one colour at its
--- top to another at its bottom.
function draw.gradient(x1, y1, x2, y2, top, bottom, rounding, corners)
  box(x1, y1, x2, y2)
  ui.beginGradientShade()
  ui.drawRectFilled(p1, p2, white, (rounding or 0) * scale, corners or ui.CornerFlags.All)
  ui.endGradientShade(p3:set(p1.x, p1.y), p4:set(p1.x, p2.y), top, bottom, true)
end

--- A slanted glint of light, strongest along its middle and gone at its
--- sides, that never reaches past `min` and `max`.
local clear = rgbm(1, 1, 1, 0)
function draw.glint(x, width, lean, y1, y2, min, max, light)
  local function across(at) return originX + math.max(min, math.min(max, at)) * scale end
  local top, bottom = originY + y1 * scale, originY + y2 * scale
  local half, middle = width / 2, originY + (y1 + y2) / 2 * scale
  -- Shaded square to its slanted sides, so that they fade out along their length.
  local tall = y2 - y1
  local step = half * tall * scale / (tall * tall + 4 * lean * lean)
  for side = 0, 1 do
    local left = x + side * half
    ui.beginGradientShade()
    ui.drawQuadFilled(p1:set(across(left + lean), top), p2:set(across(left + half + lean), top),
      p3:set(across(left + half - lean), bottom), p4:set(across(left - lean), bottom), white)
    local from = originX + left * scale
    ui.endGradientShade(p1:set(from, middle), p2:set(from + step * tall, middle + step * 2 * lean),
      side == 0 and clear or light, side == 0 and light or clear, true)
  end
end

-- A soft shadow is a stack of see-through boxes, each a step larger than
-- the one above it. The outer ones are the faintest, so the shadow is
-- darkest against what casts it and fades away without a rim.
local SHADOW_LAYERS = 8
local shadowColor = rgbm(0, 0, 0, 0) -- reused: only its opacity changes
local shadowShare = {} -- of the shadow's strength, per layer
do
  local function level(layer) return (1 - (layer - 0.5) / SHADOW_LAYERS) ^ 2 end
  for layer = 1, SHADOW_LAYERS do
    shadowShare[layer] = level(layer) - (layer < SHADOW_LAYERS and level(layer + 1) or 0)
  end
end

--- The shadow of a box: `spread` is how far it reaches past the box, `drop`
--- how far it falls below it, `strength` how dark it is right at the edge.
function draw.shadow(x1, y1, x2, y2, rounding, spread, strength, drop)
  for layer = 1, SHADOW_LAYERS do
    local grow = spread * layer / SHADOW_LAYERS
    shadowColor.mult = strength * shadowShare[layer]
    ui.drawRectFilled(
      p1:set(originX + (x1 - grow) * scale, originY + (y1 - grow + drop) * scale),
      p2:set(originX + (x2 + grow) * scale, originY + (y2 + grow + drop) * scale),
      shadowColor, (rounding + grow) * scale, ui.CornerFlags.All)
  end
end

--- The same for a box whose top is shifted to the right by `lean`; x1 and x2
--- are its corners at the bottom, and it stands from 0 to `height`.
function draw.slantedShadow(x1, x2, lean, height, spread, strength, drop)
  for layer = 1, SHADOW_LAYERS do
    local grow = spread * layer / SHADOW_LAYERS
    shadowColor.mult = strength * shadowShare[layer]
    local top, bottom = drop - grow, height + drop + grow
    draw.quad(x1 + lean - grow, top, x2 + lean + grow, top, x2 + grow, bottom, x1 - grow, bottom, shadowColor)
  end
end

--- A line. One that runs straight across or straight down is a hairline of
--- whole pixels; a slanted one is drawn where it falls.
function draw.line(x1, y1, x2, y2, color, thickness)
  if y1 == y2 then
    local width = stroke(thickness)
    local top = originY + floor(y1 * scale - width / 2 + 0.5)
    ui.drawRectFilled(p1:set(px(x1), top), p2:set(px(x2), top + width), color, 0, 0)
  elseif x1 == x2 then
    local width = stroke(thickness)
    local left = originX + floor(x1 * scale - width / 2 + 0.5)
    ui.drawRectFilled(p1:set(left, py(y1)), p2:set(left + width, py(y2)), color, 0, 0)
  else
    ui.drawLine(
      p1:set(originX + x1 * scale, originY + y1 * scale),
      p2:set(originX + x2 * scale, originY + y2 * scale),
      color, (thickness or 1) * scale)
  end
end

function draw.quad(x1, y1, x2, y2, x3, y3, x4, y4, color)
  ui.drawQuadFilled(
    p1:set(originX + x1 * scale, originY + y1 * scale),
    p2:set(originX + x2 * scale, originY + y2 * scale),
    p3:set(originX + x3 * scale, originY + y3 * scale),
    p4:set(originX + x4 * scale, originY + y4 * scale),
    color)
end

--- A four-sided shape shaded from one colour at its top to another at its bottom.
function draw.quadGradient(x1, y1, x2, y2, x3, y3, x4, y4, top, bottom)
  ui.beginGradientShade()
  draw.quad(x1, y1, x2, y2, x3, y3, x4, y4, white)
  ui.endGradientShade(p1:set(originX, originY + math.min(y1, y2) * scale), p2:set(originX, originY + math.max(y3, y4) * scale),
    top, bottom, true)
end

function draw.disc(x, y, radius, color, segments)
  ui.drawCircleFilled(p1:set(originX + x * scale, originY + y * scale), radius * scale, color, segments or 20)
end

function draw.ring(x, y, radius, color, thickness, segments)
  ui.drawCircle(p1:set(originX + x * scale, originY + y * scale), radius * scale, color, segments or 32,
    (thickness or 1) * scale)
end

-- Paths: add points, then stroke once.

function draw.point(x, y)
  ui.pathLineTo(p1:set(originX + x * scale, originY + y * scale))
end

--- Angles in radians: 0 points right, a quarter turn (pi / 2) points down.
function draw.arc(x, y, radius, from, to, segments)
  ui.pathArcTo(p1:set(originX + x * scale, originY + y * scale), radius * scale, from, to, segments or 24)
end

function draw.stroke(color, closed, thickness)
  ui.pathStroke(color, closed or false, (thickness or 1) * scale)
end

--- Makes a box clickable. Returns whether it was clicked, whether the mouse
--- is over it and whether it is held down. Draws nothing.
function draw.button(id, x1, y1, x2, y2, flags)
  box(x1, y1, x2, y2)
  ui.setCursor(p1)
  local pressed = ui.invisibleButton(id, p3:set(p2.x - p1.x, p2.y - p1.y), flags or ui.ButtonFlags.None)
  local hovered = ui.itemHovered()
  if hovered then ui.setMouseCursor(ui.MouseCursor.Hand) end
  return pressed, hovered, ui.itemActive()
end

--- How far across the overlay the mouse is.
function draw.mouseX()
  return (ui.mouseLocalPos().x - originX) / scale
end

--- A type size in whole real pixels.
local function textSize(size)
  local pixels = floor(size * scale + 0.5)
  return pixels < MIN_TEXT and MIN_TEXT or pixels
end

--- Text in a box: aligned left, centre or right, centred vertically, cut off at the box.
function draw.text(text, size, x1, y1, x2, y2, align, color, font)
  ui.pushDWriteFont(font or draw.fonts.regular)
  ui.dwriteDrawTextClipped(text, textSize(size), p1:set(px(x1), py(y1)), p2:set(px(x2), py(y2)),
    align or draw.LEFT, draw.CENTER, false, color)
  ui.popDWriteFont()
end

-- Names of drivers and cars can be longer than their column. Cut off at the
-- box they would end in half a letter, so they are shortened to what fits,
-- with an ellipsis. Measuring is slow: every answer is remembered, and this
-- is for the few-times-a-second code that prepares rows, not for every frame.
local fitted, fittedCount = {}, 0

--- The first `bytes` bytes of the text, without splitting a UTF-8 character
--- or leaving a space at the end.
local function head(text, bytes)
  while bytes > 0 do
    local following = string.byte(text, bytes + 1)
    if not following or following < 128 or following >= 192 then break end
    bytes = bytes - 1
  end
  return (string.gsub(string.sub(text, 1, bytes), '%s+$', ''))
end

--- The text if it fits `width` design pixels at this size, otherwise as much
--- of it as fits, ending in an ellipsis. Call from a window's drawing code.
function draw.fit(text, size, width, font)
  font = font or draw.fonts.regular
  local key = (font == draw.fonts.semi and 's' or 'r') .. size .. '/' .. width .. '/' .. text
  local known = fitted[key]
  if known then return known end

  local result = text
  ui.pushDWriteFont(font)
  if ui.measureDWriteText(text, size).x > width then
    local low, high = 0, #text -- bytes of the text kept
    while low < high do
      local middle = math.floor((low + high + 1) / 2)
      if ui.measureDWriteText(head(text, middle) .. '…', size).x <= width then low = middle else high = middle - 1 end
    end
    result = head(text, low) .. '…'
  end
  ui.popDWriteFont()

  if fittedCount >= 400 then fitted, fittedCount = {}, 0 end -- names of sessions long gone
  fitted[key] = result
  fittedCount = fittedCount + 1
  return result
end

-- Figures. The typeface's digits differ in width (its 1 is much narrower
-- than its 0) and the game's text drawing has no switch for equal-width
-- digits, so a number is set one character at a time in cells of a fixed
-- width. Times then line up in columns and do not shuffle as they count.
-- Cell widths are shares of the type size, a little over the widest glyph.
local DIGIT_CELL, MARK_CELL, SIGN_CELL = 0.68, 0.29, 0.63
local cells, characters = {}, {}
for byte = 48, 57 do cells[byte] = DIGIT_CELL end
cells[58], cells[46] = MARK_CELL, MARK_CELL -- : and .
cells[43], cells[45] = SIGN_CELL, SIGN_CELL -- + and -
for byte in pairs(cells) do characters[byte] = string.char(byte) end

--- A number in a box, like draw.text but with every digit the same width.
--- Returns where it ends, for a unit to follow. Text holding anything but
--- digits, signs, colons and points is drawn as ordinary text.
function draw.figures(text, size, x1, y1, x2, y2, align, color, font)
  local pixels = textSize(size)
  -- Cells are whole pixels wide, so every digit sits the same way on the
  -- screen's grid and a column of times stays a column at any size.
  local width = 0
  for k = 1, #text do
    local cell = cells[string.byte(text, k)]
    if not cell then
      draw.text(text, size, x1, y1, x2, y2, align, color, font)
      return x2
    end
    width = width + floor(cell * pixels + 0.5)
  end

  local x = px(x1)
  if align == draw.RIGHT then
    x = px(x2) - width
  elseif align == draw.CENTER then
    x = floor((px(x1) + px(x2) - width) / 2 + 0.5)
  end
  local top, bottom = py(y1), py(y2)
  ui.pushDWriteFont(font or draw.fonts.semi)
  for k = 1, #text do
    local byte = string.byte(text, k)
    local cell = floor(cells[byte] * pixels + 0.5)
    -- The box is wider than the cell: it only centres the character, and
    -- must not shave the edge off a wide one.
    ui.dwriteDrawTextClipped(characters[byte], pixels, p1:set(x - cell, top), p2:set(x + cell * 2, bottom),
      draw.CENTER, draw.CENTER, false, color)
    x = x + cell
  end
  ui.popDWriteFont()
  return (x - originX) / scale
end

return draw
