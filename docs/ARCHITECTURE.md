# Architecture

## 1. Getting live data out of Assetto Corsa

Assetto Corsa (the original, "AC1") offers four ways to read live data. They
differ mostly in *whose* data you get.

| Source | Covers | Verdict |
| --- | --- | --- |
| **Native shared memory** (`acpmf_physics`, `acpmf_graphics`, `acpmf_static`) | Player car only: inputs, fuel, tyres, session type, flag, time left | Used, for what only it has |
| **UDP remote telemetry** (port 9996) | Player car only, less than shared memory | Not used |
| **Python app API** (`ac.getCarState(carId, …)`, `ac.getDriverName(carId)` …) | **Every car**: track position, laps, lap times, pit status, world position, names | Used: the only client-side source for opponents |
| Dedicated-server UDP plugin | Every car, but server-side only | Not applicable to a client tool |

A Relative, Standings or Track Map needs opponents, so an in-game Python app
is unavoidable. That is also what RaceLab does: its Assetto Corsa setup guide
has the user copy a "RacelabLib" folder into `apps/python` and enable it under
*UI Modules*. Wheel-vendor and spotter tools use the same technique.

### The constraint that shapes the design

AC embeds **Python 3.3** (`system/x64/python33.dll` + `Python33.zip`) and
ships **no extension modules**: no `_socket`, no `_ctypes`. Checked on a real
install; the only `.pyd` files in the game folder belong to third-party apps
that bundle their own. So inside the game:

- sockets (UDP/WebSocket) work only if the plugin ships binary `.pyd` files
  built for Python 3.3;
- `mmap` **is** available, because it is compiled into `python33.dll`.

The plugin therefore publishes through a **named shared-memory page created
with `mmap`**: zero bundled binaries, no ports, no firewall prompt, and a
write costs microseconds on the game's render thread. The WebSocket the
overlays need is provided by the desktop app instead.

## 2. System overview

```
 acs.exe (Assetto Corsa)                 SimRaceOverlays.exe (Electron main process)
┌──────────────────────────┐            ┌─────────────────────────────────────────────┐
│ Python plugin            │  shared    │ PluginSource ──┐                            │
│  ac.* API, every frame ──┼─ memory ──▶│                ├▶ TelemetryHub ─▶ Snapshot  │
│  Local\SimRaceOverlays_AC│  (seqlock) │ AcNativeSource ┘        │                   │
│                          │            │ (acpmf_* pages)         ▼                   │
│ game's own acpmf_* pages ┼───────────▶│                 Pipeline (gaps, relative)   │
└──────────────────────────┘            │                         │ view models       │
                                        │                         ▼                   │
                                        │   OverlayServer  http + ws on 127.0.0.1     │
                                        │        │                    ▲               │
                                        │  OverlayManager        LayoutStore          │
                                        └────────┼────────────────────────────────────┘
                                                 │ same URLs
                         ┌───────────────────────┴───────────────┐
                         ▼                                       ▼
            transparent overlay windows                 OBS browser sources
            (always on top, click-through)
```

### Tech stack

| Part | Choice | Why |
| --- | --- | --- |
| Plugin | Python 3.3, standard library only (`mmap`, `struct`, `json`) | Runs on the game's interpreter with nothing to install |
| Desktop shell | Electron | First-class transparent / always-on-top / non-focusable / click-through windows; no compiler toolchain needed to build (Tauri needs Rust + MSVC) |
| Shared-memory access | `koffi` (FFI, prebuilt) | Calls `OpenFileMapping`/`MapViewOfFile` without a native build step |
| Overlay transport | HTTP + WebSocket (`ws`) on loopback | One code path for app windows and OBS |
| Overlays | Plain HTML/CSS/ES modules, no framework or bundler | Small, fast, trivially hostable as browser sources |
| Tests | `node:test`, plus the plugin self-check on `python33.dll` | No test dependencies |

## 3. The plugin (`plugin/SimRaceOverlays`)

```
SimRaceOverlays.py            entry point: acMain / acUpdate / acShutdown, status window
simraceoverlays_core/
  protocol.py                 page layout (mirrored by desktop/.../protocol.js)
  shm.py                      named mapping + seqlock
  collector.py                defensive reads from the ac API
  bridge.py                   scheduling: what is published how often
```

`acUpdate` runs on the game's main thread once per rendered frame, so the
budget is tight and explicit:

| Every | Published | Cost |
| --- | --- | --- |
| frame | header (heartbeat, clock) + focused car's inputs | 9 API calls |
| 1/30 s (`RATE_HZ`) | table of all cars | 12 API calls per car |
| 1 s | names, car models, track (JSON, only written when changed) | – |

