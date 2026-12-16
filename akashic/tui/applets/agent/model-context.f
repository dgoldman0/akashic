\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  model-context.f - Owned provider-neutral model context ledger
\ =====================================================================
\  This ledger is distinct from the visible transcript. Messages retain
\  model-visible text, tool records retain canonical JSON and call identity,
\  and provider records retain opaque state only for the provider that owns it.
\  A context keeps its items in a table of pointers, each to an item record
\  of its own, so an item keeps its place while the table grows; only
\  memory bounds how many items a context holds.
\ =====================================================================

PROVIDED akashic-agent-model-context

REQUIRE message-role.f
REQUIRE ../../../interop/request-bus.f
REQUIRE ../../../interop/codecs/json-value.f

0 CONSTANT ACTX-S-OK
1 CONSTANT ACTX-S-CAPACITY
2 CONSTANT ACTX-S-INVALID
3 CONSTANT ACTX-S-NOMEM
4 CONSTANT ACTX-S-CODEC

1 CONSTANT ACTX-K-MESSAGE
2 CONSTANT ACTX-K-TOOL-CALL
3 CONSTANT ACTX-K-TOOL-RESULT
4 CONSTANT ACTX-K-PROVIDER

1 CONSTANT ACTX-F-RECOVERED

  0 CONSTANT _ACI-KIND
  8 CONSTANT _ACI-ROLE
 16 CONSTANT _ACI-RUN-ID
 24 CONSTANT _ACI-FLAGS
 32 CONSTANT _ACI-STATUS
 40 CONSTANT _ACI-SOURCE
_ACI-SOURCE CV-SIZE + CONSTANT _ACI-NAME
_ACI-NAME CV-SIZE + CONSTANT _ACI-CALL-ID
_ACI-CALL-ID CV-SIZE + CONSTANT _ACI-DATA
_ACI-DATA CV-SIZE + CONSTANT AGENT-CONTEXT-ITEM-SIZE

: ACTXI.KIND     ( item -- a ) _ACI-KIND + ;
: ACTXI.ROLE     ( item -- a ) _ACI-ROLE + ;
: ACTXI.RUN-ID   ( item -- a ) _ACI-RUN-ID + ;
: ACTXI.FLAGS    ( item -- a ) _ACI-FLAGS + ;
: ACTXI.STATUS   ( item -- a ) _ACI-STATUS + ;
: ACTXI.SOURCE   ( item -- value ) _ACI-SOURCE + ;
: ACTXI.NAME     ( item -- value ) _ACI-NAME + ;
: ACTXI.CALL-ID  ( item -- value ) _ACI-CALL-ID + ;
: ACTXI.DATA     ( item -- value ) _ACI-DATA + ;

: ACTXI-INIT  ( item -- ) AGENT-CONTEXT-ITEM-SIZE 0 FILL ;

: ACTXI-FREE  ( item -- )
    DUP ACTXI.SOURCE CV-FREE
    DUP ACTXI.NAME CV-FREE
    DUP ACTXI.CALL-ID CV-FREE
    DUP ACTXI.DATA CV-FREE
    ACTXI-INIT ;

: _ACTXI-TEXT  ( value -- addr len )
    DUP CV-TYPE@ CV-T-STRING = IF
        DUP CV-DATA@ SWAP CV-LEN@
    ELSE
        DROP 0 0
    THEN ;

: ACTXI-SOURCE-TEXT  ( item -- addr len ) ACTXI.SOURCE _ACTXI-TEXT ;
: ACTXI-NAME-TEXT    ( item -- addr len ) ACTXI.NAME _ACTXI-TEXT ;
: ACTXI-CALL-ID-TEXT ( item -- addr len ) ACTXI.CALL-ID _ACTXI-TEXT ;
: ACTXI-DATA-TEXT    ( item -- addr len ) ACTXI.DATA _ACTXI-TEXT ;

: _ACTXI-STRING?  ( value -- flag )
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 EXIT THEN
    DUP CV-LEN@ 0= IF DROP -1 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ UTF8-VALID? ;

: _ACTXI-EMPTY-STRING?  ( value -- flag )
    DUP CV-TYPE@ CV-T-STRING = SWAP CV-LEN@ 0= AND ;

