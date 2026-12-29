-- Runs the Pitwall CSP app against a mock of the CSP Lua API and a simulated
-- race, and writes what each window drew as an SVG. APP and OUT are globals
-- set by run.js, and so is SIZE when it is asked for every overlay at one
-- size, and SECTOR_ENDS for a track with other sectors than the usual three.
-- PART is 'race' for the first scenario, 'styles' for every style of every
-- overlay, and 'settings' for the settings window and all that follows it.

package.path = APP .. '/?.lua;' .. APP .. '/src/?.lua;' .. package.path
function package.add(dir) end

-- ---------------------------------------------------------------- vectors
local vecMeta = {}
vecMeta.__index = vecMeta
function vecMeta:set(x, y) self.x, self.y = x, y return self end
function vec2(x, y) return setmetatable({ x = x or 0, y = y or 0 }, vecMeta) end

function rgbm(r, g, b, m) return { r = r or 0, g = g or 0, b = b or 0, mult = m == nil and 1 or m } end

-- --------------------------------------------------------------------- ui
local ops = {}
local path = {}
local fontStack = {}
local cursor = vec2(0, 0)
local extent = vec2(0, 0)
HOVERED = false

local function col(c)
  assert(type(c) == 'table' and c.r and c.mult, 'colour expected')
  return string.format('rgba(%d,%d,%d,%.3f)', math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5),
    math.floor(c.b * 255 + 0.5), c.mult)
end
local function num(v) assert(type(v) == 'number' and v == v, 'number expected, got ' .. tostring(v)) return v end
local function pt(p) assert(type(p) == 'table' and p.x and p.y, 'vec2 expected') return num(p.x), num(p.y) end

local fontMeta = {}
fontMeta.__index = fontMeta
function fontMeta:weight(w) assert(type(w) == 'number', 'unknown font weight') self.w = w return self end
function fontMeta:allowRealSizes(allow) assert(allow == nil or type(allow) == 'boolean') return self end

ui = {
  Alignment = { Start = -1, Center = 0, End = 1 },
  CornerFlags = { None = 0, TopLeft = 1, TopRight = 2, BottomLeft = 4, BottomRight = 8, Top = 3, Bottom = 12,
                  Left = 5, Right = 10, All = 15 },
}
ui.DWriteFont = setmetatable({
  Weight = { Thin = 100, UltraLight = 200, Light = 300, SemiLight = 350, Regular = 400, Medium = 500,
             SemiBold = 600, Bold = 700, UltraBold = 800, Black = 900, UltraBlack = 950 },
}, { __call = function(_, name, dir)
  assert(type(name) == 'string' and name ~= '', 'font name expected')
  assert(dir == nil or type(dir) == 'string', 'font folder must be a string')
  return setmetatable({ name = name, dir = dir, w = 400 }, fontMeta)
end })

