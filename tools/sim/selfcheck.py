# -*- coding: utf-8 -*-
"""End-to-end self check of the plugin without the game.

Loads the real plugin entry point against the fake `ac` API, runs a few
hundred frames, then decodes the shared page and verifies it. Exits 0 and
prints "SELFCHECK OK" on success.

    python tools/sim/selfcheck.py

Python 3.3 compatible, so tools/sim/check_py33.py can run this exact file
on the interpreter Assetto Corsa ships.
"""
import json
import mmap
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN_DIR = os.path.normpath(os.path.join(HERE, "..", "..", "plugin", "SimRaceOverlays"))


def main():
    sys.path.insert(0, HERE)
    sys.path.insert(0, PLUGIN_DIR)

    import fake_ac
    world = fake_ac.install()

    import SimRaceOverlays as plugin
    from simraceoverlays_core import protocol

    name = plugin.acMain("1.16.4")
    assert name == "SimRaceOverlays", name
    ac = sys.modules["ac"]
    assert plugin._bridge is not None, "bridge failed to start: %r" % (ac.logged,)

    dt = 1.0 / 60.0
    frames = 60 * 30
    for _ in range(frames):
        world.step(dt)
        plugin.acUpdate(dt)

    # Read the page back the way an external process would.
    page = mmap.mmap(-1, protocol.MAP_SIZE, protocol.MAP_NAME, mmap.ACCESS_READ)
    try:
        header = struct.unpack_from(protocol.HEADER_FMT, page, 0)
        (magic, version, seq, heartbeat, clock, static_rev, static_len,
         car_count, car_stride, focused, player_off, cars_off, static_off) = header

        assert magic == protocol.MAGIC, magic
        assert version == protocol.VERSION, version
        assert seq % 2 == 0, "page left mid-write (seq=%d)" % seq
        assert heartbeat == frames, (heartbeat, frames)
        assert abs(clock - frames * dt) < 1e-6, clock
        assert car_count == len(world.cars), car_count
        assert car_stride == protocol.CAR_STRIDE
        assert focused == 0

        static = json.loads(bytes(page[static_off:static_off + static_len]).decode("utf-8"))
        assert static["track"] == "monza", static
        assert len(static["cars"]) == car_count
        assert static["cars"][5]["driver"] == fake_ac.DRIVERS[5], static["cars"][5]
        assert abs(static["trackLength"] - world.track_length) < 0.5

        positions = set()
        for i in range(car_count):
            rec = struct.unpack_from(protocol.CAR_FMT, page, cars_off + i * car_stride)
            spline, speed, wx, wy, wz, laps, lap_ms, last_ms, best_ms, lb_pos, rt_pos, flags = rec
            assert 0.0 <= spline < 1.0, spline
            assert flags & protocol.FLAG_CONNECTED
            positions.add(rt_pos)
            sim = world.cars[i]
            # The table is published at 30 Hz against 60 fps frames, so it
            # may lag the world by one frame.
            assert abs(spline - sim.spline) < 0.001 or abs(abs(spline - sim.spline) - 1.0) < 0.001
        assert positions == set(range(car_count)), sorted(positions)
        parked = struct.unpack_from(protocol.CAR_FMT, page, cars_off + (car_count - 1) * car_stride)
        assert parked[11] & protocol.FLAG_IN_PIT_BOX

        gas, brake, clutch, steer, gear, rpm, speed, perf, turbo = struct.unpack_from(
            protocol.PLAYER_FMT, page, player_off)
        assert 0.0 <= gas <= 1.0 and 0.0 <= brake <= 1.0, (gas, brake)
        assert gear >= 2 and rpm > 0.0 and speed > 0.0

        status = [text for text in ac.labels.values() if text.startswith("Streaming")]
        assert status, ac.labels

        plugin.acShutdown()
        assert bytes(page[0:4]) == b"\x00\x00\x00\x00", "magic not cleared on shutdown"
    finally:
        page.close()

    print("SELFCHECK OK  python %d.%d  cars=%d  frames=%d  static=%d bytes" % (
        sys.version_info[0], sys.version_info[1], car_count, frames, static_len))
    return 0


if __name__ == "__main__":
    try:
        code = main()
    except Exception:
        import traceback
        traceback.print_exc()
        print("SELFCHECK FAILED")
        code = 1
    sys.exit(code)
