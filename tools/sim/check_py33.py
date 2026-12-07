# -*- coding: utf-8 -*-
"""Runs the plugin self check on the interpreter Assetto Corsa ships.

AC embeds Python 3.3 as system/x64/python33.dll with its standard library in
Python33.zip, but there is no python.exe. This host (run it with any modern
64-bit Python) loads that DLL through ctypes and executes
tools/sim/selfcheck.py inside it, which proves the plugin's syntax and every
stdlib module it imports really work on the game's runtime.

    python tools/sim/check_py33.py "C:/.../steamapps/common/assettocorsa"
"""
import ctypes
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def main(argv):
    if len(argv) != 2:
        print(__doc__)
        return 2
    runtime_dir = os.path.join(argv[1], "system", "x64")
    dll_path = os.path.join(runtime_dir, "python33.dll")
    zip_path = os.path.join(runtime_dir, "Python33.zip")
    for path in (dll_path, zip_path):
        if not os.path.isfile(path):
            print("not found: " + path)
            return 2

    os.add_dll_directory(runtime_dir)
    py33 = ctypes.CDLL(dll_path)

    # Point the embedded runtime at AC's zipped stdlib only, exactly like
    # the game does, so nothing from this machine's Python can leak in.
    py33.Py_SetPath.argtypes = [ctypes.c_wchar_p]
    py33.Py_SetPath(zip_path)
    py33.Py_InitializeEx(0)

    script = os.path.join(HERE, "selfcheck.py")
    bootstrap = (
        "import sys\n"
        "path = {0!r}\n"
        "sys.argv = [path]\n"
        "g = {{'__name__': '__selfcheck__', '__file__': path}}\n"
        "exec(compile(open(path, encoding='utf-8').read(), path, 'exec'), g)\n"
        "sys.exit_code = g['main']()\n"
        "sys.stdout.flush()\n"
    ).format(script)

    py33.PyRun_SimpleString.argtypes = [ctypes.c_char_p]
    py33.PyRun_SimpleString.restype = ctypes.c_int
    failed = py33.PyRun_SimpleString(bootstrap.encode("utf-8"))
    if failed:
        print("SELFCHECK FAILED on python33.dll")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