: ACTXI-VALID?  ( item -- flag )
    >R
    R@ ACTXI.RUN-ID @ 0< IF R> DROP 0 EXIT THEN
    R@ ACTXI.KIND @ CASE
        ACTX-K-MESSAGE OF
            R@ ACTXI.ROLE @ DUP AROLE-USER < SWAP AROLE-SYSTEM > OR IF
                R> DROP 0 EXIT
            THEN
            R@ ACTXI.SOURCE _ACTXI-EMPTY-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.NAME _ACTXI-EMPTY-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.CALL-ID _ACTXI-EMPTY-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.DATA DUP CV-TYPE@ CV-T-STRING <> IF
                DROP R> DROP 0 EXIT
            THEN
            DUP CV-LEN@ IF DUP CV-DATA@ SWAP CV-LEN@ UTF8-VALID? ELSE DROP -1 THEN
        ENDOF
        ACTX-K-TOOL-CALL OF
            R@ ACTXI.ROLE @ AROLE-ASSISTANT <> IF R> DROP 0 EXIT THEN
            R@ ACTXI.SOURCE _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.NAME _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.CALL-ID _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.DATA _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            \ Checked against its own length, not the 64 KiB JSON-VALID?
            \ allows: only memory bounds a call or a result.
            R@ ACTXI-DATA-TEXT DUP JSON-VALID-LIMIT?
        ENDOF
        ACTX-K-TOOL-RESULT OF
            R@ ACTXI.ROLE @ AROLE-TOOL <> IF R> DROP 0 EXIT THEN
            R@ ACTXI.SOURCE _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.NAME _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.CALL-ID _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.DATA _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI-DATA-TEXT DUP JSON-VALID-LIMIT?
        ENDOF
        ACTX-K-PROVIDER OF
            R@ ACTXI.ROLE @ 0<> IF R> DROP 0 EXIT THEN
            R@ ACTXI.SOURCE _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.NAME DUP CV-TYPE@ CV-T-STRING <> IF
                DROP R> DROP 0 EXIT
            THEN
            DUP CV-LEN@ IF DUP CV-DATA@ SWAP CV-LEN@ UTF8-VALID? ELSE DROP -1 THEN
            0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.CALL-ID _ACTXI-EMPTY-STRING? 0= IF R> DROP 0 EXIT THEN
            R@ ACTXI.DATA _ACTXI-STRING? 0= IF R> DROP 0 EXIT THEN
            \ Checked against its own length, as a call and a result are:
            \ a provider's record can pass the 64 KiB JSON-VALID? allows.
            R@ ACTXI-DATA-TEXT 2DUP DUP JSON-VALID-LIMIT? IF
                JSON-OBJECT?
            ELSE
                2DROP 0
            THEN
        ENDOF
        0 SWAP
    ENDCASE
    R> DROP ;

 0 CONSTANT _ACTX-COUNT
 8 CONSTANT _ACTX-REVISION
16 CONSTANT _ACTX-FLAGS
24 CONSTANT _ACTX-TABLE      \ the items' pointers, or 0
32 CONSTANT _ACTX-TABLE-CAP  \ how many the table has room for
40 CONSTANT AGENT-MODEL-CONTEXT-SIZE

: ACTX.COUNT    ( context -- a ) _ACTX-COUNT + ;
: ACTX.REVISION ( context -- a ) _ACTX-REVISION + ;
: ACTX.FLAGS    ( context -- a ) _ACTX-FLAGS + ;

: ACTX-NEW  ( -- context status )
    AGENT-MODEL-CONTEXT-SIZE ALLOCATE
    DUP IF 2DROP 0 ACTX-S-NOMEM EXIT THEN
    DROP DUP AGENT-MODEL-CONTEXT-SIZE 0 FILL
    1 OVER ACTX.REVISION ! ACTX-S-OK ;

: ACTX-NTH  ( index context -- item | 0 )
    >R DUP 0< OVER R@ ACTX.COUNT @ >= OR IF DROP R> DROP 0 EXIT THEN
    CELLS R> _ACTX-TABLE + @ + @ ;

\ The cell of the table that holds the INDEX-th item.
: _ACTX-SLOT  ( index context -- a ) _ACTX-TABLE + @ SWAP CELLS + ;

