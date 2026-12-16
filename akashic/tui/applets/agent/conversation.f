\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  conversation.f - Owned conversation transcript and streamed messages
\ =====================================================================
\  A conversation keeps its messages in a table of pointers, each to a
\  message record of its own, so a message keeps its place while the table
\  grows.  The table doubles as it fills: only memory bounds how many
\  messages a conversation holds.
\ =====================================================================

PROVIDED akashic-agent-conversation

REQUIRE message-role.f
REQUIRE model-context.f

0 CONSTANT AMSG-S-COMPLETE
1 CONSTANT AMSG-S-STREAMING
2 CONSTANT AMSG-S-PENDING
3 CONSTANT AMSG-S-APPROVAL
4 CONSTANT AMSG-S-ERROR
5 CONSTANT AMSG-S-CANCELLED

1  CONSTANT AMSG-F-TOOL
2  CONSTANT AMSG-F-AUDIT
4  CONSTANT AMSG-F-APPROVED
8  CONSTANT AMSG-F-DENIED
16 CONSTANT AMSG-F-RECOVERED
\ A system message that says what a reply's citations name: the SOURCES
\ card (citations.f).
32 CONSTANT AMSG-F-CITATIONS

 0 CONSTANT _AM-ROLE
 8 CONSTANT _AM-STATE
16 CONSTANT _AM-RUN-ID
24 CONSTANT _AM-TEXT-A
32 CONSTANT _AM-TEXT-U
40 CONSTANT _AM-TEXT-CAP
48 CONSTANT _AM-TIME-MS
56 CONSTANT _AM-FLAGS
64 CONSTANT AGENT-MESSAGE-SIZE

: AMSG.ROLE      ( message -- a ) _AM-ROLE + ;
: AMSG.STATE     ( message -- a ) _AM-STATE + ;
: AMSG.RUN-ID    ( message -- a ) _AM-RUN-ID + ;
: AMSG.TEXT-A    ( message -- a ) _AM-TEXT-A + ;
: AMSG.TEXT-U    ( message -- a ) _AM-TEXT-U + ;
: AMSG.TEXT-CAP  ( message -- a ) _AM-TEXT-CAP + ;
: AMSG.TIME-MS   ( message -- a ) _AM-TIME-MS + ;
: AMSG.FLAGS     ( message -- a ) _AM-FLAGS + ;

: AMSG-TEXT  ( message -- addr len )
    DUP AMSG.TEXT-A @ SWAP AMSG.TEXT-U @ ;

: AMSG-INIT  ( message -- ) AGENT-MESSAGE-SIZE 0 FILL ;

: AMSG-FREE  ( message -- )
    DUP AMSG.TEXT-A @ ?DUP IF FREE THEN
    AMSG-INIT ;

 0 CONSTANT _AC-ID
 8 CONSTANT _AC-COUNT
16 CONSTANT _AC-REVISION
24 CONSTANT _AC-ACTIVE-RUN
32 CONSTANT _AC-FLAGS
40 CONSTANT _AC-MODEL-CONTEXT
48 CONSTANT _AC-TABLE        \ the messages' pointers, or 0
56 CONSTANT _AC-TABLE-CAP    \ how many the table has room for
64 CONSTANT AGENT-CONVERSATION-SIZE

: ACONV.ID          ( conversation -- a ) _AC-ID + ;
: ACONV.COUNT       ( conversation -- a ) _AC-COUNT + ;
: ACONV.REVISION    ( conversation -- a ) _AC-REVISION + ;
: ACONV.ACTIVE-RUN  ( conversation -- a ) _AC-ACTIVE-RUN + ;
: ACONV.FLAGS       ( conversation -- a ) _AC-FLAGS + ;
: ACONV.MODEL-CONTEXT ( conversation -- a ) _AC-MODEL-CONTEXT + ;

VARIABLE _ACN-C
VARIABLE _ACN-X

