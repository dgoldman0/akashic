\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  vfs-reclaim.f - Freeing space on a full volume for a save that failed
\ =====================================================================
\  Some owners of a volume's files can give space back: the Library
\  deletes its oldest kept revisions.  Such an owner registers a hook for
\  its volume.  A save the volume had no room for asks the volume to
\  reclaim, which runs the volume's hooks in turn until one frees space,
\  and then runs the save again; it stops once no hook frees anything.
\
\  The volume counts the writes it refused for want of room
\  (VFS-NOSPC-COUNT@ in vfs.f), so a save whose own status does not say
\  why it failed can compare the count before and after it.
\
\  A hook runs ( context -- freed status ): FREED counts the bytes it
\  gave back and STATUS is zero when it ran.  A hook that is busy, or
\  that would need the volume's own reclaim, answers zero bytes.  Hooks
\  do not nest: a save a hook makes that fails for want of room is not
\  offered another reclaim.
\
\  Public API:
\    VFS-RECLAIM-HOOK-SIZE  ( -- n )   bytes of a hook record its owner keeps
\    VFS-RECLAIM-REGISTER   ( hook xt context vfs -- )
\    VFS-RECLAIM-UNREGISTER ( hook -- )
\    VFS-RECLAIM            ( vfs -- freed? )
\    VFS-RECLAIM-NOSPC?     ( count vfs -- flag )   the count moved since COUNT
\ =====================================================================

PROVIDED akashic-vfs-reclaim

REQUIRE vfs.f

0  CONSTANT _VRH-XT
8  CONSTANT _VRH-CONTEXT
16 CONSTANT _VRH-VFS
24 CONSTANT _VRH-NEXT
32 CONSTANT VFS-RECLAIM-HOOK-SIZE

VARIABLE _VRC-HOOKS
VARIABLE _VRC-ACTIVE
VARIABLE _VRC-HOOK
VARIABLE _VRC-FREED

: VFS-RECLAIM-UNREGISTER  ( hook -- )
    _VRC-HOOKS
    BEGIN DUP @ WHILE
        DUP @ 2 PICK = IF
            DUP @ _VRH-NEXT + @ SWAP ! DROP EXIT
        THEN
        @ _VRH-NEXT +
    REPEAT
    2DROP ;

\ Register HOOK, a record the owner keeps until it unregisters it, to run
\ XT with CONTEXT when VFS reclaims.  A hook registered again moves to the
\ end.
: VFS-RECLAIM-REGISTER  ( hook xt context vfs -- )
    3 PICK VFS-RECLAIM-UNREGISTER
    3 PICK _VRH-VFS + !
    2 PICK _VRH-CONTEXT + !
    OVER _VRH-XT + !
    0 OVER _VRH-NEXT + !
    _VRC-HOOKS
    BEGIN DUP @ WHILE @ _VRH-NEXT + REPEAT
    ! ;

: _VRC-RUN  ( hook -- freed )
    DUP _VRH-CONTEXT + @ SWAP _VRH-XT + @ CATCH
    ?DUP IF 2DROP 0 EXIT THEN
    IF DROP 0 THEN ;

\ Run VFS's hooks in turn until one frees space.
: VFS-RECLAIM  ( vfs -- freed? )
    _VRC-ACTIVE @ IF DROP 0 EXIT THEN
    -1 _VRC-ACTIVE !
    0 _VRC-FREED !
    _VRC-HOOKS @ _VRC-HOOK !
    BEGIN _VRC-HOOK @ _VRC-FREED @ 0= AND WHILE
        _VRC-HOOK @ _VRH-VFS + @ OVER = IF
            _VRC-HOOK @ _VRC-RUN 0 MAX _VRC-FREED !
        THEN
        _VRC-HOOK @ _VRH-NEXT + @ _VRC-HOOK !
    REPEAT
    DROP
    0 _VRC-ACTIVE !
    _VRC-FREED @ 0> ;

: VFS-RECLAIM-NOSPC?  ( count vfs -- flag )
    VFS-NOSPC-COUNT@ <> ;
