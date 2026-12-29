-- Corners: where the turns of the track are, what they are numbered and what
-- they are called.
--
-- Official turn numbers count kinks that hardly bend and split chicanes, so
-- they cannot be told from the shape of the track. They are kept here for
-- circuits that have them, as distances along the lap. Which circuit it is
-- shows from its bends, not from its folder: the bends of a Monaco by anybody
-- are where Monaco's turns are. On any other track the turns are counted in
-- order, or, where the track names its corners, go by their names alone.

local corners = {}

local CIRCUITS = {
  { -- Bahrain
    length = 5412,
    705, 799, 911, 1494, 1758, 1852, 1943, 2200, 2560, 2656, 3427, 3822, 4040, 4843, 4924,
  },
  { -- Baku
    length = 6003,
    296, 636, 1500, 1724, 2061, 2119, 2506, 2704, 2731, 2760, 2807, 2864, 3267, 3495, 3718, 4077, 4267, 4506,
    4660, 4973,
  },
  { -- Barcelona
    length = 4657,
    812, 893, 1145, 1712, 2149, 2333, 2503, 2594, 2862, 3456, 3605, 3712, 3988, 4296,
  },
  { -- Barcelona, with the last chicane
    length = 4590,
    856, 936, 1204, 1741, 2160, 2393, 2545, 2645, 2897, 3477, 3613, 3745, 3989, 4117, 4157, 4266,
  },
  { -- Circuit of the Americas
    length = 5513,
    642, 885, 1148, 1234, 1333, 1465, 1693, 1847, 1940, 2150, 2532, 3722, 3955, 4028, 4230, 4417, 4551, 4689,
    4970, 5275,
  },
  { -- Hungaroring
    length = 4381,
    642, 1140, 1320, 1795, 2035, 2369, 2412, 2578, 2717, 2911, 3109, 3502, 3767, 4057,
  },
  { -- Imola
    length = 4909,
    254, 884, 945, 1086, 1517, 1614, 1891, 2289, 2536, 2671, 2921, 3015, 3098, 3511, 3560, 4110, 4305, 4445,
    4754,
    names = { [2] = 'Tamburello', [3] = 'Tamburello', [4] = 'Tamburello', [5] = 'Villeneuve', [6] = 'Villeneuve', [7] = 'Tosa', [9] = 'Piratella',
    [11] = 'Acque Minerali', [12] = 'Acque Minerali', [13] = 'Acque Minerali', [14] = 'Variante Alta', [15] = 'Variante Alta',
    [17] = 'Rivazza', [18] = 'Rivazza' },
  },
  { -- Interlagos
    length = 4309,
    345, 443, 629, 1383, 1546, 1985, 2123, 2284, 2410, 2702, 2910, 3202, 3313, 3571, 3972,
    names = { 'Senna S', 'Senna S', 'Curva do Sol', 'Descida do Lago', [6] = 'Ferradura', [7] = 'Ferradura', [8] = 'Laranjinha', [9] = 'Pinheirinho',
    [10] = 'Bico de Pato', [11] = 'Mergulho', [12] = 'Junção', [14] = 'Subida dos Boxes' },
  },
  { -- Jeddah
    length = 6174,
    485, 544, 684, 987, 1093, 1246, 1362, 1437, 1593, 1695, 1797, 1885, 2413, 2732, 2936, 3065, 3166, 3389,
    3587, 3795, 3996, 4239, 4328, 4471, 4762, 5124, 5510,
  },
  { -- Laguna Seca
    length = 3557,
    64, 487, 775, 1047, 1547, 1938, 2190, 2458, 2712, 2968, 3255,
  },
  { -- Las Vegas
    length = 6201,
    278, 373, 561, 683, 1538, 1801, 2020, 2073, 2200, 2688, 2952, 3182, 3943, 5119, 5179, 5238, 5990,
  },
  { -- Lusail
    length = 5419,
    797, 1088, 1311, 1730, 1887, 2199, 2595, 2787, 2908, 3140, 3451, 3758, 3959, 4164, 4458, 4933,
  },
  { -- Melbourne
    length = 5278,
    356, 438, 1080, 1234, 1433, 1861, 1972, 2175, 3284, 3398, 4100, 4363, 4608, 4772,
  },
  { -- Melbourne, before 2022
    length = 5252,
    388, 516, 1113, 1249, 1473, 1893, 2013, 2250, 2554, 2642, 3346, 3466, 4143, 4387, 4651, 4783,
  },
  { -- Mexico City
    length = 4304,
    1206, 1279, 1339, 2035, 2105, 2241, 2575, 2689, 2764, 2950, 3052, 3609, 3788, 3853, 3897, 3962, 4083,
  },
  { -- Miami
    length = 5412,
    379, 483, 575, 1142, 1280, 1429, 1567, 1666, 2193, 2473, 3113, 3226, 3355, 3430, 3449, 3540, 4859, 4998,
    5207,
  },
  { -- Monaco
    length = 3337,
    194, 584, 749, 875, 1101, 1220, 1299, 1386, 1717, 2045, 2097, 2325, 2477, 2507, 2641, 2662, 2736, 2853,
    2944,
    names = { 'Sainte Dévote', 'Beau Rivage', 'Massenet', 'Casino', 'Mirabeau Haute', 'Grand Hotel Hairpin', 'Mirabeau Bas', 'Portier', 'Tunnel',
    'Nouvelle Chicane', 'Nouvelle Chicane', 'Tabac', 'Louis Chiron', 'Louis Chiron', 'Piscine', 'Piscine', [18] = 'La Rascasse', [19] = 'Antony Noghès' },
  },
  { -- Montreal
    length = 4361,
    225, 327, 704, 761, 985, 1207, 1295, 1976, 2057, 2654, 2760, 3128, 3846, 3879,
  },
  { -- Monza
    length = 5793,
    907, 964, 1478, 2125, 2177, 2536, 2856, 3926, 4017, 4119, 5206,
  },
  { -- Mugello
    length = 5195,
    724, 926, 1092, 1455, 1600, 1914, 2083, 2395, 2667, 3005, 3158, 3600, 3850, 3965, 4478,
  },
  { -- Red Bull Ring
    length = 4318,
    431, 1067, 1367, 2182, 2370, 2698, 3019, 3220, 3756, 3945,
  },
  { -- Shanghai
    length = 5451,
    574, 758, 911, 1046, 1348, 1602, 2063, 2361, 2552, 2668, 3145, 3230, 3433, 4799, 4881, 5176,
  },
  { -- Silverstone
    length = 5891,
    452, 611, 867, 1038, 1229, 1963, 2182, 2526, 3051, 3603, 3694, 3839, 3980, 4127, 4989, 5440, 5530, 5680,
  },
  { -- Singapore
    length = 4940,
    399, 467, 537, 688, 955, 1379, 1753, 1981, 2169, 2588, 2749, 2829, 2996, 3556, 3776, 4264, 4339, 4603, 4720,
  },
  { -- Singapore, before 2023
    length = 4997,
    448, 476, 584, 684, 972, 1440, 1805, 2017, 2209, 2637, 2777, 2857, 3053, 3585, 3829, 3933, 4025, 4225, 4313,
    4449, 4493, 4801, 4901,
  },
  { -- Spa
    length = 7004,
    382, 1061, 1174, 1273, 2406, 2485, 2650, 3042, 3284, 3800, 4047, 4468, 4626, 4922, 5172, 5893, 6167, 6704,
    6771,
  },
  { -- Suzuka
    length = 5807,
    702, 819, 1066, 1196, 1350, 1514, 1845, 2257, 2413, 2729, 2882, 3134, 3769, 3924, 4962, 5355, 5427, 5593,
  },
  { -- Yas Marina
    length = 5281,
    388, 629, 838, 1030, 1421, 2618, 2677, 2878, 3693, 4030, 4189, 4319, 4427, 4549, 4815, 5046,
  },
  { -- Zandvoort
    length = 4259,
    361, 667, 832, 1045, 1231, 1391, 1692, 2010, 2227, 2486, 3068, 3156, 3461, 3741,
    names = { 'Tarzanbocht', 'Gerlachbocht', 'Hugenholtzbocht', 'Hunserug', 'Slotemakerbocht', [7] = 'Scheivlak', [8] = 'Mastersbocht',
    [11] = 'Hans Ernstbocht', [12] = 'Hans Ernstbocht', [14] = 'Arie Luyendijkbocht' },
  },
}

