-- What the styles of several overlays are made of: slanted plates, type with
-- a dark rim for over the track, the dot at the live end of a graph, and the
-- easing of what moves.

local draw = require('draw')
local theme = require('theme')

local parts = {
  ink = draw.rgb(16, 14, 8), -- type on a lit bar or plate
  goldTop = draw.rgb(255, 214, 84), goldBottom = draw.rgb(226, 168, 14),
  slabTop = draw.rgb(30, 31, 36), slabBottom = draw.rgb(9, 10, 12),
  pitTop = draw.rgb(2, 2, 3), pitBottom = draw.rgb(12, 13, 15),
}

function parts.clamp(value)
  return math.max(0, math.min(1, value))
end

function parts.easeOut(share)
  return 1 - (1 - parts.clamp(share)) ^ 3
end

function parts.easeBoth(share)
  share = parts.clamp(share)
  return share * share * (3 - 2 * share)
end

--- A plate from y1 to y2 whose top is shifted to the right by `lean`; x1 and
--- x2 are its corners at the bottom.
function parts.slab(x1, x2, y1, y2, lean, top, bottom)
  draw.quadGradient(x1 + lean, y1, x2 + lean, y1, x2, y2, x1, y2, top, bottom)
end

local rim = draw.rgb(0, 0, 0, 0.4)

--- Text or a number with a dark rim, to be read against anything. Returns
--- where a number ends.
function parts.lifted(write, text, size, x1, y1, x2, y2, align, color)
  local font = draw.fonts.semi
  for side = -1, 1, 2 do
    write(text, size, x1 + side, y1 + 1, x2 + side, y2 + 1, align, rim, font)
    write(text, size, x1, y1 + 1 + side, x2, y2 + 1 + side, align, rim, font)
  end
  return write(text, size, x1, y1, x2, y2, align, color, font)
end

local drop = draw.rgb(0, 0, 0, 0.7)

--- The same with a single shadow, for where there is a lot of it.
function parts.shadowed(write, text, size, x1, y1, x2, y2, align, color)
  write(text, size, x1 + 1, y1 + 1, x2 + 1, y2 + 1, align, drop, draw.fonts.semi)
  write(text, size, x1, y1, x2, y2, align, color, draw.fonts.semi)
end

local halo = rgbm(0, 0, 0, 1)

function parts.liveDot(x, y, color)
  halo.r, halo.g, halo.b, halo.mult = color.r, color.g, color.b, 0.3
  draw.disc(x, y, 6.5, halo)
  draw.disc(x, y, 3.6, color)
  draw.disc(x, y, 1.5, theme.text)
end

return parts
