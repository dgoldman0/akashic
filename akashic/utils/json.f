\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ json.f — JSON vocabulary for KDOS / Megapad-64
\
\ A complete JSON reader and builder library.
\ Operates on (addr len) cursor pairs pointing into JSON text.
\
\ Prefix: JSON-   (public API)
\         _JSON-  (internal helpers)
\
\ Load with:   REQUIRE json.f

PROVIDED akashic-json

REQUIRE ../text/utf8.f
REQUIRE ../text/utf16.f
REQUIRE string.f
REQUIRE ../concurrency/guard.f

\ =====================================================================
\  Error Handling
\ =====================================================================
\
\  Configurable: abort on error or set a flag and continue.
\  Application picks its mode at startup.

VARIABLE JSON-ERR                    \ 0 = ok, non-zero = error code
VARIABLE JSON-ABORT-ON-ERROR         \ -1 = abort, 0 = flag-only
0 JSON-ERR !
0 JSON-ABORT-ON-ERROR !              \ default: soft-fail

\ Error codes
1 CONSTANT JSON-E-NOT-FOUND         \ key not found
2 CONSTANT JSON-E-WRONG-TYPE        \ unexpected value type
3 CONSTANT JSON-E-UNTERMINATED      \ unterminated string
4 CONSTANT JSON-E-UNEXPECTED        \ unexpected character
5 CONSTANT JSON-E-OVERFLOW          \ buffer overflow
6 CONSTANT JSON-E-DEPTH             \ nesting exceeds bounded parser depth
7 CONSTANT JSON-E-DUPLICATE         \ duplicate member selected by lookup

: JSON-FAIL  ( err-code -- )
    JSON-ERR !
    JSON-ABORT-ON-ERROR @ ABORT" JSON error" ;

: JSON-OK?  ( -- flag )
    JSON-ERR @ 0= ;

: JSON-CLEAR-ERR  ( -- )
    0 JSON-ERR ! ;

\ =====================================================================
\  Strict document validation
\ =====================================================================
\  Cursor helpers elsewhere in this module intentionally remain small
\  and allocation-free.  JSON-VALID? supplies the conservative strict grammar
\  gate for protocol and interoperability codecs before those helpers are used.
\  Protocols with a larger, independently bounded receive buffer can use
\  JSON-VALID-LIMIT? without changing the process-wide default.

65536 CONSTANT JSON-MAX-DOCUMENT
16 CONSTANT JSON-MAX-DEPTH

VARIABLE _JV-A
VARIABLE _JV-U
VARIABLE _JV-DEPTH
VARIABLE _JV-OK

: _JV-FAIL  ( -- ) 0 _JV-OK ! ;

: _JV-PEEK  ( -- c | -1 )
    _JV-U @ 0= IF -1 ELSE _JV-A @ C@ THEN ;

: _JV-ADV  ( count -- )
    DUP _JV-U @ > IF DROP _JV-FAIL EXIT THEN
    DUP _JV-A +! NEGATE _JV-U +! ;

: _JV-WS  ( -- )
    BEGIN
        _JV-U @ 0> IF
            _JV-A @ C@ DUP 32 = OVER 9 = OR OVER 10 = OR SWAP 13 = OR
        ELSE 0 THEN
    WHILE
        1 _JV-A +! -1 _JV-U +!
    REPEAT ;

: _JV-HEX?  ( c -- flag )
    DUP 48 >= OVER 57 <= AND IF DROP -1 EXIT THEN
    DUP 65 >= OVER 70 <= AND IF DROP -1 EXIT THEN
    DUP 97 >= SWAP 102 <= AND ;

: _JV-DIGIT?  ( c -- flag )
    DUP 48 >= SWAP 57 <= AND ;

: _JV-HEX4  ( -- )
    _JV-U @ 4 < IF _JV-FAIL EXIT THEN
    4 0 DO
        _JV-A @ I + C@ _JV-HEX? 0= IF _JV-FAIL THEN
    LOOP
    _JV-OK @ IF 4 _JV-ADV THEN ;

: _JV-STRING  ( -- )
    _JV-PEEK 34 <> IF _JV-FAIL EXIT THEN
    1 _JV-ADV
    BEGIN _JV-U @ 0> WHILE
        _JV-A @ C@ DUP 34 = IF
            DROP 1 _JV-ADV EXIT
        THEN
        DUP 32 < IF DROP _JV-FAIL EXIT THEN
        92 = IF
            1 _JV-ADV
            _JV-U @ 0= IF _JV-FAIL EXIT THEN
            _JV-A @ C@ DUP 34 = OVER 92 = OR OVER 47 = OR
            OVER 98 = OR OVER 102 = OR OVER 110 = OR
            OVER 114 = OR OVER 116 = OR IF
                DROP 1 _JV-ADV
            ELSE
                117 = IF
                    1 _JV-ADV _JV-HEX4
                    _JV-OK @ 0= IF EXIT THEN
                ELSE
                    _JV-FAIL EXIT
                THEN
            THEN
        ELSE
            1 _JV-A +! -1 _JV-U +!
        THEN
    REPEAT
    _JV-FAIL ;

VARIABLE _JVL-A
VARIABLE _JVL-U

: _JV-LITERAL  ( addr len -- )
    _JVL-U ! _JVL-A !
    _JV-U @ _JVL-U @ < IF _JV-FAIL EXIT THEN
    _JV-A @ _JVL-U @ _JVL-A @ _JVL-U @ STR-STR= 0= IF
        _JV-FAIL EXIT
    THEN
    _JVL-U @ _JV-ADV ;

: _JV-NUMBER  ( -- )
    _JV-PEEK 45 = IF
        1 _JV-ADV
        _JV-U @ 0= IF _JV-FAIL EXIT THEN
    THEN
    _JV-PEEK DUP 48 = IF
        DROP 1 _JV-ADV
        _JV-U @ IF _JV-PEEK _JV-DIGIT? IF _JV-FAIL EXIT THEN THEN
    ELSE
        DUP 49 >= SWAP 57 <= AND 0= IF _JV-FAIL EXIT THEN
        BEGIN _JV-U @ 0> IF _JV-PEEK _JV-DIGIT? ELSE 0 THEN WHILE
            1 _JV-ADV
        REPEAT
    THEN
    _JV-U @ IF _JV-PEEK 46 = ELSE 0 THEN IF
        1 _JV-ADV
        _JV-U @ 0= IF _JV-FAIL EXIT THEN
        _JV-PEEK _JV-DIGIT? 0= IF _JV-FAIL EXIT THEN
        BEGIN _JV-U @ 0> IF _JV-PEEK _JV-DIGIT? ELSE 0 THEN WHILE
            1 _JV-ADV
        REPEAT
    THEN
    _JV-U @ IF _JV-PEEK DUP 101 = SWAP 69 = OR ELSE 0 THEN IF
        1 _JV-ADV
        _JV-U @ 0= IF _JV-FAIL EXIT THEN
        _JV-PEEK DUP 43 = SWAP 45 = OR IF 1 _JV-ADV THEN
        _JV-U @ 0= IF _JV-FAIL EXIT THEN
        _JV-PEEK _JV-DIGIT? 0= IF _JV-FAIL EXIT THEN
        BEGIN _JV-U @ 0> IF _JV-PEEK _JV-DIGIT? ELSE 0 THEN WHILE
            1 _JV-ADV
        REPEAT
    THEN ;

DEFER _JV-VALUE

: _JV-DEPTH+  ( -- flag )
    1 _JV-DEPTH +!
    _JV-DEPTH @ JSON-MAX-DEPTH > IF _JV-FAIL 0 ELSE -1 THEN ;

: _JV-ARRAY  ( -- )
    _JV-DEPTH+ 0= IF EXIT THEN
    1 _JV-ADV _JV-WS
    _JV-PEEK 93 = IF 1 _JV-ADV -1 _JV-DEPTH +! EXIT THEN
    BEGIN
        _JV-VALUE
        _JV-OK @ 0= IF -1 _JV-DEPTH +! EXIT THEN
        _JV-WS
        _JV-PEEK 93 = IF
            1 _JV-ADV -1 _JV-DEPTH +! EXIT
        THEN
        _JV-PEEK 44 <> IF
            _JV-FAIL -1 _JV-DEPTH +! EXIT
        THEN
        1 _JV-ADV _JV-WS
    AGAIN ;

