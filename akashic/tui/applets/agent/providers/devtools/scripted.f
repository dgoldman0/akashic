\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  scripted.f - Deterministic streaming provider for tests and demos
\ =====================================================================
\  Its replies depend only on the prompt.  A source may give the provider
\  a catalog (run-settings.f), as device-flow.f does; a turn then runs on
\  the selected model, or on the one its designation names, which the
\  catalog must offer.  Without a catalog it runs no designated turn.
\  SCRIPTED-LAST-RUN tells which model the last turn ran on.
\
\  A turn's reference is not echoed: the reply says how many bytes it
\  had and the first eight hex digits of its SHA3-256, before the prompt,
\  and SCRIPTED-LAST-REFERENCE tells the same.
\
\  After echoing the prompt, a prompt that begins "call NAME INPUT" asks
\  for the tool NAME with INPUT, the rest of the prompt, a JSON object (an
\  empty one when the prompt ends at the name), which the provider reads
\  with the schema the turn shows the tool with, as a real provider reads
\  a model's input; an input the schema refuses is said so, and a tool the
\  turn does not offer is asked for with the text as given, which the
\  gateway refuses.  A call followed by " then call NAME INPUT" asks for
\  that next tool once the first one's result comes back, in the same
\  run, and so on along the prompt; one followed by " then say TEXT"
\  goes on with TEXT as more of the reply once its result comes back,
\  and the run finishes, as a model replies after reading.  A prompt
\  that begins "tools" is told the names of the tools the turn offers.
\  Otherwise a prompt naming a "source" or a "task" asks for a tool, one
\  naming an "approval" asks for an approval, and one naming "linger"
\  keeps the run open, saying nothing more, until it is cancelled.  Any
\  other prompt completes.  An approval asked by a prompt that also names
\  "long" gives its reason a line for each of a hundred simulated
\  changes, so the review it opens is taller than a screen.
\ =====================================================================

PROVIDED akashic-agent-scripted-provider

REQUIRE ../../provider-source.f
REQUIRE ../../tool-gateway.f
REQUIRE ../../../../../interop/codecs/capability-json.f
REQUIRE ../../../../../interop/request-bus.f
REQUIRE ../../../../../interop/codecs/json-value.f
REQUIRE ../../../../../utils/string.f
REQUIRE ../../../../../math/sha3.f

0 CONSTANT _SP-IDLE
1 CONSTANT _SP-STREAMING
2 CONSTANT _SP-WAITING

\ A tool's output is written into a buffer grown to hold it, as the
\ production providers write theirs.

 0 CONSTANT _SP-STATE
 8 CONSTANT _SP-STEP
16 CONSTANT _SP-RUN-ID
24 CONSTANT _SP-PROMPT-A
32 CONSTANT _SP-PROMPT-U
40 CONSTANT _SP-SEQUENCE
48 CONSTANT _SP-PROVIDER
56 CONSTANT _SP-TURN-CONTEXT-N
64 CONSTANT _SP-MODEL           \ the last turn's model, effort and tier,
72 CONSTANT _SP-EFFORT          \ or 0
80 CONSTANT _SP-TIER
88 CONSTANT _SP-VERBOSITY
96 CONSTANT _SP-REFERENCE-U      \ the last turn's reference: its bytes,
104 CONSTANT _SP-REFERENCE-DIGEST \ and its SHA3-256
\ What the reply says before the prompt.
136 CONSTANT _SP-LEAD-U
144 CONSTANT _SP-LEAD
\ The turn's tool gateway, or 0: the tools a prompt naming them is told.
_SP-LEAD 80 + CONSTANT _SP-GATEWAY
\ A named call's input, read with the tool's schema.
_SP-GATEWAY 8 + CONSTANT _SP-ARGS
_SP-ARGS CV-SIZE + CONSTANT _SP-EVENT
\ The prompt's text from its next call on, "call NAME INPUT ...", or 0 0.
_SP-EVENT AGENT-EVENT-SIZE + CONSTANT _SP-NEXT-A
_SP-NEXT-A 8 + CONSTANT _SP-NEXT-U
_SP-NEXT-U 8 + CONSTANT SCRIPTED-PROVIDER-CONTEXT-SIZE

