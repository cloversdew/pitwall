# -*- coding: utf-8 -*-
"""SimRaceOverlays -- Assetto Corsa telemetry bridge.

Publishes live data for every car on track to a named shared-memory page
that the SimRaceOverlays desktop app reads. The plugin draws nothing on
track; it only shows a small status window in the in-game app bar.

Install: copy this folder to  <assettocorsa>/apps/python/SimRaceOverlays
and enable "SimRaceOverlays" in Options > General > UI Modules.

Runs on AC's embedded Python 3.3 -- keep the syntax 3.3 compatible.
"""
import os
import sys
import traceback

import ac
import acsys

APP_NAME = "SimRaceOverlays"
APP_DIR = os.path.dirname(os.path.abspath(__file__))
MAX_LOGGED_ERRORS = 5
MAX_CONSECUTIVE_ERRORS = 300  # about five seconds of frames

if APP_DIR not in sys.path:
    sys.path.insert(0, APP_DIR)

_bridge = None
_status_label = None
_status_timer = 0.0
_frames = 0
_logged_errors = 0
_consecutive_errors = 0


def _log(message):
    try:
        ac.log("[{0}] {1}".format(APP_NAME, message))
    except Exception:
        pass


def _read_rate_hz(default):
    """Reads [GENERAL] RATE_HZ from config.ini next to this file."""
    try:
        import configparser
        parser = configparser.ConfigParser()
        parser.read(os.path.join(APP_DIR, "config.ini"))
        return parser.getfloat("GENERAL", "RATE_HZ")
    except Exception:
        return default


def _set_status(text):
    if _status_label is None:
        return
    try:
        ac.setText(_status_label, text)
    except Exception:
        pass


def acMain(ac_version):
    global _bridge, _status_label
    try:
        window = ac.newApp(APP_NAME)
        ac.setSize(window, 260, 62)
        _status_label = ac.addLabel(window, "Starting...")
        ac.setPosition(_status_label, 10, 34)
    except Exception:
        _log("could not create status window:\n" + traceback.format_exc())

    try:
        from simraceoverlays_core import __version__
        from simraceoverlays_core.bridge import Bridge, DEFAULT_RATE_HZ
        _bridge = Bridge(ac, acsys, rate_hz=_read_rate_hz(DEFAULT_RATE_HZ))
        _log("v{0} started, publishing at {1:.0f} Hz".format(__version__, _bridge.rate_hz))
    except Exception:
        _bridge = None
        _log("failed to start:\n" + traceback.format_exc())
        _set_status("Failed to start - see py_log.txt")
    return APP_NAME


def acUpdate(deltaT):
    global _bridge, _status_timer, _frames, _logged_errors, _consecutive_errors
    if _bridge is None:
        return
    try:
        _bridge.update(deltaT)
        _consecutive_errors = 0
    except Exception:
        _consecutive_errors += 1
        if _logged_errors < MAX_LOGGED_ERRORS:
            _logged_errors += 1
            _log("update failed:\n" + traceback.format_exc())
        if _consecutive_errors >= MAX_CONSECUTIVE_ERRORS:
            # Something is permanently wrong; stop costing the game frames.
            _log("too many errors, telemetry disabled for this session")
            _set_status("Stopped after errors - see py_log.txt")
            _shutdown_bridge()
        return

    _frames += 1
    _status_timer += deltaT
    if _status_timer >= 1.0:
        _set_status("Streaming {0} cars  |  {1:.0f} fps".format(
            _bridge.car_count, _frames / _status_timer))
        _status_timer = 0.0
        _frames = 0


def _shutdown_bridge():
    global _bridge
    bridge, _bridge = _bridge, None
    if bridge is not None:
        try:
            bridge.close()
        except Exception:
            pass


def acShutdown():
    _shutdown_bridge()