: _JV-OBJECT  ( -- )
    _JV-DEPTH+ 0= IF EXIT THEN
    1 _JV-ADV _JV-WS
    _JV-PEEK 125 = IF 1 _JV-ADV -1 _JV-DEPTH +! EXIT THEN
    BEGIN
        _JV-STRING
        _JV-OK @ 0= IF -1 _JV-DEPTH +! EXIT THEN
        _JV-WS
        _JV-PEEK 58 <> IF
            _JV-FAIL -1 _JV-DEPTH +! EXIT
        THEN
        1 _JV-ADV _JV-WS
        _JV-VALUE
        _JV-OK @ 0= IF -1 _JV-DEPTH +! EXIT THEN
        _JV-WS
        _JV-PEEK 125 = IF
            1 _JV-ADV -1 _JV-DEPTH +! EXIT
        THEN
        _JV-PEEK 44 <> IF
            _JV-FAIL -1 _JV-DEPTH +! EXIT
        THEN
        1 _JV-ADV _JV-WS
    AGAIN ;

: _JV-VALUE-IMPL  ( -- )
    _JV-WS
    _JV-U @ 0= IF _JV-FAIL EXIT THEN
    _JV-PEEK CASE
        34 OF _JV-STRING ENDOF
        91 OF _JV-ARRAY ENDOF
        123 OF _JV-OBJECT ENDOF
        116 OF S" true" _JV-LITERAL ENDOF
        102 OF S" false" _JV-LITERAL ENDOF
        110 OF S" null" _JV-LITERAL ENDOF
        DUP 45 = OVER _JV-DIGIT? OR IF
            _JV-NUMBER
        ELSE
            _JV-FAIL
        THEN
    ENDCASE ;

' _JV-VALUE-IMPL IS _JV-VALUE

: JSON-VALID-LIMIT?  ( addr len max-len -- flag )
    >R
    OVER 0= OVER 0< OR OVER 0= OR OVER R@ > OR IF
        2DROP R> DROP 0 EXIT
    THEN
    R> DROP
    2DUP UTF8-VALID? 0= IF 2DROP 0 EXIT THEN
    _JV-U ! _JV-A !
    0 _JV-DEPTH ! -1 _JV-OK !
    _JV-VALUE _JV-WS
    _JV-OK @ _JV-U @ 0= AND ;

: JSON-VALID?  ( addr len -- flag )
    JSON-MAX-DOCUMENT JSON-VALID-LIMIT? ;

\ =====================================================================
\  Layer 0 — Primitives
\ =====================================================================
\
\  Character-level scanning.  Every word takes an (addr len) cursor
\  and returns a new cursor advanced past the scanned element.

\ /STRING ( addr len n -- addr+n len-n )
\   Standard Forth word; defined here in case BIOS lacks it.
: /STRING  ( addr len n -- addr+n len-n )
    ROT OVER + -ROT - ;

\ JSON-SKIP-WS ( addr len -- addr' len' )
\   Skip JSON whitespace: space, tab, LF, CR.
VARIABLE _JSW-A
VARIABLE _JSW-U

: JSON-SKIP-WS  ( addr len -- addr' len' )
    _JSW-U ! _JSW-A !
    BEGIN
        _JSW-U @ 0> IF
            _JSW-A @ C@ DUP 32 = OVER 9 = OR OVER 10 = OR SWAP 13 = OR
        ELSE 0 THEN
    WHILE
        1 _JSW-A +! -1 _JSW-U +!
    REPEAT
    _JSW-A @ _JSW-U @ ;

\ JSON-SKIP-STRING ( addr len -- addr' len' )
\   Skip past a JSON string value.  addr must point at opening ".
\   Cursor ends up just past the closing ".
VARIABLE _JSS-A
VARIABLE _JSS-U
VARIABLE _JSS-CLOSED

: _JSS-ADV  ( count -- )
    DUP _JSS-A +! NEGATE _JSS-U +! ;

: JSON-SKIP-STRING  ( addr len -- addr' len' )
    _JSS-U ! _JSS-A ! 0 _JSS-CLOSED !
    _JSS-U @ 0= IF _JSS-A @ _JSS-U @ EXIT THEN
    _JSS-A @ C@ 34 <> IF _JSS-A @ _JSS-U @ EXIT THEN
    1 _JSS-ADV
    BEGIN _JSS-U @ 0> WHILE
        _JSS-A @ C@ 92 = IF
            _JSS-U @ 2 >= IF 2 ELSE 1 THEN _JSS-ADV
        ELSE
            _JSS-A @ C@ 34 = IF
                1 _JSS-ADV -1 _JSS-CLOSED ! _JSS-A @ _JSS-U @ EXIT
            THEN
            1 _JSS-ADV
        THEN
    REPEAT
    JSON-E-UNTERMINATED JSON-FAIL _JSS-A @ _JSS-U @ ;

\ JSON-SKIP-VALUE ( addr len -- addr' len' )
\   Skip one complete JSON value: string, number, object, array,
\   boolean, or null.  Depth-aware for nested structures.
VARIABLE _JSON-DEPTH
VARIABLE _JSV-A
VARIABLE _JSV-U

: _JSV-ADV  ( count -- )
    DUP _JSV-A +! NEGATE _JSV-U +! ;

: JSON-SKIP-VALUE  ( addr len -- addr' len' )
    JSON-SKIP-WS _JSV-U ! _JSV-A !
    _JSV-U @ 0= IF _JSV-A @ _JSV-U @ EXIT THEN
    _JSV-A @ C@
    DUP 34 = IF                      \ " — string
        DROP _JSV-A @ _JSV-U @ JSON-SKIP-STRING EXIT
    THEN
    DUP 123 = OVER 91 = OR IF       \ { or [ — nested structure
        DROP
        1 _JSON-DEPTH !
        1 _JSV-ADV
        BEGIN
            _JSV-U @ 0> _JSON-DEPTH @ 0> AND
        WHILE
            _JSV-A @ C@
            DUP 34 = IF              \ " inside — skip string
                DROP _JSV-A @ _JSV-U @ JSON-SKIP-STRING
                _JSV-U ! _JSV-A !
            ELSE DUP 123 = OVER 91 = OR IF   \ { or [
                DROP 1 _JSON-DEPTH +!
                1 _JSV-ADV
            ELSE DUP 125 = OVER 93 = OR IF   \ } or ]
                DROP -1 _JSON-DEPTH +!
                1 _JSV-ADV
            ELSE
                DROP 1 _JSV-ADV
            THEN THEN THEN
        REPEAT
        _JSV-A @ _JSV-U @ EXIT
    THEN
    \ number, true, false, null — scan until delimiter
    DROP
    BEGIN
        _JSV-U @ 0> WHILE
        _JSV-A @ C@ DUP 44 =        \ ,
        OVER 125 = OR               \ }
        OVER  93 = OR               \ ]
        OVER  32 = OR               \ space
        OVER   9 = OR               \ tab
        OVER  10 = OR               \ LF
        SWAP  13 = OR               \ CR
        IF _JSV-A @ _JSV-U @ EXIT THEN
        1 _JSV-ADV
    REPEAT
    _JSV-A @ _JSV-U @ ;

\ JSON-SKIP-KV ( addr len -- addr' len' )
\   Skip one "key":value pair in an object.
: JSON-SKIP-KV  ( addr len -- addr' len' )
    JSON-SKIP-WS
    JSON-SKIP-STRING                 \ skip key string
    JSON-SKIP-WS
    DUP 0> IF
        OVER C@ 58 = IF             \ : colon
            1 /STRING
        THEN
    THEN
    JSON-SKIP-VALUE ;               \ skip value

\ =====================================================================
\  Layer 1 — Type Introspection
\ =====================================================================
\
\  Examine the current value without consuming it.

\ Type tag constants
0 CONSTANT JSON-T-ERROR
1 CONSTANT JSON-T-STRING
2 CONSTANT JSON-T-NUMBER
3 CONSTANT JSON-T-OBJECT
4 CONSTANT JSON-T-ARRAY
5 CONSTANT JSON-T-BOOL
6 CONSTANT JSON-T-NULL

