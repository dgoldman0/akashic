\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  app-builder.f - trusted-local source -> image -> catalog transaction
\ =====================================================================
\
\  This is a developer workflow for native local Forth, not a sandbox.
\  The source is compiled with MegaPad's checked evaluator, serialized as
\  a v2 named-export image, and then removed from the live dictionary.
\  Immutable content-addressed image and installed-manifest files are
\  published first.  The durable catalog upsert is the final commit point.
\
\  An applet built here is native code that runs with the machine's full
\  authority, so ABUILD-INSTALL builds only a project the user allowed:
\  the caller asks with ABUILD-ASK, the system's host shows
\  ABUILD-STATEMENT for the question ABUILD-ASKING names and answers with
\  ABUILD-ANSWER, and the caller then installs, which uses up the answer.
\
\  Public API:
\    ABUILD-CATALOG!       ( catalog -- )
\    ABUILD-STATEMENT      ( -- a u )
\    ABUILD-ASK            ( project-path-a project-path-u place -- status )
\    ABUILD-ASKING         ( -- project-path-a project-path-u place | 0 0 0 )
\    ABUILD-ANSWER         ( allowed? -- )
\    ABUILD-QUESTION@      ( -- state )
\    ABUILD-WITHDRAW       ( -- )
\    ABUILD-INSTALL        ( project-path-a project-path-u place -- entry status )
\    ABUILD-LAST-STATUS    ( -- status )
\    ABUILD-LAST-DETAIL    ( -- detail )
\    ABUILD-EVAL-STATUS    ( -- status )
\    ABUILD-EVAL-LINE      ( -- line )
\    ABUILD-EVAL-COLUMN    ( -- column )
\    ABUILD-EVAL-THROW     ( -- throw-code )
\    ABUILD-EVAL-TOKEN     ( -- addr len )
\    ABUILD-SOURCE-PATH    ( -- addr len )
\    ABUILD-INSTALLED-PATH ( -- addr len )
\
\  The project's manifest and source are read in the place the project is
\  in.  The image and installed manifest are published in the catalog's
\  place (ACAT-PLACE), where the loader reads them.
\
\  A successful return owns no temporary buffers.  The returned catalog
\  entry is stable until the next catalog mutation.  Failed compilation
\  rolls HERE/LATEST back through IMG-DISCARD and keeps the evaluator's
\  diagnostics for ABUILD-EVAL-STATUS and its neighbours.  The checked
\  evaluator's status is shared with every evaluation that encloses the
\  build, so an install gives the evaluator back as it found it: a build
\  that failed, and said so in its status, does not fail the caller's own
\  line.  Native source may still perform arbitrary ambient side effects
\  while it is evaluated; trusted-local is the security boundary.
\ =====================================================================

PROVIDED akashic-tui-app-builder

REQUIRE app-manifest.f
REQUIRE app-catalog.f
REQUIRE ../utils/binimg.f
REQUIRE ../utils/fmt.f
REQUIRE ../utils/buffer-writer.f
REQUIRE ../utils/fs/vfs-replace.f
REQUIRE ../utils/fs/place-replace.f
REQUIRE ../math/sha3.f

\ ---------------------------------------------------------------------
\ Status values
\ ---------------------------------------------------------------------

   0 CONSTANT ABUILD-S-OK
-200 CONSTANT ABUILD-E-SETUP
-201 CONSTANT ABUILD-E-BUSY
-202 CONSTANT ABUILD-E-IO
-203 CONSTANT ABUILD-E-BOUNDS
-204 CONSTANT ABUILD-E-NOMEM
-205 CONSTANT ABUILD-E-MANIFEST
-206 CONSTANT ABUILD-E-COMPILE
-207 CONSTANT ABUILD-E-ENTRY
-208 CONSTANT ABUILD-E-IMAGE
-209 CONSTANT ABUILD-E-SERIALIZE
-210 CONSTANT ABUILD-E-COLLISION
-211 CONSTANT ABUILD-E-PUBLISH
-212 CONSTANT ABUILD-E-CATALOG
-213 CONSTANT ABUILD-E-THROW
-214 CONSTANT ABUILD-E-UNSUPPORTED
-215 CONSTANT ABUILD-E-UNCONFIRMED   \ the user has not allowed this install

4096   CONSTANT ABUILD-MANIFEST-MAX
524288 CONSTANT ABUILD-SOURCE-MAX
4096   CONSTANT _AB-MANIFEST-BUF-MAX
1024   CONSTANT _AB-CHECK-BUF-SIZE

