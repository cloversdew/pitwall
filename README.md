# Pitwall

Race overlays for **Assetto Corsa**, drawn inside the game by
[Custom Shaders Patch](https://acstuff.club/patch/). Eleven overlays you can
switch on, drag into place and resize; no extra program runs beside the game.

![The eleven overlays, with Inputs in its five styles](docs/images/pitwall.png)

*Drawn by the project's test rig from a simulated race, not a screenshot of
the game. Names are made up. The two bottom rows are the five styles of Inputs.*

## Overlays

| Overlay | Shows |
| --- | --- |
| Relative | The cars around you on the road, nearest in the middle, with live time gaps and their last lap. Names turn red for a car a lap ahead of you and blue for one a lap behind |
| Standings | The classification with the gap to the leader, best and last laps; the session's fastest lap in purple. When the field does not fit: the leaders, then the cars around you. Five more styles: Tower, Slanted, Floating, Your row opens and Gap bars |
| Track map | The circuit with every car on it, numbered by position and coloured by car model, the turn numbers beside the road and the next corner with its name and the distance to it |
| Inputs | A four-second graph of throttle and brake, a bar for each pedal (clutch, brake, throttle) with what it reads now, gear, speed and the steering wheel. Four more styles are built around a filled graph: Card, Slanted, Into the bars and Floating |
| Boost | For a hybrid car: what is left of this lap's deployment allowance and the battery as two bars, each with a tick and a figure for where it stood when the last lap ended, and the deploy, regen and MGU-H settings. The bars fade to red while energy is deployed, and the battery turns green while it recharges. Five more styles: Card, Slanted, Floating, Into the bars and Dial |
| Delta | The time ahead of (green) or behind (red) your best lap of the session, as a number over a bar that grows from its middle, with the best lap, the last lap and the time this lap is heading for. Your sectors and the running lap time can be shown with it. When you beat your best lap the bar grows into a banner with the time: purple for the fastest lap of the session, green for your own best. Five more styles: Card, Slanted, Lap graph, Floating and Sector blocks |
| Lap timing | The lap you are driving, each sector's time against your best (purple: the fastest of anyone in the session, green: your best, yellow: slower), and the lap your best sectors add up to |
| Fuel | What is in the tank, fuel per lap, laps of fuel left, and whether it reaches the flag or how much to add |
| Tyres | Temperature across each tread (inner, middle, outer), core temperature, pressure and life. Colours are measured against the temperature the compound works best at. Five more styles: Car from above, Slanted, Filled graphs, Floating and Into the bars |
| Radar | The cars within about two car lengths, drawn around yours, with a red edge on the side where one is alongside |
| Flags | A block in the colour of the flag while one is out, with what it asks of you |

In the Relative and Standings every car has a slanted stripe in the colour of
its model, and gaps that are still estimates (no timing history yet) are dimmed.

## Install

You need Assetto Corsa with Custom Shaders Patch (written against 0.3.0) on
Windows 10 or 11.

1. Download `Pitwall-x.y.z.zip` from the
   [releases](https://github.com/cloversdew/pitwall/releases).
2. Extract it into your Assetto Corsa folder, the one that holds `acs.exe`.
   The app ends up in `apps\lua\Pitwall`.
3. Start a session, move the mouse to the right edge of the screen and open
   **Pitwall** from the app bar.

To update, extract the new zip over the old one. To remove the app, delete
`apps\lua\Pitwall`.

## Using it

The Pitwall window has a switch and a size slider (60% to 200%) for every overlay.

- **Move** an overlay by dragging it. The game remembers which overlays are
  open, where they are and how big.
- **Radar, Flags and Boost** stay hidden until there is something to show
  (Boost: until you drive a hybrid car). Hover the mouse over where one is to
  see its outline.
- **Relative**: how many cars to show ahead and behind (1 to 6 each).
- **Track map**: the turn numbers, and the line with the next corner. Grand
  Prix circuits have their official numbers; other tracks go by the names they
  come with, or are counted in order.
- **Standings**: its style, and how many rows (3 to 30).
- **Tyres** and **Boost**: their style.
- **Inputs**: its style. All but Classic also have switches for the
  percentages, gold lines where ABS or traction control cut in, a rev light,
  the steering and the clutch.
- **Delta**: its style. Classic and Floating have a bar, and how many seconds
  fill half of it can be set (Bar range, 1 to 5); Classic can also show your
  sectors.

## Good to know

- **Fuel** needs about a quarter of a lap for a first estimate (dimmed) and a
  whole clean lap for a measured figure. Laps with a pit stop do not count.
- **Boost**: "This lap" is what is left of the deployment allowance the car
  has for one lap; a car without such an allowance shows only the battery.
  The "Last lap" figures start after your first full lap.
- **Delta** compares with your best lap of the current session, so it starts
  after your first timed lap.
- **Text** is set in [Rubik](https://github.com/googlefonts/rubik), which comes
  with the app (`fonts/`, under the SIL Open Font License).
- **Status**: the app loads and runs in the game. The current look, the tyre
  life reading and the sign of the delta have so far only been checked on a
  simulated race; see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), section 7.

## Desktop app and OBS

The repository also holds **SimRaceOverlays**: the same overlays as windows
of a desktop app, fed by a Python plugin in the game, and served to OBS as
browser sources. Its guide is [docs/DESKTOP.md](docs/DESKTOP.md).

| | In-game app (Pitwall) | Desktop app |
| --- | --- | --- |
| Needs | Custom Shaders Patch, nothing else | the plugin and the desktop app |
| Drawn by | the game itself | Windows, over the game |
| Cost while driving | a few hundred shapes per frame inside the game's own picture | the game loses direct presentation and shares the graphics card with nine browser windows |
| Exclusive fullscreen, VR | yes | no |
| OBS | part of the game capture | each overlay as its own browser source |

## Development

```
csp/Pitwall/              the in-game app (Lua)
tools/csp-check/          runs it against a simulated race, without the game
tools/pack-pitwall.js     builds the release zip
plugin/SimRaceOverlays/   the desktop app's in-game plugin (Python 3.3)
desktop/                  the desktop app (Electron)
tools/sim/                a fake game for the desktop app
docs/                     how it all works, and the desktop app's guide
```

Requirements: Node.js 22.2 or later.

Check the in-game app without the game: every file is parsed as Lua, then the
app runs against a mock of the Custom Shaders Patch API and a simulated race,
and what each window drew is written to `tools/csp-check/out` as SVG.

```powershell
cd tools/csp-check
npm install
npm run check
```

To try a change in the game, copy `csp\Pitwall` to
`assettocorsa\apps\lua\Pitwall` and restart the session.

### Making a release

1. Set the new `VERSION` in `csp/Pitwall/manifest.ini` and commit.
2. Build the zip, which holds only the in-game app:

   ```powershell
   node tools/pack-pitwall.js
   ```

3. Publish it with the [GitHub CLI](https://cli.github.com/), using the same
   version in the tag and the file name:

   ```powershell
   gh release create pitwall-0.3.0 dist/Pitwall-0.3.0.zip --title "Pitwall 0.3.0" --notes "What changed"
   ```