VARIABLE _ACTXG-C
VARIABLE _ACTXG-CAP
VARIABLE _ACTXG-NEW

\ Room in the table for NEEDED more items: it grows to twice its room, or
\ to what NEEDED asks when that is more.  0, or -1 when memory cannot grow
\ it, which leaves it as it was.
: _ACTX-GROW  ( needed context -- ior )
    _ACTXG-C ! _ACTXG-C @ ACTX.COUNT @ +
    DUP _ACTXG-C @ _ACTX-TABLE-CAP + @ > 0= IF DROP 0 EXIT THEN
    _ACTXG-C @ _ACTX-TABLE-CAP + @ 2* 8 MAX MAX _ACTXG-CAP !
    _ACTXG-CAP @ CELLS ALLOCATE IF DROP -1 EXIT THEN _ACTXG-NEW !
    _ACTXG-NEW @ _ACTXG-CAP @ CELLS 0 FILL
    _ACTXG-C @ _ACTX-TABLE + @ ?DUP IF
        DUP _ACTXG-NEW @ _ACTXG-C @ ACTX.COUNT @ CELLS CMOVE FREE
    THEN
    _ACTXG-NEW @ _ACTXG-C @ _ACTX-TABLE + !
    _ACTXG-CAP @ _ACTXG-C @ _ACTX-TABLE-CAP + ! 0 ;

\ Whether the context can take NEEDED more items, its table grown to hold
\ them: false only when memory cannot grow it.
: ACTX-ROOM?  ( needed context -- flag ) _ACTX-GROW 0= ;

\ Frees an item's strings and its record.
: _ACTXI-DESTROY  ( item -- ) DUP ACTXI-FREE FREE ;

VARIABLE _ACTXF-C

: ACTX-FREE  ( context -- )
    DUP 0= IF DROP EXIT THEN
    _ACTXF-C !
    _ACTXF-C @ ACTX.COUNT @ 0 ?DO I _ACTXF-C @ ACTX-NTH _ACTXI-DESTROY LOOP
    _ACTXF-C @ _ACTX-TABLE + @ ?DUP IF FREE THEN
    _ACTXF-C @ FREE ;

VARIABLE _ACTXA-KIND
VARIABLE _ACTXA-ROLE
VARIABLE _ACTXA-RUN
VARIABLE _ACTXA-FLAGS
VARIABLE _ACTXA-STATUS
VARIABLE _ACTXA-SA
VARIABLE _ACTXA-SU
VARIABLE _ACTXA-NA
VARIABLE _ACTXA-NU
VARIABLE _ACTXA-CA
VARIABLE _ACTXA-CU
VARIABLE _ACTXA-DA
VARIABLE _ACTXA-DU
VARIABLE _ACTXA-C
VARIABLE _ACTXA-I

: _ACTXA-FAIL  ( status -- item status )
    _ACTXA-I @ _ACTXI-DESTROY 0 SWAP ;