\ JSON-TYPE? ( addr len -- type )
\   Return the type tag for the value at the current cursor position.
: JSON-TYPE?  ( addr len -- type )
    JSON-SKIP-WS
    DUP 0> 0= IF 2DROP JSON-T-ERROR EXIT THEN
    OVER C@
    DUP 34 = IF DROP 2DROP JSON-T-STRING EXIT THEN       \ "
    DUP 123 = IF DROP 2DROP JSON-T-OBJECT EXIT THEN      \ {
    DUP 91 = IF DROP 2DROP JSON-T-ARRAY EXIT THEN        \ [
    DUP 116 = IF DROP 2DROP JSON-T-BOOL EXIT THEN        \ t (true)
    DUP 102 = IF DROP 2DROP JSON-T-BOOL EXIT THEN        \ f (false)
    DUP 110 = IF DROP 2DROP JSON-T-NULL EXIT THEN        \ n (null)
    DUP 45 = IF DROP 2DROP JSON-T-NUMBER EXIT THEN       \ - (negative)
    DUP 48 >= OVER 57 <= AND IF DROP 2DROP JSON-T-NUMBER EXIT THEN  \ 0-9
    DROP 2DROP JSON-T-ERROR ;

\ Convenience type-checking words
: JSON-STRING?  ( addr len -- flag )  JSON-TYPE? JSON-T-STRING = ;
: JSON-NUMBER?  ( addr len -- flag )  JSON-TYPE? JSON-T-NUMBER = ;
: JSON-OBJECT?  ( addr len -- flag )  JSON-TYPE? JSON-T-OBJECT = ;
: JSON-ARRAY?   ( addr len -- flag )  JSON-TYPE? JSON-T-ARRAY  = ;
: JSON-BOOL?    ( addr len -- flag )  JSON-TYPE? JSON-T-BOOL   = ;
: JSON-NULL?    ( addr len -- flag )  JSON-TYPE? JSON-T-NULL   = ;

\ =====================================================================
\  Layer 2 — Value Extraction
\ =====================================================================
\
\  Pull Forth-native values out of JSON text.

\ JSON-GET-STRING ( addr len -- str-addr str-len )
\   Extract the inner bytes of a JSON string (without quotes).
\   Does NOT unescape — returns raw bytes.  Zero-copy.
\   addr must point at the opening " quote.
VARIABLE _JGS-A
VARIABLE _JGS-U
VARIABLE _JGS-START

: JSON-GET-STRING  ( addr len -- str-addr str-len )
    JSON-SKIP-WS _JGS-U ! _JGS-A !
    _JGS-U @ 0= IF JSON-E-WRONG-TYPE JSON-FAIL 0 0 EXIT THEN
    _JGS-A @ C@ 34 <> IF JSON-E-WRONG-TYPE JSON-FAIL 0 0 EXIT THEN
    _JGS-A @ 1+ _JGS-START !
    _JGS-A @ _JGS-U @ JSON-SKIP-STRING
    _JGS-U ! _JGS-A !
    _JSS-CLOSED @ 0= IF 0 0 EXIT THEN
    _JGS-A @ _JGS-START @ - 1-
    _JGS-START @ SWAP ;

\ JSON-UNESCAPE ( src slen dest dmax -- len )
\   Decode a validated JSON string body into UTF-8.  This handles all
\   standard escapes, \uXXXX, and paired UTF-16 surrogates.  JSON-ERR
\   distinguishes a successful empty string from malformed or short output.
VARIABLE _JU-SRC
VARIABLE _JU-LEN
VARIABLE _JU-DST
VARIABLE _JU-MAX
VARIABLE _JU-POS
VARIABLE _JU-VALUE
VARIABLE _JU-GOOD
VARIABLE _JU-HIGH
VARIABLE _JU-CP
VARIABLE _JU-CP-LEN
CREATE _JU-UTF8 4 ALLOT

: _JU-ADV  ( count -- )
    DUP _JU-SRC +! NEGATE _JU-LEN +! ;

: _JU-HEX  ( c -- n | -1 )
    DUP 48 >= OVER 57 <= AND IF 48 - EXIT THEN
    DUP 65 >= OVER 70 <= AND IF 55 - EXIT THEN
    DUP 97 >= OVER 102 <= AND IF 87 - EXIT THEN
    DROP -1 ;

: _JU-HEX4  ( -- value flag )
    _JU-LEN @ 4 < IF 0 0 EXIT THEN
    0 _JU-VALUE ! -1 _JU-GOOD !
    4 0 DO
        _JU-SRC @ I + C@ _JU-HEX DUP 0< IF
            DROP 0 _JU-GOOD !
        ELSE
            _JU-VALUE @ 16 * + _JU-VALUE !
        THEN
    LOOP
    _JU-GOOD @ 0= IF 0 0 EXIT THEN
    4 _JU-ADV _JU-VALUE @ -1 ;

: _JU-BYTE  ( c -- flag )
    _JU-POS @ _JU-MAX @ >= IF DROP 0 EXIT THEN
    _JU-DST @ _JU-POS @ + C! 1 _JU-POS +! -1 ;

: _JU-CODEPOINT  ( cp -- flag )
    DUP 0< OVER 0x10FFFF > OR IF DROP 0 EXIT THEN
    DUP 0xD800 >= OVER 0xDFFF <= AND IF DROP 0 EXIT THEN
    _JU-CP !
    _JU-CP @ _JU-UTF8 UTF8-ENCODE _JU-UTF8 - DUP _JU-CP-LEN !
    _JU-POS @ + _JU-MAX @ > IF 0 EXIT THEN
    _JU-UTF8 _JU-DST @ _JU-POS @ + _JU-CP-LEN @ CMOVE
    _JU-CP-LEN @ _JU-POS +! -1 ;

: _JU-ERROR  ( code -- length )
    JSON-FAIL 0 ;

: JSON-UNESCAPE  ( src slen dest dmax -- len )
    JSON-CLEAR-ERR
    _JU-MAX ! _JU-DST ! _JU-LEN ! _JU-SRC ! 0 _JU-POS !
    BEGIN _JU-LEN @ 0> WHILE
        _JU-SRC @ C@ 92 <> IF
            _JU-SRC @ C@ _JU-BYTE 0= IF
                JSON-E-OVERFLOW _JU-ERROR EXIT
            THEN
            1 _JU-ADV
        ELSE
            1 _JU-ADV
            _JU-LEN @ 0= IF JSON-E-UNTERMINATED _JU-ERROR EXIT THEN
            _JU-SRC @ C@ DUP 117 = IF
                DROP 1 _JU-ADV _JU-HEX4 0= IF
                    DROP JSON-E-UNEXPECTED _JU-ERROR EXIT
                THEN
                DUP UTF16-HIGH? IF
                    _JU-HIGH !
                    _JU-LEN @ 6 < IF JSON-E-UNEXPECTED _JU-ERROR EXIT THEN
                    _JU-SRC @ C@ 92 <> _JU-SRC @ 1+ C@ 117 <> OR IF
                        JSON-E-UNEXPECTED _JU-ERROR EXIT
                    THEN
                    2 _JU-ADV _JU-HEX4 0= IF
                        DROP JSON-E-UNEXPECTED _JU-ERROR EXIT
                    THEN
                    DUP UTF16-LOW? 0= IF
                        DROP JSON-E-UNEXPECTED _JU-ERROR EXIT
                    THEN
                    _JU-HIGH @ SWAP UTF16-JOIN
                ELSE
                    DUP UTF16-LOW? IF
                        DROP JSON-E-UNEXPECTED _JU-ERROR EXIT
                    THEN
                THEN
                _JU-CODEPOINT 0= IF JSON-E-OVERFLOW _JU-ERROR EXIT THEN
            ELSE DUP 34 = IF DROP 34 ELSE
            DUP 92 = IF DROP 92 ELSE
            DUP 47 = IF DROP 47 ELSE
            DUP 98 = IF DROP 8 ELSE
            DUP 102 = IF DROP 12 ELSE
            DUP 110 = IF DROP 10 ELSE
            DUP 114 = IF DROP 13 ELSE
            DUP 116 = IF DROP 9 ELSE
                DROP JSON-E-UNEXPECTED _JU-ERROR EXIT
            THEN THEN THEN THEN THEN THEN THEN THEN
                _JU-BYTE 0= IF JSON-E-OVERFLOW _JU-ERROR EXIT THEN
                1 _JU-ADV
            THEN
        THEN
    REPEAT
    _JU-POS @ ;

\ Return the unescape status in the same guarded transaction as the decoded
\ length.  Callers must not sample process-wide JSON-ERR in a later call.
: JSON-UNESCAPE-CHECKED  ( src slen dest dmax -- len ior )
    JSON-UNESCAPE JSON-ERR @ ;

\ JSON-GET-NUMBER ( addr len -- n )
\   Parse a signed integer from JSON.  Stops at first non-digit.
VARIABLE _JSON-NUM-NEG
: JSON-GET-NUMBER  ( addr len -- n )
    JSON-SKIP-WS
    0 _JSON-NUM-NEG !
    DUP 0> 0= IF 2DROP 0 EXIT THEN
    OVER C@ 45 = IF                  \ minus sign
        -1 _JSON-NUM-NEG !
        1 /STRING
    THEN
    0                                \ accumulator
    BEGIN
        OVER 0> WHILE
        2 PICK C@ DUP 48 >= SWAP 57 <= AND
        0= IF NIP NIP
            _JSON-NUM-NEG @ IF NEGATE THEN
            EXIT
        THEN
        10 *
        2 PICK C@ 48 - +
        >R 1 /STRING R>
    REPEAT
    NIP NIP
    _JSON-NUM-NEG @ IF NEGATE THEN ;

\ JSON-GET-BOOL ( addr len -- flag )
\   Extract boolean: true -> -1, false -> 0.
: JSON-GET-BOOL  ( addr len -- flag )
    JSON-SKIP-WS
    DUP 0> 0= IF 2DROP 0 EXIT THEN
    OVER C@ 116 = IF 2DROP -1 EXIT THEN    \ t -> true
    OVER C@ 102 = IF 2DROP  0 EXIT THEN    \ f -> false
    2DROP JSON-E-WRONG-TYPE JSON-FAIL 0 ;

\ =====================================================================
\  Layer 3 — Object Navigation (Depth-Aware)
\ =====================================================================
\
\  Scoped key lookup: searches only at the current nesting level.

\ JSON-ENTER ( addr len -- addr' len' )
\   Enter a { or [.  Returns cursor positioned at first element
\   (after the opening brace/bracket + whitespace).
: JSON-ENTER  ( addr len -- addr' len' )
    JSON-SKIP-WS
    DUP 0> 0= IF JSON-E-UNEXPECTED JSON-FAIL EXIT THEN
    OVER C@ DUP 123 = SWAP 91 = OR 0= IF
        JSON-E-WRONG-TYPE JSON-FAIL EXIT
    THEN
    1 /STRING JSON-SKIP-WS ;

\ _JSON-STR=  ( s1 l1 s2 l2 -- flag )
\   Compare two strings for equality.
: _JSON-STR=  ( s1 l1 s2 l2 -- flag )
    ROT OVER <> IF 2DROP DROP 0 EXIT THEN     \ lengths differ
    DUP 0= IF DROP 2DROP -1 EXIT THEN         \ both empty → equal
    0 DO
        OVER I + C@  OVER I + C@ <> IF
            2DROP 0 UNLOOP EXIT
        THEN
    LOOP
    2DROP -1 ;

\ JSON-KEY ( addr len key-addr key-len -- val-addr val-len )
\   Depth-aware key lookup within the current object.
\   Searches only top-level keys of the object (does not descend
\   into nested structures).  Cursor must be inside an object
\   (past the opening {).  Returns cursor at the value for the key.
\   Calls JSON-FAIL if key not found.
VARIABLE _JK-KA
VARIABLE _JK-KL

: JSON-KEY  ( addr len kaddr klen -- vaddr vlen )
    _JK-KL ! _JK-KA !
    JSON-SKIP-WS
    BEGIN
        DUP 0> IF OVER C@ 125 <> ELSE 0 THEN   \ not } and len > 0
    WHILE
        \ skip comma if present
        OVER C@ 44 = IF 1 /STRING JSON-SKIP-WS THEN
        \ current position should be at a key string "..."
        OVER C@ 34 <> IF
            JSON-E-UNEXPECTED JSON-FAIL
            0 0 EXIT
        THEN
        \ extract key name and compare
        2DUP JSON-GET-STRING         ( oaddr olen kstr klen )
        _JK-KA @ _JK-KL @ _JSON-STR=
        IF
            \ found it — skip past the key string and colon
            JSON-SKIP-STRING         \ skip "key"
            JSON-SKIP-WS
            OVER C@ 58 = IF 1 /STRING THEN   \ skip :
            JSON-SKIP-WS
            EXIT
        THEN
        \ not this key — skip the whole key:value pair
        JSON-SKIP-KV
        JSON-SKIP-WS
    REPEAT
    2DROP
    JSON-E-NOT-FOUND JSON-FAIL
    0 0 ;

\ JSON-KEY? ( addr len key-addr key-len -- val-addr val-len flag )
\   Like JSON-KEY but returns a flag instead of failing.
\   flag = -1 on success, 0 on not-found.
VARIABLE _JK-SAVE-ABORT
: JSON-KEY?  ( addr len kaddr klen -- vaddr vlen flag )
    JSON-ABORT-ON-ERROR @ _JK-SAVE-ABORT !
    JSON-CLEAR-ERR
    0 JSON-ABORT-ON-ERROR !
    JSON-KEY
    _JK-SAVE-ABORT @ JSON-ABORT-ON-ERROR !
    JSON-OK? DUP 0= IF >R 2DROP 0 0 R> THEN ;

\ JSON-HAS? ( addr len key-addr key-len -- flag )
\   Does this object contain the key?  Does not move cursor.
VARIABLE _JH-SAVE-ABORT
: JSON-HAS?  ( addr len kaddr klen -- flag )
    JSON-ABORT-ON-ERROR @ _JH-SAVE-ABORT !
    2>R 2DUP 2R>
    JSON-CLEAR-ERR
    0 JSON-ABORT-ON-ERROR !
    JSON-KEY
    _JH-SAVE-ABORT @ JSON-ABORT-ON-ERROR !
    JSON-OK?
    >R 2DROP 2DROP R> ;

\ =====================================================================
\  Layer 4 — Array Navigation
\ =====================================================================
\
\  Uses JSON-ENTER from Layer 3 to enter arrays.

\ JSON-NEXT ( addr len -- addr' len' flag )
\   Advance to the next element in an array or object.
\   Skips the current value, then skips comma + whitespace.
\   Returns flag = -1 if another element exists, 0 at end (] or }).
: JSON-NEXT  ( addr len -- addr' len' flag )
    JSON-SKIP-VALUE
    JSON-SKIP-WS
    DUP 0> 0= IF 0 EXIT THEN
    OVER C@ 93 = IF 0 EXIT THEN          \ ]
    OVER C@ 125 = IF 0 EXIT THEN         \ }
    OVER C@ 44 = IF 1 /STRING THEN       \ skip ,
    JSON-SKIP-WS
    DUP 0> 0= IF 0 EXIT THEN
    OVER C@ 93 = IF 0 EXIT THEN          \ ] after comma
    OVER C@ 125 = IF 0 EXIT THEN         \ } after comma
    -1 ;

