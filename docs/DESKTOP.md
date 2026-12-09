# SimRaceOverlays: the desktop app

The same nine overlays as windows of a Windows desktop app, drawn over the
game, and served to OBS as browser sources. A small in-game Python plugin
(`plugin/SimRaceOverlays`) streams telemetry for every car to the app
(`desktop/`). How it works: [ARCHITECTURE.md](ARCHITECTURE.md).

Use this when you want each overlay as its own OBS source, or do not run
Custom Shaders Patch. For driving, the in-game app described in the
[README](../README.md) costs far less: overlays from another program make
Windows blend them over the game and share the graphics card with it.

| Overlay | Shows |
| --- | --- |
| Relative | Cars around you on track with live time gaps, their last lap, and a colour stripe per car model |
| Standings | Classification, gap to the leader, best and last laps; when the field does not fit, the top three and the cars around you |
| Track Map | The circuit with every car on it. It draws itself during the first lap on a track it has not seen, then remembers it |
| Input Telemetry | Throttle and brake traces, pedal bars, steering, gear and speed. In a hybrid car also the battery, what is left of the lap's deployment allowance, and the ERS modes |
| Fuel Calculator | Fuel per lap, laps of fuel left, and whether you can finish the race or how much to add |
| Flags | A marshal's light panel in the flag's colour while a flag is out; nothing otherwise |
| Delta Bar | A dial with the time ahead of (green) or behind (red) your best lap of the session, beside the running, best and last lap times |
| Radar | Cars within about two car lengths, drawn around yours; a red edge when one is alongside. Hidden when nobody is near |
| Tyres | Temperature across each tyre (inner, middle, outer), core temperature, pressure and the game's wear figure |

## Install

Requirements: Windows 10/11 (64-bit) and Assetto Corsa (Steam). Content
Manager and Custom Shaders Patch are supported but not required.

1. **Install the desktop app.** Run `SimRaceOverlays Setup x.y.z.exe`
   (build it with `npm run dist`, see below) and start *SimRaceOverlays*.
2. **Install the plugin.** The app finds your Assetto Corsa folder and shows
   an **Install plugin** button at the top of its window. Click it. It copies
   the plugin to `assettocorsa\apps\python\SimRaceOverlays` and enables it.
   If the game is not found, use **Choose folder…** and pick the folder that
   contains `acs.exe`.
3. **Run the game borderless or windowed.** Overlays from any program cannot
   draw over exclusive fullscreen.
   - Content Manager: *Settings › Assetto Corsa › Video* → untick **Fullscreen**.
   - Original launcher: *Options › Video* → untick **Fullscreen**.
4. **Drive.** The overlays appear when you are on track; switch individual
   ones off with the tick box on their card in the app window. In the game's app
   bar (right edge of the screen) the *SimRaceOverlays* app shows
   "Streaming N cars" when the plugin is working.

### Arranging overlays

| Action | How |
| --- | --- |
| Unlock overlays | `Ctrl+Shift+E`, the tray icon, or **Move overlays** in the app window |
| Move | drag the unlocked overlay |
| Resize | mouse wheel over the unlocked overlay, or the *Size* slider |
| Lock again | **Done** on the overlay, `Ctrl+Shift+E`, or **Lock overlays** |
| Opacity, rows shown | the overlay's card in the app window |
| Hide / show everything | `Ctrl+Shift+H` |
| Arrange without the game | tick **Demo data** |

Outside edit mode overlays are click-through and can never take keyboard
focus, so they do not interfere with the game. The moving ones (track map,
radar, delta bar, inputs) animate at up to 60 frames a second, a limit that
keeps them from taking frames from the game. Closing the app window keeps
the overlays running; quit from the tray icon.

### Layouts

A layout stores which overlays are on, where they are, and their size,
opacity and settings. Create as many as you like in the left column.

Give a layout **cars** and/or **sessions** under *Use this layout
automatically* and it is activated whenever you drive that car or enter that
session type. The most specific match wins (car + session, then car, then
session, then a layout with no rules). Automatic switching can be turned off
with the checkbox under the layout list.