: ACTX-APPEND-RAW  ( kind role run flags status source-a source-u name-a name-u call-a call-u data-a data-u context -- item status )
    _ACTXA-C ! _ACTXA-DU ! _ACTXA-DA ! _ACTXA-CU ! _ACTXA-CA !
    _ACTXA-NU ! _ACTXA-NA ! _ACTXA-SU ! _ACTXA-SA ! _ACTXA-STATUS !
    _ACTXA-FLAGS ! _ACTXA-RUN ! _ACTXA-ROLE ! _ACTXA-KIND !
    _ACTXA-C @ 0= IF 0 ACTX-S-INVALID EXIT THEN
    1 _ACTXA-C @ _ACTX-GROW IF 0 ACTX-S-NOMEM EXIT THEN
    AGENT-CONTEXT-ITEM-SIZE ALLOCATE IF DROP 0 ACTX-S-NOMEM EXIT THEN
    DUP _ACTXA-I ! ACTXI-INIT
    _ACTXA-KIND @ _ACTXA-I @ ACTXI.KIND !
    _ACTXA-ROLE @ _ACTXA-I @ ACTXI.ROLE !
    _ACTXA-RUN @ _ACTXA-I @ ACTXI.RUN-ID !
    _ACTXA-FLAGS @ _ACTXA-I @ ACTXI.FLAGS !
    _ACTXA-STATUS @ _ACTXA-I @ ACTXI.STATUS !
    _ACTXA-SA @ _ACTXA-SU @ _ACTXA-I @ ACTXI.SOURCE CV-STRING!
    IF ACTX-S-NOMEM _ACTXA-FAIL EXIT THEN
    _ACTXA-NA @ _ACTXA-NU @ _ACTXA-I @ ACTXI.NAME CV-STRING!
    IF ACTX-S-NOMEM _ACTXA-FAIL EXIT THEN
    _ACTXA-CA @ _ACTXA-CU @ _ACTXA-I @ ACTXI.CALL-ID CV-STRING!
    IF ACTX-S-NOMEM _ACTXA-FAIL EXIT THEN
    _ACTXA-DA @ _ACTXA-DU @ _ACTXA-I @ ACTXI.DATA CV-STRING!
    IF ACTX-S-NOMEM _ACTXA-FAIL EXIT THEN
    _ACTXA-I @ ACTXI-VALID? 0= IF ACTX-S-INVALID _ACTXA-FAIL EXIT THEN
    _ACTXA-I @ _ACTXA-C @ ACTX.COUNT @ _ACTXA-C @ _ACTX-SLOT !
    1 _ACTXA-C @ ACTX.COUNT +!
    1 _ACTXA-C @ ACTX.REVISION +!
    _ACTXA-I @ ACTX-S-OK ;

: ACTX-APPEND-MESSAGE  ( role run-id text-a text-u context -- item status )
    _ACTXA-C ! _ACTXA-DU ! _ACTXA-DA ! _ACTXA-RUN ! _ACTXA-ROLE !
    ACTX-K-MESSAGE _ACTXA-ROLE @ _ACTXA-RUN @ 0 0
    0 0 0 0 0 0 _ACTXA-DA @ _ACTXA-DU @ _ACTXA-C @
    ACTX-APPEND-RAW ;

\ The explicit forms below keep provider identity and call identity intact.
VARIABLE _ACTXT-RUN
VARIABLE _ACTXT-SA
VARIABLE _ACTXT-SU
VARIABLE _ACTXT-NA
VARIABLE _ACTXT-NU
VARIABLE _ACTXT-CA
VARIABLE _ACTXT-CU
VARIABLE _ACTXT-DA
VARIABLE _ACTXT-DU
VARIABLE _ACTXT-STATUS
VARIABLE _ACTXT-C

: ACTX-APPEND-TOOL-CALL  ( run source-a source-u name-a name-u call-a call-u json-a json-u context -- item status )
    _ACTXT-C ! _ACTXT-DU ! _ACTXT-DA ! _ACTXT-CU ! _ACTXT-CA !
    _ACTXT-NU ! _ACTXT-NA ! _ACTXT-SU ! _ACTXT-SA ! _ACTXT-RUN !
    ACTX-K-TOOL-CALL AROLE-ASSISTANT _ACTXT-RUN @ 0 0
    _ACTXT-SA @ _ACTXT-SU @ _ACTXT-NA @ _ACTXT-NU @
    _ACTXT-CA @ _ACTXT-CU @ _ACTXT-DA @ _ACTXT-DU @ _ACTXT-C @
    ACTX-APPEND-RAW ;

: ACTX-APPEND-TOOL-RESULT  ( run source-a source-u name-a name-u call-a call-u json-a json-u status context -- item status )
    _ACTXT-C ! _ACTXT-STATUS ! _ACTXT-DU ! _ACTXT-DA !
    _ACTXT-CU ! _ACTXT-CA ! _ACTXT-NU ! _ACTXT-NA !
    _ACTXT-SU ! _ACTXT-SA ! _ACTXT-RUN !
    ACTX-K-TOOL-RESULT AROLE-TOOL _ACTXT-RUN @ 0 _ACTXT-STATUS @
    _ACTXT-SA @ _ACTXT-SU @ _ACTXT-NA @ _ACTXT-NU @
    _ACTXT-CA @ _ACTXT-CU @ _ACTXT-DA @ _ACTXT-DU @ _ACTXT-C @
    ACTX-APPEND-RAW ;

