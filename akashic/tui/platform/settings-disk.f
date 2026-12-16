\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  settings-disk.f — Files on the MegaPad-64 settings disk
\ =====================================================================
\  Megapad-64 / KDOS Forth      Prefix: SETDISK- / _SDK-
\
\  The settings disk is MegaPad's second storage unit.  Its medium is
\  write-protected, so only the host changes it, by rebuilding or editing
\  the settings image.  KDOS opens its raw volume read-only
\  (SETTINGS-OPEN).  This module mounts that volume for one read, and
\  gives back the mount, its arena and the volume after it.  The settings
\  files are TOML, and SETDISK-BOOL? reads one boolean setting from a
\  file's text, as Desk's system settings and the boot's user volume do.
\ =====================================================================

PROVIDED akashic-tui-settings-disk

REQUIRE ../../utils/fs/drivers/vfs-mp64fs.f
REQUIRE ../../utils/toml.f

\ The mount's working storage, as the boot disk's mount takes, and the
\ arena descriptor it lies under: four cells kept here, so that a read
\ adds nothing to the dictionary (ARENA-NEW-AT).
131072 CONSTANT _SDK-ARENA-SIZE
CREATE _SDK-ARENA-DESC  4 CELLS ALLOT

VARIABLE _SDK-ARENA   \ the descriptor, while it holds an arena
VARIABLE _SDK-VFS
VARIABLE _SDK-FD
VARIABLE _SDK-BUF
VARIABLE _SDK-LEN

\ Give back what a read took, in reverse: the file, the mount with its
\ arena (or the arena alone, when the mount failed), and the volume.
: _SDK-RELEASE  ( -- )
    _SDK-FD @ ?DUP IF VFS-CLOSE? DROP THEN  0 _SDK-FD !
    _SDK-VFS @ ?DUP IF
        VFS-DESTROY
    ELSE
        _SDK-ARENA @ ?DUP IF ARENA-DESTROY THEN
    THEN
    0 _SDK-VFS !  0 _SDK-ARENA !
    SETTINGS-VOLUME VOL-CLOSE DROP
    SETTINGS-BD BD-CLOSE DROP ;

: _SDK-READ  ( name-a name-u -- ior )
    SETTINGS-OPEN ?DUP IF NIP NIP EXIT THEN
    _SDK-ARENA-DESC _SDK-ARENA-SIZE A-XMEM ARENA-NEW-AT ?DUP IF NIP NIP EXIT THEN
    _SDK-ARENA-DESC _SDK-ARENA !
    _SDK-ARENA @ SETTINGS-VOLUME VMP-NEW ?DUP IF NIP NIP NIP EXIT THEN
    _SDK-VFS !
    VFS-FF-READ _SDK-VFS @ VFS-OPEN? ?DUP IF NIP EXIT THEN
    _SDK-FD !
    _SDK-FD @ VFS-SIZE DUP _SDK-LEN !
    \ An empty file is no bytes in no buffer: KDOS cannot ALLOCATE none.
    DUP 0= IF EXIT THEN
    ALLOCATE ?DUP IF NIP EXIT THEN _SDK-BUF !
    _SDK-BUF @ _SDK-LEN @ _SDK-FD @ VFS-READ-EXACT ?DUP IF
        _SDK-BUF @ FREE  0 _SDK-BUF !
        EXIT
    THEN
    0 ;

\ SETDISK-READ ( name-a name-u -- buf len ior )
\   Read the whole named file from the settings disk into a buffer
\   ALLOCATEd to its size, which the caller FREEs.  An empty file reads
\   as 0 0, which FREE takes too.  A nonzero ior, for no settings disk,
\   no such file or a failed read, leaves no buffer.
: SETDISK-READ  ( name-a name-u -- buf len ior )
    0 _SDK-ARENA !  0 _SDK-VFS !  0 _SDK-FD !  0 _SDK-BUF !  0 _SDK-LEN !
    _SDK-READ _SDK-RELEASE
    ?DUP IF 0 0 ROT EXIT THEN
    _SDK-BUF @ _SDK-LEN @ 0 ;

\ SETDISK-BOOL? ( a u path-a path-u -- flag )
\   Whether the setting at PATH in the settings text at A U is the
\   boolean true.  A setting that is missing, or is not a boolean, is
\   false.  The TOML layer's error state and abort switch are left as they
\   were, for whoever parses next.
: SETDISK-BOOL?  ( a u path-a path-u -- flag )
    TOML-ERR @ >R  TOML-ABORT-ON-ERROR @ >R  0 TOML-ABORT-ON-ERROR !
    TOML-PATH? IF
        2DUP TOML-BOOL? IF TOML-GET-BOOL TOML-OK? AND ELSE 2DROP 0 THEN
    ELSE
        2DROP 0
    THEN
    R> TOML-ABORT-ON-ERROR !  R> TOML-ERR ! ;
