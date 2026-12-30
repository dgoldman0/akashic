# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Linked real-Desk qualification of ordinary shell publication and actions."""

import sys

import test_desk_host_characterization as characterization


SHELL_CASES = r'''
VARIABLE _dh-model
VARIABLE _dh-panes
VARIABLE _dh-tasks
VARIABLE _dh-record
VARIABLE _dh-want-kind
VARIABLE _dh-want-id
VARIABLE _dh-seen-shell
VARIABLE _dh-launchers
VARIABLE _dh-launched-c
CREATE _dh-comp-c COMP-DESC ALLOT
CREATE _dh-app-c APP-DESC ALLOT
: _dh-fill-c  ( -- )
    _dh-comp-c COMP-DESC-INIT
    S" test.desk.host.c" _dh-comp-c COMP.ID-U ! _dh-comp-c COMP.ID-A !
    _dh-app-c APP-DESC-INIT _dh-comp-c _dh-app-c APP.COMP-DESC !
    S" <uidl><region><label id=host-marker-c text=C/></region></uidl>"
        _dh-app-c APP.UIDL-U ! _dh-app-c APP.UIDL-A ! ;
: _dh-shell-launcher-count  ( -- n )
    0 _dh-launchers !
    _dh-model @ SHM.COUNT @ 0 ?DO
        I _dh-model @ SHM-ENTRY SHME.KIND @ SHM-K-LAUNCHER = IF
            1 _dh-launchers +!
        THEN
    LOOP _dh-launchers @ ;
CREATE _dh-stale-task SHM-ENTRY-SIZE ALLOT
CREATE _dh-long-title 50000 ALLOT
_dh-long-title 50000 65 FILL
CREATE _dh-field-s 4103 ALLOT
: _dh-field ( -- a ) _dh-field-s 7 + -8 AND ;

: _dh-shell-observer ( model host context -- )
    731 = _dh-assert
    _DESK-HOST = _dh-assert
    DUP IF DUP SHM.READY @ _dh-assert THEN
    _dh-model ! 1 _dh-seen-shell +! ;
: _dh-shell-find ( kind slot-id -- entry|0 )
    _dh-want-id ! _dh-want-kind !
    _dh-model @ SHM.COUNT @ 0 ?DO
        I _dh-model @ SHM-ENTRY
        DUP SHME.KIND @ _dh-want-kind @ =
        OVER SHME.IDENTITY @ _dh-want-id @ = AND IF UNLOOP EXIT THEN DROP
    LOOP 0 ;
: _dh-shell-counts ( -- )
    0 _dh-panes ! 0 _dh-tasks !
    _DESK-HOST AHOST-SHELL-MODEL@ DUP _dh-model ! 0<> _dh-assert
    _dh-model @ SHM.COUNT @ 0 ?DO
        I _dh-model @ SHM-ENTRY
        DUP SHME.KIND @ SHM-K-PANE = IF 1 _dh-panes +! THEN
        DUP SHME.KIND @ SHM-K-TASK = IF
            1 _dh-tasks +!
            DUP SHME.FLAGS @ SHM-F-SELECTED SHM-F-MINIMIZED OR AND
            SHM-F-SELECTED SHM-F-MINIMIZED OR <> _dh-assert
        THEN DROP
    LOOP ;
: _dh-shell-after-paint ( -- )
    _dh-shell-counts
    _dh-tasks @ 2 = _dh-assert
    _DESK-FULLFRAME-ACTIVE? IF 1 ELSE 2 THEN _dh-panes @ = _dh-assert
    SHM-K-PANE _dh-bid @ _dh-shell-find DUP 0<> _dh-assert
    DUP SHME.CONTENT-W @ _dh-bs @ _SL-RGN @ RGN-W = _dh-assert
    SHME.WIDTH @ _dh-bs @ _SL-RGN @ RGN-W = _dh-assert ;

CREATE _dh-press 24 ALLOT
: _dh-press-at ( row col -- handled? )
    SWAP 16 LSHIFT OR _dh-press 16 + !
    KEY-MOUSE-LEFT _dh-press 8 + ! KEY-T-MOUSE _dh-press !
    _dh-press _DESK-DISPATCH-TASKBAR ;

: _dh-shell-cases ( -- )
    ['] _dh-shell-observer 731 AHOST-SHELL-OBSERVE!
    _dh-desk @ DESK-PAINT-CB
    _dh-seen-shell @ 1 = _dh-assert
    SHM-K-PANE _dh-aid @ _dh-shell-find DUP SHME.CONTENT-W @ 49 = _dh-assert
    SHME.WIDTH @ 50 = _dh-assert
    SHM-K-TASK _dh-aid @ _dh-shell-find DUP _dh-stale-task SHM-ENTRY-SIZE CMOVE
    DUP SHME.ROW @ OVER SHME.COL @ _dh-model @ SHM-HIT = _dh-assert
    SHM-K-TASK _dh-aid @ _dh-shell-find DUP SHME.COL @ SWAP SHME.WIDTH @ +
    SCR-H 1- SWAP _dh-model @ SHM-HIT 0= _dh-assert

    \ An already-running pinned app is omitted from the hotbar so it does not
    \ appear twice on the taskbar; a non-running pinned app appears as a
    \ launcher, opens through the catalog resolver, leaves the hotbar once
    \ running, and returns to the hotbar once closed.
    S" test.desk.host.a" _DESK-CATALOG @ ACAT-FIND-ID DUP 0<> _dh-assert
    DUP ACE.FLAGS DUP @ ACAT-F-PINNED OR SWAP ! DROP
    _dh-desk @ DESK-PAINT-CB
    _dh-shell-launcher-count 1 = _dh-assert
    0 _dh-launched-c !
    _dh-model @ SHM.COUNT @ 0 ?DO
        I _dh-model @ SHM-ENTRY DUP SHME.KIND @ SHM-K-LAUNCHER = IF
            DUP _dh-model @ SHME-ACTION$ S" test.desk.host.a" STR-STR= 0= _dh-assert
            DUP _dh-model @ SHME-ACTION$ S" test.desk.host.c" STR-STR= IF
                _dh-model @ _DESK-SHELL-LAUNCH _dh-assert
                -1 _dh-launched-c ! LEAVE
            THEN
        THEN DROP
    LOOP
    _dh-launched-c @ _dh-assert
    DESK-SLOT-COUNT 3 = _dh-assert
    _DESK-HOST AHOST-SHELL-MODEL@ 0= _dh-assert
    _dh-desk @ DESK-PAINT-CB
    _dh-shell-launcher-count 0= _dh-assert
    _dh-model @ SHM.DIVIDER-COL @ -1 = _dh-assert
    S" test.desk.host.c" _DESK-CATALOG @ ACAT-FIND-ID ACE.SLOT @
        DUP 0<> _dh-assert APP-CLOSE-R-WINDOW DESK-REQUEST-CLOSE-ID
        APP-CLOSE-D-ALLOW = _dh-assert
    DESK-SLOT-COUNT 2 = _dh-assert
    _dh-desk @ DESK-PAINT-CB
    _dh-shell-launcher-count 1 = _dh-assert
    _dh-model @ SHM.DIVIDER-COL @ 0>= _dh-assert
    _dh-bid @ DESK-FOCUS-ID

    \ Prompt paint owns the taskbar row and removes its hit targets.  The
    \ model carries the prompt as its TEXT field across the screen, as the
    \ paint left it: a value too long for the row scrolled the same way.
    S" Ask:" _dh-long-title 100 _DESK-PROMPT @ PRM-SHOW
    _dh-desk @ DESK-PAINT-CB
    _dh-model @ SHM.FLAGS @ SHM-F-TASKBAR-HIDDEN AND 0<> _dh-assert
    SCR-H 1- 0 _dh-model @ SHM-HIT 0= _dh-assert
    _dh-model @ SHM-PROMPT@ DUP 0<> _dh-assert DROP
    DUP UFLD-KIND@ UFLD-K-TEXT = _dh-assert
    DUP UFLD-WIDTH@ SCR-W = _dh-assert
    DUP UFLD-SCROLL-OFFSET + @ 0> _dh-assert
    UFLD-LABEL@ S" Ask:" STR-STR= _dh-assert
    _dh-field 4096 _DESK-PROMPT @ PRM-FIELD-CAPTURE UFLD-S-OK = _dh-assert
    _dh-field SWAP _dh-model @ SHM-PROMPT@ COMPARE 0= _dh-assert
    \ Closed, as Escape closes it, it leaves the model and holds no memory.
    _DESK-PROMPT @ DUP PRM-HIDE _DESK-PROMPT-CANCEL
    _DESK-PROMPT @ _PRM-O-INPUT + @ INP-BUFFER@ 0= _dh-assert 0= _dh-assert
    _dh-desk @ DESK-PAINT-CB
    _dh-model @ SHM.PROMPT-U @ 0= _dh-assert

    \ With nothing to say, Desk shows no status field.  With the taskbar
    \ back, Desk's status field goes in the model where the paint put it,
    \ after every string: its label's slot is the cells of "[Practice: ",
    \ its value's the rest, up to the closing bracket; here it is Desk's
    \ own warning that a resident did not open.  The prompt took it out
    \ while it held the row.
    _dh-model @ SHM-STATUS@ NIP 0= _dh-assert
    1 _DESK-RESIDENTS-SHORT !
    _dh-desk @ DESK-PAINT-CB
    _dh-model @ SHM-STATUS@ DUP 0<> _dh-assert OVER USF-BYTES@ = _dh-assert
    DUP USF-LABEL@ S" Practice" STR-STR= _dh-assert
    DUP USF-VALUE@ _DSF-VA @ _DSF-VU @ STR-STR= _dh-assert
    DUP USF-SEVERITY@ _DSF-SEVERITY @ = _dh-assert
    DUP USF-LABEL-COLS@ 11 = _dh-assert
    USF-WIDTH@ DUP _DSF-VU @ 12 + = _dh-assert
    SCR-W SWAP - 1- _dh-model @ SHM.STATUS-COL @ = _dh-assert
    _dh-model @ SHM.STATUS-ROW @ SCR-H 1- = _dh-assert
    SCR-H 1- _dh-model @ SHM.STATUS-COL @ SCR-GET CELL-CP@ 91 = _dh-assert
    SCR-H 1- _dh-model @ SHM.STATUS-COL @ 11 + SCR-GET CELL-CP@
        _DSF-VA @ C@ = _dh-assert
    \ The taskbar's entries end clear of it.
    _dh-model @ SHM.END-COL @ _dh-model @ SHM.STATUS-COL @ < _dh-assert

    \ The app shell's notice, while the paint shows one, goes in the model as
    \ its UDLG notice where the paint put it, after Desk's prompt while that
    \ is open, and leaves when it ends.
    S" Saved" 60000 ASHELL-TOAST-WARNING _ASHELL-TOAST-LATCH
    _dh-desk @ DESK-PAINT-CB
    _dh-model @ SHM-NOTICE@ DUP 0<> _dh-assert OVER UDLG-BYTES@ = _dh-assert
    DUP UDLG-FLAGS@ UDLG-F-NOTICE = _dh-assert
    DUP UDLG-SEVERITY@ 3 = _dh-assert
    UDLG-MESSAGE@ S" Saved" STR-STR= _dh-assert
    ASHELL-NOTICE-ROOT 2DROP
    _dh-model @ SHM.NOTICE-COL @ = _dh-assert
    DUP SCR-H 1- = _dh-assert _dh-model @ SHM.NOTICE-ROW @ = _dh-assert
    \ The status field follows the notice.
    _dh-model @ SHM.NOTICE-OFF @ _dh-model @ SHM.NOTICE-U @ + 7 + -8 AND
        _dh-model @ SHM.STATUS-OFF @ = _dh-assert
    S" Ask:" _dh-long-title 3 _DESK-PROMPT @ PRM-SHOW
    _dh-desk @ DESK-PAINT-CB
    _dh-model @ SHM.PROMPT-U @ 0<> _dh-assert
    _dh-model @ SHM.STATUS-U @ 0= _dh-assert
    _dh-model @ SHM.PROMPT-OFF @ _dh-model @ SHM.PROMPT-U @ + 7 + -8 AND
        _dh-model @ SHM.NOTICE-OFF @ = _dh-assert
    _DESK-PROMPT @ DUP PRM-HIDE _DESK-PROMPT-CANCEL
    \ The paints here have no flush, which would start the notice's time
    \ once its output had gone out; start it as that flush would.
    _ASHELL-TOAST-ARM
    MS@ 1- _ASHELL-TOAST-EXPIRY ! _ASHELL-TOAST-LATCH
    _dh-desk @ DESK-PAINT-CB
    _dh-model @ SHM.NOTICE-U @ 0= _dh-assert
    0 _DESK-RESIDENTS-SHORT !

    \ A title too long for the model's bank grows the bank: the whole title
    \ is published. Restore descriptors before continuing.
    _dh-long-title _dh-app-a APP.TITLE-A ! 50000 _dh-app-a APP.TITLE-U !
    _dh-desk @ DESK-PAINT-CB
    _DESK-HOST AHOST-SHELL-MODEL@ 0<> _dh-assert
    SHM-K-PANE _dh-aid @ _dh-shell-find DUP 0<> _dh-assert
    DUP SHME.TITLE-U @ 50000 = _dh-assert
    _dh-model @ SHME-TITLE$ NIP 50000 = _dh-assert
    0 _dh-app-a APP.TITLE-A ! 0 _dh-app-a APP.TITLE-U !
    _dh-desk @ DESK-PAINT-CB
    _DESK-HOST AHOST-SHELL-MODEL@ 0<> _dh-assert

    \ A press after a relayout but before the next paint resolves against
    \ the taskbar still on screen, though rich publication withdrew it.
    _DESK-FOCUS-SA @ _dh-bs @ = _dh-assert
    SHM-K-TASK _dh-aid @ _dh-shell-find DUP 0<> _dh-assert
    DUP SHME.ROW @ SWAP SHME.COL @
    DESK-RELAYOUT
    _DESK-HOST AHOST-SHELL-MODEL@ 0= _dh-assert
    _dh-press-at _dh-assert
    _DESK-FOCUS-SA @ _dh-as @ = _dh-assert
    _dh-desk @ DESK-PAINT-CB
    0 0 AHOST-SHELL-OBSERVE!
    _dh-stack ;
'''