local REACH = 45 -- metres between a turn and the bend it may belong to

-- ---------------------------------------------------------------------------
-- The bends of the track

local function middleLine(length, count)
  local xs, zs = {}, {}
  for k = 1, count do
    local at = (k - 1) / count
    local point, ahead = ac.trackProgressToWorldCoordinate(at), ac.trackProgressToWorldCoordinate((at + 2 / length) % 1)
    local sides = ac.getTrackAISplineSides(at)
    local x, z = point.x, point.z
    -- From the racing line to the middle of the road: the racing line takes
    -- the bend out of a chicane.
    local hx, hz = ahead.x - x, ahead.z - z
    local long = math.sqrt(hx * hx + hz * hz)
    if long > 0.01 and sides.x > 0 and sides.x < 30 and sides.y > 0 and sides.y < 30 then
      local across = (sides.y - sides.x) / 2 / long
      x, z = x - hz * across, z + hx * across
    end
    xs[k], zs[k] = x, z
  end
  return xs, zs
end

local function smooth(values, reach)
  local count, sum, out = #values, 0, {}
  for k = -reach, reach do sum = sum + values[k % count + 1] end
  for k = 1, count do
    out[k] = sum / (reach * 2 + 1)
    sum = sum + values[(k + reach) % count + 1] - values[(k - 1 - reach) % count + 1]
  end
  return out