: _SPC.STATE      ( context -- a ) _SP-STATE + ;
: _SPC.STEP       ( context -- a ) _SP-STEP + ;
: _SPC.RUN-ID     ( context -- a ) _SP-RUN-ID + ;
: _SPC.PROMPT-A   ( context -- a ) _SP-PROMPT-A + ;
: _SPC.PROMPT-U   ( context -- a ) _SP-PROMPT-U + ;
: _SPC.SEQUENCE   ( context -- a ) _SP-SEQUENCE + ;
: _SPC.PROVIDER   ( context -- a ) _SP-PROVIDER + ;
: _SPC.TURN-CONTEXT-N ( context -- a ) _SP-TURN-CONTEXT-N + ;
: _SPC.MODEL      ( context -- a ) _SP-MODEL + ;
: _SPC.NEXT-A     ( context -- a ) _SP-NEXT-A + ;
: _SPC.NEXT-U     ( context -- a ) _SP-NEXT-U + ;
: _SPC.EFFORT     ( context -- a ) _SP-EFFORT + ;
: _SPC.TIER       ( context -- a ) _SP-TIER + ;
: _SPC.VERBOSITY  ( context -- a ) _SP-VERBOSITY + ;
: _SPC.REFERENCE-U ( context -- a ) _SP-REFERENCE-U + ;
: _SPC.REFERENCE-DIGEST ( context -- a ) _SP-REFERENCE-DIGEST + ;
: _SPC.LEAD-U     ( context -- a ) _SP-LEAD-U + ;
: _SPC.LEAD       ( context -- a ) _SP-LEAD + ;
: _SPC.GATEWAY    ( context -- a ) _SP-GATEWAY + ;
: _SPC.ARGS       ( context -- value ) _SP-ARGS + ;
: _SPC.EVENT      ( context -- event ) _SP-EVENT + ;

: SCRIPTED-LAST-CONTEXT-N  ( provider -- count )
    APROV.CONTEXT @ _SPC.TURN-CONTEXT-N @ ;

\ The model the last turn ran on, with its effort and tier (0 for none)
\ and its verbosity; all 0 when the provider has no catalog.
: SCRIPTED-LAST-RUN  ( provider -- model effort tier verbosity )
    APROV.CONTEXT @ >R
    R@ _SPC.MODEL @ R@ _SPC.EFFORT @ R@ _SPC.TIER @ R> _SPC.VERBOSITY @ ;

\ The last turn's reference: its bytes and the address of its SHA3-256,
\ all zero when it had none.
: SCRIPTED-LAST-REFERENCE  ( provider -- u digest )
    APROV.CONTEXT @ DUP _SPC.REFERENCE-U @ SWAP _SPC.REFERENCE-DIGEST ;

\ Adds text to what the reply says before the prompt.
: _SCRIPTED-LEAD+  ( a u context -- )
    >R DUP R@ _SPC.LEAD-U @ + 80 > IF 2DROP R> DROP EXIT THEN
    R@ _SPC.LEAD R@ _SPC.LEAD-U @ + SWAP DUP R> _SPC.LEAD-U +! MOVE ;

: _SCRIPTED-HEX  ( nibble -- c ) 15 AND DUP 10 < IF 48 + ELSE 87 + THEN ;

VARIABLE _SPR-C
CREATE _SPR-DIGIT 1 ALLOT

\ Adds byte X's two hex digits to what the reply says before the prompt.
: _SCRIPTED-HEX+  ( x -- )
    DUP 4 RSHIFT _SCRIPTED-HEX _SPR-DIGIT C! _SPR-DIGIT 1 _SPR-C @ _SCRIPTED-LEAD+
    _SCRIPTED-HEX _SPR-DIGIT C! _SPR-DIGIT 1 _SPR-C @ _SCRIPTED-LEAD+ ;

\ Records TURN's reference, and what the reply says before the prompt:
\ the reference's bytes and the first eight hex digits of its SHA3-256,
\ when it has one.
: _SCRIPTED-REFERENCE!  ( turn context -- )
    DUP _SPR-C ! 0 SWAP _SPC.LEAD-U !
    ATURN-REFERENCE DUP _SPR-C @ _SPC.REFERENCE-U !
    ?DUP IF
        _SPR-C @ _SPC.REFERENCE-DIGEST SHA3-256-HASH
        S" With a reference of " _SPR-C @ _SCRIPTED-LEAD+
        _SPR-C @ _SPC.REFERENCE-U @ NUM>STR _SPR-C @ _SCRIPTED-LEAD+
        S"  bytes, SHA3 " _SPR-C @ _SCRIPTED-LEAD+
        4 0 DO _SPR-C @ _SPC.REFERENCE-DIGEST I + C@ _SCRIPTED-HEX+ LOOP
        S" . " _SPR-C @ _SCRIPTED-LEAD+
    ELSE
        DROP _SPR-C @ _SPC.REFERENCE-DIGEST 32 0 FILL
    THEN
    S" You asked: " _SPR-C @ _SCRIPTED-LEAD+ ;