\ JSON-NEXT-VALUE ( addr len -- addr' len' )
\   Like JSON-NEXT but unconditional — skip the current value and
\   advance to the next element, discarding the end-of-collection flag.
\   Useful when the caller knows more elements exist (e.g. parsing a
\   fixed-layout array sequentially).
: JSON-NEXT-VALUE  ( addr len -- addr' len' )
    JSON-NEXT DROP ;

\ JSON-NTH ( addr len n -- addr' len' )
\   Jump to the nth element (0-based) in an array.
\   Cursor must be inside the array (past [).
: JSON-NTH  ( addr len n -- addr' len' )
    DUP 0= IF DROP EXIT THEN        \ 0th element: already there
    0 DO
        JSON-SKIP-VALUE
        JSON-SKIP-WS
        DUP 0> 0= IF
            JSON-E-NOT-FOUND JSON-FAIL UNLOOP EXIT
        THEN
        OVER C@ 93 = IF
            JSON-E-NOT-FOUND JSON-FAIL UNLOOP EXIT
        THEN
        OVER C@ 44 = IF 1 /STRING THEN
        JSON-SKIP-WS
    LOOP ;

\ JSON-COUNT ( addr len -- n )
\   Count elements in an array or object.
\   Cursor must be inside (past [ or {).  Scans without consuming.
: JSON-COUNT  ( addr len -- n )
    0 >R
    JSON-SKIP-WS
    DUP 0> 0= IF 2DROP R> EXIT THEN
    OVER C@ 93 = IF 2DROP R> EXIT THEN    \ empty array
    OVER C@ 125 = IF 2DROP R> EXIT THEN   \ empty object
    R> 1+ >R                              \ count first element
    BEGIN
        JSON-SKIP-VALUE
        JSON-SKIP-WS
        DUP 0> IF
            OVER C@ 44 = IF
                1 /STRING JSON-SKIP-WS
                R> 1+ >R
                -1
            ELSE 0 THEN
        ELSE 0 THEN
    0= UNTIL
    2DROP R> ;

\ =====================================================================
\  Layer 5 — Path Access
\ =====================================================================
\
\  Navigate deep structures with dot-separated key paths.
\  e.g. S" post.author.handle" JSON-PATH

\ _JSON-FIND-DOT ( addr len -- offset | -1 )
\   Find the first '.' (46) in a string.  Returns offset or -1.
: _JSON-FIND-DOT  ( addr len -- offset )
    0 ?DO
        DUP I + C@ 46 = IF DROP I UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

\ JSON-PATH ( addr len path-addr path-len -- addr' len' )
\   Navigate a dot-separated path.  Each segment is a key name.
\   Enters objects automatically.
\   Example: S" user.name" JSON-PATH
\   is equivalent to: JSON-ENTER S" user" JSON-KEY JSON-ENTER S" name" JSON-KEY
VARIABLE _JP-PA
VARIABLE _JP-PL

: JSON-PATH  ( addr len paddr plen -- addr' len' )
    _JP-PL ! _JP-PA !
    BEGIN
        _JP-PL @ 0>
    WHILE
        \ Enter the current object
        JSON-ENTER
        JSON-OK? 0= IF EXIT THEN
        \ Find dot in remaining path
        _JP-PA @ _JP-PL @ _JSON-FIND-DOT
        DUP -1 = IF
            \ no dot — last segment
            DROP
            _JP-PA @ _JP-PL @ JSON-KEY
            EXIT
        THEN
        \ dot found at offset — extract segment before dot
        >R
        _JP-PA @ R@ JSON-KEY         \ look up this segment
        JSON-OK? 0= IF R> DROP EXIT THEN
        \ advance path past the dot
        _JP-PA @ R@ 1+ + _JP-PA !
        _JP-PL @ R> 1+ - _JP-PL !
    REPEAT ;

\ JSON-PATH? ( addr len path-addr path-len -- addr' len' flag )
\   Like JSON-PATH but returns flag instead of failing.
VARIABLE _JPQ-SAVE-ABORT
: JSON-PATH?  ( addr len paddr plen -- addr' len' flag )
    JSON-ABORT-ON-ERROR @ _JPQ-SAVE-ABORT !
    JSON-CLEAR-ERR
    0 JSON-ABORT-ON-ERROR !
    JSON-PATH
    _JPQ-SAVE-ABORT @ JSON-ABORT-ON-ERROR !
    JSON-OK? DUP 0= IF >R 2DROP 0 0 R> THEN ;

\ =====================================================================
\  Layer 6 — Iteration
\ =====================================================================
\
\  Structured iteration over object key-value pairs.
\  Array iteration uses JSON-ENTER + JSON-NEXT from Layers 3-4.

\ JSON-EACH-KEY ( addr len -- addr' len' key-addr key-len flag )
\   Iterate over object entries.  Call after JSON-ENTER on an object.
\   On each call:
\     - If at a "key":value pair, extracts key name, leaves cursor
\       at the value, and returns flag = -1.
\     - At } or empty, returns flag = 0 (and dummy key 0 0).
\   After processing the value, caller must call JSON-SKIP-VALUE
\   (or JSON-NEXT) to advance past the value before calling again.
\
\   Typical usage:
\     my-json JSON-ENTER
\     BEGIN JSON-EACH-KEY WHILE
\       2SWAP                      ( key-addr key-len val-addr val-len )
\       ... process key and value ...
\       JSON-SKIP-VALUE            ( advance past value )
\       JSON-SKIP-WS
\     REPEAT 2DROP
: JSON-EACH-KEY  ( addr len -- addr' len' key-addr key-len flag )
    JSON-SKIP-WS
    DUP 0> 0= IF 0 0 0 EXIT THEN
    OVER C@ 125 = IF 0 0 0 EXIT THEN    \ } — end of object
    OVER C@ 93  = IF 0 0 0 EXIT THEN    \ ] — shouldn't happen, but safe
    \ skip comma if present
    OVER C@ 44 = IF 1 /STRING JSON-SKIP-WS THEN
    OVER C@ 125 = IF 0 0 0 EXIT THEN    \ } after comma (trailing comma)
    \ expect a key string
    OVER C@ 34 <> IF
        JSON-E-UNEXPECTED JSON-FAIL
        0 0 0 EXIT
    THEN
    \ extract key name
    2DUP JSON-GET-STRING             ( obj-a obj-l key-a key-l )
    2>R                              \ save key on rstack
    \ skip past the key string and colon
    JSON-SKIP-STRING
    JSON-SKIP-WS
    OVER C@ 58 = IF 1 /STRING THEN  \ skip :
    JSON-SKIP-WS
    2R> -1 ;