\ Internal result from immutable-file probing.
1 CONSTANT _AB-PUB-MISSING

\ ---------------------------------------------------------------------
\ Operation state
\ ---------------------------------------------------------------------

VARIABLE _ab-catalog
VARIABLE _ab-busy
VARIABLE _ab-status
VARIABLE _ab-detail
VARIABLE _ab-result
VARIABLE _ab-path-a
VARIABLE _ab-path-u
VARIABLE _ab-place         \ the project's place

VARIABLE _ab-project-a
VARIABLE _ab-project-u
VARIABLE _ab-project-mft
VARIABLE _ab-source-a
VARIABLE _ab-source-u
VARIABLE _ab-image-a
VARIABLE _ab-image-u
VARIABLE _ab-image-cap
VARIABLE _ab-installed-mft
VARIABLE _ab-marked
VARIABLE _ab-eval-depth
VARIABLE _ab-eval-saved
VARIABLE _ab-fd

\ The evaluator's status, throw code, line and column as the caller had
\ them, and as the last build left them.
VARIABLE _ab-outer-status
VARIABLE _ab-outer-throw
VARIABLE _ab-outer-line
VARIABLE _ab-outer-column
VARIABLE _ab-eval-status
VARIABLE _ab-eval-throw
VARIABLE _ab-eval-line
VARIABLE _ab-eval-column

CREATE _ab-source-digest   SHA3-256-LEN ALLOT
CREATE _ab-image-digest    SHA3-256-LEN ALLOT
CREATE _ab-manifest-digest SHA3-256-LEN ALLOT
CREATE _ab-source-hex      64 ALLOT
CREATE _ab-image-hex       64 ALLOT
CREATE _ab-image-path      24 ALLOT
CREATE _ab-manifest-path   24 ALLOT
VARIABLE _ab-image-path-u
VARIABLE _ab-manifest-path-u
CREATE _ab-source-path MFT-PATH-MAX ALLOT
VARIABLE _ab-source-path-u

CREATE _ab-manifest-buf _AB-MANIFEST-BUF-MAX ALLOT
CREATE _ab-manifest-writer CBW-SIZE ALLOT
CREATE _ab-check-buf _AB-CHECK-BUF-SIZE ALLOT
CREATE _ab-find-buf 24 ALLOT

: ABUILD-CATALOG!  ( catalog -- ) _ab-catalog ! ;
: ABUILD-LAST-STATUS  ( -- status ) _ab-status @ ;
: ABUILD-LAST-DETAIL  ( -- detail ) _ab-detail @ ;
: ABUILD-EVAL-STATUS  ( -- status ) _ab-eval-status @ ;
: ABUILD-EVAL-LINE    ( -- line ) _ab-eval-line @ ;
: ABUILD-EVAL-COLUMN  ( -- column ) _ab-eval-column @ ;
: ABUILD-EVAL-THROW   ( -- throw-code ) _ab-eval-throw @ ;
: ABUILD-EVAL-TOKEN   ( -- addr len ) EVAL-TOKEN ;
: ABUILD-SOURCE-PATH  ( -- addr len )
    _ab-source-path _ab-source-path-u @ ;
: ABUILD-INSTALLED-PATH  ( -- addr len )
    _ab-manifest-path _ab-manifest-path-u @ ;

: _AB-CAPTURE-SOURCE-PATH  ( -- )
    _ab-project-mft @ MFT-SOURCE
    DUP _ab-source-path-u !
    _ab-source-path SWAP CMOVE ;

: _AB-FAIL  ( detail public-status -- public-status )
    SWAP _ab-detail ! ;

: _AB-FREE-VAR  ( variable-address -- )
    DUP @ ?DUP IF FREE THEN
    0 SWAP ! ;

: _AB-CLOSE-FD  ( -- )
    _ab-fd @ ?DUP IF VFS-CLOSE 0 _ab-fd ! THEN ;

: _AB-RESET-EVALUATOR  ( -- )
    EVALUATOR-RESET
    _ab-eval-saved @ IF _ab-eval-depth @ EVAL-DEPTH ! THEN ;

: _AB-EVAL-TAKE  ( -- )
    EVAL-STATUS @ _ab-outer-status !  EVAL-THROW @ _ab-outer-throw !
    EVAL-LINE @ _ab-outer-line !  EVAL-COLUMN @ _ab-outer-column ! ;