\ Records the model TURN runs on, with its options: the one its
\ designation names, which the provider's catalog must offer, or else
\ the selection.  2 when the catalog does not offer the designation.
: _SCRIPTED-MODEL!  ( turn context -- ior )
    >R ATURN.DESIGNATION @ ?DUP 0= IF
        R@ _SPC.PROVIDER @ APROV-RUN-SETTINGS ?DUP IF
            DUP ARSET-SELECTED-MODEL DUP R@ _SPC.MODEL !
            DUP ARMODEL-SELECTED-EFFORT R@ _SPC.EFFORT !
            ARMODEL-SELECTED-TIER R@ _SPC.TIER !
            ARSET.VERBOSITY @ R> _SPC.VERBOSITY ! 0 EXIT
        THEN
        0 R@ _SPC.MODEL ! 0 R@ _SPC.EFFORT ! 0 R@ _SPC.TIER !
        0 R> _SPC.VERBOSITY ! 0 EXIT
    THEN
    DUP R@ _SPC.PROVIDER @ APROV-RUN-SETTINGS ARSET-DESIGNATION
    IF 2DROP R> DROP 2 EXIT THEN                      ( designation model )
    DUP R@ _SPC.MODEL !
    OVER ARDES-EFFORT 2 PICK ARMODEL-FIND-EFFORT
    OVER ARMODEL-EFFORT-NTH R@ _SPC.EFFORT !
    OVER ARDES-TIER 2 PICK ARMODEL-FIND-TIER
    OVER ARMODEL-TIER-NTH R@ _SPC.TIER !
    DROP ARDES.VERBOSITY @ R> _SPC.VERBOSITY ! 0 ;

VARIABLE _SPE-KIND
VARIABLE _SPE-NA
VARIABLE _SPE-NU
VARIABLE _SPE-DA
VARIABLE _SPE-DU
VARIABLE _SPE-Q
VARIABLE _SPE-C
VARIABLE _SPP-Q
VARIABLE _SPP-C

VARIABLE _SPE-DV  \ the event's data as a value, or 0 for the text

: _SCRIPTED-POST  ( -- ior )
    _SPE-C @ _SPC.EVENT AEV-FREE
    _SPE-KIND @ _SPE-C @ _SPC.EVENT AEV.KIND !
    _SPE-C @ _SPC.RUN-ID @ _SPE-C @ _SPC.EVENT AEV.RUN-ID !
    _SPE-C @ _SPC.SEQUENCE @ _SPE-C @ _SPC.EVENT AEV.SEQUENCE !
    1 _SPE-C @ _SPC.SEQUENCE +!
    _SPE-NU @ IF
        _SPE-NA @ _SPE-NU @ _SPE-C @ _SPC.EVENT AEV.NAME CV-STRING!
        IF _SPE-C @ _SPC.EVENT AEV-FREE 1 EXIT THEN
    THEN
    _SPE-DV @ IF
        _SPE-DV @ _SPE-C @ _SPC.EVENT AEV.DATA CV-COPY
        IF _SPE-C @ _SPC.EVENT AEV-FREE 1 EXIT THEN
    ELSE _SPE-DU @ IF
        _SPE-DA @ _SPE-DU @ _SPE-C @ _SPC.EVENT AEV.DATA CV-STRING!
        IF _SPE-C @ _SPC.EVENT AEV-FREE 1 EXIT THEN
    THEN THEN
    _SPE-KIND @ AEV-TOOL-CALL = IF
        S" scripted.call" _SPE-C @ _SPC.EVENT AEV.CALL-ID CV-STRING!
        IF _SPE-C @ _SPC.EVENT AEV-FREE 1 EXIT THEN
    THEN
    _SPE-C @ _SPC.EVENT _SPE-Q @ AEQ-POST ;

: _SCRIPTED-EMIT  ( kind name-a name-u data-a data-u queue context -- ior )
    _SPE-C ! _SPE-Q ! _SPE-DU ! _SPE-DA !
    _SPE-NU ! _SPE-NA ! _SPE-KIND ! 0 _SPE-DV !
    _SCRIPTED-POST ;

\ As _SCRIPTED-EMIT, the event's data a copy of VALUE.
: _SCRIPTED-EMIT-VALUE  ( kind name-a name-u value queue context -- ior )
    _SPE-C ! _SPE-Q ! _SPE-DV ! _SPE-NU ! _SPE-NA ! _SPE-KIND !
    _SCRIPTED-POST ;

\ The long approval's reason: the reason every approval gives, then a line
\ for each simulated change.  It is built once, on first use.
100 CONSTANT _SP-LONG-CHANGES
\ The reason's 29 bytes, then a line of at most 32 for each change.
29 _SP-LONG-CHANGES 32 * + CONSTANT _SP-LONG-CAP
CREATE _SP-LONG _SP-LONG-CAP ALLOT
VARIABLE _SP-LONG-U  0 _SP-LONG-U !
: _SP-LONG+  ( a u -- )
    DUP >R _SP-LONG _SP-LONG-U @ + SWAP MOVE R> _SP-LONG-U +! ;
