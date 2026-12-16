#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Streams keeps its store in its home's folder.

One RAM volume holds /records/own.  Where a check needs a home, the
registry's default set makes a place over that folder the home, as the
shipping form gives each applet a folder of its own under records, and a
Streams instance with no endpoint takes it.  The applet binds the folder
once as it opens (utils/fs/place-folder.f) and opens its sources' SR3
store there, whose outbox its Bluesky destination posts through once a
person first sends a post.  Nothing lands at the volume's root.

Every check runs on a fresh native machine (native_forth.py) and prints
its results after a `RESULT:` marker.
"""
from native_forth import NativeForth

VOLUME = (
    'VARIABLE VA',
    ': T-VOLUME  ( -- )',
    '    16777216 A-XMEM ARENA-NEW IF -1 THROW THEN',
    '    VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN VA !',
    '    S" records" VA @ VFS-MKDIR THROW',
    '    S" /records" VA @ VFS-CD? THROW  S" own" VA @ VFS-MKDIR THROW',
    '    S" /" VA @ VFS-CD? THROW ;',
    ': FOUND.  ( a u -- )  VA @ VFS-RESOLVE? NIP 0= . ;',
    'T-VOLUME',
)

# Streams posts over the AT protocol's TLS transport, which compiles against
# MegaPad's networking module as the images that carry Streams load it.
APPLET = NativeForth(("tui/applets/streams/streams.f",),
                     system_modules=("networking.f",), prelude=VOLUME + (
    'VARIABLE PVA  VARIABLE D-REC  VARIABLE T-SET  VARIABLE T-PLACE',
    'CREATE FI COMP-INST ALLOT  FI COMP-INST 0 FILL',
    ': T-PLACES  ( -- )',
    '    S" va" PLACES-VOLUME THROW PVA !  VA @ PVA @ PVOL-ATTACH THROW',
    '    S" records" S" /records" PLACE-WRITABLE PVA @ PLACES-DECLARE THROW',
    '        D-REC ! ;',
    'T-PLACES',
    # The registry's default becomes a set whose home is /records/own,
    # granted at ACCESS.
    ': T-HOME  ( access -- )',
    '    PLSET-NEW THROW T-SET !',
    '    DUP D-REC @ T-SET @ PLSET-GRANT THROW T-PLACE !',
    '    S" own" T-PLACE @ T-SET @ PLSET-GRANT-IN THROW',
    '    T-SET @ PLSET-HOME!  T-SET @ PLACES-DEFAULT! ;',
    # A fresh Streams instance's state, as its init callback finds it.
    ': T-STATE  ( -- )',
    '    _STM-STATE-SIZE ALLOCATE THROW DUP _STM-STATE-SIZE 0 FILL',
    '    _STM-CURRENT-STATE !  FI _STM-CURRENT-INSTANCE ! ;',
    # Bind the home and open the sources' store as the init callback
    # does, show where the store keeps its files, whether it is there for
    # the Bluesky destination, and that the destination, which loads the
    # first time a person sends a post, is not open yet.
    ': T-OPEN  ( -- )',
    '    _STM-HOME-BIND',
    '    _STM-FOLDER _STM-FOLDER-U @ TYPE SPACE  _STM-FOLDER-VFS @ VA @ = .',
    '    _STM-FEEDS-OPEN  _STM-FEEDS-STATUS @ .',
    '    4 0 DO  I _STM-FEEDS _FSRC-PATH$ TYPE SPACE  LOOP',
    '    _STM-POSTS-OPEN  _STM-STORE-OPEN? .  _STM-DEST . ;',
))

def result(suite, lines, max_steps=4_000_000_000):
    raw = suite.run(['." RESULT: "', *lines, 'CR'], max_steps)
    text = "".join(chr(b) if 0x20 <= b < 0x7F or b in (10, 13, 9) else ""
                   for b in raw)
    assert "RESULT:" in text, text[-600:]
    tail = text.rsplit("RESULT:", 1)[1]
    assert "??" not in tail, tail
    return " ".join(tail.split())


def expect(suite, lines, wanted):
    got = result(suite, lines)
    assert got == " ".join(str(item) for item in wanted), got


FEED_STORE_PATHS = [
    "/records/own/streams-ops-p",
    "/records/own/streams-ops-s",
    "/records/own/streams-ops-ra",
    "/records/own/streams-ops-rb",
]


def test_the_applet_opens_its_store_in_its_home_folder():
    """The sources' store opens on the home's instance at its files in the
    home's folder, made there as Streams first opens, not at the volume's
    root, and is there for the Bluesky destination, which opens on it the
    first time it is used."""
    expect(APPLET, [
        ': T  PLACE-WRITABLE T-HOME  T-STATE  T-OPEN',
        '     S" /records/own/streams-ops-p" FOUND.',
        '     S" /streams-ops-p" FOUND.',
        '     _STM-POSTS-RELEASE .',
        '     _STM-FEEDS FEEDSRC-CLOSE .',
        '     DEPTH . ;',
        'T',
    ], ["/records/own", -1, 0, *FEED_STORE_PATHS, -1, 0,
        -1, 0, -1, 0, 0])


def test_a_read_only_home_opens_the_store_for_reading():
    """Bound for reading, the sources' store, absent and not to be made
    there, stays blocked, and is not there for the destination."""
    expect(APPLET, [
        ': T  PLACE-READ-ONLY T-HOME  T-STATE  T-OPEN',
        '     S" /records/own/streams-ops-p" FOUND.',
        '     _STM-FEEDS FEEDSRC-STATE@ FEEDSRC-STATE-BLOCKED = .',
        '     _STM-FEEDS FEEDSRC-CLOSE .',
        '     DEPTH . ;',
        'T',
    ], ["/records/own", -1, 4, *FEED_STORE_PATHS, 0, 0,
        0, -1, 0, 0])


def test_without_a_home_the_store_stays_closed():
    expect(APPLET, [
        ': T  0 PLACES-DEFAULT!  T-STATE',
        '     _STM-HOME-BIND  _STM-FOLDER-VFS @ .  _STM-FOLDER-U @ .',
        '     _STM-FEEDS-OPEN _STM-FEEDS-OPEN? 0= .',
        '     _STM-FEEDS-STATUS @ FEEDSRC-S-STATE = .',
        '     _STM-POSTS-OPEN _STM-STORE-OPEN? 0= .',
        '     DEPTH . ;',
        'T',
    ], [0, 0, -1, -1, -1, 0])
