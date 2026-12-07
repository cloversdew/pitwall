# -*- coding: utf-8 -*-
"""Schedules telemetry collection and publishes it to the shared page.

Called once per rendered frame from acUpdate, on the game's main thread.
Work is budgeted so the plugin stays far below a millisecond per frame:

    every frame        header + focused-car inputs   (9 API calls)
    `rate_hz` per sec  the per-car table             (12 calls per car)
    once per second    names / track info as JSON    (only written on change)

Python 3.3 compatible.
"""
import json
import struct
import time

from . import __version__, protocol
from .collector import Collector
from .shm import SharedPage

DEFAULT_RATE_HZ = 30.0
MIN_RATE_HZ = 5.0
MAX_RATE_HZ = 120.0
STATIC_INTERVAL = 1.0


class Bridge(object):
    def __init__(self, ac, acsys, rate_hz=DEFAULT_RATE_HZ, page=None):
        self._collector = Collector(ac, acsys)
        self._page = page if page is not None else SharedPage()
        self._header = struct.Struct(protocol.HEADER_FMT)

        rate_hz = max(MIN_RATE_HZ, min(MAX_RATE_HZ, float(rate_hz)))
        self.rate_hz = rate_hz
        self._cars_interval = 1.0 / rate_hz

        self._clock = 0.0
        self._heartbeat = 0
        self._cars_timer = self._cars_interval  # publish cars on the first frame
        self._static_timer = STATIC_INTERVAL    # ...and static info too
        self._static_json = None
        self._static_len = 0
        # Seeded from the wall clock so a restarted game never reuses a
        # revision the desktop app has already cached.
        self._static_rev = int(time.time()) & 0x3FFFFFFF
        self.car_count = 0

    def update(self, delta_t):
        """Publish one frame. `delta_t` is seconds since the previous frame."""
        try:
            delta_t = float(delta_t)
        except (TypeError, ValueError):
            delta_t = 0.0
        if delta_t < 0.0 or delta_t != delta_t:
            delta_t = 0.0

        self._clock += delta_t
        self._cars_timer += delta_t
        self._static_timer += delta_t
        self._heartbeat = (self._heartbeat + 1) & 0xFFFFFFFF

        collector = self._collector
        page = self._page
        buf = page.buffer

        # Serialise outside the seqlock so readers are blocked as briefly
        # as possible.
        static_bytes = None
        if self._static_timer >= STATIC_INTERVAL:
            self._static_timer = 0.0
            static_bytes = self._refresh_static()

        focused = collector.focused_car()
        write_cars = self._cars_timer >= self._cars_interval

        page.begin()
        try:
            if static_bytes is not None:
                page.write_bytes(protocol.STATIC_OFFSET, static_bytes)
                self._static_len = len(static_bytes)
                self._static_rev = (self._static_rev + 1) & 0x7FFFFFFF
            if write_cars:
                # Keep the remainder so the long-run rate stays exact, but
                # do not try to catch up after a long stall.
                self._cars_timer %= self._cars_interval
                self.car_count = collector.pack_cars(buf, protocol.CARS_OFFSET)
            collector.pack_player(buf, protocol.PLAYER_OFFSET, max(focused, 0))
            self._write_header(buf, focused)
        finally:
            page.end()

    def _refresh_static(self):
        """Returns encoded JSON when the static info changed, else None."""
        info = self._collector.read_static(__version__)
        text = json.dumps(info, sort_keys=True, separators=(",", ":"))
        if text == self._static_json:
            return None
        data = text.encode("utf-8")
        if len(data) > protocol.STATIC_CAPACITY:
            # Cannot realistically happen (128 cars is ~15 KB); refuse to
            # publish truncated JSON rather than corrupt the reader.
            return None
        self._static_json = text
        return data

    def _write_header(self, buf, focused):
        seq = struct.unpack_from(protocol.SEQ_FMT, buf, protocol.SEQ_OFFSET)[0]
        self._header.pack_into(
            buf, protocol.HEADER_OFFSET,
            protocol.MAGIC,
            protocol.VERSION,
            seq,  # owned by the seqlock; rewritten with its current value
            self._heartbeat,
            self._clock,
            self._static_rev,
            self._static_len,
            self.car_count,
            protocol.CAR_STRIDE,
            focused,
            protocol.PLAYER_OFFSET,
            protocol.CARS_OFFSET,
            protocol.STATIC_OFFSET,
        )

    def close(self):
        self._page.close()
