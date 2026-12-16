\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  user-volume.f — the user volume, where documents and records live
\ =====================================================================
\  Megapad-64 / KDOS Forth      Prefix: USERVOL- / _USERVOL-
\
\  The user volume is the ext4 volume on the machine's user storage unit,
\  KDOS's USER-UNIT.  It holds the user's documents and the applets'
\  records, and it is the volume the running system writes.  This module
\  mounts it through ext4's staged-write binding, gives the writer its
\  clock and its workspace, and reports the outcome to the places registry
\  (places.f) as the volume `user`: attached, with the instance, or
\  refused, with the reason.  A unit that holds no medium leaves the
\  volume missing.  Nothing here stops a boot; composition decides what
\  the outcome means for the places it declares on the volume.
\
\  Public API:
\    USERVOL-SAFE-MODE!    ( flag -- )             The journal mode the next
\                                                  mount starts in.
\    USERVOL-MOUNT         ( arena-bytes -- ior )  Mount the user volume.
\    USERVOL-VFS           ( -- vfs | 0 )          The mounted volume, or 0.
\    USERVOL-DATA-CREDITS  ( -- n )                The mounted writer's data
\                                                  blocks per transaction.
\
\  The mount's arena, ARENA-BYTES of extended memory, holds the VFS's and
\  the driver's records for the mount; the cache of entries and names takes
\  its pages from the heap (vfs.f).  The writer's workspace is an arena of
\  its own, at the size the driver asks for the writer's credits, which the
\  mount chooses from what the volume's journal admits and the extended
\  memory holds.  Both stay with the mount, and a mount that fails gives
\  both back, and the unit.
\
\  The volume mounts in normal mode, where a change becomes durable at the
\  next sync, unless USERVOL-SAFE-MODE! asked for safe mode, where each
\  change is durable when its call returns; the boot reads the choice
\  from the settings disk.  Desk may change the mode later through the
\  driver (EXT4-SET-SAFE-MODE?).  A driver check that only a bug or a
\  dishonest device can fail holds the volume in safe mode for the rest of
\  the session, a mount's own recovery included, and the registry then
\  answers why (PLACES-SAFE-WHY), which Desk says.  The volume settles,
\  committing its changes and writing its journal home, when the places
\  registry asks (PLACES-SETTLE), which Desk does once input has been
\  quiet.
\
\  docs/utils/fs/user-volume.md describes the module and the volume.
\ =====================================================================

PROVIDED akashic-user-volume

REQUIRE drivers/vfs-ext4.f
REQUIRE places.f

\ The writer's credits for one transaction: metadata blocks, data blocks
\ and revoke records.  The mount takes the most data blocks, from
\ USERVOL-DATA-CREDITS-MAX down by halves to USERVOL-DATA-CREDITS-MIN,
\ that the volume's journal admits and whose workspace the extended memory
\ holds.  128 saved a 256 KiB file fastest, and every save of 64 KiB or less
\ cost the same from 64 blocks up
\ (local_testing/evidence/user-volume-writer-profile-20261119.md).
16  CONSTANT USERVOL-META-CREDITS
2   CONSTANT USERVOL-REVOKE-CREDITS
128 CONSTANT USERVOL-DATA-CREDITS-MAX
16  CONSTANT USERVOL-DATA-CREDITS-MIN

CREATE _USERVOL-BD      /BLOCK-DEVICE ALLOT
CREATE _USERVOL-VOLUME  /VOLUME ALLOT
_USERVOL-BD      /BLOCK-DEVICE  0 FILL
_USERVOL-VOLUME  /VOLUME        0 FILL

VARIABLE _USERVOL-VFS      0 _USERVOL-VFS !
VARIABLE _USERVOL-ARENA    0 _USERVOL-ARENA !
VARIABLE _USERVOL-WRITER   0 _USERVOL-WRITER !
VARIABLE _USERVOL-RECORD
VARIABLE _USERVOL-V
VARIABLE _USERVOL-DATA     0 _USERVOL-DATA !
VARIABLE _USERVOL-SAFE     0 _USERVOL-SAFE !

: USERVOL-VFS  ( -- vfs | 0 )  _USERVOL-VFS @ ;

\ USERVOL-SAFE-MODE! ( flag -- )
\   Mount in safe mode when FLAG is true, in normal mode, the default,
\   when it is false.  It takes effect at the next USERVOL-MOUNT.
: USERVOL-SAFE-MODE!  ( flag -- )  0<> _USERVOL-SAFE ! ;

\ USERVOL-DATA-CREDITS ( -- n )
\   The data blocks the mounted writer takes in one transaction; 0 while
\   no mount has bound a writer.
: USERVOL-DATA-CREDITS  ( -- n )  _USERVOL-DATA @ ;

\ The writer's clock: the machine's epoch in milliseconds.
: _USERVOL-NOW  ( context -- epoch-ms ior )  DROP EPOCH@ 0 ;

\ _USERVOL-ARENA-FOR ( bytes -- arena flag )
\   The arena of a writer whose least workspace is BYTES.  The writer keeps
\   committed transactions in the journal, with their metadata in memory,
\   until a checkpoint writes them home, and it keeps them in whatever its
\   arena holds beyond that least workspace.  The mount gives it as much
\   again, or the least alone when the extended memory holds no more.
: _USERVOL-ARENA-FOR  ( bytes -- arena flag )
    DUP 2* A-XMEM ARENA-NEW 0= IF NIP 0 EXIT THEN DROP
    A-XMEM ARENA-NEW ;