: _SCRIPTED-LONG-REASON  ( -- a u )
    _SP-LONG-U @ 0= IF
        S" Persist the simulated change?" _SP-LONG+
        _SP-LONG-CHANGES 1+ 1 DO
            10 _SP-LONG _SP-LONG-U @ + C! 1 _SP-LONG-U +!
            S" Simulated change " _SP-LONG+ I NUM>STR _SP-LONG+
            S"  of " _SP-LONG+ _SP-LONG-CHANGES NUM>STR _SP-LONG+
            S" ." _SP-LONG+
        LOOP
    THEN
    _SP-LONG _SP-LONG-U @ ;

: _SCRIPTED-CONNECT  ( queue context -- ior )
    _SPP-C ! _SPP-Q !
    APROV-S-READY _SPP-C @ _SPC.PROVIDER @ APROV.STATE !
    AEV-CONNECTED 0 0 S" Deterministic provider ready"
    _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT ;

: _SCRIPTED-DISCONNECT  ( queue context -- )
    _SPP-C ! _SPP-Q !
    APROV-S-OFFLINE _SPP-C @ _SPC.PROVIDER @ APROV.STATE !
    AEV-DISCONNECTED 0 0 S" Provider disconnected"
    _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT DROP ;

VARIABLE _SPS-A
VARIABLE _SPS-U
VARIABLE _SPS-T
VARIABLE _SPS-Q
VARIABLE _SPS-C

: _SCRIPTED-START  ( turn queue context -- ior )
    _SPS-C ! _SPS-Q ! _SPS-T !
    _SPS-C @ _SPC.STATE @ _SP-IDLE <> IF 1 EXIT THEN
    _SPS-T @ ATURN-VALID? 0= IF 1 EXIT THEN
    _SPS-T @ _SPS-C @ _SCRIPTED-MODEL! ?DUP IF EXIT THEN
    _SPS-T @ _SPS-C @ _SCRIPTED-REFERENCE!
    _SPS-T @ ATURN-PROMPT _SPS-U ! _SPS-A !
    _SPS-C @ _SPC.PROMPT-A @ ?DUP IF FREE THEN
    _SPS-U @ ALLOCATE DUP IF SWAP DROP EXIT THEN
    DROP DUP _SPS-C @ _SPC.PROMPT-A !
    _SPS-A @ SWAP _SPS-U @ CMOVE
    _SPS-U @ _SPS-C @ _SPC.PROMPT-U !
    _SPS-T @ ATURN.RUN-ID @ _SPS-C @ _SPC.RUN-ID !
    _SPS-T @ ATURN.CONTEXT-N @ _SPS-C @ _SPC.TURN-CONTEXT-N !
    _SPS-T @ ATURN.TOOL-GATEWAY @ _SPS-C @ _SPC.GATEWAY !
    0 _SPS-C @ _SPC.NEXT-A ! 0 _SPS-C @ _SPC.NEXT-U !
    1 _SPS-C @ _SPC.SEQUENCE !
    0 _SPS-C @ _SPC.STEP !
    _SP-STREAMING _SPS-C @ _SPC.STATE !
    AEV-RUN-STARTED 0 0 0 0 _SPS-Q @ _SPS-C @ _SCRIPTED-EMIT ;

: _SCRIPTED-CANCEL  ( run-id queue context -- ior )
    _SPP-C ! _SPP-Q !
    _SPP-C @ _SPC.RUN-ID @ <> IF 1 EXIT THEN
    _SP-IDLE _SPP-C @ _SPC.STATE !
    AEV-CANCELLED 0 0 S" Run cancelled" _SPP-Q @ _SPP-C @
    _SCRIPTED-EMIT ;

: _SCRIPTED-FINISH-MESSAGE  ( queue context -- ior )
    _SPP-C ! _SPP-Q !
    AEV-MESSAGE-DONE 0 0 0 0 _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
    ?DUP IF EXIT THEN
    AEV-RUN-DONE 0 0 0 0 _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT ;

\ A prompt "call NAME INPUT": asks for the tool NAME with INPUT, the rest
\ of the prompt, an object or an empty one when the prompt ends at the
\ name, read with the schema the turn shows the tool with.
VARIABLE _SPK-NA
VARIABLE _SPK-NU
VARIABLE _SPK-IA
VARIABLE _SPK-IU
VARIABLE _SPK-G