\ JSON-VALUE-SPAN ( value-a value-u -- value-a span-u )
\   Return the exact span of the value at the cursor. The document must have
\   passed JSON-VALID? before callers use this navigation helper.
VARIABLE _JFV-A
VARIABLE _JFV-U

: JSON-VALUE-SPAN  ( value-a value-u -- value-a span-u )
    _JFV-U ! _JFV-A !
    _JFV-A @ _JFV-U @ JSON-SKIP-VALUE DROP _JFV-A @ -
    _JFV-A @ SWAP ;

\ JSON-FIELD ( object-a object-u key-a key-u
\              -- value-a value-u found ior )
\   Exact, duplicate-aware lookup in a validated object. JSON object names
\   are unescaped before comparison, so escaped spellings cannot evade the
\   duplicate check. Returned value spans borrow the input document.
256 CONSTANT JSON-FIELD-MAX-KEY

VARIABLE _JFL-TARGET-A
VARIABLE _JFL-TARGET-U
VARIABLE _JFL-CUR-A
VARIABLE _JFL-CUR-U
VARIABLE _JFL-KEY-A
VARIABLE _JFL-KEY-U
VARIABLE _JFL-FOUND-A
VARIABLE _JFL-FOUND-U
VARIABLE _JFL-COUNT
VARIABLE _JFL-IOR
CREATE _JFL-KEY-BUF JSON-FIELD-MAX-KEY ALLOT

: _JSON-FIELD-MATCH?  ( -- flag )
    _JFL-KEY-U @ _JFL-TARGET-U @ 6 * > IF 0 EXIT THEN
    _JFL-KEY-A @ _JFL-KEY-U @ _JFL-KEY-BUF JSON-FIELD-MAX-KEY
    JSON-UNESCAPE
    JSON-OK? 0= IF DROP JSON-E-UNEXPECTED _JFL-IOR ! 0 EXIT THEN
    _JFL-KEY-BUF SWAP
    _JFL-TARGET-A @ _JFL-TARGET-U @ STR-STR= ;

: JSON-FIELD  ( object-a object-u key-a key-u -- value-a value-u found ior )
    _JFL-TARGET-U ! _JFL-TARGET-A !
    _JFL-TARGET-U @ JSON-FIELD-MAX-KEY > IF
        2DROP 0 0 0 JSON-E-OVERFLOW EXIT
    THEN
    2DUP JSON-OBJECT? 0= IF 2DROP 0 0 0 JSON-E-WRONG-TYPE EXIT THEN
    JSON-ENTER _JFL-CUR-U ! _JFL-CUR-A !
    0 _JFL-COUNT ! 0 _JFL-IOR !
    BEGIN
        _JFL-CUR-A @ _JFL-CUR-U @ JSON-EACH-KEY
        IF
            _JFL-KEY-U ! _JFL-KEY-A ! _JFL-CUR-U ! _JFL-CUR-A !
            _JSON-FIELD-MATCH? IF
                _JFL-COUNT @ IF JSON-E-DUPLICATE _JFL-IOR ! THEN
                _JFL-CUR-A @ _JFL-CUR-U @ JSON-VALUE-SPAN
                _JFL-FOUND-U ! _JFL-FOUND-A !
                1 _JFL-COUNT +!
            THEN
            _JFL-CUR-A @ _JFL-CUR-U @ JSON-NEXT DROP
            _JFL-CUR-U ! _JFL-CUR-A !
        ELSE
            2DROP 2DROP
            _JFL-IOR @ IF 0 0 0 _JFL-IOR @ EXIT THEN
            _JFL-COUNT @ IF
                _JFL-FOUND-A @ _JFL-FOUND-U @ -1 0
            ELSE
                0 0 0 0
            THEN
            EXIT
        THEN
    AGAIN ;

\ =====================================================================
\  Layer 7 — Comparison & Matching
\ =====================================================================
\
\  Compare JSON values without extracting to separate buffers.

\ JSON-STRING= ( addr len str-addr str-len -- flag )
\   Is the JSON string value equal to the given Forth string?
\   Compares raw (un-escaped) inner bytes.
: JSON-STRING=  ( addr len saddr slen -- flag )
    2>R
    JSON-GET-STRING                  ( got-addr got-len  R: saddr slen )
    2R> _JSON-STR= ;

\ JSON-NUMBER= ( addr len n -- flag )
\   Is the JSON number value equal to n?
: JSON-NUMBER=  ( addr len n -- flag )
    >R JSON-GET-NUMBER R> = ;