Rules the plugin follows:

- **Never break the game.** Every API result is coerced and range-checked (AC
  returns `-1` where a string is expected, and NaNs happen); exceptions never
  leave `acUpdate`; after 300 consecutive failures the plugin switches itself off.
- **No threads, no blocking calls.** AC only runs Python during its callbacks.
- **Unique module names.** All AC apps share one interpreter and `sys.modules`.

### Shared page (protocol v1)

`Local\SimRaceOverlays_AC`, 256 KB, little-endian.

| Offset | Block | Contents |
| --- | --- | --- |
| 0 | Header (56 B) | magic `SROV`, version, **seq**, heartbeat, clock, static revision/length, car count/stride, focused car, block offsets |
| 64 | Player (36 B) | gas, brake, clutch, steer, gear, rpm, speed, delta, boost |
| 256 | Cars (128 × 64 B) | spline position, speed, world x/y/z, lap count, current/last/best lap, leaderboard positions, flags (connected, pit lane, pit box, invalid lap, finished) |
| 16384 | Static | UTF-8 JSON: track, layout, track length, server, `cars[{id, driver, model}]` |

Consistency uses a **seqlock**: the writer makes `seq` odd, writes, makes it
even. The reader copies the page and retries if `seq` was odd or changed.
Liveness uses the **heartbeat**; on shutdown the plugin zeroes the magic.

## 4. The desktop app (`desktop/src`)

```
main/
  main.js                    composition root: lifecycle, tray, shortcuts, IPC
  pipeline.js                snapshots -> view models -> server topics
  telemetry/
    sharedMemory.js          Win32 named-mapping reader (koffi)
    protocol.js              page decoding with bounds validation
    pluginSource.js          seqlock read, heartbeat/stale handling
    acNativeSource.js        session type, flag, time left, fuel, tyres, ERS from acpmf_*
    demoSource.js            synthetic field for arranging layouts
    telemetryHub.js          64 Hz poll -> normalised Snapshot + connection state
  core/
    gapTracker.js            time gaps from per-car timing history
    standings.js             classification
    relative.js              Relative view model
    standingsView.js         Standings view model (gap to leader, row selection)
    fuel.js                  per-lap fuel use and what the race still needs
    trackOutline.js          circuit shape learned from car positions, saved per track
    radar.js                 nearby cars in the focused car's frame, alongside warning
  server/overlayServer.js    static files + WebSocket pub/sub
  windows/overlayManager.js  overlay windows, edit mode (drag / scale)
  layouts/                   layoutStore.js (persistence), autoSwitch.js
  overlays/registry.js       the list of overlays and their settings
  plugin/acInstall.js        find the game, install + enable the plugin
  preload/                   contextBridge APIs for overlay and control pages
renderer/
  shared/                    overlay runtime (WebSocket client, presentation, startOverlay),
                             timeline.js (motion between samples), text formatting, base CSS
  overlays/<id>/             one folder per overlay: relative, standings, trackmap,
                             inputs, fuel, flags, delta, radar, tyres
  control/                   the app window
```

### Design decisions

**Racing logic lives in the main process; overlay pages only render.** The
pipeline publishes ready-made view models per topic, each at the rate it
needs. App windows and OBS sources therefore always agree, and logic is
unit-tested without a browser.

| Topic | Rate | Overlay |
| --- | --- | --- |
| `status` | on change | all (connection state) |
| `relative` | 10 Hz | Relative |
| `standings` | 2 Hz | Standings |
| `inputs` | every snapshot (about 60 Hz), with `t` | Input Telemetry |
| `fuel` | 2 Hz | Fuel Calculator |
| `flags` | on change | Flags |
| `trackmap` | every new car table (30 Hz), with `t` | Track Map (car positions) |
| `trackmap-outline` | when it grows, and every 5 s | Track Map (circuit shape) |
| `delta` | every snapshot (about 60 Hz), with `t` | Delta Bar |
| `radar` | every new car table (30 Hz), with `t` | Radar |
| `tyres` | 2 Hz | Tyres |