\ The capability the turn offers by the id NAME, or 0.
: _SCRIPTED-TOOL  ( name-a name-u context -- cap | 0 )
    _SPC.GATEWAY @ DUP _SPK-G ! 0= IF 2DROP 0 EXIT THEN
    _SPK-G @ ATOOLG-TOOL-N 0 ?DO
        I _SPK-G @ ATOOLG-TOOL-NTH ?DUP IF
            DUP CAP.ID-A @ OVER CAP.ID-U @ 4 PICK 4 PICK STR-STR= IF
                NIP NIP UNLOOP EXIT
            THEN DROP
        THEN
    LOOP
    2DROP 0 ;

\ Where TEXT holds " then call " or " then say ", whichever comes first,
\ or -1.  Both begin " then ", which the next step's text follows.
: _SPK-THEN$  ( -- a u ) S"  then call " ;
: _SPK-THEN-SAY$  ( -- a u ) S"  then say " ;
: _SPK-SAY$  ( -- a u ) S" say " ;
VARIABLE _SPK-HIT
: _SPK-THEN?  ( a u -- index | -1 )
    DUP 0 ?DO
        OVER I + OVER I -
        2DUP _SPK-THEN$ STR-STARTS? _SPK-HIT !
        _SPK-THEN-SAY$ STR-STARTS? _SPK-HIT @ OR IF 2DROP I UNLOOP EXIT THEN
    LOOP
    2DROP -1 ;

\ The call the prompt asks for now: the prompt's first, or the one its
\ last result let go on to.  A " then call" after it waits for its turn.
: _SCRIPTED-CALL  ( queue context -- ior )
    _SPP-C ! _SPP-Q !
    _SPP-C @ _SPC.NEXT-U @ IF
        _SPP-C @ _SPC.NEXT-A @ _SPP-C @ _SPC.NEXT-U @
    ELSE
        _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
    THEN
    5 /STRING
    2DUP _SPK-THEN? DUP 0< IF
        DROP 0 0
    ELSE
        >R OVER R@ + 6 + OVER R@ - 6 - ROT DROP R> -ROT
    THEN
    _SPP-C @ _SPC.NEXT-U ! _SPP-C @ _SPC.NEXT-A !
    STR-TRIM
    32 STR-SPLIT IF STR-TRIM ELSE 2DROP S" {}" THEN _SPK-IU ! _SPK-IA !
    _SPK-NU ! _SPK-NA !
    _SP-WAITING _SPP-C @ _SPC.STATE !
    _SPK-NA @ _SPK-NU @ _SPP-C @ _SCRIPTED-TOOL ?DUP 0= IF
        AEV-TOOL-CALL _SPK-NA @ _SPK-NU @ _SPK-IA @ _SPK-IU @
        _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT EXIT
    THEN
    _SPP-C @ _SPC.GATEWAY @ ATOOLG-CAP-SCHEMA
    _SPP-C @ _SPC.ARGS DUP CV-FREE CV-INIT
    _SPK-IA @ _SPK-IU @ ROT _SPP-C @ _SPC.ARGS CAPJSON-DECODE-INPUT IF
        AEV-TEXT-DELTA 0 0 S"  The tool's input does not match its schema."
        _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT ?DUP IF EXIT THEN
        _SPP-Q @ _SPP-C @ _SCRIPTED-FINISH-MESSAGE
        _SP-IDLE _SPP-C @ _SPC.STATE ! EXIT
    THEN
    AEV-TOOL-CALL _SPK-NA @ _SPK-NU @ _SPP-C @ _SPC.ARGS
    _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT-VALUE
    _SPP-C @ _SPC.ARGS CV-FREE ;

\ A prompt that begins "tools": the reply names the tools the turn
\ offers, in the gateway's order, or says it offers none.
VARIABLE _SPL-G
VARIABLE _SPL-A
VARIABLE _SPL-U

: _SPL+  ( a u -- ) DUP >R _SPL-A @ _SPL-U @ + SWAP MOVE R> _SPL-U +! ;

\ The bytes the listing of GATEWAY's tools takes at most.
: _SCRIPTED-TOOLS-SIZE  ( gateway -- u )
    18 OVER ATOOLG-TOOL-N 0 ?DO
        I 2 PICK ATOOLG-TOOL-NTH ?DUP IF CAP.ID-U @ 2 + + THEN
    LOOP NIP ;