\ =====================================================================
\  Layer 8 — JSON Builder
\ =====================================================================
\
\  Build JSON text with automatic comma insertion.
\  Output is vectored: set JSON-EMIT-XT and JSON-TYPE-XT to
\  redirect output (e.g. to a buffer, UART, pipe).
\
\  Comma-state stack tracks nesting depth.  Each level records
\  whether a comma is needed before the next value.

\ ── Vectored output ──────────────────────────────────────────────────
\  Default output words: EMIT and TYPE from the Forth system.
\  Users can redirect by storing an XT into these variables.
VARIABLE JSON-EMIT-XT              \ ( char -- )
VARIABLE JSON-TYPE-XT              \ ( addr len -- )

: _JSON-DEFAULT-EMIT  EMIT ;
: _JSON-DEFAULT-TYPE  TYPE ;

' _JSON-DEFAULT-EMIT JSON-EMIT-XT !
' _JSON-DEFAULT-TYPE JSON-TYPE-XT !

: JSON-EMIT  ( c -- )   JSON-EMIT-XT @ EXECUTE ;
: JSON-TYPE  ( a u -- ) JSON-TYPE-XT @ EXECUTE ;

\ ── Buffer-based output target ───────────────────────────────────────
\  JSON-SET-OUTPUT ( addr max -- )
\    Direct builder output into a user-provided buffer.
\  JSON-OUTPUT-RESULT ( -- addr len )
\    Return what was written so far.
\  JSON-OUTPUT-RESET  ( -- )
\    Reset write position to 0.
\  JSON-OUTPUT-NEED ( -- u )
\    The bytes the output needed, kept or not: a buffer this large holds
\    an output that did not fit.  0 0 JSON-SET-OUTPUT measures only.

VARIABLE _JB-BUF                   \ buffer base address
VARIABLE _JB-MAX                   \ buffer capacity
VARIABLE _JB-POS                   \ current write position
VARIABLE _JB-OVERFLOW              \ output exceeded caller capacity
VARIABLE _JB-SPILL                 \ bytes past the capacity, counted only

: _JB-EMIT  ( c -- )
    _JB-POS @  _JB-MAX @  < IF
        _JB-BUF @ _JB-POS @ + C!
        1 _JB-POS +!
    ELSE
        DROP -1 _JB-OVERFLOW ! 1 _JB-SPILL +!
    THEN ;

: _JB-TYPE  ( addr len -- )
    0 ?DO
        DUP I + C@ _JB-EMIT
    LOOP DROP ;