: ACONV-NEW  ( -- conversation ior )
    AGENT-CONVERSATION-SIZE ALLOCATE
    DUP IF EXIT THEN
    DROP DUP _ACN-C ! AGENT-CONVERSATION-SIZE 0 FILL
    ACTX-NEW DUP IF
        NIP _ACN-C @ FREE 0 SWAP EXIT
    THEN
    DROP _ACN-X !
    _ACN-X @ _ACN-C @ ACONV.MODEL-CONTEXT !
    1 _ACN-C @ ACONV.ID ! 1 _ACN-C @ ACONV.REVISION !
    _ACN-C @ 0 ;

: ACONV-NTH  ( index conversation -- message | 0 )
    >R DUP 0< OVER R@ ACONV.COUNT @ >= OR IF DROP R> DROP 0 EXIT THEN
    CELLS R> _AC-TABLE + @ + @ ;

VARIABLE _ACG-C
VARIABLE _ACG-CAP
VARIABLE _ACG-NEW

\ Room in the table for NEEDED more messages: it grows to twice its room,
\ or to what NEEDED asks when that is more.  0, or -1 when memory cannot
\ grow it, which leaves it as it was.
: _ACONV-GROW  ( needed conversation -- ior )
    _ACG-C ! _ACG-C @ ACONV.COUNT @ +
    DUP _ACG-C @ _AC-TABLE-CAP + @ > 0= IF DROP 0 EXIT THEN
    _ACG-C @ _AC-TABLE-CAP + @ 2* 8 MAX MAX _ACG-CAP !
    _ACG-CAP @ CELLS ALLOCATE IF DROP -1 EXIT THEN _ACG-NEW !
    _ACG-NEW @ _ACG-CAP @ CELLS 0 FILL
    _ACG-C @ _AC-TABLE + @ ?DUP IF
        DUP _ACG-NEW @ _ACG-C @ ACONV.COUNT @ CELLS CMOVE FREE
    THEN
    _ACG-NEW @ _ACG-C @ _AC-TABLE + !
    _ACG-CAP @ _ACG-C @ _AC-TABLE-CAP + ! 0 ;

\ Whether the conversation can take NEEDED more messages, its table grown
\ to hold them: false only when memory cannot grow it.
: ACONV-ROOM?  ( needed conversation -- flag ) _ACONV-GROW 0= ;

\ Frees a message's text and its record.
: _AMSG-DESTROY  ( message -- ) DUP AMSG-FREE FREE ;

VARIABLE _ACF-C

: ACONV-FREE  ( conversation -- )
    DUP 0= IF DROP EXIT THEN
    DUP _ACF-C !
    _ACF-C @ ACONV.COUNT @ 0 ?DO I _ACF-C @ ACONV-NTH _AMSG-DESTROY LOOP
    _ACF-C @ _AC-TABLE + @ ?DUP IF FREE THEN
    _ACF-C @ ACONV.MODEL-CONTEXT @ ACTX-FREE
    FREE ;

VARIABLE _AMT-A
VARIABLE _AMT-U
VARIABLE _AMT-M
VARIABLE _AMT-P

: AMSG-TEXT!  ( addr len message -- ior )
    _AMT-M ! _AMT-U ! _AMT-A !
    _AMT-M @ AMSG.TEXT-A @ ?DUP IF FREE THEN
    0 _AMT-M @ AMSG.TEXT-A ! 0 _AMT-M @ AMSG.TEXT-U !
    0 _AMT-M @ AMSG.TEXT-CAP !
    _AMT-U @ 0= IF 0 EXIT THEN
    _AMT-U @ ALLOCATE DUP IF SWAP DROP EXIT THEN
    DROP DUP _AMT-P ! DROP
    _AMT-A @ _AMT-P @ _AMT-U @ CMOVE
    _AMT-P @ _AMT-M @ AMSG.TEXT-A !
    _AMT-U @ DUP _AMT-M @ AMSG.TEXT-U !
    _AMT-M @ AMSG.TEXT-CAP ! 0 ;

VARIABLE _ACA-ROLE
VARIABLE _ACA-STATE
VARIABLE _ACA-RUN
VARIABLE _ACA-A
VARIABLE _ACA-U
VARIABLE _ACA-C
VARIABLE _ACA-M