: _SCRIPTED-TOOLS  ( queue context -- ior )
    _SPP-C ! _SPP-Q !
    0 _SPL-A !
    _SPP-C @ _SPC.GATEWAY @ DUP _SPL-G ! IF _SPL-G @ ATOOLG-TOOL-N ELSE 0 THEN
    IF
        _SPL-G @ _SCRIPTED-TOOLS-SIZE ALLOCATE IF DROP 1 EXIT THEN
        _SPL-A ! 0 _SPL-U !
        S"  Tools offered: " _SPL+
        _SPL-G @ ATOOLG-TOOL-N 0 ?DO
            I _SPL-G @ ATOOLG-TOOL-NTH ?DUP IF
                _SPL-U @ 16 > IF S" , " _SPL+ THEN
                DUP CAP.ID-A @ SWAP CAP.ID-U @ _SPL+
            THEN
        LOOP
        S" ." _SPL+
        AEV-TEXT-DELTA 0 0 _SPL-A @ _SPL-U @
    ELSE
        AEV-TEXT-DELTA 0 0 S"  Tools offered: none."
    THEN
    _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
    _SPL-A @ ?DUP IF FREE THEN
    ?DUP IF EXIT THEN
    _SPP-Q @ _SPP-C @ _SCRIPTED-FINISH-MESSAGE
    _SP-IDLE _SPP-C @ _SPC.STATE ! ;

\ A prompt that begins "tool NAME": the reply gives the description the
\ turn's gateway shows for NAME (ATOOLG-CAP-DESC), including any scope
\ bindings and allowed resource URIs, or says the tool is not offered.
: _SCRIPTED-TOOL-DESC  ( queue context -- ior )
    _SPP-C ! _SPP-Q !
    0 _SPL-A !
    _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @ 5 /STRING STR-TRIM
    _SPP-C @ _SCRIPTED-TOOL ?DUP IF
        _SPP-C @ _SPC.GATEWAY @ ATOOLG-CAP-DESC
        DUP 20 + ALLOCATE IF DROP 2DROP 1 EXIT THEN
        _SPL-A ! 0 _SPL-U !
        S"  Tool description: " _SPL+ _SPL+
        AEV-TEXT-DELTA 0 0 _SPL-A @ _SPL-U @
    ELSE
        AEV-TEXT-DELTA 0 0 S"  Tool not offered."
    THEN
    _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
    _SPL-A @ ?DUP IF FREE THEN
    ?DUP IF EXIT THEN
    _SPP-Q @ _SPP-C @ _SCRIPTED-FINISH-MESSAGE
    _SP-IDLE _SPP-C @ _SPC.STATE ! ;

: _SCRIPTED-POLL  ( queue context -- ior )
    _SPP-C ! _SPP-Q !
    _SPP-C @ _SPC.STATE @ _SP-STREAMING <> IF 0 EXIT THEN
    _SPP-C @ _SPC.STEP @ CASE
        0 OF
            AEV-TEXT-DELTA 0 0
            S" Connected through Akashic's provider-neutral runtime. "
            _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
        ENDOF
        1 OF
            AEV-TEXT-DELTA 0 0 _SPP-C @ _SPC.LEAD _SPP-C @ _SPC.LEAD-U @
            _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
        ENDOF
        2 OF
            AEV-TEXT-DELTA 0 0
            _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
            _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
        ENDOF
        3 OF
            _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
            S" call " STR-STARTSI? IF
                _SPP-Q @ _SPP-C @ _SCRIPTED-CALL
            ELSE
            _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
            S" tools" STR-STARTSI? IF
                _SPP-Q @ _SPP-C @ _SCRIPTED-TOOLS
            ELSE
            _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
            S" tool " STR-STARTSI? IF
                _SPP-Q @ _SPP-C @ _SCRIPTED-TOOL-DESC
            ELSE
            _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
            S" linger" STR-STRI-CONTAINS IF
                \ The run stays open, saying nothing more, until cancelled.
                -1 _SPP-C @ _SPC.STEP +! 0
            ELSE
            _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
            S" source" STR-STRI-CONTAINS IF
                _SP-WAITING _SPP-C @ _SPC.STATE !
                AEV-TOOL-CALL S" daybook.source"
                0 0 _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
            ELSE
            _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
            S" task" STR-STRI-CONTAINS IF
                _SP-WAITING _SPP-C @ _SPC.STATE !
                AEV-TOOL-CALL S" daybook.task.capture"
                _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
                _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
            ELSE
            _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
            S" approval" STR-STRI-CONTAINS IF
                _SP-WAITING _SPP-C @ _SPC.STATE !
                AEV-APPROVAL S" simulated.persist"
                _SPP-C @ _SPC.PROMPT-A @ _SPP-C @ _SPC.PROMPT-U @
                S" long" STR-STRI-CONTAINS IF
                    _SCRIPTED-LONG-REASON
                ELSE S" Persist the simulated change?" THEN
                _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
            ELSE
                _SPP-Q @ _SPP-C @ _SCRIPTED-FINISH-MESSAGE
                _SP-IDLE _SPP-C @ _SPC.STATE !
            THEN
            THEN
            THEN
            THEN
            THEN
            THEN
            THEN
        ENDOF
        0 SWAP
    ENDCASE
    DUP 0= IF 1 _SPP-C @ _SPC.STEP +! THEN ;