**Moving overlays animate at the display's refresh rate, not the data
rate.** Telemetry arrives 30 to 60 times a second and unevenly: the plugin
writes the driver's inputs on every game frame but the car table 30 times a
second, and the app polls on Windows' 15.6 ms timer grid. Drawing each
sample as it arrives stutters however fast the data is. So the hub polls on
every timer slot (64 Hz), drops frames it has already seen, and marks which
snapshots carry a new car table (`carsRev`); the pipeline stamps the topics
that move with the race clock `t` they were sampled at; and the pages
(`shared/timeline.js`, driven by `startOverlay`'s `animate` hook) draw, on
every display frame (up to a cap), a moment about one sample interval in the past blended
from the two samples around it. Motion then runs at the monitor's rate and
at the speed it really happened, for a delay of 15 to 45 ms. Drawing is
capped at 60 frames a second (see Known limits for why). Bars use CSS
transforms so a frame costs no layout. While the game is paused `t` stands
still and nothing is redrawn; an overlay that shows nothing runs no
animation at all. Text (gaps, lap times, the delta figure) deliberately
stays at 10 to 15 changes a second: faster than that digits only blur.

**The radar works out headings itself.** The game reports where opponents
are but not which way they point, so `Radar` takes each car's heading from
the direction it moves in (and, before a car has moved, from the direction
of the recorded track outline). Positions are then turned into the focused
car's frame. The world's handedness matters here: looking down on a track,
+x is right and +z is down, verified against the racing-line files of six
circuits whose direction is known (Imola and Laguna Seca anticlockwise;
Monza, Spa, Mugello and the Red Bull Ring clockwise).

**Tyres and the delta come from two places.** Tyre temperatures, pressures
and wear are read from the game's own `acpmf_physics` page (player's car
only). The delta to the best lap is the game's own performance meter, which
the plugin already sends with the driver inputs.