\ Keep the build's diagnostics and give the caller its evaluator back.
: _AB-EVAL-GIVE-BACK  ( -- )
    EVAL-STATUS @ _ab-eval-status !  EVAL-THROW @ _ab-eval-throw !
    EVAL-LINE @ _ab-eval-line !  EVAL-COLUMN @ _ab-eval-column !
    _ab-outer-status @ EVAL-STATUS !  _ab-outer-throw @ EVAL-THROW !
    _ab-outer-line @ EVAL-LINE !  _ab-outer-column @ EVAL-COLUMN ! ;

\ ---------------------------------------------------------------------
\ Bounded exact VFS read
\ ---------------------------------------------------------------------

VARIABLE _abr-a
VARIABLE _abr-u
VARIABLE _abr-cap
VARIABLE _abr-size
VARIABLE _abr-buf

: _AB-READ-FILE  ( path-a path-u cap -- buffer length status )
    _abr-cap ! _abr-u ! _abr-a !
    0 _abr-buf ! 0 _ab-fd !
    _abr-a @ _abr-u @ VFS-FF-READ _ab-place @ PLACE-OPEN
    IF DROP 0 0 ABUILD-E-IO EXIT THEN _ab-fd !
    _ab-fd @ VFS-SIZE DUP _abr-size !
    1 < _abr-size @ _abr-cap @ > OR IF
        _AB-CLOSE-FD 0 0 ABUILD-E-BOUNDS EXIT
    THEN
    _abr-size @ ALLOCATE DUP IF
        2DROP _AB-CLOSE-FD 0 0 ABUILD-E-NOMEM EXIT
    THEN
    DROP _abr-buf !
    _abr-buf @ _abr-size @ _ab-fd @ VFS-READ-EXACT IF
        _AB-CLOSE-FD _abr-buf @ FREE 0 _abr-buf !
        0 0 ABUILD-E-IO EXIT
    THEN
    _AB-CLOSE-FD
    _abr-buf @ _abr-size @ ABUILD-S-OK
    0 _abr-buf ! ;

\ ---------------------------------------------------------------------
\ Safe dictionary lookup for binding a just-compiled marked export
\ ---------------------------------------------------------------------

: _AB-FIND-WORD  ( addr len -- xt flag )
    DUP 0= OVER 23 > OR IF 2DROP 0 0 EXIT THEN
    DUP _ab-find-buf C!
    _ab-find-buf 1+ SWAP CMOVE
    _ab-find-buf FIND
    DUP 0= IF NIP 0 THEN ;

\ ---------------------------------------------------------------------
\ Installed-manifest serializer
\ ---------------------------------------------------------------------

: _AB-SERIAL-RESET  ( -- writer-status )
    _ab-manifest-buf _AB-MANIFEST-BUF-MAX
        _ab-manifest-writer CBW-INIT ;

: _AB-APPEND  ( addr len -- )
    _ab-manifest-writer CBW-APPEND DROP ;

: _AB-CHAR+  ( c -- )
    _ab-manifest-writer CBW-CHAR DROP ;

: _AB-NL  ( -- ) 10 _AB-CHAR+ ;

: _AB-QUOTED  ( addr len -- )
    [CHAR] " _AB-CHAR+ _AB-APPEND [CHAR] " _AB-CHAR+ _AB-NL ;

: _AB-NUMBER-LINE  ( prefix-a prefix-u n -- )
    >R _AB-APPEND R> _ab-manifest-writer CBW-NUMBER DROP _AB-NL ;

: _AB-SERIAL-STATUS  ( -- status )
    _ab-manifest-writer CBW-STATUS@
    IF ABUILD-E-SERIALIZE ELSE ABUILD-S-OK THEN ;

