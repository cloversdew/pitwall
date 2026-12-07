# -*- coding: utf-8 -*-
"""Reads telemetry from Assetto Corsa's Python API (`ac` / `acsys`).

The API modules are injected so the collector can be exercised outside the
game with fakes (see tools/sim). Every API call is defensive: mods, CSP
versions and online sessions return surprising values (-1 instead of a
string, ints instead of floats, missing functions), and an exception raised
inside acUpdate must never reach the game.

Python 3.3 compatible.
"""
import struct

from . import protocol


def _num(value, default=0.0):
    """Coerce an API result to float; AC returns -1 / None on bad ids."""
    try:
        value = float(value)
    except (TypeError, ValueError):
        return default
    # NaN / inf would poison the consumer's maths.
    if value != value or value in (float("inf"), float("-inf")):
        return default
    return value


def _int(value, default=0):
    try:
        value = int(value)
    except (TypeError, ValueError, OverflowError):
        return default
    if value > 2147483647 or value < -2147483648:
        return default
    return value


def _text(value):
    """AC returns -1 (an int) where a string is not available."""
    if isinstance(value, str):
        return value
    return ""


class Collector(object):
    def __init__(self, ac, acsys, max_cars=protocol.MAX_CARS):
        self._ac = ac
        self._cs = acsys.CS
        self._max_cars = max_cars
        self._car_struct = struct.Struct(protocol.CAR_FMT)
        self._player_struct = struct.Struct(protocol.PLAYER_FMT)
        # Optional API functions are resolved once; missing ones become None.
        self._fn_cache = {}

    # -- low level helpers -------------------------------------------------

    def _fn(self, name):
        try:
            return self._fn_cache[name]
        except KeyError:
            fn = getattr(self._ac, name, None)
            self._fn_cache[name] = fn
            return fn

    def _call(self, name, default, *args):
        fn = self._fn(name)
        if fn is None:
            return default
        try:
            return fn(*args)
        except Exception:
            return default

    def _state(self, car_id, key, default=0.0):
        try:
            return self._ac.getCarState(car_id, key)
        except Exception:
            return default

    # -- public API --------------------------------------------------------

    def car_count(self):
        count = _int(self._call("getCarsCount", 0))
        if count < 0:
            return 0
        return min(count, self._max_cars)

    def focused_car(self):
        return _int(self._call("getFocusedCar", 0))

    def read_static(self, plugin_version):
        """Slow-changing session description; serialised as JSON."""
        cars = []
        for car_id in range(self.car_count()):
            model = _text(self._call("getCarName", "", car_id))
            if not model:
                continue
            cars.append({
                "id": car_id,
                "driver": _text(self._call("getDriverName", "", car_id)),
                "model": model,
            })
        return {
            "plugin": plugin_version,
            "track": _text(self._call("getTrackName", "", 0)),
            "layout": _text(self._call("getTrackConfiguration", "", 0)),
            "trackLength": _num(self._call("getTrackLength", 0.0, 0)),
            "server": _text(self._call("getServerName", "")),
            "cars": cars,
        }

    def pack_player(self, buf, offset, car_id):
        cs = self._cs
        state = self._state
        self._player_struct.pack_into(
            buf, offset,
            _num(state(car_id, cs.Gas)),
            _num(state(car_id, cs.Brake)),
            _num(state(car_id, cs.Clutch)),
            _num(state(car_id, cs.Steer)),
            _int(state(car_id, cs.Gear)),
            _num(state(car_id, cs.RPM)),
            _num(state(car_id, cs.SpeedMS)),
            _num(state(car_id, cs.PerformanceMeter)),
            _num(state(car_id, cs.TurboBoost)),
        )

    def pack_cars(self, buf, offset):
        """Write one record per car slot; returns the number of slots."""
        cs = self._cs
        state = self._state
        call = self._call
        pack_into = self._car_struct.pack_into
        stride = protocol.CAR_STRIDE
        count = self.car_count()

        for car_id in range(count):
            pos = state(car_id, cs.WorldPosition, None)
            try:
                wx, wy, wz = _num(pos[0]), _num(pos[1]), _num(pos[2])
            except (TypeError, IndexError):
                wx = wy = wz = 0.0

            flags = 0
            # isConnected is absent offline / on old builds: assume connected.
            if _int(call("isConnected", 1, car_id), 1) != 0:
                flags |= protocol.FLAG_CONNECTED
            if _int(call("isCarInPitline", 0, car_id)) > 0:
                flags |= protocol.FLAG_IN_PIT_LANE
            if _int(call("isCarInPit", 0, car_id)) > 0:
                flags |= protocol.FLAG_IN_PIT_BOX
            if _int(state(car_id, cs.LapInvalidated)) > 0:
                flags |= protocol.FLAG_LAP_INVALID
            if _int(state(car_id, cs.RaceFinished)) > 0:
                flags |= protocol.FLAG_FINISHED

            pack_into(
                buf, offset + car_id * stride,
                _num(state(car_id, cs.NormalizedSplinePosition)),
                _num(state(car_id, cs.SpeedMS)),
                wx, wy, wz,
                _int(state(car_id, cs.LapCount)),
                _int(state(car_id, cs.LapTime)),
                _int(state(car_id, cs.LastLap)),
                _int(state(car_id, cs.BestLap)),
                _clamp16(_int(call("getCarLeaderboardPosition", -1, car_id), -1)),
                _clamp16(_int(call("getCarRealTimeLeaderboardPosition", -1, car_id), -1)),
                flags,
            )
        return count


def _clamp16(value):
    if value > 32767:
        return 32767
    if value < -32768:
        return -32768
    return value