**The track map draws itself.** Assetto Corsa's API has no track outline, so
`TrackOutline` divides the lap into 360 slices and gives each the world
position of the first car seen there at racing speed, outside the pit lane.
A finished outline is saved to `%APPDATA%\SimRaceOverlays\tracks\` and is
there immediately the next time that track and layout are driven. Demo data
is never saved.

**Fuel is measured per whole lap.** `FuelTracker` averages the last five laps
driven start to finish on track; laps with a pit visit or a refuel are left
out. Before the first whole lap it scales up what has been used so far and
marks the figure as an estimate. Race distance comes from the lap count, or
in a timed race from the time left and the driver's lap time.

**Overlay windows load the same URL OBS does.** In the app, a preload script
adds `window.overlayHost` (edit mode, size reporting, drag); in OBS it is
absent and the page reads `?scale=&opacity=` instead.

**Scale and opacity are CSS, applied by the page.** Chromium's zoom is
per-origin, so `setZoomFactor` would scale every overlay at once. The page
reports its rendered size and the window is resized to hug it, which keeps
the click-through area exact.

**Windows that cannot disturb the game.** `focusable: false` (never takes
keyboard focus), `setIgnoreMouseEvents(true)` outside edit mode,
`alwaysOnTop` at the `screen-saver` level (re-asserted every 2 s), shown with
`showInactive()`. While dragging, the main process follows the cursor itself
rather than trusting renderer mouse events.

**Time gaps are measured, not guessed.** `GapTracker` splits the lap into 512
slices and stores when each car entered each slice. "Gap to the car ahead" is
"how long ago was it where I am now" – stable through corners, where
distance ÷ speed swings wildly. Until history exists the Relative falls back
to distance ÷ speed and marks the value as estimated (shown dimmed).

**Two telemetry sources, clear roles.** The plugin page provides every car;
AC's native pages add session type, flag, time left and fuel, and let the app
tell "game running but plugin not loaded" apart from "game not running".

**Security.** The server binds to `127.0.0.1` only, rejects foreign `Host`
headers (DNS rebinding) and foreign WebSocket origins, and cannot serve files
outside `renderer/`. Renderers are sandboxed with context isolation; IPC
handlers check the sender and expose a fixed action list. Everything read
from shared memory or from `layouts.json` is validated before use.

### Layouts

`%APPDATA%\SimRaceOverlays\layouts.json`:

```json
{
  "activeLayoutId": "…", "autoSwitch": true,
  "layouts": [{
    "id": "…", "name": "GT3 race",
    "activation": { "cars": ["ks_ferrari_488_gt3"], "sessions": ["race"] },
    "overlays": { "relative": { "enabled": true, "x": 48, "y": 260, "scale": 1,
                                "opacity": 1, "settings": { "rowsAhead": 3, "rowsBehind": 3 } } }
  }]
}
```

Auto-switch runs only when the car or session *changes*, so a layout picked
by hand stays until the situation changes. Scoring: car match 2, session
match 1, highest wins, ties keep the current layout.

## 5. Adding an overlay

Each overlay is three small pieces: a page in `renderer/overlays/<id>/`
(use `startOverlay` from `shared/overlay-client.js`: it handles subscribing,
hiding when there is no data, and the edit-mode placeholder; give anything
that moves a `Timeline` and draw it in `animate`), an entry in
`overlays/registry.js`, and a publisher in `pipeline.js`. Settings declared
in the registry appear in the app window automatically and reach the page
with its presentation, or as URL parameters of the same name in OBS.

A further idea not built: reading each track's `ai/fast_lane.ai` (version 7:
16-byte header, then 20-byte records of x, y, z, distance, index) would give
the Track Map its outline immediately instead of after the first lap.

## 6. Known limits

- **Exclusive fullscreen** hides every desktop overlay; run the game
  borderless/windowed. (VR needs an OpenVR/OpenXR overlay layer – out of scope here.)
- AC has **no car classes or car numbers** in its API. The colour stripe in
  the Relative, Standings and Track Map therefore stands for the car *model*
  (`core/carTint.js`: models sorted by name, six colours, then they repeat),
  and the Track Map numbers its dots by position. Real classes would need
  each car's `ui_car.json`.
- **The look** uses the conventions RaceLab's overlays made familiar; the
  designs are this project's own. The theme is in `shared/overlay-base.css`,
  and no RaceLab artwork, logo or layout file is used.
- Opponent data is as good as AC's netcode: remote cars' positions are
  interpolated by the game.
- **Test coverage**: the plugin, telemetry path and Relative have run in
  live sessions. Standings, Track Map, Input Telemetry, Fuel Calculator,
  Flags, Delta Bar, Radar and Tyres are unit-tested and checked on screen
  with demo data only.
- **Frame rate**: the moving overlays draw at most 60 frames a second
  (`MAX_ANIMATION_FPS` in `shared/overlay-client.js`). Uncapped on a 300 Hz
  monitor, next to a game already using the whole graphics card, they took
  about 8% of the GPU (app plus desktop compositor) and 60% of a CPU core,
  and the game visibly lagged. Capped: about 6% and 27%, measured with the
  game paused. Raising the cap wants a setting and a measurement of the
  game's frame rate (the plugin's heartbeat counts game frames).
- **ERS** (in the Input Telemetry) comes from the game's own shared memory,
  so like Fuel and Tyres it covers only the car you drive. The offsets were
  checked against a live hybrid car (battery, deployment, 4 MJ a lap, modes).
  The delivery profile is shown as the number the game reports, counted from
  0; the profile's name lives in the car's data files and is not read. A
  plain KERS shows battery and allowance without modes (not seen live yet).
- **Radar** draws every car as the same 4.7 × 1.9 m box (the game reports no
  dimensions), and a car that is sliding is drawn pointing where it travels.
- **Tyres** uses one colour scale for every compound, and like Fuel covers
  only the car you drive.
- **Delta Bar** assumes the game's performance meter is negative when you
  are ahead of your best lap; this sign is the first thing to confirm in a
  live session.
- **Flags** shows what the game reports for the player; in single player
  that is mostly blue and chequered flags.
- **Fuel** reads the tank from the game's own shared memory, which covers
  the car you drive; while spectating another car it shows nothing useful.

## 7. The in-game version (`csp/Pitwall`)

The desktop app's overlays are windows of another program. Windows has to
blend them over the game, which takes the game off its fastest presentation
path, and nine browser processes share the graphics card with it. On a
machine whose card the game already fills, the game lags even with the
overlays capped at 60 fps. `csp/Pitwall` is the answer to that: a Custom
Shaders Patch Lua app, drawn by the game in its own frame.

- **Layout.** `manifest.ini` declares one window per overlay plus a settings
  window; `Pitwall.lua` wires them to the files in `src/`. `state.lua` is
  the shared data (order, gap history, session, car names and colours),
  recalculated a few times a second; the overlays draw from it every frame.
  `draw.lua` maps "design pixels" to the window at the overlay's scale and
  allocates nothing per call; `theme.lua` has the colours. `sectors.lua`
  has the sector times that Lap timing and the Delta share. `pedals.lua` keeps
  the last four seconds of the pedals and draws the graph; `inputs.lua` has the
  classic style of Inputs and `inputstyles.lua` the others. `menu.lua` is the
  settings window: drawn the same way, with the game's invisible buttons
  (`draw.button`) under what can be clicked.
- **Type** is Rubik in two weights (regular and semibold). The two font
  files come with the app in `fonts/`, with their licence (SIL Open Font
  License), and are loaded from there with
  `ui.DWriteFont('Rubik', ac.dirname() .. '/fonts')`, so the overlays look
  the same on every PC. They are instances of Rubik's variable font at
  weights 400 and 600, cut with fontTools, with all of its letters (Latin,
  Cyrillic, Hebrew). Its digits are not all one
  width and CSP's text drawing has no switch for tabular figures, so
  `draw.figures` sets numbers one character at a time in fixed-width cells
  (widths in `draw.lua`, measured from the font); anything that counts or
  sits in a column goes through it. Labels are sentence case, sizes come
  from one scale (11, 13, 15, 18, 22, 56) and measures sit on a 4 px grid.
  Driver and car names longer than their column are shortened with an
  ellipsis by `draw.fit`, which measures once per name and remembers.
  This look is the in-game app's own; the desktop overlays still use Segoe
  UI and the earlier styling.
- **Sharp at any size.** An overlay can be drawn at 60% to 200%. Straight
  edges, hairlines and the boxes text sits in are rounded to whole screen
  pixels in `draw.lua`, type sizes are whole pixels and never under 8, and
  the cells of `draw.figures` are whole pixels wide. The fonts are created
  with `allowRealSizes`, because CSP otherwise rounds type sizes to its own
  steps while the layout scales smoothly. Curves and slanted shapes (the
  pedal graph, the map, the stripes) are drawn where they fall.
- **Depth.** Panels are near-black, shaded from top to bottom, with a soft
  shadow, a line of light along the top edge, bars lit from above and dark
  cells set into the panel (`theme.panelBox`, `theme.well`, `theme.fill`).
  Shading uses `ui.beginGradientShade` / `ui.endGradientShade`, which colour
  any shape drawn between them, round corners included. The shadow is eight
  see-through boxes of growing size, the outer ones the faintest; every
  overlay's window is larger than its panel by `draw.margin` to make room
  for it.
- **Filled graphs** are columns one screen pixel wide, each a rectangle with a
  colour in every corner (`draw.patch`), under a line. Slanted pieces side by
  side would show a seam where their softened edges meet; whole-pixel
  rectangles have none. A stretch at one height is a single rectangle, so full
  throttle costs one.
- **Data** comes straight from CSP (`ac.getCar`, `ac.getSim`): no plugin, no
  shared memory, no interpolation. That also gives things the desktop app
  cannot have: the track outline from the first metre
  (`ac.trackProgressToWorldCoordinate`), every car's real heading for the
  radar, and each compound's best temperature for the tyre colours.
- **The racing logic is a port** of `desktop/src/main/core` (gap history in
  512 slices per lap, relative, standings rows, fuel). A fix in one belongs
  in the other.
- **Checking it without the game**: `tools/csp-check` (`npm install`, then
  `npm run check`) parses every file as LuaJIT-compatible Lua, runs the app
  in a Lua interpreter against a mock of the CSP API and a simulated race
  (start, race with a flag and a car alongside, the hybrid deploying and
  charging, qualifying, nobody near, paused with cars gone, no cars at
  all), and writes what every window drew to
  `tools/csp-check/out/*.svg`. The mock is this project's reading of CSP's
  definitions (`extension/internal/lua-sdk/ac_apps/lib.lua` in the game
  folder), so a wrong assumption about CSP passes it: the game is the test.
- **Tested in the game** (CSP 0.3.0, one car on track): the app loads
  without script errors, overlays drag by their body, and the game keeps
  positions, open windows and the size sliders' values.
- **Not yet tested in the game**: the settings window as `menu.lua` draws it
  (clicks, slider drags, moving it by its body, its close button); sector
  times (`car.currentSplits`, `lastSplits`, `bestSplits`, `sim.lapSplits`:
  when each list changes at the end of a lap, and whether other cars have
  them); the Delta's banner for a faster lap; the styles of Inputs built around
  a filled graph, and what `car.absInAction`, `tractionControlInAction` and
  `rpmLimiter` say in different cars; how the overlays look next to the
  simulation's pictures, including that Rubik loads from the app's `fonts`
  folder in both weights (if it does not, DirectWrite falls back to another
  face and the figure cells still hold); what drawing figures a character at a
  time costs per frame with a full standings table; the shading
  (`ui.endGradientShade` with colours that carry their own opacity), the
  shadows and `allowRealSizes`, all taken from CSP's definitions; tyre life
  (drawn as `1 - tyreWear`); the sign of the delta; a full grid.

## Sources

- RaceLab for Assetto Corsa – https://racelab.app/assettocorsa/
- RaceLab AC setup guide (plugin in `apps/python`, UI Modules) – https://garage.racelab.app/docs/first-steps/ac
- AC shared-memory struct layouts (C# mirror) – https://github.com/mdjarv/assettocorsasharedmemory
- CSP additions to the Python API – https://github.com/ac-custom-shaders-patch/acc-extension-config/wiki/Python-Apps-%E2%80%93-New-functions
- The game's own `apps/python/system/acsys.py` (authoritative list of `acsys.CS` values)