: _AB-SERIALIZE-INSTALLED  ( -- status )
    _AB-SERIAL-RESET IF ABUILD-E-SERIALIZE EXIT THEN
    S" [package]" _AB-APPEND _AB-NL
    S" format = " 1 _AB-NUMBER-LINE
    S" trust = " _AB-APPEND S" local" _AB-QUOTED
    S" source = " _AB-APPEND
        _ab-project-mft @ MFT-SOURCE _AB-QUOTED
    S" source-sha3 = " _AB-APPEND _ab-source-hex 64 _AB-QUOTED
    S" image = " _AB-APPEND
        _ab-image-path _ab-image-path-u @ _AB-QUOTED
    S" image-sha3 = " _AB-APPEND _ab-image-hex 64 _AB-QUOTED
    _AB-NL
    S" [app]" _AB-APPEND _AB-NL
    S" id = " _AB-APPEND
        _ab-project-mft @ MFT-ID _AB-QUOTED
    S" title = " _AB-APPEND
        _ab-project-mft @ MFT-TITLE _AB-QUOTED
    S" version = " _AB-APPEND
        _ab-project-mft @ MFT-VERSION _AB-QUOTED
    S" abi = " 1 _AB-NUMBER-LINE
    S" entry = " _AB-APPEND
        _ab-project-mft @ MFT-ENTRY _AB-QUOTED
    S" width = " _ab-project-mft @ MFT-WIDTH _AB-NUMBER-LINE
    S" height = " _ab-project-mft @ MFT-HEIGHT _AB-NUMBER-LINE
    _ab-project-mft @ MFT-UIDL-FILE DUP IF
        S" uidl-file = " _AB-APPEND _AB-QUOTED
    ELSE
        2DROP
    THEN
    _AB-SERIAL-STATUS ;

\ ---------------------------------------------------------------------
\ Content-addressed names
\ ---------------------------------------------------------------------

: _AB-MAKE-IMAGE-PATH  ( -- )
    S" /.i" _ab-image-path SWAP CMOVE
    _ab-image-digest 6 _ab-image-path 3 + FMT->HEX DROP
    S" .m64" _ab-image-path 15 + SWAP CMOVE
    19 _ab-image-path-u ! ;

: _AB-MAKE-MANIFEST-PATH  ( -- )
    S" /.m" _ab-manifest-path SWAP CMOVE
    _ab-manifest-digest 6 _ab-manifest-path 3 + FMT->HEX DROP
    S" .toml" _ab-manifest-path 15 + SWAP CMOVE
    20 _ab-manifest-path-u ! ;

\ ---------------------------------------------------------------------
\ Immutable publication
\ ---------------------------------------------------------------------

VARIABLE _abp-data
VARIABLE _abp-u
VARIABLE _abp-path-a
VARIABLE _abp-path-u
VARIABLE _abp-off
VARIABLE _abp-chunk
CREATE _ab-repl VREPL-SIZE ALLOT
_ab-repl VREPL-SIZE 0 FILL

: _AB-CHECK-EXISTING  ( -- status )
    0 _ab-fd !
    _abp-path-a @ _abp-path-u @ VFS-FF-READ _ab-catalog @ ACAT-PLACE
        PLACE-OPEN ?DUP IF
        NIP VFS-IOR-REASON VFS-R-NOENT = IF _AB-PUB-MISSING ELSE ABUILD-E-IO THEN
        EXIT
    THEN _ab-fd !
    _ab-fd @ VFS-SIZE _abp-u @ <> IF
        _AB-CLOSE-FD ABUILD-E-COLLISION EXIT
    THEN
    0 _abp-off !
    BEGIN _abp-off @ _abp-u @ < WHILE
        _abp-u @ _abp-off @ - _AB-CHECK-BUF-SIZE MIN
        DUP _abp-chunk !
        _ab-check-buf SWAP _ab-fd @ VFS-READ-EXACT IF
            _AB-CLOSE-FD ABUILD-E-IO EXIT
        THEN
        _ab-check-buf _abp-chunk @
        _abp-data @ _abp-off @ + _abp-chunk @ COMPARE IF
            _AB-CLOSE-FD ABUILD-E-COLLISION EXIT
        THEN
        _abp-chunk @ _abp-off +!
    REPEAT
    _AB-CLOSE-FD ABUILD-S-OK ;

: _AB-REPL-USABLE?  ( status -- flag )
    DUP VREPL-S-OK =
    OVER VREPL-S-ROLLED-BACK = OR
    SWAP VREPL-S-COMMITTED-CLEANUP = OR ;