function ui.getCursor() return vec2(cursor.x, cursor.y) end
function ui.dummy(size) extent.x, extent.y = pt(size) end
function ui.windowHovered() return HOVERED end
function ui.drawRectFilled(a, b, color, rounding, corners)
  local x1, y1 = pt(a) local x2, y2 = pt(b)
  assert(x2 >= x1 and y2 >= y1, 'rect upside down')
  ops[#ops + 1] = { 'rect', x1, y1, x2, y2, col(color), num(rounding or 0), corners or 15 }
end
function ui.drawRect(a, b, color, rounding, corners, thickness)
  local x1, y1 = pt(a) local x2, y2 = pt(b)
  ops[#ops + 1] = { 'frame', x1, y1, x2, y2, col(color), num(rounding or 0), num(thickness or 1) }
end
function ui.drawRectFilledMultiColor(a, b, tl, tr, br, bl)
  local x1, y1 = pt(a) local x2, y2 = pt(b)
  assert(x2 >= x1 and y2 >= y1, 'rect upside down')
  ops[#ops + 1] = { 'fade', x1, y1, x2, y2, col(tl), col(tr), col(br), col(bl) }
end
-- Everything drawn between the two calls takes its colour from a gradient
-- running from the first point to the second.
local shadeFrom = nil
function ui.beginGradientShade()
  assert(not shadeFrom, 'gradient shade already open')
  shadeFrom = #ops + 1
end
function ui.endGradientShade(a, b, from, to, useAlpha)
  assert(shadeFrom, 'no gradient shade open')
  local x1, y1 = pt(a) local x2, y2 = pt(b)
  assert(x1 ~= x2 or y1 ~= y2, 'gradient has no length')
  for k = shadeFrom, #ops do ops[k].grad = { x1, y1, x2, y2, col(from), col(to) } end
  shadeFrom = nil
end
function ui.drawLine(a, b, color, thickness)
  local x1, y1 = pt(a) local x2, y2 = pt(b)
  ops[#ops + 1] = { 'line', x1, y1, x2, y2, col(color), num(thickness or 1) }
end
function ui.drawQuadFilled(a, b, c, d, color)
  local x1, y1 = pt(a) local x2, y2 = pt(b) local x3, y3 = pt(c) local x4, y4 = pt(d)
  ops[#ops + 1] = { 'quad', x1, y1, x2, y2, x3, y3, x4, y4, col(color) }
end
function ui.drawCircleFilled(p, radius, color, segments)
  local x, y = pt(p)
  ops[#ops + 1] = { 'disc', x, y, num(radius), col(color) }
end
function ui.drawCircle(p, radius, color, segments, thickness)
  local x, y = pt(p)
  ops[#ops + 1] = { 'ring', x, y, num(radius), col(color), num(thickness or 1) }
end
function ui.pathLineTo(p) local x, y = pt(p) path[#path + 1] = x path[#path + 1] = y end
function ui.pathArcTo(center, radius, from, to, segments)
  local cx, cy = pt(center)
  segments = segments or 10
  for k = 0, segments do
    local a = from + (to - from) * k / segments
    path[#path + 1] = cx + math.cos(a) * radius
    path[#path + 1] = cy + math.sin(a) * radius
  end
end
function ui.pathStroke(color, closed, thickness)
  ops[#ops + 1] = { 'path', path, col(color), closed and true or false, num(thickness or 1) }
  path = {}
end
function ui.pushDWriteFont(font) assert(type(font) == 'table' and font.w, 'font expected') fontStack[#fontStack + 1] = font end
function ui.popDWriteFont() assert(#fontStack > 0, 'font stack empty') fontStack[#fontStack] = nil end
-- The rig cannot read a font file, so text is measured from a table: the
-- advance widths of the typeface's characters 32 to 126 in thousandths of
-- the type size, regular weight. Anything else counts as 0.56.
local ADVANCES = {
  Rubik = {
    245, 245, 374, 697, 618, 761, 694, 218, 338, 338, 446, 622, 249, 484, 252, 481, 635, 428, 587, 601, 621, 594, 603,
    513, 636, 593, 256, 271, 492, 570, 491, 531, 832, 670, 668, 666, 689, 606, 584, 681, 713, 273, 634, 601, 563, 794,
    694, 677, 642, 677, 655, 622, 579, 701, 654, 801, 633, 647, 600, 326, 481, 326, 432, 748, 337, 552, 595, 552, 595,
    560, 385, 597, 609, 242, 254, 516, 243, 889, 606, 574, 596, 596, 380, 510, 391, 602, 554, 802, 539, 551, 509, 368,
    233, 368, 560,
  },
}
function ui.measureDWriteText(text, size)
  assert(type(text) == 'string', 'text must be a string, got ' .. type(text))
  assert(#fontStack > 0, 'no font pushed')
  local advances = assert(ADVANCES[fontStack[#fontStack].name], 'no advance widths for this typeface in the rig')
  local width = 0
  for _, code in utf8.codes(text) do width = width + (advances[code - 31] or 560) end
  return vec2(width * num(size) / 1000, size * 1.2)
end
function ui.dwriteDrawTextClipped(text, size, a, b, h, v, wrap, color)
  assert(type(text) == 'string', 'text must be a string, got ' .. type(text))
  local x1, y1 = pt(a) local x2, y2 = pt(b)
  assert(#fontStack > 0, 'no font pushed')
  ops[#ops + 1] = { 'text', text, num(size), x1, y1, x2, y2, h, col(color), fontStack[#fontStack].w,
    fontStack[#fontStack].name }
end
-- widgets of the settings window
ui.ButtonFlags = { None = 0, Repeat = 1 }
ui.MouseCursor = { Hand = 7 }
local buttons, lastButton = {}, nil -- where each button of the frame is
local mouse = { x = -1, y = -1, clicked = nil, held = nil } -- what the mouse does, by the button's name
function ui.setCursor(p) cursor.x, cursor.y = pt(p) end
function ui.setMouseCursor(kind) num(kind) end
function ui.mouseLocalPos() return vec2(mouse.x, mouse.y) end
function ui.invisibleButton(id, size, flags)
  local width, height = pt(size)
  num(flags)
  assert(not buttons[id], 'two buttons called ' .. id)
  assert(cursor.x + width <= extent.x and cursor.y + height <= extent.y, id .. ': outside the window')
  buttons[id] = { cursor.x, cursor.y, cursor.x + width, cursor.y + height }
  lastButton = id
  return mouse.clicked == id
end
function ui.itemHovered() return mouse.clicked == lastButton or mouse.held == lastButton end
function ui.itemActive() return mouse.held == lastButton end

-- --------------------------------------------------------------------- ac
ac = {
  SessionType = { Undefined = 0, Practice = 1, Qualify = 2, Race = 3, Hotlap = 4, TimeAttack = 5, Drift = 6, Drag = 7 },
  FlagType = { None = 0, Start = 1, Caution = 2, Stop = 5, ReturnToPits = 8, FasterCar = 12, Finished = 13, OneLapLeft = 14 },
}

local TRACK_LENGTH = 4200
local winding = false
local function trackPoint(progress)
  local a = progress * math.pi * 2
  if winding then -- six lobes, with real corners between them
    local r = 480 + 170 * math.sin(a * 6)
    return { x = math.cos(a) * r, y = 0, z = math.sin(a) * r }
  end
  -- a kidney-shaped loop
  local r = 500 + 140 * math.sin(a * 2) + 60 * math.cos(a * 3)
  return { x = math.cos(a) * r * 1.3, y = 0, z = math.sin(a) * r }
end

local sim = {
  carsCount = 8, focusedCar = 0, dt = 1 / 30, frame = 0, raceSessionType = ac.SessionType.Race,
  raceFlagType = ac.FlagType.None, sessionTimeLeft = 0, currentSessionIndex = 0, trackLengthM = TRACK_LENGTH,
  isTrackOpen = false,
}
local session = { laps = 12, isTimedRace = false, type = ac.SessionType.Race }
local NAMES = { 'You', 'Tomás Herrera', 'Marta Vidal', 'Dario Conti', 'Kenji Arakawa', 'Lucie Fontaine',
                'Sven Åkesson', 'Maximilian von Hohenberg-Schwarzenau' }
local MODELS = { 'ferrari_488_gt3', 'ferrari_488_gt3', 'porsche_911_gt3_r', 'mclaren_650_gt3', 'mclaren_650_gt3',
                 'porsche_911_gt3_r', 'audi_r8_lms', 'audi_r8_lms' }
local MODEL_NAMES = { ferrari_488_gt3 = 'Ferrari 488 GT3', porsche_911_gt3_r = 'Porsche 911 GT3 R 2016',
                      mclaren_650_gt3 = 'McLaren 650 GT3', audi_r8_lms = 'Audi R8 LMS GT3 Evo II Endurance 2022' }
local cars = {}

-- The game's lists count from 0 and answer to #.
local function list(values)
  return setmetatable({}, { __index = function(_, k)
    assert(type(k) == 'number' and k >= 0, 'lists of splits count from 0')
    return values[k + 1]
  end, __len = function() return #values end })
end
local SPLITS = SECTOR_ENDS or { 0, 0.31, 0.66 } -- the start line, then where sectors end
sim.lapSplits = list(SPLITS)
local function zeroes()
  local t = {}
  for k = 1, #SPLITS do t[k] = 0 end
  return t
end

local function newCar(index)
  local wheels = {}
  for k = 0, 3 do
    wheels[k] = { tyreOptimumTemperature = 85, tyreInsideTemperature = 92 + k * 4, tyreMiddleTemperature = 86 + k,
                  tyreOutsideTemperature = 70 + k * 5, tyreCoreTemperature = 84 + k * 3, tyrePressure = 27.2 + k * 0.1,
                  tyreWear = 0.02 * k }
  end
  return {
    index = index, splinePosition = 0, lapCount = 0, speedMs = 0, racePosition = index + 1,
    bestLapTimeMs = 0, previousLapTimeMs = 0, lapTimeMs = 0, isConnected = true, isInPit = false, isInPitlane = false,
    isHidingLabels = false, position = { x = 0, y = 0, z = 0 }, look = { x = 1, y = 0, z = 0 },
    gas = 0, brake = 0, clutch = 1, rpm = 4000, rpmLimiter = index == 1 and 0 or 8000,
    absInAction = false, tractionControlInAction = false, steer = 0, gear = 3, speedKmh = 0, fuel = 60, maxFuel = 110,
    kersPresent = index == 0, kersMaxKJ = index == 0 and 4000 or 0, kersCharge = index == 0 and 0.62 or 0, kersInput = 0,
    kersCurrentKJ = 0, kersCharging = false, mgukDelivery = 3, mgukDeliveryCount = index == 0 and 4 or 0,
    mgukRecovery = 5, mguhChargingBatteries = true, performanceMeter = 0, isLapValid = true, wheels = wheels,
    currentSplits = list({}), lastSplits = list({}), bestSplits = list(zeroes()), isLastLapValid = true,
    splits = {}, bests = zeroes(),
    pace = 56 - index * 0.35, grid = 0.985 - index * 0.004,
  }
end

function ac.dirname() return APP end
function ac.getSim() return sim end
function ac.getCar(index) return cars[index] end
function ac.getSession() return session end
function ac.getDriverName(index) return NAMES[index + 1] end
function ac.getCarID(index) return MODELS[index + 1] end
function ac.getCarName(index) return MODEL_NAMES[MODELS[index + 1]] end
function ac.hasTrackSpline() return true end
function ac.trackProgressToWorldCoordinate(v) return trackPoint(v) end
local trackId, trackNames = 'mock/track', ''
function ac.getTrackFullID() return trackId end
function ac.getTrackAISplineSides() return vec2(6, 6) end
function ac.getTrackDataFilename(name) return name end
function io.load(name, fallback) return name == 'sections.ini' and trackNames or fallback end
math.atan2 = math.atan2 or math.atan
unpack = unpack or table.unpack
local STORED -- what the app keeps between sessions
function ac.storage(layout)
  local t = {}
  STORED = t
  for k, v in pairs(layout) do t[k] = (SIZE and k:sub(1, 5) == 'scale') and SIZE or v end
  return t
end
local openWindows = {}
function ac.isWindowOpen(id) return openWindows[id] ~= false end
function ac.setWindowOpen(id, open) openWindows[id] = open end

script = {}

-- ------------------------------------------------------------- simulation
local time = 0
local function place(car, lateral)
  local p = trackPoint(car.splinePosition)
  local q = trackPoint((car.splinePosition + 0.0005) % 1)
  local hx, hz = q.x - p.x, q.z - p.z
  local length = math.sqrt(hx * hx + hz * hz)
  hx, hz = hx / length, hz / length
  car.look = { x = hx, y = 0, z = hz }
  car.position = { x = p.x - hz * lateral, y = 0, z = p.z + hx * lateral }
end

local function step(dt)
  time = time + dt
  sim.dt = dt
  sim.frame = sim.frame + 1
  for index = 0, sim.carsCount - 1 do
    local car = cars[index]
    if not car.isInPit then
      local speed = car.pace * (0.85 + 0.15 * math.sin(time * 0.7 + index))
      car.speedMs, car.speedKmh = speed, speed * 3.6
      local before = car.splinePosition
      car.splinePosition = car.splinePosition + speed * dt / TRACK_LENGTH
      car.lapTimeMs = car.lapTimeMs + dt * 1000
      -- A sector ends: at a point within the lap, or with the lap itself.
      local finished = #car.splits + 1
      local lineAt = SPLITS[finished + 1] or 1
      if car.started and car.splinePosition >= lineAt and before < lineAt then
        local sum = 0
        for _, split in ipairs(car.splits) do sum = sum + split end
        local split = math.floor(car.lapTimeMs) - sum
        car.splits[finished] = split
        if car.bests[finished] == 0 or split < car.bests[finished] then car.bests[finished] = split end
        car.bestSplits = list(car.bests)
        if finished == #SPLITS then
          car.lastSplits, car.splits = list(car.splits), {}
        end
        car.currentSplits = list(car.splits)
      end
      if car.splinePosition >= 1 then
        car.splinePosition = car.splinePosition - 1
        if car.started then
          car.lapCount = car.lapCount + 1
          car.previousLapTimeMs = math.floor(car.lapTimeMs)
          if car.bestLapTimeMs == 0 or car.previousLapTimeMs < car.bestLapTimeMs then car.bestLapTimeMs = car.previousLapTimeMs end
        end
        car.started = true
        car.lapTimeMs = 0
      end
      place(car, index % 2 == 0 and 2 or -2)
    end
    car.fuel = car.fuel - dt * 0.045
    car.gas = math.max(0, math.sin(time * 1.3 + index))
    car.brake = math.max(0, -math.sin(time * 1.3 + index)) * 0.8
    car.steer = 70 * math.sin(time * 0.9)
    car.rpm = 6600 + 1390 * math.sin(time * 2.1)
    car.clutch = math.sin(time * 2.1) > 0.97 and 0.2 or 1
    car.absInAction, car.tractionControlInAction = car.brake > 0.7, car.gas > 0.3 and car.gas < 0.5
    car.kersInput = car.gas > 0.6 and 0.7 or 0
    car.kersCurrentKJ = (car.lapTimeMs / 1000) * 30
    car.performanceMeter = 0.4 * math.sin(time * 0.2)
  end
  -- the game's own race order
  local order = {}
  for index = 0, sim.carsCount - 1 do order[#order + 1] = cars[index] end
  table.sort(order, function(a, b)
    local da = (a.started and a.lapCount + a.splinePosition or a.splinePosition - 1)
    local db = (b.started and b.lapCount + b.splinePosition or b.splinePosition - 1)
    return da > db
  end)
  for position, car in ipairs(order) do car.racePosition = position end
end

local function reset()
  cars = {}
  for index = 0, sim.carsCount - 1 do
    cars[index] = newCar(index)
    cars[index].splinePosition = cars[index].grid
    place(cars[index], 0)
  end
  time = 0
end

-- ---------------------------------------------------------------- output
local function esc(s) return (s:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;')) end

local svgCount = 0
local function toSvg(list, width, height)
  svgCount = svgCount + 1
  local out, defs = {}, {}
  local COLOR_AT = { rect = 6, frame = 6, line = 6, quad = 10, disc = 5, ring = 5, path = 3 }
  for _, op in ipairs(list) do
    local kind = op[1]
    if op.grad and COLOR_AT[kind] then
      local id = 's' .. svgCount .. '_' .. (#defs + 1)
      defs[#defs + 1] = string.format('<linearGradient id="%s" gradientUnits="userSpaceOnUse" x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>',
        id, op.grad[1], op.grad[2], op.grad[3], op.grad[4], op.grad[5], op.grad[6])
      local shaded = {}
      for k, v in ipairs(op) do shaded[k] = v end
      shaded[COLOR_AT[kind]] = 'url(#' .. id .. ')'
      op = shaded
    end
    if kind == 'rect' and op[8] ~= 15 and op[7] > 0 then
      -- Only some corners are round: a path, corner by corner.
      local x1, y1, x2, y2 = op[2], op[3], op[4], op[5]
      local function radius(flag) return math.floor(op[8] / flag) % 2 == 1 and op[7] or 0 end
      local tl, tr, bl, br = radius(1), radius(2), radius(4), radius(8)
      out[#out + 1] = string.format('<path d="M%.2f,%.2f H%.2f A%.2f,%.2f 0 0 1 %.2f,%.2f V%.2f A%.2f,%.2f 0 0 1 %.2f,%.2f H%.2f A%.2f,%.2f 0 0 1 %.2f,%.2f V%.2f A%.2f,%.2f 0 0 1 %.2f,%.2f Z" fill="%s"/>',
        x1 + tl, y1, x2 - tr, tr, tr, x2, y1 + tr, y2 - br, br, br, x2 - br, y2, x1 + bl, bl, bl, x1, y2 - bl,
        y1 + tl, tl, tl, x1 + tl, y1, op[6])
    elseif kind == 'rect' then
      out[#out + 1] = string.format('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx="%.2f" fill="%s"/>',
        op[2], op[3], op[4] - op[2], op[5] - op[3], op[7], op[6])
    elseif kind == 'frame' then
      out[#out + 1] = string.format('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx="%.2f" fill="none" stroke="%s" stroke-width="%.2f"/>',
        op[2], op[3], op[4] - op[2], op[5] - op[3], op[7], op[6], op[8])
    elseif kind == 'fade' then
      -- An SVG gradient runs one way only: a box shaded both ways is cut in strips.
      local tl, tr, br, bl = op[6], op[7], op[8], op[9]
      local across = tl == bl and tr == br
      local strips = (across or (tl == tr and bl == br)) and 1 or math.max(1, math.ceil((op[4] - op[2]) / 4))
      local function between(a, b, share)
        local mixed, others = {}, {}
        for v in b:gmatch('[%d.]+') do others[#others + 1] = tonumber(v) end
        for v in a:gmatch('[%d.]+') do mixed[#mixed + 1] = tonumber(v) + (others[#mixed + 1] - tonumber(v)) * share end
        return string.format('rgba(%.0f,%.0f,%.0f,%.3f)', mixed[1], mixed[2], mixed[3], mixed[4])
      end
      for strip = 1, strips do
        local id = 'g' .. svgCount .. '_' .. (#defs + 1)
        local share, width = strips == 1 and 0 or (strip - 0.5) / strips, (op[4] - op[2]) / strips
        local from, to = tl, tr
        if not across then from, to = between(tl, tr, share), between(bl, br, share) end
        defs[#defs + 1] = string.format('<linearGradient id="%s"%s><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>',
          id, across and '' or ' x1="0" y1="0" x2="0" y2="1"', from, to)
        out[#out + 1] = string.format('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="url(#%s)"%s/>',
          op[2] + (strip - 1) * width, op[3], width, op[5] - op[3], id, across and '' or ' shape-rendering="crispEdges"')
      end
    elseif kind == 'line' then
      out[#out + 1] = string.format('<line x1="%.2f" y1="%.2f" x2="%.2f" y2="%.2f" stroke="%s" stroke-width="%.2f"/>',
        op[2], op[3], op[4], op[5], op[6], op[7])
    elseif kind == 'quad' then
      out[#out + 1] = string.format('<polygon points="%.2f,%.2f %.2f,%.2f %.2f,%.2f %.2f,%.2f" fill="%s"/>',
        op[2], op[3], op[4], op[5], op[6], op[7], op[8], op[9], op[10])
    elseif kind == 'disc' then
      out[#out + 1] = string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" fill="%s"/>', op[2], op[3], op[4], op[5])
    elseif kind == 'ring' then
      out[#out + 1] = string.format('<circle cx="%.2f" cy="%.2f" r="%.2f" fill="none" stroke="%s" stroke-width="%.2f"/>',
        op[2], op[3], op[4], op[5], op[6])
    elseif kind == 'path' then
      local points = {}
      for k = 1, #op[2], 2 do points[#points + 1] = string.format('%.2f,%.2f', op[2][k], op[2][k + 1]) end
      out[#out + 1] = string.format('<%s points="%s" fill="none" stroke="%s" stroke-width="%.2f" stroke-linejoin="round"/>',
        op[4] and 'polygon' or 'polyline', table.concat(points, ' '), op[3], op[5])
    elseif kind == 'text' then
      local anchor, x = 'start', op[4]
      if op[8] == 0 then anchor, x = 'middle', (op[4] + op[6]) / 2 elseif op[8] == 1 then anchor, x = 'end', op[6] end
      out[#out + 1] = string.format('<text x="%.2f" y="%.2f" font-size="%.2f" font-weight="%d" font-family="%s" fill="%s" text-anchor="%s" dominant-baseline="central">%s</text>',
        x, (op[5] + op[7]) / 2, op[3], op[10], op[11], op[9], anchor, esc(op[2]))
    end
  end
  return string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %.1f %.1f" font-family="Segoe UI">\n<defs>%s</defs>\n%s\n</svg>\n',
    math.ceil(width), math.ceil(height), width, height, table.concat(defs), table.concat(out, '\n'))
end

local WINDOWS = { 'Relative', 'Standings', 'Trackmap', 'Inputs', 'Boost', 'Delta', 'Timing', 'Fuel', 'Tyres', 'Radar', 'Flags' }
local report = {}

local function drawMenu(dt, tag)
  ops, path, extent, buttons = {}, {}, vec2(0, 0), {}
  local x, y = cursor.x, cursor.y
  script.windowMain(dt)
  cursor.x, cursor.y = x, y
  assert(#fontStack == 0 and #path == 0, 'menu: font stack or path left open')
  if tag then WRITE(OUT .. '/' .. tag .. '-menu.svg', toSvg(ops, extent.x, extent.y)) end
end

local function drawAll(tag, dt)
  for _, name in ipairs(WINDOWS) do
    ops, path, extent = {}, {}, vec2(0, 0)
    script['window' .. name](dt)
    assert(#fontStack == 0, name .. ': font stack not empty')
    assert(#path == 0, name .. ': path left open')
    if tag then
      report[#report + 1] = string.format('%-10s %-10s %4d ops  %dx%d', tag, name, #ops, extent.x, extent.y)
      if extent.x > 0 then
        WRITE(OUT .. '/' .. tag .. '-' .. name:lower() .. '.svg', toSvg(ops, extent.x, extent.y))
      end
    end
  end
  drawMenu(dt, tag)
end

-- A click on, or a drag to a point along, one of the settings window's buttons.
local function click(id)
  mouse.clicked = id
  drawMenu(1 / 30)
  mouse.clicked = nil
end
local function dragTo(id, share)
  drawMenu(1 / 30)
  local at = assert(buttons[id], 'no button called ' .. id)
  mouse.held, mouse.x = id, at[1] + (at[3] - at[1]) * share
  drawMenu(1 / 30)
  mouse.held = nil
end

local function run(seconds, drawEvery)
  local frames = math.floor(seconds * 30)
  for frame = 1, frames do
    step(1 / 30)
    script.update(1 / 30)
    if frame % drawEvery == 0 then drawAll(nil, drawEvery / 30) end
  end
end

local ok, err = xpcall(function()
  reset()
  dofile(APP .. '/Pitwall.lua')

  -- Scenario 1: a race, into its third lap, a yellow flag out, a car alongside.
  -- The styles need the race behind them, but not its pictures.
  local isRace = PART ~= 'styles' and PART ~= 'settings'
  if isRace then
    run(4, 1)
    drawAll('start', 1 / 30)
    run(170, 15) -- every step of the race, drawn twice a second
  else
    run(174, 90)
  end
  cars[3].isInPitlane = true
  local focus = cars[0]
  local beside = cars[1]
  beside.splinePosition = (focus.splinePosition + 1.5 / TRACK_LENGTH) % 1
  beside.isInPit = false
  step(1 / 30)
  place(focus, 0)
  place(beside, 3.2)
  sim.raceFlagType = ac.FlagType.Caution
  for _ = 1, 20 do script.update(1 / 30) drawAll(nil, 1 / 30) end
  if isRace then drawAll('race', 1 / 30) end
  if SECTOR_ENDS then -- another kind of track: the race was the test, and how the Delta copes
    for number = 1, 6 do
      assert(STORED.deltaStyle == number)
      ops, path, extent = {}, {}, vec2(0, 0)
      script.windowDelta(1)
      WRITE(OUT .. '/sectors-' .. number .. '.svg', toSvg(ops, extent.x, extent.y))
      click('more deltaStyle')
    end
    return
  end
  -- The hybrid system deploying, then charging: the battery bar's arrowheads.
  if isRace then
    cars[0].kersInput, cars[0].kersCharging = 0.7, false
    for _ = 1, 15 do drawAll(nil, 1 / 30) end -- the bars take a moment to change colour
    drawAll('deploy', 1 / 30)
    cars[0].kersInput, cars[0].kersCharging = 0, true
    for _ = 1, 15 do drawAll(nil, 1 / 30) end
    drawAll('charge', 1 / 30)
    cars[0].kersCharging = false
  end
  if PART == 'race' then return end

  if PART ~= 'settings' then
    -- Every style of Inputs, with its parts as they come, all on and all off;
    -- without a car to read, and at the ends of what the pedals and revs do.
    local PARTS = { 'inputsPercent', 'inputsAssists', 'inputsRevs', 'inputsSteering', 'inputsClutch' }
    local STYLES = { 'classic', 'card', 'slanted', 'bars', 'floating' }
    local function drawInputs(tag)
      ops, path, extent = {}, {}, vec2(0, 0)
      script.windowInputs(1 / 30)
      assert(#fontStack == 0 and #path == 0, 'Inputs: font stack or path left open')
      if tag then
        report[#report + 1] = string.format('%-22s %4d ops  %dx%d', tag, #ops, extent.x, extent.y)
        WRITE(OUT .. '/' .. tag .. '.svg', toSvg(ops, extent.x, extent.y))
      end
    end
    local function setParts(on)
      for _, key in ipairs(PARTS) do
        if STORED[key] ~= on then click('toggle ' .. key) end
        assert(STORED[key] == on, key .. ' did not switch')
      end
    end
    local usual = {}
    for _, key in ipairs(PARTS) do usual[key] = STORED[key] end
    assert(STORED.inputsStyle == 1 and not buttons['toggle inputsRevs'], 'the classic style has parts to switch')
    for number, name in ipairs(STYLES) do
      assert(STORED.inputsStyle == number, 'the arrow did not take the next style')
      drawInputs('style-' .. name)
      drawAll(nil, 1 / 30)
      if number > 1 then
        if number == 2 then drawAll('styles', 1 / 30) end
        setParts(true)
        drawInputs('style-' .. name .. '-all')
        setParts(false)
        drawInputs('style-' .. name .. '-none')
        for _, key in ipairs(PARTS) do if usual[key] then click('toggle ' .. key) end end
        local car = cars[0]
        local gas, brake, rpm, gear = car.gas, car.brake, car.rpm, car.gear
        for _, at in ipairs({ { 0, 0, 0, 0 }, { 1, 1, 8000, -1 }, { 0.5, 0.52, 7990, 8 }, { 0.02, 0.97, 9000, 1 } }) do
          car.gas, car.brake, car.rpm, car.gear = at[1], at[2], at[3], at[4]
          drawInputs()
        end
        car.gas, car.brake, car.gear = 1, 0.94, 7
        drawInputs('style-' .. name .. '-both')
        car.gas, car.brake, car.rpm, car.gear = gas, brake, rpm, gear
        local missing = cars[0]
        cars[0] = nil
        drawInputs()
        cars[0] = missing
      end
      click('more inputsStyle')
    end
    assert(STORED.inputsStyle == 1, 'the styles do not go round')
    click('less inputsStyle')
    assert(STORED.inputsStyle == #STYLES, 'the back arrow does not go round')
    click('more inputsStyle')

    -- The styles of the other overlays, each in every state that changes its look.
    local function drawOne(window, tag, dt)
      ops, path, extent = {}, {}, vec2(0, 0)
      script['window' .. window](dt or 1 / 30)
      assert(#fontStack == 0 and #path == 0, window .. ': font stack or path left open')
      for _, op in ipairs(ops) do
        for k = 2, #op do assert(op[k] == op[k], window .. ': something is drawn nowhere') end
      end
      if tag then
        report[#report + 1] = string.format('%-26s %4d ops  %dx%d', tag, #ops, extent.x, extent.y)
        WRITE(OUT .. '/' .. tag .. '.svg', toSvg(ops, extent.x, extent.y))
      end
      local words = {}
      for _, op in ipairs(ops) do if op[1] == 'text' then words[#words + 1] = op[2] end end
      return table.concat(words)
    end
    local function eachStyle(key, count, check)
      for number = 1, count do
        assert(STORED[key] == number, key .. ': the arrow did not take the next style')
        check(number)
        click('more ' .. key)
      end
      assert(STORED[key] == 1, key .. ' does not go round')
    end
    local me = cars[0]
    local function without(window)
      cars[0] = nil
      drawOne(window)
      cars[0] = me
    end

    local kept = { me.bestLapTimeMs, me.performanceMeter, me.isLapValid, me.splinePosition, me.lapTimeMs }
    me.bestLapTimeMs, me.lapTimeMs = math.max(me.bestLapTimeMs, 90000), 60000
    for k = 0, 300 do -- most of a lap: behind, then ahead
      me.splinePosition = k / 300 * 0.8
      me.performanceMeter = math.sin(k / 38) * 0.62 + 0.1 - k / 700
      require('delta').update(1 / 30)
    end
    eachStyle('deltaStyle', 6, function(number)
      local said = drawOne('Delta', 'delta-' .. number, 1)
      assert(said:find(string.format('%+.3f', me.performanceMeter), 1, true), 'no delta in style ' .. number .. ': ' .. said)
      me.performanceMeter = -me.performanceMeter
      drawOne('Delta', 'delta-' .. number .. '-other', 1)
      me.performanceMeter, me.isLapValid = -me.performanceMeter, false
      drawOne('Delta', 'delta-' .. number .. '-invalid', 1)
      me.isLapValid, me.bestLapTimeMs = true, 0
      drawOne('Delta', 'delta-' .. number .. '-first', 1)
      me.bestLapTimeMs = 90000
      drawOne('Delta', nil, 1)
      without('Delta')
      -- A faster lap: the banner opens, stays and closes.
      if number > 1 then
        sim.currentSessionIndex = 20 + number
        me.bestLapTimeMs, me.lapTimeMs = 90000, 60000
        drawOne('Delta')
        me.bestLapTimeMs, me.previousLapTimeMs, me.lapTimeMs = 89000, 89000, 10
        for frame = 1, 135 do
          me.lapTimeMs = me.lapTimeMs + 1000 / 30
          local wanted = frame == 6 or frame == 40 or frame == 122
          local text = drawOne('Delta', wanted and string.format('delta-%d-banner-%03d', number, frame) or nil)
          if frame == 40 then assert(text:find('1:29.000-1.000', 1, true) or text:find('-1.0001:29.000', 1, true), 'no banner in style ' .. number .. ': ' .. text) end
          if frame == 135 then assert(not text:find('lap1:', 1, true), 'the banner stays') end
        end
        me.bestLapTimeMs, me.lapTimeMs = 90000, 60000
      end
    end)
    sim.currentSessionIndex = 0
    me.bestLapTimeMs, me.performanceMeter, me.isLapValid, me.splinePosition, me.lapTimeMs = unpack(kept)
    script.update(1)

    local rowsKept = STORED.standingsRows
    eachStyle('standingsStyle', 6, function(number)
      local said = drawOne('Standings', 'standings-' .. number, 1)
      assert(number == 2 and said:find('ÅKE', 1, true) or said:find('Tomás', 1, true), 'nobody in style ' .. number .. ': ' .. said)
      -- Two cars trade places: their rows slide.
      local a, b = cars[2].racePosition, cars[3].racePosition
      cars[2].racePosition, cars[3].racePosition = b, a
      script.update(1)
      local places = {}
      for _ = 1, 45 do
        drawOne('Standings')
        local y
        for _, op in ipairs(ops) do -- the last one: a shadow comes before its text
          if op[1] == 'text' and (op[2] == 'Marta Vidal' or op[2] == 'VID') then y = (op[5] + op[7]) / 2 end
        end
        if places[#places] ~= y then places[#places + 1] = y end
        if #places == 4 and not places.shown then
          places.shown = true
          WRITE(OUT .. '/standings-' .. number .. '-moving.svg', toSvg(ops, extent.x, extent.y))
        end
      end
      assert(number == 1 and #places == 2 or number > 1 and #places > 4, 'the rows do not slide in style ' .. number .. ': ' .. #places)
      cars[2].racePosition, cars[3].racePosition = a, b
      script.update(1)
      for _ = 1, 9 do click('less standingsRows') end -- a hole between the leaders and you
      drawOne('Standings', nil, 1)
      sim.focusedCar = 6
      script.update(1)
      drawOne('Standings', 'standings-' .. number .. '-short', 1)
      sim.focusedCar = 0
      script.update(1)
      while STORED.standingsRows < rowsKept do click('more standingsRows') end
      sim.raceSessionType = ac.SessionType.Qualify
      script.update(1)
      drawOne('Standings', 'standings-' .. number .. '-quali', 1)
      sim.raceSessionType = ac.SessionType.Race
      script.update(1)
      without('Standings')
      drawOne('Standings', nil, 1)
    end)

    local wheelsKept = {}
    for k = 0, 3 do
      wheelsKept[k] = {}
      for key, value in pairs(me.wheels[k]) do wheelsKept[k][key] = value end
    end
    for second = 1, 80 do
      for k = 0, 3 do me.wheels[k].tyreCoreTemperature = 85 + 26 * math.sin(second / 11 + k * 1.3) end
      require('tyres').update(1)
    end
    eachStyle('tyresStyle', 6, function(number)
      for k = 0, 3 do
        local wheel = me.wheels[k]
        wheel.tyreInsideTemperature, wheel.tyreMiddleTemperature, wheel.tyreOutsideTemperature = 98 + k * 6, 92 + k * 6, 60 + k * 12
        wheel.tyreWear = ({ 0.02, 0.3, 0.55, 0.9 })[k + 1]
      end
      drawOne('Tyres', 'tyres-' .. number, 1)
      for k = 0, 3 do
        local wheel = me.wheels[k]
        wheel.tyreCoreTemperature, wheel.tyreWear, wheel.tyreOptimumTemperature = ({ -5, 8, 188, 100 })[k + 1], k < 2 and 1 or 0, 0
      end
      drawOne('Tyres', 'tyres-' .. number .. '-ends', 1)
      for k = 0, 3 do
        for key, value in pairs(wheelsKept[k]) do me.wheels[k][key] = value end
        me.wheels[k].tyreCoreTemperature = ({ 104, 91, 86, 63 })[k + 1]
      end
      without('Tyres')
    end)
    for k = 0, 3 do me.wheels[k].tyreCoreTemperature = wheelsKept[k].tyreCoreTemperature end

    -- Boost: a lap behind it, then energy going out, coming in and at rest;
    -- full and empty; cars without an allowance, settings or hybrid system.
    local hybrid = {}
    for _, key in ipairs({ 'kersCharge', 'kersCurrentKJ', 'kersMaxKJ', 'kersPresent', 'kersInput', 'kersCharging',
                           'mgukDeliveryCount', 'lapCount' }) do hybrid[key] = me[key] end
    local function set(values) for key, value in pairs(values) do me[key] = value end end
    eachStyle('boostStyle', 6, function(number)
      local function boost(tag, ...)
        local said = drawOne('Boost', tag and 'boost-' .. number .. tag, 1)
        for _, wanted in ipairs({ ... }) do
          assert(said:find(wanted, 1, true), string.format('Boost style %d%s: no "%s" in %s', number, tag or '', wanted, said))
        end
        return said
      end
      local function marks() -- of the last lap
        local count = 0
        for _, op in ipairs(ops) do
          for k = 2, #op do if op[k] == 'rgba(255,255,255,0.900)' or op[k] == 'rgba(255,255,255,0.850)' then count = count + 1 end end
        end
        return count
      end
      local tells = number == 3 and '' or 'Deploying' -- the slanted one says it in colour and arrows
      if number == 5 then tells = '' end
      sim.currentSessionIndex = 40 + number
      set({ kersCharge = 0.72, kersCurrentKJ = 1720, kersInput = 0.7, kersCharging = false })
      script.update(1 / 30)
      boost('-first', '72', '57')
      assert(marks() == 0, 'Boost style ' .. number .. ' marks a last lap that was not driven')
      set({ kersCharge = 0.66, kersCurrentKJ = 2500 })
      script.update(1 / 30)
      set({ kersCharge = 0.72, kersCurrentKJ = 1720, lapCount = me.lapCount + 1 })
      script.update(1 / 30)
      boost('-deploy', '72', '57', tells)
      assert(marks() >= 2, 'Boost style ' .. number .. ' does not mark the last lap')
      -- The arrows move, the numbers do not.
      local before = toSvg(ops, extent.x, extent.y):gsub('[sg]%d+_', '')
      script.update(1 / 10)
      boost(nil, '72', '57')
      local after = toSvg(ops, extent.x, extent.y):gsub('[sg]%d+_', '')
      assert((before ~= after) == (number ~= 2 and number ~= 4 and number ~= 6), 'Boost style ' .. number .. ': the arrows')
      set({ kersInput = 0, kersCharging = true })
      boost('-charge', '72', '57', number ~= 3 and number ~= 5 and 'Charging' or '')
      set({ kersCharging = false })
      assert(not boost('-rest', '72', '57'):find('ing', 1, true), 'Boost style ' .. number .. ' says something at rest')
      local tall, wide = extent.y, extent.x
      set({ mgukDeliveryCount = 0 })
      boost('-nosettings', '72', '57')
      set({ kersMaxKJ = 0, kersInput = 0.7 })
      assert(not boost('-battery', '72'):find('This lap', 1, true), 'Boost style ' .. number .. ' shows an allowance the car has not')
      assert(number == 6 or extent.x < wide or extent.y < tall, 'Boost style ' .. number .. ' keeps room for nothing')
      set({ mgukDeliveryCount = hybrid.mgukDeliveryCount, kersMaxKJ = hybrid.kersMaxKJ })
      for tag, at in pairs({ ['-full'] = { 1, 0 }, ['-empty'] = { 0, 4000 }, ['-low'] = { 0.04, 3700 } }) do
        set({ kersCharge = at[1], kersCurrentKJ = at[2] })
        boost(tag, tostring(math.floor(at[1] * 100 + 0.5)))
        set({ kersInput = 0, kersCharging = true })
        boost()
        set({ kersInput = 0.7, kersCharging = false })
      end
      set({ kersPresent = false, kersMaxKJ = 0 })
      assert(boost() == '', 'Boost style ' .. number .. ' draws for a car without a hybrid system')
      HOVERED = true
      boost('-hover', 'Boost')
      HOVERED = false
      set(hybrid)
      without('Boost')
    end)
    sim.currentSessionIndex = 0
    script.update(1 / 30)
  end
  if PART == 'styles' then return end

  -- The settings window, clicked through.
  click('switch fuel')
  assert(openWindows.fuel == false, 'the switch did not close Fuel')
  for _ = 1, 10 do drawAll(nil, 1 / 30) end
  drawAll('switched', 1 / 30)
  click('switch fuel')
  assert(openWindows.fuel == true, 'the switch did not open Fuel again')
  local before = STORED.scaleTyres
  dragTo('size tyres', 1)
  assert(STORED.scaleTyres == 2, 'the slider does not reach 200%')
  dragTo('size tyres', 0)
  assert(STORED.scaleTyres == 0.6, 'the slider does not reach 60%')
  dragTo('size tyres', (8 + 178 * (before * 100 - 60) / 140) / 194) -- back to where it was, along the slider
  assert(STORED.scaleTyres == before, 'the slider missed a size')
  local rows = STORED.standingsRows
  click('more standingsRows')
  assert(STORED.standingsRows == rows + 1, 'plus did not add a row')
  click('less standingsRows')
  assert(STORED.standingsRows == rows, 'minus did not take a row away')
  -- The track map with names for its corners, without the names, and bare.
  local function readMap(tag)
    ops, path, extent = {}, {}, vec2(0, 0)
    script.windowTrackmap(1 / 30)
    if tag then WRITE(OUT .. '/map-' .. tag .. '.svg', toSvg(ops, extent.x, extent.y)) end
    local words = {}
    for _, op in ipairs(ops) do if op[1] == 'text' then words[#words + 1] = op[2] end end
    return table.concat(words, ' '), extent.y
  end
  winding, trackId = true, 'mock/winding'
  local said, tall = readMap('counted')
  assert(said:find('Turn %d+ %d+'), 'no next corner on a track without names: ' .. said)
  trackId = 'mock/named'
  trackNames = '[SECTION_0]\r\nIN=0.95\r\nOUT=0.2\r\nTEXT=Curva Grande[SECTION_1]\r\nIN=0.2\r\nOUT=0.6\r\nTEXT=Eau Rouge\r\n[SECTION_2]\r\nIN=0.6\r\nOUT=0.95\r\nTEXT=T13\r\n'
  said = readMap('named')
  assert(said:find('Curva Grande') or said:find('Eau Rouge') or said:find('T13'), 'no name for the next corner: ' .. said)
  click('toggle mapCorner')
  click('toggle mapNumbers')
  local bare, short = readMap('bare')
  assert(short < tall and not bare:find('Rouge'), 'the next corner did not go away')
  click('toggle mapCorner')
  click('toggle mapNumbers')
  assert(STORED.mapCorner and STORED.mapNumbers, 'the map switches do not come back on')
  winding, trackId, trackNames = false, 'mock/track', ''
  click('toggle deltaSectors')
  assert(STORED.deltaSectors == false, 'the switch did not turn the sectors off')
  for _ = 1, 10 do drawAll(nil, 1 / 30) end
  drawAll('nosectors', 1 / 30)
  click('toggle deltaSectors')
  assert(STORED.deltaSectors == true, 'the switch did not turn the sectors on again')
  for _ = 1, 9 do click('less relativeAhead') end
  assert(STORED.relativeAhead == 1, 'minus went past the smallest value')
  click('more relativeAhead') click('more relativeAhead')
  click('close')
  assert(openWindows.main == false, 'the close button did not close the window')

  if #SPLITS == 3 then
    -- Sector times, moment by moment: what the Lap timing overlay says.
    local car, purple = cars[0], nil
    local function read(window, dt)
      ops, path, extent = {}, {}, vec2(0, 0)
      script[window](dt)
      local words = {}
      purple = 0
      for _, op in ipairs(ops) do
        if op[1] == 'text' then
          words[#words + 1] = op[2]
          if op[9] == col(require('theme').fastest) then purple = purple + 1 end
        end
      end
      return table.concat(words)
    end
    local function says()
      for _ = 1, 3 do script.update(1) end
      return read('windowTiming', 1 / 30)
    end
    local function expect(text, what)
      local said = says()
      assert(said:find(text, 1, true), what .. ': no "' .. text .. '" in ' .. said)
    end
    for index = 0, sim.carsCount - 1 do cars[index].bestSplits = list({ 29000, 32000, 28000 }) end
    car.bestSplits, car.currentSplits = list({ 30000, 31000, 29000 }), list({})
    sim.focusedCar = 1
    says()
    sim.focusedCar = 0
    car.lapTimeMs = 12340
    expect('S112.3S231.000S329.000', 'first sector running')
    expect('Best possible1:30.000', 'best sectors added up')
    car.lapTimeMs, car.currentSplits, car.bestSplits = 47300, list({ 29900 }), list({ 29900, 31000, 29000 })
    expect('S129.900-0.100S217.4S329.000', 'first sector faster')
    assert(purple == 0, 'purple for a sector somebody else did faster')
    car.lapTimeMs, car.currentSplits, car.bestSplits = 60500, list({ 29900, 30500 }), list({ 29900, 30500, 29000 })
    expect('S230.500-0.500S30.1', 'second sector fastest of all')
    assert(purple > 0, 'no purple for the fastest sector of the session')
    car.lapTimeMs, car.currentSplits, car.lastSplits = 1000, list({}), list({ 29900, 30500, 29400 })
    expect('S11.0S230.500-0.500S329.400+0.400', 'lap finished, its sectors still up')
    car.lapTimeMs = 7000
    expect('S17.0S230.500S329.000', 'the finished lap cleared away')
    car.lapTimeMs, car.currentSplits = 95000, list({ 95000 })
    expect('S11:35.000+65.1S20.0', 'a sector of over a minute')
    car.lapTimeMs, car.currentSplits = 500, list({})
    expect('S10.5S230.500S329.000', 'a lap cut short leaves nothing behind')

    -- The Delta's banner: for a lap that beats an earlier one, and only then.
    local function finishLap(time, tag)
      car.previousLapTimeMs, car.lapTimeMs = time, 10
      if car.bestLapTimeMs == 0 or time < car.bestLapTimeMs then car.bestLapTimeMs = time end
      local said = ''
      for frame = 1, 30 do
        car.lapTimeMs = car.lapTimeMs + 1000 / 30
        said = read('windowDelta', 1 / 30)
        if tag and frame % 5 == 0 then WRITE(string.format('%s/%s-%02d.svg', OUT, tag, frame), toSvg(ops, extent.x, extent.y)) end
      end
      return said
    end
    local function shows(said, text, what) assert(said:find(text, 1, true), what .. ': no "' .. text .. '" in ' .. said) end
    local function quiet(said, what)
      assert(not said:find('Fastest lap', 1, true) and not said:find('Personal best', 1, true), what .. ': a banner in ' .. said)
    end
    local function wait(tag)
      local said
      for frame = 1, 110 do
        said = read('windowDelta', 1 / 30)
        if tag and frame % 5 == 0 then WRITE(string.format('%s/%s-%03d.svg', OUT, tag, frame), toSvg(ops, extent.x, extent.y)) end
      end
      return said
    end
    for index = 1, sim.carsCount - 1 do cars[index].bestLapTimeMs = 89000 + index end
    sim.currentSessionIndex = 7
    car.bestLapTimeMs = 0
    script.update(1)
    read('windowDelta', 1 / 30)
    quiet(finishLap(89500), 'first lap of the session')
    local said = finishLap(89200)
    shows(said, 'Personal best1:29.200-0.300', 'better than before, but not than everybody')
    quiet(wait(), 'after the banner')
    shows(finishLap(88119, 'fastest'), 'Fastest lap1:28.119-1.081', 'fastest of all')
    quiet(wait('fastest-out'), 'after the banner')
    quiet(finishLap(88400), 'a slower lap')
    quiet(finishLap(88119), 'the same time again')
    car.bestLapTimeMs = 0
    sim.currentSessionIndex = 8
    script.update(1)
    quiet(read('windowDelta', 1 / 30), 'a new session')
    car.bestLapTimeMs, sim.focusedCar = 95000, 1
    script.update(1)
    quiet(read('windowDelta', 1 / 30), 'watching a faster car')
    sim.focusedCar = 0
  end

  -- Scenario 2: qualifying at another scale, 30 cars would not fit: 5 rows, chequered flag, no hybrid.
  sim.currentSessionIndex = 1
  sim.raceSessionType = ac.SessionType.Qualify
  sim.sessionTimeLeft = 754000
  sim.raceFlagType = ac.FlagType.Finished
  sim.focusedCar = 6
  run(3, 1)
  drawAll('quali', 1 / 30)

  -- Scenario 3: nobody near, no flag, mouse over: the placeholders.
  sim.raceFlagType = ac.FlagType.None
  cars[6].splinePosition = (cars[6].splinePosition + 0.37) % 1
  HOVERED = true
  run(1, 1)
  drawAll('hover', 1 / 30)

  -- Scenario 4: the watched car disappears, cars disconnect, paused (dt = 0).
  HOVERED = false
  sim.focusedCar = -1
  cars[4].isConnected = false
  cars[5].isInPit = true
  for _ = 1, 30 do
    sim.dt = 0
    sim.frame = sim.frame + 1
    script.update(1 / 30)
    drawAll(nil, 1 / 30)
  end
  drawAll('paused', 1 / 30)

  -- Scenario 5: no cars at all (between sessions): every overlay must still draw.
  HOVERED = true
  for index = 0, sim.carsCount - 1 do cars[index] = nil end
  sim.carsCount, sim.focusedCar, sim.dt = 0, 0, 1 / 30
  for _ = 1, 30 do
    sim.frame = sim.frame + 1
    script.update(1 / 30)
    drawAll(nil, 1 / 30)
  end
  drawAll('nocar', 1 / 30)
end, debug.traceback)

for _, line in ipairs(report) do print(line) end
if not ok then
  print('ERROR: ' .. tostring(err))
  os.exit(1)
end
print('all scenarios ran')
