\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ A packing run on the ext4 user volume, with the packing contract's
\ helpers (lib-pack-l12.f) on the volume utils/fs/user-volume.f mounts.
\ The Library lives at the volume's root and takes its policy from the
\ volume's facts at each open: texts from its bytes per inode get files
\ of their own, and packs are cut at twice that while the Library is
\ small.  _LPX-FIRST provisions the Library and saves document 1's
\ revisions, whose old texts wait in files of their own; _LPX-RUN takes
\ one packing run when one is due; _LPX-AFTER checks what the runs left
\ and reads every version; _LPX-REOPEN opens the Library again, as its
\ next open does, and reads every version; _LPX-COLD opens it on a
\ volume a later boot mounted and reads every version once more.  Each
\ phase prints its own PASS or FAIL.

PROVIDED akashic-library-pack-ext4-contracts

\ Texts longer than the user volume's 16 KiB per inode, so each gets a
\ file of its own; eight revisions leave seven waiting for packing.
20000 CONSTANT _LPX-U
8 CONSTANT _LPX-REVISIONS

VARIABLE _LPX-runs

: _LPX-phase  ( -- )
    _LP12-begin
    USERVOL-VFS DUP 0<> _LP12-assert _LP12-vfs !
    0 _LP12-loose-min ! 0 _LP12-pack-size ! _LPX-U _LP12-u ! ;

: _LPX-end  ( a u -- )
    2>R _LP12-stack
    ." LIBRARY PACK EXT4 " 2R> TYPE
    _LP12-fails @ IF
        ."  FAIL " _LP12-fails @ . ." /" _LP12-checks @ . CR
    ELSE
        ."  PASS " _LP12-checks @ . CR
    THEN ;

: _LPX-policy.  ( -- )
    ." LIBRARY PACK EXT4 POLICY " _LP12-objects OBJS-LOOSE-MIN@ .
    _LP12-objects OBJS-PACK-SIZE@ . _LP12-work LIBPA-TEXT-BYTES@ . CR ;

\ Every revision of document 1 reads back as the edit made it.
: _LPX-versions?  ( -- ) _LPX-REVISIONS 1+ 1 1 _LP12-versions? ;

: _LPX-FIRST  ( -- )
    _LPX-phase
    0 _LPX-runs !
    _LP12-bind _LP12-provision
    _LPX-policy.
    _LP12-objects OBJS-LOOSE-MIN@ _LPX-U < _LP12-assert
    1 _LP12-cur-a _LP12-create LIBPA-S-OK _LP12-status
    _LPX-REVISIONS 1 1 _LP12-cur-a _LP12-edits
    _LP12-work LIBPA-LOOSE-AGED@
        _LPX-REVISIONS 1- _LPX-U OBJS-RECORD-BYTES * = _LP12-assert
    _LP12-work LIBPA-PACK-DUE? _LP12-assert
    1 1 _LP12-kept LIBPA-S-OK _LP12-status
    _LP12-loose-file? _LP12-assert
    S" FIRST" _LPX-end ;

\ One packing run when one is due, reported with its upkeep steps, its
\ pack and the pack's length; NONE when no run is due.
: _LPX-RUN  ( -- )
    _LP12-begin
    _LP12-work LIBPA-PACK-DUE? IF
        _LP12-pack-run LIBPA-S-OK _LP12-status
        1 _LPX-runs +!
        _LP12-work _LIBPIX.PK-SEQ @ DUP _LP12-pack-row
        ." LIBRARY PACK EXT4 RUN " _LP12-steps @ . .
            _LIBPAK-LENGTH _LP12-pack-field . CR
        _LIBPAK-STATE _LP12-pack-field _LIBPAK-DELTA = _LP12-assert
    ELSE
        ." LIBRARY PACK EXT4 NONE" CR
    THEN
    S" STEP" _LPX-end ;

\ The runs packed the oldest texts, and the newest kept one still waits.
: _LPX-AFTER  ( -- )
    _LP12-begin
    _LPX-runs @ 0> _LP12-assert
    _LP12-work LIBPA-PACK-DUE? 0= _LP12-assert
    1 1 _LP12-kept LIBPA-S-OK _LP12-status
    _LP12-row-kind OBJS-PACKED = _LP12-assert
    _LP12-loose-file? 0= _LP12-assert
    _LPX-REVISIONS 1 _LP12-kept LIBPA-S-OK _LP12-status
    _LP12-row-kind OBJS-LOOSE = _LP12-assert
    _LP12-loose-file? _LP12-assert
    _LPX-versions?
    _LP12-leftovers 0= _LP12-assert
    S" AFTER" _LPX-end ;

: _LPX-REOPEN  ( -- )
    _LP12-begin
    _LP12-reopen
    _LP12-spare-status @ LIBPA-S-OK = _LP12-assert
    _LPX-policy.
    _LPX-versions?
    S" REOPEN" _LPX-end ;

: _LPX-COLD  ( -- )
    _LPX-phase
    _LP12-bind
    _LP12-store _LP12-pwork PSTORE-PROVISION PERSIST-S-OK _LP12-status
    _LP12-reopen
    _LP12-spare-status @ LIBPA-S-OK = _LP12-assert
    _LPX-policy.
    _LPX-versions?
    _LP12-leftovers 0= _LP12-assert
    S" COLD" _LPX-end ;