: _AB-PUBLISH-IMMUTABLE  ( data-a data-u path-a path-u -- status )
    _abp-path-u ! _abp-path-a ! _abp-u ! _abp-data !
    _AB-CHECK-EXISTING DUP ABUILD-S-OK = IF EXIT THEN
    DUP _AB-PUB-MISSING <> IF EXIT THEN DROP
    _abp-path-a @ _abp-path-u @ _ab-catalog @ ACAT-PLACE -1 _ab-repl
        PLACE-VREPL! IF ABUILD-E-IO EXIT THEN
    _ab-repl VREPL-RECOVER DUP _AB-REPL-USABLE? 0= IF EXIT THEN DROP
    _abp-data @ _abp-u @ _ab-repl VREPL-REPLACE
    DUP VREPL-S-OK = OVER VREPL-S-COMMITTED-CLEANUP = OR IF
        DROP ABUILD-S-OK
    THEN ;

\ ---------------------------------------------------------------------
\ Build body and cleanup
\ ---------------------------------------------------------------------

VARIABLE _ab-max
VARIABLE _ab-entry-xt

: _AB-INSTALL-BODY  ( -- status )
    \ An image is machine code.  A system whose dictionary holds none can
    \ build nothing, and says so before a file is read or source compiled.
    IMG-VERIFY-SYSTEM DUP IF ABUILD-E-UNSUPPORTED _AB-FAIL EXIT THEN DROP
    _ab-catalog @ 0= IF ABUILD-E-SETUP EXIT THEN

    _ab-path-a @ _ab-path-u @ ABUILD-MANIFEST-MAX _AB-READ-FILE
    DUP IF >R 2DROP R> EXIT THEN
    DROP _ab-project-u ! _ab-project-a !

    _ab-project-a @ _ab-project-u @ MFT-PARSE
    DUP IF ABUILD-E-MANIFEST _AB-FAIL >R DROP R> EXIT THEN
    DROP _ab-project-mft !
    _ab-project-mft @ MFT-VALIDATE-PROJECT DUP IF
        ABUILD-E-MANIFEST _AB-FAIL EXIT
    THEN DROP

    _AB-CAPTURE-SOURCE-PATH
    _ab-source-path _ab-source-path-u @ ABUILD-SOURCE-MAX _AB-READ-FILE
    DUP IF >R 2DROP R> EXIT THEN
    DROP _ab-source-u ! _ab-source-a !
    _ab-source-a @ _ab-source-u @ _ab-source-digest SHA3-256-HASH
    _ab-source-digest 32 _ab-source-hex FMT->HEX DROP

    EVAL-DEPTH @ _ab-eval-depth ! -1 _ab-eval-saved !
    \ The build starts with the evaluator's sticky gate open; the
    \ install gives the caller's status back when it ends.
    0 EVAL-STATUS ! 0 EVAL-THROW !
    IMG-MARK -1 _ab-marked !
    _ab-source-a @ _ab-source-u @ SOURCE-EVALUATE-CHECKED
    DUP IF ABUILD-E-COMPILE _AB-FAIL EXIT THEN DROP

    _ab-project-mft @ MFT-ENTRY _AB-FIND-WORD
    DUP 0= IF 2DROP ABUILD-E-ENTRY EXIT THEN
    DROP _ab-entry-xt !
    _ab-entry-xt @ _ab-project-mft @ MFT-ENTRY IMG-ENTRY-NAMED
    DUP IF ABUILD-E-ENTRY _AB-FAIL EXIT THEN DROP

    IMG-BUFFER-MAX
    DUP IF ABUILD-E-IMAGE _AB-FAIL >R DROP R> EXIT THEN
    DROP DUP _ab-max !
    ALLOCATE DUP IF
        2DROP ABUILD-E-NOMEM EXIT
    THEN
    DROP _ab-image-a ! _ab-max @ _ab-image-cap !
    _ab-image-a @ _ab-image-cap @ IMG-BUILD-INTO
    DUP IF ABUILD-E-IMAGE _AB-FAIL >R DROP R> EXIT THEN
    DROP _ab-image-u !

    IMG-DISCARD DUP IF ABUILD-E-IMAGE _AB-FAIL EXIT THEN
    DROP 0 _ab-marked ! _AB-RESET-EVALUATOR

    _ab-image-a @ _ab-image-u @ _ab-image-digest SHA3-256-HASH
    _ab-image-digest 32 _ab-image-hex FMT->HEX DROP
    _AB-MAKE-IMAGE-PATH
    _AB-SERIALIZE-INSTALLED DUP IF EXIT THEN DROP

    _ab-manifest-buf _ab-manifest-writer CBW-LENGTH@ MFT-PARSE
    DUP IF ABUILD-E-SERIALIZE _AB-FAIL >R DROP R> EXIT THEN
    DROP _ab-installed-mft !
    _ab-installed-mft @ MFT-VALIDATE-INSTALLED DUP IF
        ABUILD-E-SERIALIZE _AB-FAIL EXIT
    THEN DROP

    _ab-manifest-buf _ab-manifest-writer CBW-LENGTH@
        _ab-manifest-digest SHA3-256-HASH
    _AB-MAKE-MANIFEST-PATH

    _ab-image-a @ _ab-image-u @
        _ab-image-path _ab-image-path-u @ _AB-PUBLISH-IMMUTABLE
    DUP IF
        DUP ABUILD-E-COLLISION = IF EXIT THEN
        ABUILD-E-PUBLISH _AB-FAIL EXIT
    THEN DROP

    _ab-manifest-buf _ab-manifest-writer CBW-LENGTH@
        _ab-manifest-path _ab-manifest-path-u @ _AB-PUBLISH-IMMUTABLE
    DUP IF
        DUP ABUILD-E-COLLISION = IF EXIT THEN
        ABUILD-E-PUBLISH _AB-FAIL EXIT
    THEN DROP

    _ab-installed-mft @ MFT-ID
    _ab-installed-mft @ MFT-TITLE
    _ab-installed-mft @ MFT-VERSION
    _ab-manifest-path _ab-manifest-path-u @
    ACAT-F-ENABLED ACAT-F-PINNED OR
    _ab-catalog @ ACAT-UPSERT-PACKAGE
    DUP IF ABUILD-E-CATALOG _AB-FAIL EXIT THEN DROP

    _ab-installed-mft @ MFT-ID _ab-catalog @ ACAT-FIND-ID
    DUP 0= IF DROP ABUILD-E-CATALOG EXIT THEN
    _ab-result ! ABUILD-S-OK ;

