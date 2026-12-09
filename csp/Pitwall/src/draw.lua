-- Drawing helpers shared by every overlay.
--
-- An overlay is designed on a fixed grid of "design pixels" and drawn at any
-- size: draw.begin() takes the scale and the design size, and every function
-- below takes design coordinates. Nothing here allocates per call, since all
-- of it runs on every frame of the game.

local draw = {}

local originX, originY, scale = 0, 0, 1
local p1, p2, p3, p4 = vec2(), vec2(), vec2(), vec2()

-- One family in two weights: Bahnschrift, Windows' own cut of the DIN
-- lettering used on instruments and road signs. '@System' takes it from the
-- fonts installed in Windows instead of the game's font folders.
local Weight = ui.DWriteFont.Weight
draw.fonts = {
  regular = ui.DWriteFont('Bahnschrift', '@System'):weight(Weight.Regular),
  semi = ui.DWriteFont('Bahnschrift', '@System'):weight(Weight.SemiBold),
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

--- Starts an overlay: reserves its space in the window and sets the grid.
function draw.begin(newScale, width, height)
  local cursor = ui.getCursor()
  originX, originY, scale = cursor.x, cursor.y, newScale
  ui.dummy(p1:set(width * scale, height * scale))
end

function draw.rect(x1, y1, x2, y2, color, rounding, corners)
  ui.drawRectFilled(
    p1:set(originX + x1 * scale, originY + y1 * scale),
    p2:set(originX + x2 * scale, originY + y2 * scale),
    color, (rounding or 0) * scale, corners or ui.CornerFlags.All)
end

function draw.frame(x1, y1, x2, y2, color, rounding, thickness)
  ui.drawRect(
    p1:set(originX + x1 * scale, originY + y1 * scale),
    p2:set(originX + x2 * scale, originY + y2 * scale),
    color, (rounding or 0) * scale, ui.CornerFlags.All, (thickness or 1) * scale)
end

--- A rectangle fading from one colour at its left edge to another at its right.
function draw.fade(x1, y1, x2, y2, left, right)
  ui.drawRectFilledMultiColor(
    p1:set(originX + x1 * scale, originY + y1 * scale),
    p2:set(originX + x2 * scale, originY + y2 * scale),
    left, right, right, left)
end

function draw.line(x1, y1, x2, y2, color, thickness)
  ui.drawLine(
    p1:set(originX + x1 * scale, originY + y1 * scale),
    p2:set(originX + x2 * scale, originY + y2 * scale),
    color, (thickness or 1) * scale)
end

function draw.quad(x1, y1, x2, y2, x3, y3, x4, y4, color)
  ui.drawQuadFilled(
    p1:set(originX + x1 * scale, originY + y1 * scale),
    p2:set(originX + x2 * scale, originY + y2 * scale),
    p3:set(originX + x3 * scale, originY + y3 * scale),
    p4:set(originX + x4 * scale, originY + y4 * scale),
    color)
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

--- Text in a box: aligned left, centre or right, centred vertically, cut off at the box.
function draw.text(text, size, x1, y1, x2, y2, align, color, font)
  ui.pushDWriteFont(font or draw.fonts.regular)
  ui.dwriteDrawTextClipped(text, size * scale,
    p1:set(originX + x1 * scale, originY + y1 * scale),
    p2:set(originX + x2 * scale, originY + y2 * scale),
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
local DIGIT_CELL, MARK_CELL, SIGN_CELL = 0.58, 0.24, 0.54
local cells, characters = {}, {}
for byte = 48, 57 do cells[byte] = DIGIT_CELL end
cells[58], cells[46] = MARK_CELL, MARK_CELL -- : and .
cells[43], cells[45] = SIGN_CELL, SIGN_CELL -- + and -
for byte in pairs(cells) do characters[byte] = string.char(byte) end

--- A number in a box, like draw.text but with every digit the same width.
--- Returns where it ends, for a unit to follow. Text holding anything but
--- digits, signs, colons and points is drawn as ordinary text.
function draw.figures(text, size, x1, y1, x2, y2, align, color, font)
  local width = 0
  for k = 1, #text do
    local cell = cells[string.byte(text, k)]
    if not cell then
      draw.text(text, size, x1, y1, x2, y2, align, color, font)
      return x2
    end
    width = width + cell
  end
  width = width * size

  local x = x1
  if align == draw.RIGHT then x = x2 - width elseif align == draw.CENTER then x = (x1 + x2 - width) / 2 end
  local top, bottom = originY + y1 * scale, originY + y2 * scale
  ui.pushDWriteFont(font or draw.fonts.semi)
  for k = 1, #text do
    local byte = string.byte(text, k)
    local cell = cells[byte] * size
    ui.dwriteDrawTextClipped(characters[byte], size * scale,
      p1:set(originX + x * scale, top), p2:set(originX + (x + cell) * scale, bottom),
      draw.CENTER, draw.CENTER, false, color)
    x = x + cell
  end
  ui.popDWriteFont()
  return x
end

return draw