: JSON-SET-OUTPUT  ( addr max -- )
    _JB-MAX ! _JB-BUF !  0 _JB-POS ! 0 _JB-OVERFLOW ! 0 _JB-SPILL !
    ['] _JB-EMIT JSON-EMIT-XT !
    ['] _JB-TYPE JSON-TYPE-XT ! ;

: JSON-OUTPUT-RESULT  ( -- addr len )
    _JB-BUF @ _JB-POS @ ;

: JSON-OUTPUT-RESET  ( -- )
    0 _JB-POS ! 0 _JB-OVERFLOW ! 0 _JB-SPILL ! ;

: JSON-OUTPUT-OK?  ( -- flag )
    _JB-OVERFLOW @ 0= ;

: JSON-OUTPUT-NEED  ( -- u )
    _JB-POS @ _JB-SPILL @ + ;

\ ── Comma-state stack ────────────────────────────────────────────────
\  Each nesting level has a flag: 0 = no comma needed, 1 = need comma.
\ Typed values add a tag array around every native container, so their legal
\ builder nesting is deeper than the reader's document limit.
64 CONSTANT JSON-BUILDER-MAX-DEPTH
CREATE _JC-STACK JSON-BUILDER-MAX-DEPTH ALLOT
VARIABLE _JC-DEPTH

: _JC-RESET  0 _JC-DEPTH ! ;
_JC-RESET

: _JC-PUSH  ( -- )
    _JC-DEPTH @ JSON-BUILDER-MAX-DEPTH < IF
        0 _JC-STACK _JC-DEPTH @ + C!
        1 _JC-DEPTH +!
    ELSE
        -1 _JB-OVERFLOW !
    THEN ;

: _JC-POP  ( -- )
    _JC-DEPTH @ 0> IF  -1 _JC-DEPTH +!  THEN ;

: _JC-NEED?  ( -- flag )
    _JC-DEPTH @ 0> IF
        _JC-STACK _JC-DEPTH @ 1- + C@
    ELSE 0 THEN ;

: _JC-MARK  ( -- )
    _JC-DEPTH @ 0> IF
        1 _JC-STACK _JC-DEPTH @ 1- + C!
    THEN ;

: _JC-COMMA  ( -- )
    _JC-NEED? IF 44 JSON-EMIT THEN
    _JC-MARK ;

\ ── Structural tokens ───────────────────────────────────────────────

: JSON-{  ( -- )
    _JC-COMMA
    123 JSON-EMIT                    \ {
    _JC-PUSH ;

: JSON-}  ( -- )
    _JC-POP
    125 JSON-EMIT ;                  \ }

: JSON-[  ( -- )
    _JC-COMMA
    91 JSON-EMIT                     \ [
    _JC-PUSH ;

: JSON-]  ( -- )
    _JC-POP
    93 JSON-EMIT ;                   \ ]

\ ── Key ──────────────────────────────────────────────────────────────

: _JSON-QUOTED  ( addr len -- )
    34 JSON-EMIT                     \ "
    JSON-TYPE
    34 JSON-EMIT ;                   \ "

: JSON-KEY:  ( addr len -- )
    _JC-COMMA
    _JSON-QUOTED
    58 JSON-EMIT                     \ :
    \ Reset comma flag so value is not preceded by comma
    _JC-DEPTH @ 0> IF
        0 _JC-STACK _JC-DEPTH @ 1- + C!
    THEN ;

\ ── Scalar values ───────────────────────────────────────────────────

: JSON-STR  ( addr len -- )
    _JC-COMMA  _JSON-QUOTED ;

: JSON-NULL  ( -- )
    _JC-COMMA  S" null" JSON-TYPE ;

: JSON-TRUE  ( -- )
    _JC-COMMA  S" true" JSON-TYPE ;

: JSON-FALSE  ( -- )
    _JC-COMMA  S" false" JSON-TYPE ;

: JSON-BOOL  ( flag -- )
    IF JSON-TRUE ELSE JSON-FALSE THEN ;

\ Emit a caller-validated JSON value without adding quotes.
: JSON-RAW  ( addr len -- )
    _JC-COMMA JSON-TYPE ;

\ ── Number output ────────────────────────────────────────────────────
\  Print a signed integer as decimal text.

VARIABLE _JN-NEG
CREATE _JN-BUF 24 ALLOT             \ enough for 64-bit decimal

: JSON-NUM  ( n -- )
    _JC-COMMA
    DUP 0x8000000000000000 = IF
        DROP S" -9223372036854775808" JSON-TYPE EXIT
    THEN
    DUP 0< IF
        45 JSON-EMIT                 \ -
        NEGATE
    THEN
    DUP 0= IF
        DROP 48 JSON-EMIT           \ 0
        EXIT
    THEN
    \ Build digits right-to-left in _JN-BUF.
    \ Loop invariant: ( n ptr ) where ptr moves leftward from end.
    _JN-BUF 24 +                     \ ptr starts past end
    SWAP                             ( ptr n )
    BEGIN
        DUP 0>
    WHILE
        10 /MOD                      ( ptr rem quot )
        SWAP 48 +                    ( ptr quot digit )
        ROT 1-                       ( quot digit ptr-1 )
        DUP >R C!                    ( quot  R: ptr-1 )
        R>                           ( quot ptr-1 )
        SWAP                         ( ptr-1 quot )
    REPEAT
    DROP                             ( ptr' )
    _JN-BUF 24 + OVER -             ( ptr' len )
    JSON-TYPE ;

\ ── Convenience: key-value pairs ────────────────────────────────────

: JSON-KV-STR   ( kaddr klen vaddr vlen -- )
    2SWAP JSON-KEY: JSON-STR ;

: JSON-KV-NUM   ( kaddr klen n -- )
    >R JSON-KEY: R> JSON-NUM ;

: JSON-KV-BOOL  ( kaddr klen flag -- )
    >R JSON-KEY: R> JSON-BOOL ;

: JSON-KV-NULL  ( kaddr klen -- )
    JSON-KEY: JSON-NULL ;

: JSON-KV-RAW  ( kaddr klen vaddr vlen -- )
    2SWAP JSON-KEY: JSON-RAW ;

\ ── Reset builder state ─────────────────────────────────────────────

: JSON-BUILD-RESET  ( -- )
    _JC-RESET
    ['] _JSON-DEFAULT-EMIT JSON-EMIT-XT !
    ['] _JSON-DEFAULT-TYPE JSON-TYPE-XT ! ;

\ =====================================================================
\  Layer 9 — Type Guards & Escaped String Output
\ =====================================================================
\
\  Assertion words that verify the JSON cursor points at the
\  expected type, calling JSON-FAIL if not.  Preserves the cursor
\  on success; on failure sets JSON-ERR and returns cursor unchanged.

: JSON-EXPECT-STRING  ( addr len -- addr len )
    2DUP JSON-STRING? 0= IF
        JSON-E-WRONG-TYPE JSON-FAIL
    THEN ;

: JSON-EXPECT-NUMBER  ( addr len -- addr len )
    2DUP JSON-NUMBER? 0= IF
        JSON-E-WRONG-TYPE JSON-FAIL
    THEN ;

: JSON-EXPECT-OBJECT  ( addr len -- addr len )
    2DUP JSON-OBJECT? 0= IF
        JSON-E-WRONG-TYPE JSON-FAIL
    THEN ;

: JSON-EXPECT-ARRAY  ( addr len -- addr len )
    2DUP JSON-ARRAY? 0= IF
        JSON-E-WRONG-TYPE JSON-FAIL
    THEN ;

: JSON-EXPECT-BOOL  ( addr len -- addr len )
    2DUP JSON-BOOL? 0= IF
        JSON-E-WRONG-TYPE JSON-FAIL
    THEN ;

: JSON-EXPECT-NULL  ( addr len -- addr len )
    2DUP JSON-NULL? 0= IF
        JSON-E-WRONG-TYPE JSON-FAIL
    THEN ;

\ ── Escaped string output for builder ────────────────────────────────
\  JSON-ESTR ( addr len -- )
\    Emit a JSON string value with proper escaping of special chars.
\    Handles: " → \"  \ → \\  newline → \n  return → \r  tab → \t
\    backspace → \b  formfeed → \f
\  Use instead of JSON-STR when the string may contain special chars.

: _JSON-HEX-CHAR  ( nibble -- char )
    15 AND DUP 10 < IF 48 + ELSE 55 + THEN ;

: _JSON-ESCAPED-QUOTED  ( addr len -- )
    34 JSON-EMIT                     \ opening "
    0 ?DO
        DUP I + C@
        DUP 34 = IF                  \ "
            DROP 92 JSON-EMIT 34 JSON-EMIT
        ELSE DUP 92 = IF             \ backslash
            DROP 92 JSON-EMIT 92 JSON-EMIT
        ELSE DUP 10 = IF             \ newline
            DROP 92 JSON-EMIT 110 JSON-EMIT
        ELSE DUP 13 = IF             \ return
            DROP 92 JSON-EMIT 114 JSON-EMIT
        ELSE DUP  9 = IF             \ tab
            DROP 92 JSON-EMIT 116 JSON-EMIT
        ELSE DUP  8 = IF             \ backspace
            DROP 92 JSON-EMIT 98 JSON-EMIT
        ELSE DUP 12 = IF             \ formfeed
            DROP 92 JSON-EMIT 102 JSON-EMIT
        ELSE DUP 32 < IF              \ remaining control bytes -> \u00XX
            92 JSON-EMIT 117 JSON-EMIT
            48 JSON-EMIT 48 JSON-EMIT
            DUP 4 RSHIFT _JSON-HEX-CHAR JSON-EMIT
            _JSON-HEX-CHAR JSON-EMIT
        ELSE
            JSON-EMIT
        THEN THEN THEN THEN THEN THEN THEN THEN
    LOOP
    DROP
    34 JSON-EMIT ;                   \ closing "

\ The bytes JSON-ESTR writes for ADDR LEN, its quotes included.
: JSON-ESTR-LEN  ( addr len -- n )
    2 -ROT 0 ?DO                       ( n addr )
        DUP I + C@
        DUP 34 = OVER 92 = OR OVER 10 = OR OVER 13 = OR
        OVER 9 = OR OVER 8 = OR OVER 12 = OR IF
            DROP SWAP 2 + SWAP
        ELSE 32 < IF
            SWAP 6 + SWAP
        ELSE
            SWAP 1+ SWAP
        THEN THEN
    LOOP
    DROP ;

: JSON-ESTR  ( addr len -- )
    _JC-COMMA _JSON-ESCAPED-QUOTED ;

\ Escape dynamic keys. JSON-KEY: remains the fast path for safe literals.
: JSON-EKEY:  ( addr len -- )
    _JC-COMMA
    _JSON-ESCAPED-QUOTED
    58 JSON-EMIT
    _JC-DEPTH @ 0> IF
        0 _JC-STACK _JC-DEPTH @ 1- + C!
    THEN ;

\ JSON-KV-ESTR  ( kaddr klen vaddr vlen -- )
\   Key-value convenience with escaped string value.
: JSON-KV-ESTR  ( kaddr klen vaddr vlen -- )
    2SWAP JSON-KEY: JSON-ESTR ;

\ ── builder transaction guard ───────────────────────────────────────
\ JSON's streaming builder is process-global.  Individual public builder
\ words take this recursive guard, and compound encoders can hold it across
\ a complete reset/output/emit/result transaction with JSON-WITH-BUILDER.
\ This boundary is always present: production callers must not depend on the
\ optional GUARDED flag merely to keep builder output coherent.
GUARD _json-builder-guard

' JSON-EMIT       CONSTANT _json-builder-emit-xt
' JSON-TYPE       CONSTANT _json-builder-type-xt
' JSON-SET-OUTPUT CONSTANT _json-builder-set-output-xt
' JSON-OUTPUT-RESULT CONSTANT _json-builder-output-result-xt
' JSON-OUTPUT-RESET CONSTANT _json-builder-output-reset-xt
' JSON-OUTPUT-OK? CONSTANT _json-builder-output-ok-q-xt
' JSON-OUTPUT-NEED CONSTANT _json-builder-output-need-xt
' JSON-{          CONSTANT _json-builder-ob-xt
' JSON-}          CONSTANT _json-builder-cb-xt
' JSON-[          CONSTANT _json-builder-os-xt
' JSON-]          CONSTANT _json-builder-cs-xt
' JSON-KEY:       CONSTANT _json-builder-key-c-xt
' JSON-STR        CONSTANT _json-builder-str-xt
' JSON-NULL       CONSTANT _json-builder-null-xt
' JSON-TRUE       CONSTANT _json-builder-true-xt
' JSON-FALSE      CONSTANT _json-builder-false-xt
' JSON-BOOL       CONSTANT _json-builder-bool-xt
' JSON-RAW        CONSTANT _json-builder-raw-xt
' JSON-NUM        CONSTANT _json-builder-num-xt
' JSON-KV-STR     CONSTANT _json-builder-kv-str-xt
' JSON-KV-NUM     CONSTANT _json-builder-kv-num-xt
' JSON-KV-BOOL    CONSTANT _json-builder-kv-bool-xt
' JSON-KV-NULL    CONSTANT _json-builder-kv-null-xt
' JSON-KV-RAW     CONSTANT _json-builder-kv-raw-xt
' JSON-BUILD-RESET CONSTANT _json-builder-reset-xt
' JSON-ESTR       CONSTANT _json-builder-estr-xt
' JSON-EKEY:      CONSTANT _json-builder-ekey-c-xt
' JSON-KV-ESTR    CONSTANT _json-builder-kv-estr-xt

: JSON-WITH-BUILDER  ( ... xt -- ... )
    _json-builder-guard WITH-GUARD ;

: JSON-EMIT       _json-builder-emit-xt JSON-WITH-BUILDER ;
: JSON-TYPE       _json-builder-type-xt JSON-WITH-BUILDER ;
: JSON-SET-OUTPUT _json-builder-set-output-xt JSON-WITH-BUILDER ;
: JSON-OUTPUT-RESULT _json-builder-output-result-xt JSON-WITH-BUILDER ;
: JSON-OUTPUT-RESET _json-builder-output-reset-xt JSON-WITH-BUILDER ;
: JSON-OUTPUT-OK? _json-builder-output-ok-q-xt JSON-WITH-BUILDER ;
: JSON-OUTPUT-NEED _json-builder-output-need-xt JSON-WITH-BUILDER ;
: JSON-{          _json-builder-ob-xt JSON-WITH-BUILDER ;
: JSON-}          _json-builder-cb-xt JSON-WITH-BUILDER ;
: JSON-[          _json-builder-os-xt JSON-WITH-BUILDER ;
: JSON-]          _json-builder-cs-xt JSON-WITH-BUILDER ;
: JSON-KEY:       _json-builder-key-c-xt JSON-WITH-BUILDER ;
: JSON-STR        _json-builder-str-xt JSON-WITH-BUILDER ;
: JSON-NULL       _json-builder-null-xt JSON-WITH-BUILDER ;
: JSON-TRUE       _json-builder-true-xt JSON-WITH-BUILDER ;
: JSON-FALSE      _json-builder-false-xt JSON-WITH-BUILDER ;
: JSON-BOOL       _json-builder-bool-xt JSON-WITH-BUILDER ;
: JSON-RAW        _json-builder-raw-xt JSON-WITH-BUILDER ;
: JSON-NUM        _json-builder-num-xt JSON-WITH-BUILDER ;
: JSON-KV-STR     _json-builder-kv-str-xt JSON-WITH-BUILDER ;
: JSON-KV-NUM     _json-builder-kv-num-xt JSON-WITH-BUILDER ;
: JSON-KV-BOOL    _json-builder-kv-bool-xt JSON-WITH-BUILDER ;
: JSON-KV-NULL    _json-builder-kv-null-xt JSON-WITH-BUILDER ;
: JSON-KV-RAW     _json-builder-kv-raw-xt JSON-WITH-BUILDER ;
: JSON-BUILD-RESET _json-builder-reset-xt JSON-WITH-BUILDER ;
: JSON-ESTR       _json-builder-estr-xt JSON-WITH-BUILDER ;
: JSON-EKEY:      _json-builder-ekey-c-xt JSON-WITH-BUILDER ;
: JSON-KV-ESTR    _json-builder-kv-estr-xt JSON-WITH-BUILDER ;

\ ── guard ────────────────────────────────────────────────
[DEFINED] GUARDED [IF] GUARDED [IF]
GUARD _json-guard

' JSON-FAIL       CONSTANT _json-fail-xt
' JSON-OK?        CONSTANT _json-ok-q-xt
' JSON-CLEAR-ERR  CONSTANT _json-clear-err-xt
' JSON-VALID-LIMIT? CONSTANT _json-valid-limit-q-xt
' JSON-VALID?     CONSTANT _json-valid-q-xt
' JSON-SKIP-WS    CONSTANT _json-skip-ws-xt
' JSON-SKIP-STRING CONSTANT _json-skip-string-xt
' JSON-SKIP-VALUE CONSTANT _json-skip-value-xt
' JSON-SKIP-KV    CONSTANT _json-skip-kv-xt
' JSON-TYPE?      CONSTANT _json-type-q-xt
' JSON-STRING?    CONSTANT _json-string-q-xt
' JSON-NUMBER?    CONSTANT _json-number-q-xt
' JSON-OBJECT?    CONSTANT _json-object-q-xt
' JSON-ARRAY?     CONSTANT _json-array-q-xt
' JSON-BOOL?      CONSTANT _json-bool-q-xt
' JSON-NULL?      CONSTANT _json-null-q-xt
' JSON-GET-STRING CONSTANT _json-get-string-xt
' JSON-UNESCAPE   CONSTANT _json-unescape-xt
' JSON-UNESCAPE-CHECKED CONSTANT _json-unescape-checked-xt
' JSON-GET-NUMBER CONSTANT _json-get-number-xt
' JSON-GET-BOOL   CONSTANT _json-get-bool-xt
' JSON-ENTER      CONSTANT _json-enter-xt
' JSON-KEY        CONSTANT _json-key-xt
' JSON-KEY?       CONSTANT _json-key-q-xt
' JSON-HAS?       CONSTANT _json-has-q-xt
' JSON-NEXT       CONSTANT _json-next-xt
' JSON-NEXT-VALUE CONSTANT _json-next-value-xt
' JSON-NTH        CONSTANT _json-nth-xt
' JSON-COUNT      CONSTANT _json-count-xt
' JSON-PATH       CONSTANT _json-path-xt
' JSON-PATH?      CONSTANT _json-path-q-xt
' JSON-EACH-KEY   CONSTANT _json-each-key-xt
' JSON-VALUE-SPAN CONSTANT _json-value-span-xt
' JSON-FIELD      CONSTANT _json-field-xt
' JSON-STRING=    CONSTANT _json-string=-xt
' JSON-NUMBER=    CONSTANT _json-number=-xt
' JSON-EXPECT-STRING CONSTANT _json-expect-string-xt
' JSON-EXPECT-NUMBER CONSTANT _json-expect-number-xt
' JSON-EXPECT-OBJECT CONSTANT _json-expect-object-xt
' JSON-EXPECT-ARRAY CONSTANT _json-expect-array-xt
' JSON-EXPECT-BOOL CONSTANT _json-expect-bool-xt
' JSON-EXPECT-NULL CONSTANT _json-expect-null-xt

: JSON-FAIL       _json-fail-xt _json-guard WITH-GUARD ;
: JSON-OK?        _json-ok-q-xt _json-guard WITH-GUARD ;
: JSON-CLEAR-ERR  _json-clear-err-xt _json-guard WITH-GUARD ;
: JSON-VALID-LIMIT? _json-valid-limit-q-xt _json-guard WITH-GUARD ;
: JSON-VALID?     _json-valid-q-xt _json-guard WITH-GUARD ;
: JSON-SKIP-WS    _json-skip-ws-xt _json-guard WITH-GUARD ;
: JSON-SKIP-STRING _json-skip-string-xt _json-guard WITH-GUARD ;
: JSON-SKIP-VALUE _json-skip-value-xt _json-guard WITH-GUARD ;
: JSON-SKIP-KV    _json-skip-kv-xt _json-guard WITH-GUARD ;
: JSON-TYPE?      _json-type-q-xt _json-guard WITH-GUARD ;
: JSON-STRING?    _json-string-q-xt _json-guard WITH-GUARD ;
: JSON-NUMBER?    _json-number-q-xt _json-guard WITH-GUARD ;
: JSON-OBJECT?    _json-object-q-xt _json-guard WITH-GUARD ;
: JSON-ARRAY?     _json-array-q-xt _json-guard WITH-GUARD ;
: JSON-BOOL?      _json-bool-q-xt _json-guard WITH-GUARD ;
: JSON-NULL?      _json-null-q-xt _json-guard WITH-GUARD ;
: JSON-GET-STRING _json-get-string-xt _json-guard WITH-GUARD ;
: JSON-UNESCAPE   _json-unescape-xt _json-guard WITH-GUARD ;
: JSON-UNESCAPE-CHECKED
    _json-unescape-checked-xt _json-guard WITH-GUARD ;
: JSON-GET-NUMBER _json-get-number-xt _json-guard WITH-GUARD ;
: JSON-GET-BOOL   _json-get-bool-xt _json-guard WITH-GUARD ;
: JSON-ENTER      _json-enter-xt _json-guard WITH-GUARD ;
: JSON-KEY        _json-key-xt _json-guard WITH-GUARD ;
: JSON-KEY?       _json-key-q-xt _json-guard WITH-GUARD ;
: JSON-HAS?       _json-has-q-xt _json-guard WITH-GUARD ;
: JSON-NEXT       _json-next-xt _json-guard WITH-GUARD ;
: JSON-NEXT-VALUE _json-next-value-xt _json-guard WITH-GUARD ;
: JSON-NTH        _json-nth-xt _json-guard WITH-GUARD ;
: JSON-COUNT      _json-count-xt _json-guard WITH-GUARD ;
: JSON-PATH       _json-path-xt _json-guard WITH-GUARD ;
: JSON-PATH?      _json-path-q-xt _json-guard WITH-GUARD ;
: JSON-EACH-KEY   _json-each-key-xt _json-guard WITH-GUARD ;
: JSON-VALUE-SPAN _json-value-span-xt _json-guard WITH-GUARD ;
: JSON-FIELD      _json-field-xt _json-guard WITH-GUARD ;
: JSON-STRING=    _json-string=-xt _json-guard WITH-GUARD ;
: JSON-NUMBER=    _json-number=-xt _json-guard WITH-GUARD ;
: JSON-EXPECT-STRING _json-expect-string-xt _json-guard WITH-GUARD ;
: JSON-EXPECT-NUMBER _json-expect-number-xt _json-guard WITH-GUARD ;
: JSON-EXPECT-OBJECT _json-expect-object-xt _json-guard WITH-GUARD ;
: JSON-EXPECT-ARRAY _json-expect-array-xt _json-guard WITH-GUARD ;
: JSON-EXPECT-BOOL _json-expect-bool-xt _json-guard WITH-GUARD ;
: JSON-EXPECT-NULL _json-expect-null-xt _json-guard WITH-GUARD ;
[THEN] [THEN]