VARIABLE _ACTXP-RUN
VARIABLE _ACTXP-SA
VARIABLE _ACTXP-SU
VARIABLE _ACTXP-NA
VARIABLE _ACTXP-NU
VARIABLE _ACTXP-DA
VARIABLE _ACTXP-DU
VARIABLE _ACTXP-C

: ACTX-APPEND-PROVIDER  ( run source-a source-u name-a name-u json-a json-u context -- item status )
    _ACTXP-C ! _ACTXP-DU ! _ACTXP-DA ! _ACTXP-NU ! _ACTXP-NA !
    _ACTXP-SU ! _ACTXP-SA ! _ACTXP-RUN !
    ACTX-K-PROVIDER 0 _ACTXP-RUN @ 0 0
    _ACTXP-SA @ _ACTXP-SU @ _ACTXP-NA @ _ACTXP-NU @
    0 0 _ACTXP-DA @ _ACTXP-DU @ _ACTXP-C @ ACTX-APPEND-RAW ;

\ A tool call and its result are kept as the JSON of their values, whole:
\ only memory bounds them.  The request bus still holds a call's arguments
\ to its canonical bound, and a scoped run's disclosure budget bounds what
\ its results disclose (tool-gateway.f).
VARIABLE _ACTXV-KIND
VARIABLE _ACTXV-ROLE
VARIABLE _ACTXV-RUN
VARIABLE _ACTXV-SA
VARIABLE _ACTXV-SU
VARIABLE _ACTXV-NA
VARIABLE _ACTXV-NU
VARIABLE _ACTXV-CA
VARIABLE _ACTXV-CU
VARIABLE _ACTXV-V
VARIABLE _ACTXV-STATUS
VARIABLE _ACTXV-C
\ The value's JSON is written into a buffer grown to hold it; a result that
\ bears none is written as its status and any error reason string carried in
\ _ACTXV-V.
CREATE _ACTXV-BUF 0 , 0 ,
VARIABLE _ACTXV-A
VARIABLE _ACTXV-U
VARIABLE _ACTXV-ERR

: _ACTXV-BUFFER-FREE  ( -- )
    _ACTXV-BUF @ ?DUP IF DUP _ACTXV-BUF CELL+ @ 0 FILL FREE THEN
    0 _ACTXV-BUF ! 0 _ACTXV-BUF CELL+ ! ;

: _ACTXV-ERR$  ( -- a u )
    _ACTXV-V @ DUP 0= IF 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ ;

: _ACTX-APPEND-TOOL-VALUE  ( kind role -- item status )
    _ACTXV-ROLE ! _ACTXV-KIND !
    _ACTXV-STATUS @ CBUS-RESULT-BEARING? 0= IF
        _ACTXV-ERR$ DUP IF JSON-ESTR-LEN 80 + ELSE 2DROP 64 THEN
        DUP ALLOCATE IF
            2DROP 0 ACTX-S-NOMEM EXIT
        THEN
        _ACTXV-BUF ! _ACTXV-BUF CELL+ !
        JSON-BUILD-RESET _ACTXV-BUF @ _ACTXV-BUF CELL+ @ JSON-SET-OUTPUT
        JSON-{ S" ok" 0 JSON-KV-BOOL
        S" status" _ACTXV-STATUS @ JSON-KV-NUM
        _ACTXV-ERR$ DUP IF S" error" 2SWAP JSON-KV-ESTR ELSE 2DROP THEN
        JSON-}
        JSON-OUTPUT-OK? 0= IF
            _ACTXV-BUFFER-FREE 0 ACTX-S-CODEC EXIT
        THEN
        JSON-OUTPUT-RESULT _ACTXV-U ! _ACTXV-A ! 0
    ELSE
        _ACTXV-V @ _ACTXV-BUF IVJSON-ENCODE-GROWN
        SWAP _ACTXV-U ! _ACTXV-BUF @ _ACTXV-A !
    THEN
    _ACTXV-ERR !
    _ACTXV-ERR @ IF
        _ACTXV-BUFFER-FREE 0 _ACTXV-ERR @ IVJSON-E-NOMEM = IF
            ACTX-S-NOMEM ELSE ACTX-S-CODEC THEN EXIT
    THEN
    _ACTXV-KIND @ _ACTXV-ROLE @ _ACTXV-RUN @ 0 _ACTXV-STATUS @
    _ACTXV-SA @ _ACTXV-SU @ _ACTXV-NA @ _ACTXV-NU @
    _ACTXV-CA @ _ACTXV-CU @ _ACTXV-A @ _ACTXV-U @ _ACTXV-C @
    ACTX-APPEND-RAW
    _ACTXV-BUFFER-FREE ;

