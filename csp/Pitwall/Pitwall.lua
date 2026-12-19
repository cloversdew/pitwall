-- Pitwall: race overlays drawn inside Assetto Corsa by Custom Shaders Patch.
--
-- Each overlay is a window of this app (see manifest.ini) and a file in src/.
-- Being drawn by the game itself, they cost no window compositing and work
-- in exclusive fullscreen and VR, unlike the desktop app's windows.

package.add('src')

local state = require('state')
local relative = require('relative')
local standings = require('standings')
local trackmap = require('trackmap')
local inputs = require('inputs')
local boost = require('boost')
local delta = require('delta')
local fuel = require('fuel')
local tyres = require('tyres')
local radar = require('radar')
local flags = require('flags')

-- Window IDs as in manifest.ini, with the key their size is stored under.
local OVERLAYS = {
  { id = 'relative', name = 'Relative', scaleKey = 'scaleRelative' },
  { id = 'standings', name = 'Standings', scaleKey = 'scaleStandings' },
  { id = 'trackmap', name = 'Track map', scaleKey = 'scaleTrackmap' },
  { id = 'inputs', name = 'Inputs', scaleKey = 'scaleInputs' },
  { id = 'boost', name = 'Boost', scaleKey = 'scaleBoost' },
  { id = 'delta', name = 'Delta', scaleKey = 'scaleDelta' },
  { id = 'fuel', name = 'Fuel', scaleKey = 'scaleFuel' },
  { id = 'tyres', name = 'Tyres', scaleKey = 'scaleTyres' },
  { id = 'radar', name = 'Radar', scaleKey = 'scaleRadar' },
  { id = 'flags', name = 'Flags', scaleKey = 'scaleFlags' },
}

local DEFAULTS = {
  scaleRelative = 1, scaleStandings = 1, scaleTrackmap = 1, scaleInputs = 1, scaleDelta = 1,
  scaleFuel = 1, scaleTyres = 1, scaleRadar = 1, scaleFlags = 1, scaleBoost = 1,
  relativeAhead = 3, relativeBehind = 3, standingsRows = 12, deltaRange = 2,
}

-- Kept by the game between sessions. `config` is a plain copy for the
-- overlays to read on every frame.
local stored = ac.storage(DEFAULTS)
local config = { scale = 1 }
for key, _ in pairs(DEFAULTS) do config[key] = stored[key] end
-- Sizes kept from a version that went smaller than type stays readable at.
for _, overlay in ipairs(OVERLAYS) do config[overlay.scaleKey] = math.max(0.6, config[overlay.scaleKey]) end

local function set(key, value)
  config[key] = value
  stored[key] = value
end

local function show(overlay, scaleKey, dt)
  config.scale = config[scaleKey]
  overlay(dt, config)
end

function script.update(dt)
  state.update(dt)
  inputs.update(dt)
  boost.update(dt)
  fuel.update(dt)
end

function script.windowRelative(dt) show(relative, 'scaleRelative', dt) end
function script.windowStandings(dt) show(standings, 'scaleStandings', dt) end
function script.windowTrackmap(dt) show(trackmap, 'scaleTrackmap', dt) end
function script.windowInputs(dt) show(inputs.draw, 'scaleInputs', dt) end
function script.windowBoost(dt) show(boost.draw, 'scaleBoost', dt) end
function script.windowDelta(dt) show(delta, 'scaleDelta', dt) end
function script.windowFuel(dt) show(fuel.draw, 'scaleFuel', dt) end
function script.windowTyres(dt) show(tyres, 'scaleTyres', dt) end
function script.windowRadar(dt) show(radar, 'scaleRadar', dt) end
function script.windowFlags(dt) show(flags, 'scaleFlags', dt) end

-- ---------------------------------------------------------------------------
-- The settings window.

local function count(label, key, min, max)
  ui.setNextItemWidth(220)
  local value, changed = ui.slider('##' .. key, config[key], min, max, label .. ': %.0f', true)
  if changed then set(key, math.floor(value + 0.5)) end
end

function script.windowMain(dt)
  ui.text('Overlays (drag one to move it)')
  for _, overlay in ipairs(OVERLAYS) do
    local open = ac.isWindowOpen(overlay.id)
    if ui.checkbox(overlay.name, open) then ac.setWindowOpen(overlay.id, not open) end
    ui.sameLine(120)
    ui.setNextItemWidth(160)
    local percent, changed = ui.slider('##' .. overlay.scaleKey, config[overlay.scaleKey] * 100, 60, 200,
      'Size: %.0f%%')
    if changed then set(overlay.scaleKey, math.floor(percent / 5 + 0.5) * 5 / 100) end
  end

  ui.text('Radar, Flags and Boost stay hidden until there is something to show.')
  ui.text('Hover over where one is to see its outline.')

  ui.separator()
  count('Relative: cars ahead', 'relativeAhead', 1, 6)
  count('Relative: cars behind', 'relativeBehind', 1, 6)
  count('Standings: rows', 'standingsRows', 3, 30)
  count('Delta: seconds for half the bar', 'deltaRange', 1, 5)
end