end

--- How much the road turns at every step, in radians per metre: more than 0 to the right.
local function curvature(length, isOpen)
  local count = math.floor(math.max(100, math.min(3000, length / 4)))
  local step = length / count
  local xs, zs = middleLine(length, count)
  local headings, turns = {}, {}
  for k = 1, count do
    local from, to = (k - 2) % count + 1, k % count + 1
    headings[k] = math.atan2(zs[to] - zs[from], xs[to] - xs[from])
  end
  for k = 1, count do
    local turn = headings[k % count + 1] - headings[(k - 2) % count + 1]
    turns[k] = ((turn + math.pi) % (math.pi * 2) - math.pi) / (step * 2)
    -- The two ends of a road that is no loop do not meet.
    if isOpen and (k < 4 or k > count - 4) then turns[k] = 0 end
  end
  local reach = math.max(1, math.floor(8 / step + 0.5))
  return smooth(smooth(turns, reach), reach), step
end

--- Every bend tighter than `radius` metres that turns by more than `angle`
--- degrees, in order: how far along the lap it is tightest.
local function bends(curve, step, radius, angle)
  local count, limit, found = #curve, 1 / radius, {}
  local start = 0
  while start < count and math.abs(curve[start + 1]) > limit do start = start + 1 end
  local k = start
  while k < start + count do
    local bend = curve[k % count + 1]
    if math.abs(bend) <= limit then
      k = k + 1
    else
      local right, turned, tightest, at = bend > 0, 0, 0, k
      while k < start + count and math.abs(bend) > limit and (bend > 0) == right do
        turned = turned + bend * step
        if math.abs(bend) > tightest then tightest, at = math.abs(bend), k end
        k = k + 1
        bend = curve[k % count + 1]
      end
      if math.abs(math.deg(turned)) >= angle then found[#found + 1] = at % count * step end
    end
  end
  table.sort(found)
  return found
end

-- ---------------------------------------------------------------------------
-- Which circuit it is

--- Gives every turn at `places` the bend it belongs to, or none, keeping both
--- in order. Returns how far off they are on average, and the bends.
local function pair(places, found)
  local n, m, cost = #places, #found, {}
  for i = 0, n do
    cost[i] = {}
    for j = 0, m do cost[i][j] = j == 0 and i * REACH or 0 end
  end
  for i = 1, n do
    for j = 1, m do
      local together = cost[i - 1][j - 1] + math.min(REACH, math.abs(places[i] - found[j]))
      cost[i][j] = math.min(cost[i - 1][j] + REACH, cost[i][j - 1], together)
    end
  end
  local taken, i, j = {}, n, m
  while i > 0 and j > 0 do
    if cost[i][j] == cost[i][j - 1] then
      j = j - 1
    elseif cost[i][j] == cost[i - 1][j] + REACH then
      i = i - 1
    else
      if math.abs(places[i] - found[j]) < REACH then taken[i] = found[j] end
      i, j = i - 1, j - 1
    end
  end
  return cost[n][m] / n, taken
end

--- Lays a circuit's turns over the bends found, a little longer or shorter
--- and further along as fits best. Returns how far off they are, and where.
local function lay(circuit, found, length)
  local n, best, bestShift, bestStretch = #circuit, math.huge, 0, 1
  for k = -10, 10 do
    local stretch = length / circuit.length * (1 + k * 0.003)
    for shift = -240, 240, 10 do
      local sum, j = 0, 1
      for i = 1, n do
        local place = circuit[i] * stretch + shift
        while found[j + 1] and found[j + 1] <= place do j = j + 1 end
        local off = math.abs(place - found[j])
        if found[j + 1] then off = math.min(off, math.abs(found[j + 1] - place)) end
        sum = sum + math.min(REACH, off)
        if sum >= best then break end
      end
      if sum < best then best, bestShift, bestStretch = sum, shift, stretch end
    end
  end

  local places = {}
  for i = 1, n do places[i] = circuit[i] * bestStretch + bestShift end
  local off, taken = pair(places, found)
  for _ = 1, 2 do
    -- Where the turns nearby are all off by the same, so is this one.
    local moved = {}
    for i = 1, n do
      local weight, sum = 0, 0
      for j = 1, n do
        if taken[j] then
          local near = math.exp(-((places[j] - places[i]) / 250) ^ 2)
          weight, sum = weight + near, sum + near * (taken[j] - places[j])
        end
      end
      moved[i] = places[i] + (weight > 1e-6 and sum / weight or 0)
    end
    places = moved
    off, taken = pair(places, found)
  end
  for i = 1, n do places[i] = taken[i] or places[i] end
  return off, places
end

--- The circuit with its turns where these bends are, and those places. A
--- track that is like none of them, or hardly more like one than another, is
--- not one of them.
local function recognise(found, length)
  if #found < 5 then return end
  local best, second, circuit, places = math.huge, math.huge, nil, nil
  for _, candidate in ipairs(CIRCUITS) do
    if math.abs(length / candidate.length - 1) < 0.05 then
      local off, at = lay(candidate, found, length)
      if off < best then
        best, second, circuit, places = off, best, candidate, at
      else
        second = math.min(second, off)
      end
    end
  end
  if best <= 18.5 or best <= 20 and second - best >= 8 then return circuit, places end
end

-- ---------------------------------------------------------------------------
-- Names

-- Parts of a track that have a name but nothing to turn for.
local STRAIGHTS = { 'straight', 'rettifilo', 'rettilineo', 'start', 'boulevard', 'avenue', 'highway', 'droit', 'drive', ' lane', 'backstretch' }

local function isStraight(name)
  name = name:lower()
  for _, word in ipairs(STRAIGHTS) do
    if name:find(word, 1, true) then return true end
  end
  return false
end

--- The names in the track's own list: { from, to, name, number }, the number
--- only where it is part of the name, as in "T5" or "T5-Koval Lane".
local function readNames()
  local list, section, numbered = {}, nil, 0
  local text = io.load(ac.getTrackDataFilename('sections.ini'), '') or ''
  local function close()
    if section and section.from and section.to and section.name and section.name ~= '' then
      local number, rest = section.name:match('^[Tt]u?r?n?%s?(%d+)[%s%-]*(.*)$')
      section.number, section.rest = tonumber(number), rest
      if number or not isStraight(section.name) then list[#list + 1] = section end
      if number then numbered = numbered + 1 end
    end
    section = nil
  end
  for line in text:gmatch('[^\r\n]+') do
    -- Some files have the next heading at the end of a line.
    local before, heading = line:match('^(.-)(%[SECTION_%d+%])')
    local key, value = (before or line):match('^%s*(%u+)%s*=%s*(.-)%s*$')
    if key and section then
      if key == 'IN' then section.from = tonumber(value) end
      if key == 'OUT' then section.to = tonumber(value) end
      if key == 'TEXT' then section.name = value:gsub('\239\187\191', '') end
    end
    if heading then
      close()
      section = {}
    end
  end
  close()
  -- A single one is a place: the Nordschleife's T13 is not its 13th turn.
  for _, one in ipairs(list) do
    if numbered < 2 then one.number = nil elseif one.number then one.name = one.rest end
  end
  return list
end

local function within(section, share)
  if section.from <= section.to then return share >= section.from and share <= section.to end
  return share >= section.from or share <= section.to -- over the start line
end

-- ---------------------------------------------------------------------------

local known, knownFor = {}, nil

local function build()
  local sim = ac.getSim()
  local length = sim.trackLengthM
  if not ac.hasTrackSpline() or not (length > 0) then return {} end
  local curve, step = curvature(length, sim.isTrackOpen)
  local found = bends(curve, step, 450, 6)
  local names, list = readNames(), {}

  local circuit, places = recognise(found, length)
  if circuit then
    for number, place in ipairs(places) do
      local share = place / length % 1
      local name = circuit.names and circuit.names[number] or ''
      for _, section in ipairs(names) do
        if within(section, share) then name = section.name end
      end
      list[number] = { at = share, number = number, name = name }
    end
  elseif #names > 0 then
    for _, section in ipairs(names) do
      -- The tightest place of the stretch with the name; none if it is straight.
      local at, tightest = nil, 1 / 450
      for k = 1, #curve do
        local share = (k - 1) / #curve
        if math.abs(curve[k]) > tightest and within(section, share) then at, tightest = share, math.abs(curve[k]) end
      end
      if at then list[#list + 1] = { at = at, number = section.number, name = section.name } end
    end
  else
    local turns = bends(curve, step, 260, 14)
    if #turns < 3 then return {} end -- a drag strip
    for number, place in ipairs(turns) do list[number] = { at = place / length, number = number, name = '' } end
  end

  table.sort(list, function(a, b) return a.at < b.at end)
  for _, corner in ipairs(list) do
    corner.label = corner.number and tostring(corner.number) or ''
    if corner.name == '' then corner.name = 'Turn ' .. corner.label end
  end
  return list
end

--- The corners of this track in the order they are driven:
--- { at = 0 to 1 along the lap, number (or nil), label, name }.
function corners.all()
  local track = ac.getTrackFullID('/')
  if knownFor ~= track then
    knownFor = track
    known = build()
  end
  return known
end

--- The corner a car at `share` of the lap is in or coming to, and the metres
--- left to the middle of it.
function corners.next(share)
  local length = ac.getSim().trackLengthM
  local nearest, distance = nil, math.huge
  for _, corner in ipairs(corners.all()) do
    -- It stays the one for a moment after its middle.
    local ahead = ((corner.at - share) * length + 15) % length - 15
    if ahead < distance then nearest, distance = corner, ahead end
  end
  return nearest, math.max(0, distance)
end

return corners