VARIABLE _SPR-APPROVED
VARIABLE _SPR-RUN

: _SCRIPTED-RESOLVE  ( approved run-id queue context -- ior )
    _SPP-C ! _SPP-Q ! _SPR-RUN ! _SPR-APPROVED !
    _SPR-RUN @ _SPP-C @ _SPC.RUN-ID @ <> IF 1 EXIT THEN
    _SPP-C @ _SPC.STATE @ _SP-WAITING <> IF 1 EXIT THEN
    _SPR-APPROVED @ IF
        AEV-TEXT-DELTA 0 0 S"  Approved."
    ELSE
        AEV-TEXT-DELTA 0 0 S"  Denied."
    THEN
    _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT ?DUP IF EXIT THEN
    _SPP-Q @ _SPP-C @ _SCRIPTED-FINISH-MESSAGE
    _SP-IDLE _SPP-C @ _SPC.STATE ! ;

\ A prompt's " then say TEXT", once the calls before it answered: the
\ reply goes on with TEXT, and the run finishes.
VARIABLE _SPY-A
VARIABLE _SPY-U
: _SCRIPTED-SAY  ( queue context -- ior )
    _SPP-C ! _SPP-Q !
    _SPP-C @ _SPC.NEXT-A @ _SPP-C @ _SPC.NEXT-U @ _SPK-SAY$ NIP /STRING
    _SPY-U ! _SPY-A !
    0 _SPP-C @ _SPC.NEXT-A ! 0 _SPP-C @ _SPC.NEXT-U !
    AEV-TEXT-DELTA 0 0 S"  " _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT ?DUP IF EXIT THEN
    AEV-TEXT-DELTA 0 0 _SPY-A @ _SPY-U @ _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
    ?DUP IF EXIT THEN
    _SPP-Q @ _SPP-C @ _SCRIPTED-FINISH-MESSAGE
    _SP-IDLE _SPP-C @ _SPC.STATE ! ;

VARIABLE _SPT-STATUS
VARIABLE _SPT-V
CREATE _SPT-BUF 0 , 0 ,
VARIABLE _SPT-U
VARIABLE _SPT-IOR

: _SCRIPTED-TOOL-ERROR-TEXT  ( status -- addr len )
    CASE
        1 OF S" Tool input was invalid." ENDOF
        2 OF S" Tool capability was unavailable." ENDOF
        3 OF S" Tool target was closed." ENDOF
        4 OF S" Tool target state changed." ENDOF
        5 OF S" Tool request was denied." ENDOF
        6 OF S" Tool approval was not resolved." ENDOF
        7 OF S" Tool request queue was busy." ENDOF
        8 OF S" Tool request timed out." ENDOF
        9 OF S" Tool request was cancelled." ENDOF
        10 OF S" Tool handler failed." ENDOF
        11 OF S" Tool handler was not installed." ENDOF
        S" Tool request was not completed." ROT
    ENDCASE ;

: _SCRIPTED-TOOL-BUFFER-FREE  ( -- )
    _SPT-BUF @ ?DUP IF
        DUP _SPT-BUF CELL+ @ 0 FILL FREE
        0 _SPT-BUF ! 0 _SPT-BUF CELL+ !
    THEN ;

: _SCRIPTED-TOOL-VALUE  ( -- ior )
    _SPT-V @ _SPT-BUF IVJSON-ENCODE-GROWN
    _SPT-IOR ! _SPT-U !
    _SPT-IOR @ IF
        _SCRIPTED-TOOL-BUFFER-FREE 1 EXIT
    THEN
    AEV-TOOL-RESULT 0 0 _SPT-BUF @ _SPT-U @
        _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT _SPT-IOR !
    _SCRIPTED-TOOL-BUFFER-FREE
    _SPT-IOR @ ;