: ACTX-APPEND-TOOL-CALL-VALUE  ( run source-a source-u name-a name-u call-a call-u value context -- item status )
    _ACTXV-C ! _ACTXV-V ! _ACTXV-CU ! _ACTXV-CA !
    _ACTXV-NU ! _ACTXV-NA ! _ACTXV-SU ! _ACTXV-SA ! _ACTXV-RUN !
    CBUS-S-OK _ACTXV-STATUS !
    ACTX-K-TOOL-CALL AROLE-ASSISTANT _ACTX-APPEND-TOOL-VALUE ;

: ACTX-APPEND-TOOL-RESULT-VALUE  ( run source-a source-u name-a name-u call-a call-u value status context -- item status )
    _ACTXV-C ! _ACTXV-STATUS ! _ACTXV-V ! _ACTXV-CU ! _ACTXV-CA !
    _ACTXV-NU ! _ACTXV-NA ! _ACTXV-SU ! _ACTXV-SA ! _ACTXV-RUN !
    ACTX-K-TOOL-RESULT AROLE-TOOL _ACTX-APPEND-TOOL-VALUE ;

: ACTX-DROP-LAST  ( context -- )
    DUP ACTX.COUNT @ DUP 0= IF 2DROP EXIT THEN
    1- OVER ACTX-NTH _ACTXI-DESTROY
    -1 OVER ACTX.COUNT +! 1 SWAP ACTX.REVISION +! ;

VARIABLE _ACTXD-C
VARIABLE _ACTXD-RUN
VARIABLE _ACTXD-W
VARIABLE _ACTXD-ITEM

\ Drops every item of run RUN-ID; the others keep their order.
: ACTX-DROP-RUN  ( run-id context -- )
    _ACTXD-C ! _ACTXD-RUN ! 0 _ACTXD-W !
    _ACTXD-C @ ACTX.COUNT @ 0 ?DO
        I _ACTXD-C @ ACTX-NTH DUP _ACTXD-ITEM !
        ACTXI.RUN-ID @ _ACTXD-RUN @ = IF
            _ACTXD-ITEM @ _ACTXI-DESTROY
        ELSE
            _ACTXD-ITEM @ _ACTXD-W @ _ACTXD-C @ _ACTX-SLOT !
            1 _ACTXD-W +!
        THEN
    LOOP
    _ACTXD-W @ _ACTXD-C @ ACTX.COUNT @ <> IF
        _ACTXD-W @ _ACTXD-C @ ACTX.COUNT !
        1 _ACTXD-C @ ACTX.REVISION +!
    THEN ;

: ACTX-CLEAR  ( context -- )
    _ACTXF-C !
    _ACTXF-C @ ACTX.COUNT @ 0 ?DO I _ACTXF-C @ ACTX-NTH _ACTXI-DESTROY LOOP
    0 _ACTXF-C @ ACTX.COUNT ! 1 _ACTXF-C @ ACTX.REVISION +! ;

VARIABLE _ACTXL-RUN
VARIABLE _ACTXL-NA
VARIABLE _ACTXL-NU
VARIABLE _ACTXL-C

: ACTX-LAST-TOOL-CALL  ( run-id name-a name-u context -- item | 0 )
    _ACTXL-C ! _ACTXL-NU ! _ACTXL-NA ! _ACTXL-RUN !
    _ACTXL-C @ ACTX.COUNT @ BEGIN DUP 0> WHILE
        1- DUP _ACTXL-C @ ACTX-NTH DUP ACTXI.KIND @ ACTX-K-TOOL-CALL = IF
            DUP ACTXI.RUN-ID @ _ACTXL-RUN @ = IF
                DUP ACTXI-NAME-TEXT _ACTXL-NA @ _ACTXL-NU @ STR-STR= IF
                    NIP EXIT
                THEN
            THEN
        THEN
        DROP
    REPEAT
    DROP 0 ;
