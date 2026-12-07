# -*- coding: utf-8 -*-
"""Live telemetry simulator: the real plugin driven by a fake game.

Runs the plugin's own code against tools/sim/fake_ac.py in real time and
also publishes minimal copies of Assetto Corsa's native shared-memory pages
(acpmf_graphics / acpmf_static / acpmf_physics), so the desktop app sees
exactly what it would see with the game running.

    python tools/sim/run_sim.py [--session race|qualify|practice] [--cars 20]

Stop with Ctrl+C. Do not run it while Assetto Corsa itself is running.
"""
import argparse
import mmap
import os
import struct
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN_DIR = os.path.normpath(os.path.join(HERE, "..", "..", "plugin", "SimRaceOverlays"))

SESSIONS = {"practice": 0, "qualify": 1, "race": 2, "hotlap": 3}
AC_LIVE = 2
FPS = 60.0


def wstr(text, chars):
    """Fixed-size UTF-16LE field, NUL padded (wchar_t[chars])."""
    raw = text.encode("utf-16-le")[: (chars - 1) * 2]
    return raw + b"\x00" * (chars * 2 - len(raw))


class NativePages(object):
    """The subset of AC's own pages the desktop app reads."""

    def __init__(self, session, world, model):
        self.graphics = mmap.mmap(-1, 4096, "Local\\acpmf_graphics")
        self.static = mmap.mmap(-1, 4096, "Local\\acpmf_static")
        self.physics = mmap.mmap(-1, 4096, "Local\\acpmf_physics")
        self.session = session
        self.packet = 0
        self.race_laps = 12
        self.session_ms = 30 * 60 * 1000.0

        struct.pack_into("<ii", self.static, 60, 1, len(world.cars))     # numberOfSessions, numCars
        self.static[68:68 + 66] = wstr(model, 33)                         # carModel
        self.static[134:134 + 66] = wstr("monza", 33)                     # track
        struct.pack_into("<f", self.static, 416, 110.0)                   # maxFuel
        struct.pack_into("<f", self.static, 520, world.track_length)      # trackSPlineLength

    def update(self, world):
        self.packet += 1
        me = world.cars[0]
        is_race = self.session == SESSIONS["race"]
        g = self.graphics
        struct.pack_into("<iii", g, 0, self.packet, AC_LIVE, self.session)
        struct.pack_into("<ii", g, 132, me.laps, world.realtime_position(0) + 1)
        struct.pack_into("<f", g, 152, -1.0 if is_race else max(0.0, self.session_ms - world.time * 1000.0))
        struct.pack_into("<i", g, 172, self.race_laps if is_race else 0)  # numberOfLaps
        struct.pack_into("<f", g, 248, me.spline)
        flag = 2 if 20.0 < world.time % 90.0 < 28.0 else 0                # a yellow now and then
        struct.pack_into("<i", g, 268, flag)

        p = self.physics
        fuel = max(0.0, 60.0 - world.time * 0.03)
        struct.pack_into("<ifff", p, 0, self.packet, me.gas, me.brake, fuel)

    def close(self):
        # Mark the game as closed (status AC_OFF) before releasing the pages.
        struct.pack_into("<ii", self.graphics, 0, self.packet + 1, 0)
        for page in (self.graphics, self.static, self.physics):
            page.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__.strip().splitlines()[0])
    parser.add_argument("--session", choices=sorted(SESSIONS), default="race")
    parser.add_argument("--cars", type=int, default=20)
    args = parser.parse_args()

    sys.path.insert(0, HERE)
    sys.path.insert(0, PLUGIN_DIR)
    import fake_ac
    world = fake_ac.install(fake_ac.World(cars=max(1, min(args.cars, 64))))
    import SimRaceOverlays as plugin

    plugin.acMain("sim")
    if plugin._bridge is None:
        print("plugin failed to start:\n" + "\n".join(sys.modules["ac"].logged))
        return 1
    native = NativePages(SESSIONS[args.session], world, fake_ac.MODELS[0])

    print("Simulating a %s session with %d cars. Ctrl+C to stop." % (args.session, len(world.cars)))
    frame = 1.0 / FPS
    next_tick = time.perf_counter()
    try:
        while True:
            world.step(frame)
            plugin.acUpdate(frame)
            native.update(world)
            next_tick += frame
            delay = next_tick - time.perf_counter()
            if delay > 0:
                time.sleep(delay)
            else:
                next_tick = time.perf_counter()
    except KeyboardInterrupt:
        pass
    finally:
        plugin.acShutdown()
        native.close()
    print("Simulator stopped.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