: _SCRIPTED-TOOL-RESULT  ( run-id name-a name-u value status queue context -- ior )
    _SPP-C ! _SPP-Q ! _SPT-STATUS ! _SPT-V ! 2DROP
    _SPP-C @ _SPC.RUN-ID @ <> IF 1 EXIT THEN
    _SPP-C @ _SPC.STATE @ _SP-WAITING <> IF 1 EXIT THEN
    _SPT-STATUS @ CBUS-RESULT-BEARING? IF
        _SCRIPTED-TOOL-VALUE
    ELSE
        AEV-TOOL-RESULT 0 0 _SPT-STATUS @ _SCRIPTED-TOOL-ERROR-TEXT
        _SPP-Q @ _SPP-C @ _SCRIPTED-EMIT
    THEN
    ?DUP IF EXIT THEN
    \ A " then call" goes on in the same run, and a " then say" ends it.
    _SPP-C @ _SPC.NEXT-U @ IF
        _SPP-C @ _SPC.NEXT-A @ _SPP-C @ _SPC.NEXT-U @ _SPK-SAY$ STR-STARTS? IF
            _SPP-Q @ _SPP-C @ _SCRIPTED-SAY EXIT
        THEN
        _SPP-Q @ _SPP-C @ _SCRIPTED-CALL EXIT
    THEN
    _SPP-Q @ _SPP-C @ _SCRIPTED-FINISH-MESSAGE
    _SP-IDLE _SPP-C @ _SPC.STATE ! ;

VARIABLE _SPN-P
VARIABLE _SPN-C

: SCRIPTED-PROVIDER-FREE  ( provider -- )
    DUP 0= IF DROP EXIT THEN
    DUP APROV.CONTEXT @ ?DUP IF
        DUP _SPC.PROMPT-A @ ?DUP IF FREE THEN
        DUP _SPC.ARGS CV-FREE
        DUP _SPC.EVENT AEV-FREE
        FREE
    THEN
    FREE ;

: SCRIPTED-PROVIDER-NEW  ( -- provider ior )
    0 _SPN-P ! 0 _SPN-C !
    AGENT-PROVIDER-SIZE ALLOCATE
    DUP IF SWAP DROP 0 SWAP EXIT THEN
    DROP DUP _SPN-P ! APROV-INIT
    SCRIPTED-PROVIDER-CONTEXT-SIZE ALLOCATE
    DUP IF SWAP DROP _SPN-P @ FREE 0 SWAP EXIT THEN
    DROP DUP _SPN-C ! SCRIPTED-PROVIDER-CONTEXT-SIZE 0 FILL
    _SPN-C @ _SPC.ARGS CV-INIT
    _SPN-P @ _SPN-C @ _SPC.PROVIDER !
    _SPN-C @ _SPN-P @ APROV.CONTEXT !
    S" org.akashic.agent.testing.scripted"
    _SPN-P @ APROV.ID-U ! _SPN-P @ APROV.ID-A !
    APROV-PF-DEMO _SPN-P @ APROV.FLAGS !
    APROV-F-STREAMING APROV-F-CANCEL OR APROV-F-APPROVALS OR
    APROV-F-TOOLS OR APROV-F-CONTEXT OR
    _SPN-P @ APROV.FEATURES !
    ['] _SCRIPTED-CONNECT _SPN-P @ APROV.CONNECT-XT !
    ['] _SCRIPTED-DISCONNECT _SPN-P @ APROV.DISCONNECT-XT !
    ['] _SCRIPTED-START _SPN-P @ APROV.START-XT !
    ['] _SCRIPTED-CANCEL _SPN-P @ APROV.CANCEL-XT !
    ['] _SCRIPTED-POLL _SPN-P @ APROV.POLL-XT !
    ['] _SCRIPTED-RESOLVE _SPN-P @ APROV.RESOLVE-XT !
    ['] _SCRIPTED-TOOL-RESULT _SPN-P @ APROV.TOOL-RESULT-XT !
    ['] SCRIPTED-PROVIDER-FREE _SPN-P @ APROV.FREE-XT !
    _SPN-P @ 0 ;

: _SCRIPTED-SOURCE-CREATE  ( context -- provider status )
    DROP SCRIPTED-PROVIDER-NEW ;

: SCRIPTED-SOURCE-FREE  ( source -- )
    DUP AGENT-PROVIDER-SOURCE-SIZE 0 FILL FREE ;

VARIABLE _SPSRC-SOURCE

: SCRIPTED-SOURCE-NEW  ( -- source status )
    AGENT-PROVIDER-SOURCE-SIZE ALLOCATE
    DUP IF 2DROP 0 APSOURCE-S-NOMEM EXIT THEN
    DROP DUP _SPSRC-SOURCE ! APSOURCE-INIT
    S" org.akashic.agent.source.testing.scripted"
    _SPSRC-SOURCE @ APSOURCE.ID-U ! _SPSRC-SOURCE @ APSOURCE.ID-A !
    ['] _SCRIPTED-SOURCE-CREATE _SPSRC-SOURCE @ APSOURCE.NEW-XT !
    ['] SCRIPTED-SOURCE-FREE _SPSRC-SOURCE @ APSOURCE.FREE-XT !
    _SPSRC-SOURCE @ APSOURCE-S-OK ;
