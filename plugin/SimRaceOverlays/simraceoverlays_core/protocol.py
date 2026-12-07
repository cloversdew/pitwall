# -*- coding: utf-8 -*-
"""Wire format of the SimRaceOverlays shared-memory page (protocol v1).

The plugin (writer) runs inside acs.exe on Assetto Corsa's embedded
Python 3.3, so this file must stay Python 3.3 compatible: no f-strings,
no annotations on variables, no enum, no third-party imports.

The desktop app mirrors these constants in
desktop/src/main/telemetry/protocol.js -- change both together and bump
VERSION whenever the layout changes.

Page layout (little-endian, no implicit padding):

    0        HEADER   (HEADER_SIZE bytes)
    64       PLAYER   (PLAYER_SIZE bytes)   inputs of the focused car
    256      CARS     (MAX_CARS * CAR_STRIDE bytes)
    16384    STATIC   (UTF-8 JSON, up to STATIC_CAPACITY bytes)

Consistency is guaranteed by a seqlock: the writer makes `seq` odd, writes,
then makes it even again. A reader copies the page and retries if `seq` was
odd or changed while copying.
"""
import struct

MAP_NAME = "Local\\SimRaceOverlays_AC"
MAP_SIZE = 262144

MAGIC = b"SROV"
VERSION = 1

MAX_CARS = 128

HEADER_OFFSET = 0
PLAYER_OFFSET = 64
CARS_OFFSET = 256
STATIC_OFFSET = 16384
STATIC_CAPACITY = MAP_SIZE - STATIC_OFFSET

# magic, version, seq, heartbeat, clock, static_rev, static_len, car_count,
# car_stride, focused_car, player_offset, cars_offset, static_offset
HEADER_FMT = "<4sIIIdIIIIiIII"
HEADER_SIZE = struct.calcsize(HEADER_FMT)
SEQ_OFFSET = 8
SEQ_FMT = "<I"

# gas, brake, clutch, steer_deg, gear (0=R, 1=N, 2=1st...), rpm, speed_ms,
# performance_meter (delta to best lap, seconds), turbo_boost
PLAYER_FMT = "<4fi4f"
PLAYER_SIZE = struct.calcsize(PLAYER_FMT)

# spline, speed_ms, world_x, world_y, world_z,
# lap_count, lap_time_ms, last_lap_ms, best_lap_ms,
# leaderboard_pos, realtime_pos, flags, 23 reserved bytes
CAR_FMT = "<5f4i2hB23x"
CAR_STRIDE = struct.calcsize(CAR_FMT)

FLAG_CONNECTED = 0x01
FLAG_IN_PIT_LANE = 0x02
FLAG_IN_PIT_BOX = 0x04
FLAG_LAP_INVALID = 0x08
FLAG_FINISHED = 0x10

assert HEADER_SIZE <= PLAYER_OFFSET - HEADER_OFFSET
assert PLAYER_SIZE <= CARS_OFFSET - PLAYER_OFFSET
assert CAR_STRIDE == 64
assert CARS_OFFSET + MAX_CARS * CAR_STRIDE <= STATIC_OFFSET