def test_linked_desk_shell_model_and_existing_host_lifecycle(tmp_path, monkeypatch):
    source = characterization.AUTOEXEC
    # Reuse the linked host layout/lifecycle driver, not its historical
    # allocator-fault injection fixture. Current hosts preserve hidden regions.
    source = source.replace("    _dh-failure-cases\n", "")
    source = source.replace("    _dh-bs @ _SL-RGN @ 0= _dh-assert",
                            "    _dh-bs @ _SL-RGN @ 0<> _dh-assert\n"
                            "    _dh-bs @ 0 _DESK-HOST AHOST-PRESENTED? 0= _dh-assert")
    source = source.replace("    _dh-fill-sentinels\n",
                            "    _dh-fill-sentinels _dh-fill-c\n"
                            "    _dh-app-a ACAT-F-ENABLED ACAT-F-PINNED OR ACAT-F-BUILTIN OR\n"
                            "        _DESK-CATALOG @ ACAT-BIND-BUILTIN ACAT-S-OK = _dh-assert\n"
                            "    _dh-app-c ACAT-F-ENABLED ACAT-F-PINNED OR ACAT-F-BUILTIN OR\n"
                            "        _DESK-CATALOG @ ACAT-BIND-BUILTIN ACAT-S-OK = _dh-assert\n")

    source = source.replace("    _dh-desk @ DESK-PAINT-CB\n", "    _dh-desk @ DESK-PAINT-CB\n    _dh-shell-after-paint\n", 2)
    source = source.replace(": _dh-layout-cases", SHELL_CASES + "\n: _dh-layout-cases")
    marker = "    _dh-sentinels-stable? _dh-assert _dh-isolation\n\n    _dh-aid @ APP-CLOSE-R-WINDOW"
    assert marker in source
    source = source.replace(marker, "    _dh-shell-cases\n" + marker)
    marker = "    _dh-shutdown-a @ 1 = _dh-assert _dh-shutdown-b @ 0= _dh-assert"
    source = source.replace(marker, "    _dh-stale-task _DESK-SHELL-TASK-SLOT 0= _dh-assert\n" + marker)
    # Input's shared Unicode row cache belongs to the module, not to a prompt
    # instance. Warm it before lifecycle accounting so first prompt paint is
    # not mistaken for leaked per-Desk storage.
    #
    # ACAT-BIND-BUILTIN also creates /app-catalog.bin on the already-mounted
    # boot VFS, which stays mounted after Desk shuts down and retains any new
    # 4 KiB VFS cache slab pages (_VFS-PAGE = 4096 bytes -> 4112 XMEM bytes
    # after KDOS's 8-byte ALLOCATE header rounded to 16 bytes).  Account for
    # bounded mounted-VFS cache page growth explicitly while keeping the
    # byte-exact zero-leak check on Desk itself.
    source = source.replace(
        "VARIABLE _dh-shell-xmem",
        "VARIABLE _dh-shell-xmem\n"
        "VARIABLE _dh-vfs-cache\n"
        "VARIABLE _dh-vfs-delta\n"
        ": _dh-vfs-cache-bytes  ( -- u )\n"
        "    PLACES-DEFAULT PLSET-HOME PLACE-VFS VFS-CACHE-BYTES ;",
    )
    source = source.replace(
        "HEAP-FREE-BYTES _dh-shell-heap !",
        'S" warm" 0 BIDI-AUTO _INP-ROW TROW-LAYOUT DROP\n'
        "_dh-vfs-cache-bytes _dh-vfs-cache !\n"
        "HEAP-FREE-BYTES _dh-shell-heap !",
    )
    xmem_check = (
        "_dh-xmem-available DUP _dh-shell-xmem @ <> IF\n"
        '    ." DESK HOST SHELL XMEM " DUP . ." expected " _dh-shell-xmem @ . CR\n'
        "THEN\n"
        "_dh-shell-xmem @ = _dh-assert"
    )
    assert xmem_check in source
    source = source.replace(
        xmem_check,
        "_dh-vfs-cache-bytes _dh-vfs-cache @ - DUP _dh-vfs-delta !\n"
        "DUP 0>= _dh-assert\n"
        "DUP _VFS-PAGE MOD 0= _dh-assert\n"
        "DUP _VFS-PAGE 2 * <= _dh-assert\n"
        "_VFS-PAGE / _VFS-PAGE 8 + 15 + -16 AND *\n"
        "_dh-xmem-available + DUP _dh-shell-xmem @ <> IF\n"
        '    ." DESK HOST SHELL XMEM " DUP . ." expected " _dh-shell-xmem @ .\n'
        '    ." (vfs +" _dh-vfs-delta @ . ." )" CR\n'
        "THEN\n"
        "_dh-shell-xmem @ = _dh-assert",
    )
    monkeypatch.setattr(characterization, "AUTOEXEC", source)
    monkeypatch.setattr(characterization, "IMAGE", tmp_path / "desk-shell-model.img")
    monkeypatch.setattr(sys, "argv", ["test_desk_shell_model", "--timeout", "90"])
    assert characterization.main() == 0