### OBS / streaming

Each overlay card shows its URL, e.g. `http://127.0.0.1:8377/overlays/relative/`.
Add it in OBS as a **Browser** source (the app must be running). The page is
transparent and hides itself when you are not on track. Optional URL
parameters: `?scale=1.25&opacity=0.9`, plus the overlay's own settings by
name, e.g. `/overlays/trackmap/?rotation=90` or `/overlays/inputs/?traceSeconds=10`.
(Row counts of the Relative and Standings are set in the app, for both.)

### Manual plugin install

If you prefer not to use the button:

1. Copy the `plugin\SimRaceOverlays` folder to
   `...\steamapps\common\assettocorsa\apps\python\`.
2. In the game: *Options › General › UI Modules* → tick **SimRaceOverlays**
   (Content Manager: *Settings › Assetto Corsa › Apps*).

### Troubleshooting

| Symptom | Fix |
| --- | --- |
| App says "Waiting for Assetto Corsa" while on track | The plugin is not loaded: check it is ticked under UI Modules, then restart the session. |
| App says the plugin "is not sending data" | Same as above. Errors are logged to `Documents\Assetto Corsa\logs\py_log.txt` (search for `SimRaceOverlays`). |
| Overlay not visible over the game | The game is in exclusive fullscreen (step 3), or overlays are hidden (`Ctrl+Shift+H`). |
| Shortcuts do nothing | Another program owns the key combination; use the tray icon instead. |
| First seconds show grey gaps | Gaps are measured from timing history; until a car has been tracked they are estimated from distance and shown dimmed. |
| Track map says "Mapping the track…" | Normal on a track's first visit: the outline is drawn from where cars drive and is complete after about one lap. To redo a map, delete its file in `%APPDATA%\SimRaceOverlays\tracks`. |
| Fuel shows dashes | Consumption needs about a quarter of a lap for a first estimate (dimmed) and one whole lap for a measured figure. |
| Flags overlay never appears | It only shows while the game reports a flag; tick **Demo data** to see what it looks like. |
| Input Telemetry shows no battery | The ERS block only appears in a car the game reports as having ERS or KERS. Tick **Demo data** to see it. |
| Delta bar says "No best lap yet" | It compares with your best lap of the current session, so it starts after your first timed lap. |
| Radar never appears | It only shows while a car is within about 12 m ahead or behind and 9 m to the side. After a restart or a return to the pits it needs you to roll a metre to know which way you face. |
| Tyre colours look wrong for my car | The colour scale is the same for every tyre (blue below 50 °C, green around 85 °C, red above 120 °C); read the numbers for compounds with a different working range. |

Plugin update rate: `apps\python\SimRaceOverlays\config.ini` → `RATE_HZ` (default 30).

## Development

Requirements: Node.js 20+ and, for the simulator, Python 3.8+.

```powershell
cd desktop
npm install
npm start          # run the app
npm test           # unit tests
npm run dist       # build the Windows installer into desktop\dist
```

### Running without installing

To always run the latest code with no installer step, create shortcuts that
start the app straight from this folder:

```powershell
powershell -ExecutionPolicy Bypass -File tools\create-shortcut.ps1
```

This adds **SimRaceOverlays Live** to the Desktop and Start menu. Started this
way, the app notices when its own files change and shows a **Restart now**
button; one click and it is on the new version. Uninstall any installed copy
first: only one instance of the app can run at a time.

Develop without the game by running the **real plugin code against a fake
game** in a second terminal; the app then behaves exactly as if you were on
track:

```powershell
python tools/sim/run_sim.py --session race --cars 20
```

Plugin checks:

```powershell
python tools/sim/selfcheck.py                                 # plugin end to end on your Python
python tools/sim/check_py33.py "C:\...\common\assettocorsa"   # same, on the game's own python33.dll
```

The second command matters: Assetto Corsa embeds **Python 3.3**, so the
plugin must not use newer syntax or modules. It loads the game's interpreter
and runs the plugin inside it.