\ _USERVOL-WRITER-WITH ( data -- ior )
\   Bind the mounted writer to a workspace for DATA data blocks: the
\   driver's refusal when the journal does not admit that profile,
\   VFS-E-NOMEM when the extended memory does not hold its workspace.
: _USERVOL-WRITER-WITH  ( data -- ior )
    >R
    USERVOL-META-CREDITS R@ USERVOL-REVOKE-CREDITS
        _USERVOL-V @ EXT4-WRITER-WORKSPACE-BYTES? ?DUP IF NIP R> DROP EXIT THEN
    _USERVOL-ARENA-FOR IF DROP R> DROP VFS-E-NOMEM EXIT THEN
    DUP _USERVOL-WRITER !
    USERVOL-META-CREDITS R> USERVOL-REVOKE-CREDITS
        _USERVOL-V @ EXT4-BIND-WRITER-ARENA?
    DUP IF _USERVOL-WRITER @ ARENA-DESTROY  0 _USERVOL-WRITER ! THEN ;

\ _USERVOL-BIND ( -- ior )
\   Give the mounted writer its clock and a workspace for its credits,
\   with the most data blocks, from USERVOL-DATA-CREDITS-MAX down by halves
\   to USERVOL-DATA-CREDITS-MIN, that the journal admits and the memory
\   holds; the last refusal when no profile fits.
: _USERVOL-BIND  ( -- ior )
    ['] _USERVOL-NOW 0 _USERVOL-V @ EXT4-BIND-WRITE-CLOCK? ?DUP IF EXIT THEN
    USERVOL-DATA-CREDITS-MAX
    BEGIN
        DUP _USERVOL-WRITER-WITH ?DUP 0= IF _USERVOL-DATA ! 0 EXIT THEN
        OVER 2/ DUP USERVOL-DATA-CREDITS-MIN < IF DROP NIP EXIT THEN
        NIP NIP
    AGAIN ;

\ _USERVOL-RELEASE ( -- )
\   Give back what a failed mount took: the writer's workspace, the
\   instance with its arena, the volume and the unit.
: _USERVOL-RELEASE  ( -- )
    _USERVOL-WRITER @ ?DUP IF ARENA-DESTROY 0 _USERVOL-WRITER ! THEN
    0 _USERVOL-DATA !
    _USERVOL-V @ ?DUP IF
        VFS-DESTROY 0 _USERVOL-V !  0 _USERVOL-ARENA !
    THEN
    _USERVOL-ARENA @ ?DUP IF ARENA-DESTROY 0 _USERVOL-ARENA ! THEN
    _USERVOL-VOLUME VOL-CLOSE DROP
    _USERVOL-BD BD-CLOSE DROP ;

\ _USERVOL-REFUSE ( ior -- ior )   Record why the mount failed.
: _USERVOL-REFUSE  ( ior -- ior )
    _USERVOL-RELEASE
    DUP _USERVOL-RECORD @ PVOL-REFUSE ;

\ USERVOL-MOUNT ( arena-bytes -- ior )
\   Mount the user volume writable and report it as `user`.  0 when it
\   is attached; VFS-E-NOVOLUME when the unit holds no medium, which
\   leaves the volume missing; otherwise the reason the mount was
\   refused, which the registry records.  VFS-E-BUSY when it is mounted
\   already.
\ Why the driver holds the volume in safe mode after a check failed, or
\ 0 0 while it does not.
: _USERVOL-SAFE-WHY  ( vfs -- c-addr u )
    EXT4-SAFE-MODE? IF 2DROP 0 0 EXIT THEN
    SWAP EXT4-MODE-LATCHED <> IF DROP 0 0 EXIT THEN
    EXT4-SAFE-WHY$ ;

: USERVOL-MOUNT  ( arena-bytes -- ior )
    _USERVOL-VFS @ IF DROP VFS-E-BUSY EXIT THEN
    S" user" PLACES-VOLUME ?DUP IF NIP NIP EXIT THEN _USERVOL-RECORD !
    0 _USERVOL-V !  0 _USERVOL-WRITER !
    A-XMEM ARENA-NEW IF DROP VFS-E-NOMEM _USERVOL-REFUSE EXIT THEN
    _USERVOL-ARENA !
    _USERVOL-BD USER-UNIT BD-OPEN-UNIT ?DUP IF
        BD-E-NO-MEDIA = IF
            _USERVOL-RELEASE VFS-E-NOVOLUME EXIT
        THEN
        VFS-E-IO _USERVOL-REFUSE EXIT
    THEN
    _USERVOL-BD _USERVOL-VOLUME VOL-RAW IF
        VFS-E-IO _USERVOL-REFUSE EXIT
    THEN
    _USERVOL-ARENA @ _USERVOL-VOLUME EXT4-STAGED-WRITE-NEW
    ?DUP IF NIP _USERVOL-REFUSE EXIT THEN
    _USERVOL-V !
    _USERVOL-BIND ?DUP IF _USERVOL-REFUSE EXIT THEN
    \ A mount whose recovery found such a fault stays in safe mode, which
    \ normal mode's request then answers busy.
    _USERVOL-SAFE @ _USERVOL-V @ EXT4-SET-SAFE-MODE?
    DUP VFS-E-BUSY = _USERVOL-SAFE @ 0= AND IF DROP 0 THEN
    ?DUP IF _USERVOL-REFUSE EXIT THEN
    \ A volume `user` attached to another instance keeps it.
    _USERVOL-V @ _USERVOL-RECORD @ PVOL-ATTACH ?DUP IF
        _USERVOL-RELEASE EXIT
    THEN
    ['] EXT4-CHECKPOINT _USERVOL-RECORD @ PVOL-SETTLE!
    ['] _USERVOL-SAFE-WHY _USERVOL-RECORD @ PVOL-SAFE-WHY!
    _USERVOL-V @ _USERVOL-VFS !
    0 ;
