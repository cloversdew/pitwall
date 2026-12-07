# -*- coding: utf-8 -*-
"""Named shared-memory page with a seqlock (writer side).

Uses only the `mmap` module, which is compiled into AC's python33.dll.
Assetto Corsa ships no extension modules (_socket, _ctypes, ...), so this is
the one IPC transport that needs no bundled binaries.
"""
import mmap
import struct

from . import protocol


class SharedPage(object):
    """Owns the named mapping and brackets writes with the seqlock."""

    def __init__(self, name=protocol.MAP_NAME, size=protocol.MAP_SIZE):
        # fileno -1 + tagname = pagefile-backed named mapping. If the page
        # already exists (the desktop app still holds a handle from the
        # previous session) this opens it, which is exactly what we want.
        self._mm = mmap.mmap(-1, size, name)
        self._size = size
        self._seq = struct.unpack_from(protocol.SEQ_FMT, self._mm, protocol.SEQ_OFFSET)[0]
        if self._seq & 1:
            # A previous writer died mid-write; start from an even value.
            self._seq += 1
        self._writing = False

    @property
    def buffer(self):
        return self._mm

    @property
    def closed(self):
        return self._mm is None

    def begin(self):
        """Mark the page as being written (seq becomes odd)."""
        if self._writing:
            return
        self._bump()
        self._writing = True

    def end(self):
        """Publish the page (seq becomes even)."""
        if not self._writing:
            return
        self._bump()
        self._writing = False

    def _bump(self):
        self._seq = (self._seq + 1) & 0xFFFFFFFF
        struct.pack_into(protocol.SEQ_FMT, self._mm, protocol.SEQ_OFFSET, self._seq)

    def write_bytes(self, offset, data):
        end = offset + len(data)
        if offset < 0 or end > self._size:
            raise ValueError("write outside of shared page")
        self._mm[offset:end] = data

    def close(self):
        if self._mm is None:
            return
        try:
            # Zero the magic so readers see the page as dead immediately
            # instead of waiting for the heartbeat to time out.
            self.begin()
            self._mm[0:4] = b"\x00\x00\x00\x00"
            self.end()
        except Exception:
            pass
        try:
            self._mm.close()
        finally:
            self._mm = None