: _AB-CLEANUP  ( -- )
    _ab-marked @ IF
        IMG-DISCARD DUP IF
            _ab-status @ 0= IF
                DUP _ab-detail ! ABUILD-E-IMAGE _ab-status !
            THEN
        THEN DROP
        0 _ab-marked ! _AB-RESET-EVALUATOR
    THEN
    _AB-CLOSE-FD
    _ab-installed-mft @ ?DUP IF MFT-FREE 0 _ab-installed-mft ! THEN
    _ab-project-mft @ ?DUP IF MFT-FREE 0 _ab-project-mft ! THEN
    _ab-image-a _AB-FREE-VAR
    _ab-source-a _AB-FREE-VAR
    _ab-project-a _AB-FREE-VAR
    _abr-buf _AB-FREE-VAR
    0 _ab-busy ! ;

: _AB-RESET-OP  ( -- )
    0 _ab-status ! 0 _ab-detail ! 0 _ab-result !
    0 _ab-project-a ! 0 _ab-project-u ! 0 _ab-project-mft !
    0 _ab-source-a ! 0 _ab-source-u !
    0 _ab-image-a ! 0 _ab-image-u ! 0 _ab-image-cap !
    0 _ab-installed-mft ! 0 _ab-marked !
    0 _ab-eval-depth ! 0 _ab-eval-saved !
    0 _ab-fd ! 0 _abr-buf !
    0 _ab-image-path-u ! 0 _ab-manifest-path-u ! 0 _ab-source-path-u ! ;

\ ---------------------------------------------------------------------
\ The install question
\ ---------------------------------------------------------------------
\  One question waits at a time.  ASKING holds the project's path and
\  place until the host answers; an answer stands until the install uses
\  it up or the caller withdraws the question.

0 CONSTANT ABUILD-Q-NONE
1 CONSTANT ABUILD-Q-ASKING
2 CONSTANT ABUILD-Q-ALLOWED
3 CONSTANT ABUILD-Q-REFUSED

\ What the host shows the user before an install.  The source loader takes
\ a line of at most 255 bytes, so the text is put together at load time
\ from pieces that fit.
: _AB-STATEMENT-1$  ( -- a u )
    S" Installing builds this project into a native applet. " ;
: _AB-STATEMENT-2$  ( -- a u )
    S" A native applet runs with this machine's full authority: it can read " ;
: _AB-STATEMENT-3$  ( -- a u )
    S" and change every file, use every signed-in account and reach the " ;
: _AB-STATEMENT-4$  ( -- a u )
    S" network, and the sandbox does not hold it. Install only code you trust." ;