: ACONV-APPEND  ( role state run-id addr len conversation -- message ior )
    _ACA-C ! _ACA-U ! _ACA-A ! _ACA-RUN ! _ACA-STATE ! _ACA-ROLE !
    1 _ACA-C @ _ACONV-GROW IF 0 1 EXIT THEN
    AGENT-MESSAGE-SIZE ALLOCATE IF DROP 0 1 EXIT THEN
    DUP _ACA-M ! AMSG-INIT
    _ACA-ROLE @ _ACA-M @ AMSG.ROLE !
    _ACA-STATE @ _ACA-M @ AMSG.STATE !
    _ACA-RUN @ _ACA-M @ AMSG.RUN-ID !
    MS@ _ACA-M @ AMSG.TIME-MS !
    _ACA-A @ _ACA-U @ _ACA-M @ AMSG-TEXT! ?DUP IF
        _ACA-M @ _AMSG-DESTROY 0 SWAP EXIT
    THEN
    _ACA-M @ _ACA-C @ ACONV.COUNT @ CELLS _ACA-C @ _AC-TABLE + @ + !
    1 _ACA-C @ ACONV.COUNT +!
    1 _ACA-C @ ACONV.REVISION +!
    _ACA-M @ 0 ;

: ACONV-DROP-LAST  ( conversation -- )
    DUP ACONV.COUNT @ DUP 0= IF 2DROP EXIT THEN
    1- OVER ACONV-NTH _AMSG-DESTROY
    -1 OVER ACONV.COUNT +!
    1 SWAP ACONV.REVISION +! ;

\ Moves MESSAGE, already in CONVERSATION, to its end, preserving the
\ relative order of the messages after it.
VARIABLE _ACM-M
VARIABLE _ACM-C
: ACONV-MOVE-TO-END  ( message conversation -- )
    _ACM-C ! _ACM-M !
    _ACM-C @ ACONV.COUNT @ DUP 2 < IF DROP EXIT THEN
    DUP 1- _ACM-C @ ACONV-NTH _ACM-M @ = IF DROP EXIT THEN
    0 ?DO
        I _ACM-C @ ACONV-NTH _ACM-M @ = IF
            _ACM-C @ _AC-TABLE + @ I 1+ CELLS +
            _ACM-C @ _AC-TABLE + @ I CELLS +
            _ACM-C @ ACONV.COUNT @ 1- I - CELLS MOVE
            _ACM-M @ _ACM-C @ _AC-TABLE + @
            _ACM-C @ ACONV.COUNT @ 1- CELLS + !
            1 _ACM-C @ ACONV.REVISION +!
            UNLOOP EXIT
        THEN
    LOOP ;

VARIABLE _AMD-A
VARIABLE _AMD-U
VARIABLE _AMD-M
VARIABLE _AMD-P
VARIABLE _AMD-OLD-U

: AMSG-APPEND  ( addr len message -- ior )
    _AMD-M ! _AMD-U ! _AMD-A !
    _AMD-U @ 0= IF 0 EXIT THEN
    _AMD-M @ AMSG.TEXT-U @ _AMD-OLD-U !
    _AMD-OLD-U @ _AMD-U @ + ALLOCATE
    DUP IF SWAP DROP EXIT THEN
    DROP DUP _AMD-P ! DROP
    _AMD-M @ AMSG.TEXT-A @ ?DUP IF
        _AMD-P @ _AMD-OLD-U @ CMOVE
    THEN
    _AMD-A @ _AMD-P @ _AMD-OLD-U @ + _AMD-U @ CMOVE
    _AMD-M @ AMSG.TEXT-A @ ?DUP IF FREE THEN
    _AMD-P @ _AMD-M @ AMSG.TEXT-A !
    _AMD-OLD-U @ _AMD-U @ + DUP _AMD-M @ AMSG.TEXT-U !
    _AMD-M @ AMSG.TEXT-CAP !
    0 ;

: ACONV-CLEAR  ( conversation -- )
    _ACF-C !
    _ACF-C @ ACONV.COUNT @ 0 ?DO I _ACF-C @ ACONV-NTH _AMSG-DESTROY LOOP
    _ACF-C @ ACONV.MODEL-CONTEXT @ ACTX-CLEAR
    0 _ACF-C @ ACONV.COUNT ! 0 _ACF-C @ ACONV.ACTIVE-RUN !
    1 _ACF-C @ ACONV.REVISION +! ;
