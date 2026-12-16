\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Publish a new path after a producer finishes writing a sibling stage.
\ The callback takes (fd context -- ior). The final rename refuses replacement.
\ A retry recovers the reserved stage left by an interrupted publication.
REQUIRE vfs-replace.f
PROVIDED akashic-vfs-publish-new

: _VPN.FD ( p -- a ) VREPL-SIZE + ;
: _VPN.IN ( p -- a ) _VPN.FD CELL+ ;
: _VPN.XT ( p -- a ) _VPN.FD 2 CELLS + ;
: _VPN.CTX ( p -- a ) _VPN.FD 3 CELLS + ;
0 _VPN.CTX CELL+ CONSTANT _VPN-SIZE

: _VPN-CLOSE ( p -- ior )
    _VPN.FD DUP @ ?DUP IF SWAP 0 SWAP ! VFS-CLOSE? ELSE DROP 0 THEN ;
: _VPN-STREAM ( p -- )
    >R R@ VREPL-TARGET$ VFS-RP-NOFOLLOW-FINAL R@ VREPL.VFS @ VFS-RESOLVE-POLICY?
    DUP 0= IF VFS-E-EXISTS THROW THEN DUP VFS-IOR-REASON VFS-R-NOENT <> IF THROW THEN 2DROP
    R@ VREPL-RECOVER DUP VREPL-S-ROLLED-BACK <> IF THROW ELSE DROP THEN
    R@ VREPL-STAGE$ R@ VREPL.VFS @ VFS-CREATE DUP 0= IF VFS-E-IO THROW THEN R@ _VPN.IN !
    R@ VREPL-STAGE$ VFS-FF-WRITE R@ VREPL.VFS @ VFS-OPEN? THROW
    DUP R@ _VPN.FD ! R@ _VPN.CTX @ R@ _VPN.XT @ EXECUTE THROW
    R@ _VPN.FD @ VFS-FSYNC THROW R@ _VPN-CLOSE THROW
    R@ VREPL-TARGET-NAME$ R@ _VPN.IN @ DUP IN.PARENT @ VFS-RN-NOREPLACE R@ VREPL.VFS @ VFS-RENAME-AT THROW
    0 R@ _VPN.IN ! R> VREPL.VFS @ VFS-BARRIER THROW ;
: _VPN-WRITE ( path len vfs xt context p -- )
    >R R@ _VPN.CTX ! R@ _VPN.XT ! R@ VREPL-INIT THROW R@ VREPL-DERIVE-PATHS! THROW
    R@ ['] _VPN-STREAM CATCH ?DUP IF NIP
        R@ _VPN-CLOSE DROP R@ _VPN.IN @ IF R@ VREPL-STAGE$ R@ VREPL.VFS @ VFS-RM DROP THEN THROW THEN
    R> DROP ;
: _VPN-CALL ( path len vfs xt context -- ior )
    _VPN-SIZE ALLOCATE ?DUP IF >R 2DROP 2DROP 2DROP R> EXIT THEN
    DUP >R _VPN-SIZE 0 FILL R@ ['] _VPN-WRITE CATCH DUP IF >R 2DROP 2DROP 2DROP R> THEN
    R@ VREPL-VALID? IF R@ VREPL-FINI DROP THEN R> FREE ;
\ Replacement and new-file publication reserve the same hidden stage. Hold
\ the replacement module's recursive guard through recovery and final rename.
: VFS-PUBLISH-NEW ( path len vfs producer-xt context -- ior )
    ['] _VPN-CALL _vrepl-guard WITH-GUARD ;