_AB-STATEMENT-1$ NIP _AB-STATEMENT-2$ NIP + _AB-STATEMENT-3$ NIP +
    _AB-STATEMENT-4$ NIP + CONSTANT _AB-STATEMENT-SIZE
CREATE _ab-statement _AB-STATEMENT-SIZE ALLOT
VARIABLE _ab-statement-u
0 _ab-statement-u !
: _AB-STATEMENT+  ( a u -- )
    DUP >R _ab-statement _ab-statement-u @ + SWAP MOVE
    R> _ab-statement-u +! ;
_AB-STATEMENT-1$ _AB-STATEMENT+  _AB-STATEMENT-2$ _AB-STATEMENT+
_AB-STATEMENT-3$ _AB-STATEMENT+  _AB-STATEMENT-4$ _AB-STATEMENT+

: ABUILD-STATEMENT  ( -- a u )  _ab-statement _ab-statement-u @ ;

VARIABLE _ab-q-state
VARIABLE _ab-q-place
VARIABLE _ab-q-path-u
CREATE _ab-q-path MFT-PATH-MAX ALLOT
ABUILD-Q-NONE _ab-q-state !

\ Asks to install the project at PATH in PLACE.  BUSY while another
\ question waits or an install runs; BOUNDS for a path no manifest takes.
: ABUILD-ASK  ( project-path-a project-path-u place -- status )
    _ab-busy @ _ab-q-state @ ABUILD-Q-ASKING = OR IF
        DROP 2DROP ABUILD-E-BUSY EXIT
    THEN
    OVER 1 < 2 PICK MFT-PATH-MAX > OR IF DROP 2DROP ABUILD-E-BOUNDS EXIT THEN
    _ab-q-place !  DUP _ab-q-path-u !  _ab-q-path SWAP CMOVE
    ABUILD-Q-ASKING _ab-q-state !  ABUILD-S-OK ;

\ The question waiting for the user's answer, or 0 0 0.
: ABUILD-ASKING  ( -- project-path-a project-path-u place | 0 0 0 )
    _ab-q-state @ ABUILD-Q-ASKING = IF
        _ab-q-path _ab-q-path-u @ _ab-q-place @
    ELSE
        0 0 0
    THEN ;

\ The user's answer to the waiting question; without one it does nothing.
: ABUILD-ANSWER  ( allowed? -- )
    _ab-q-state @ ABUILD-Q-ASKING <> IF DROP EXIT THEN
    IF ABUILD-Q-ALLOWED ELSE ABUILD-Q-REFUSED THEN _ab-q-state ! ;

\ NONE, ASKING, ALLOWED or REFUSED.
: ABUILD-QUESTION@  ( -- state )  _ab-q-state @ ;

\ Withdraws the question, answered or not.
: ABUILD-WITHDRAW  ( -- )
    ABUILD-Q-NONE _ab-q-state !  0 _ab-q-place !
    _ab-q-path MFT-PATH-MAX 0 FILL  0 _ab-q-path-u ! ;

\ Whether the user allowed installing the project at PATH in PLACE.
: _AB-ALLOWED?  ( project-path-a project-path-u place -- flag )
    _ab-q-state @ ABUILD-Q-ALLOWED <> IF DROP 2DROP 0 EXIT THEN
    _ab-q-place @ <> IF 2DROP 0 EXIT THEN
    _ab-q-path _ab-q-path-u @ COMPARE 0= ;

\ Builds and installs the project the user allowed, using up the answer.
: ABUILD-INSTALL  ( project-path-a project-path-u place -- entry status )
    _ab-busy @ IF DROP 2DROP 0 ABUILD-E-BUSY EXIT THEN
    2 PICK 2 PICK 2 PICK _AB-ALLOWED? 0= IF
        DROP 2DROP 0 ABUILD-E-UNCONFIRMED EXIT
    THEN
    ABUILD-WITHDRAW
    _ab-place ! _ab-path-u ! _ab-path-a !
    _AB-RESET-OP -1 _ab-busy !
    _AB-EVAL-TAKE
    ['] _AB-INSTALL-BODY CATCH
    DUP IF
        _ab-detail ! ABUILD-E-THROW _ab-status !
    ELSE
        DROP _ab-status !
    THEN
    _AB-CLEANUP
    _AB-EVAL-GIVE-BACK
    _ab-status @ DUP IF 0 SWAP EXIT THEN
    DROP _ab-result @ ABUILD-S-OK ;
