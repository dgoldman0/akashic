\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  kdos-tcp-inbound.f - KDOS TCP listening, and accepted connections as
\  NIO ports
\ =====================================================================
\  A listener record owns one listening KDOS TCP socket on a port.  Each
\  connection it accepts gets a connection record from the heap, holding
\  the accepted socket and the NIO port over it.  KDOSTCPL-ACCEPT-PORT,
\  KDOSTCPL-RELEASE-PORT and KDOSTCPL-POLL make an HTTP listener's
\  acceptor (web/http-listener.f), the listener record its context.
\
\  KDOSNET (kdos-network-owner.f) is held for one lower call at a time,
\  each record its own token, never for a connection's life, so the other
\  transports of the machine interleave; a network another owner holds
\  answers as waiting.
\
\  An accepted port reads what the socket has received: bytes, nothing
\  yet, the end once the peer has closed its side and every byte is read,
\  or failure once the connection has failed.  It sends what the socket
\  takes.  Its close sends FIN once every byte is sent, waiting up to
\  KDOSTCP-CLOSE-TIMEOUT-MS for that and resetting the connection after;
\  its cancel resets the connection at once.  The machine's TCP service
\  finishes a closed connection's exchange by itself, run once by each
\  port's poll and each listener poll.  A socket whose reset meets a busy
\  network lingers on the listener until a later poll resets it.
\
\  Lifecycle:
\    KDOSTCPL-OPEN          ( port listener -- status )
\    KDOSTCPL-ACCEPT-PORT   ( listener -- nio-port | 0 )
\    KDOSTCPL-RELEASE-PORT  ( nio-port listener -- )
\    KDOSTCPL-POLL          ( listener -- )
\    KDOSTCPL-CLOSE         ( listener -- status )
\ =====================================================================

PROVIDED akashic-kdos-tcp-inbound

REQUIRE ../io-port.f
REQUIRE ../kdos-network-owner.f

0 CONSTANT KDOSTCP-S-OK
1 CONSTANT KDOSTCP-S-INVALID
2 CONSTANT KDOSTCP-S-BUSY
3 CONSTANT KDOSTCP-S-LOWER
4 CONSTANT KDOSTCP-S-STATE

\ How long a close waits for unsent bytes before it resets the connection.
2000 CONSTANT KDOSTCP-CLOSE-TIMEOUT-MS

0x4C50435444 CONSTANT _KTCPL-MAGIC   \ "DTCPL"
0x43504354 CONSTANT _KTCPC-MAGIC     \ "TCPC"

0 CONSTANT KDOSTCPL-STATE-CLOSED
1 CONSTANT KDOSTCPL-STATE-OPEN

\ The listener: its socket and port, a connection record kept for the next
\ accept, the records lingering until their sockets reset, and a count.
 0 CONSTANT _KTCPL-MAGIC-O
 8 CONSTANT _KTCPL-STATE
16 CONSTANT _KTCPL-SD
24 CONSTANT _KTCPL-PORT
32 CONSTANT _KTCPL-SPARE
40 CONSTANT _KTCPL-LINGER
48 CONSTANT _KTCPL-ACCEPTED
56 CONSTANT KDOSTCPL-SIZE

: _KTCPL.MAGIC     ( listener -- a ) _KTCPL-MAGIC-O + ;
: _KTCPL.STATE     ( listener -- a ) _KTCPL-STATE + ;
: _KTCPL.SD        ( listener -- a ) _KTCPL-SD + ;
: _KTCPL.PORT      ( listener -- a ) _KTCPL-PORT + ;
: _KTCPL.SPARE     ( listener -- a ) _KTCPL-SPARE + ;
: _KTCPL.LINGER    ( listener -- a ) _KTCPL-LINGER + ;
: _KTCPL.ACCEPTED  ( listener -- a ) _KTCPL-ACCEPTED + ;

: KDOSTCPL-ACCEPTED@  ( listener -- n ) _KTCPL.ACCEPTED @ ;
: KDOSTCPL-OPEN?  ( listener -- flag )
    DUP 0= IF EXIT THEN
    DUP _KTCPL.MAGIC @ _KTCPL-MAGIC =
    SWAP _KTCPL.STATE @ KDOSTCPL-STATE-OPEN = AND ;

\ A connection: its NIO port first, so the port's address is the record's,
\ then the accepted socket (0 once retired), the close's deadline and a
\ link for lingering.
NET-IO-PORT-SIZE CONSTANT _KTCPC-MAGIC-O
_KTCPC-MAGIC-O  8 + CONSTANT _KTCPC-SD
_KTCPC-MAGIC-O 16 + CONSTANT _KTCPC-DEADLINE
_KTCPC-MAGIC-O 24 + CONSTANT _KTCPC-NEXT
_KTCPC-MAGIC-O 32 + CONSTANT KDOSTCPC-SIZE

: _KTCPC.MAGIC     ( record -- a ) _KTCPC-MAGIC-O + ;
: _KTCPC.SD        ( record -- a ) _KTCPC-SD + ;
: _KTCPC.DEADLINE  ( record -- a ) _KTCPC-DEADLINE + ;
: _KTCPC.NEXT      ( record -- a ) _KTCPC-NEXT + ;

: _KTCPC-VALID?  ( record -- flag )
    DUP 0= IF EXIT THEN _KTCPC.MAGIC @ _KTCPC-MAGIC = ;

\ ---------------------------------------------------------------------
\ Lower calls, each inside one KDOSNET claim whose token is _KTCP-R.  The
\ scratch is the claim's: no value outlives the call.
\ ---------------------------------------------------------------------

VARIABLE _KTCP-R
VARIABLE _KTCP-B
VARIABLE _KTCP-U
VARIABLE _KTCP-N
VARIABLE _KTCP-IOR
VARIABLE _KTCP-STATE

: _KTCP-STATE-INNER  ( sd -- state )
    SOCK-TCB@ DUP IF TCB.STATE @ ELSE DROP -1 THEN ;

\ The socket's TCB state, read in one NET transaction: -1 when the socket
\ names no TCB, -2 while the NET is busy.
: _KTCP-STATE@  ( sd -- state )
    NET-TX-TRY IF DROP -2 EXIT THEN
    ['] _KTCP-STATE-INNER CATCH NET-TX-RELEASE IF DROP -1 THEN ;

: _KTCP-RECV-OP  ( -- )
    _KTCP-R @ _KTCPC.SD @ _KTCP-B @ _KTCP-U @ SOCK-TCP-RECV _KTCP-N !
    _KTCP-N @ 0= IF _KTCP-R @ _KTCPC.SD @ _KTCP-STATE@ _KTCP-STATE ! THEN ;

: _KTCP-SEND-OP  ( -- )
    _KTCP-R @ _KTCPC.SD @ _KTCP-B @ _KTCP-U @ SOCK-TCP-SEND _KTCP-N !
    _KTCP-N @ 0= IF _KTCP-R @ _KTCPC.SD @ _KTCP-STATE@ _KTCP-STATE ! THEN ;

: _KTCP-POLL-OP  ( -- ) TCP-POLL ;

\ FIN once the socket's bytes are sent; KDOS releases the socket then.
: _KTCP-CLOSE-OP  ( -- )
    _KTCP-R @ _KTCPC.SD @ SOCK-PLAIN-CLOSE-TRY DUP _KTCP-IOR !
    0= IF 0 _KTCP-R @ _KTCPC.SD ! THEN ;

\ Reset; a socket KDOS has already released counts as retired.
: _KTCP-ABORT-OP  ( -- )
    _KTCP-R @ _KTCPC.SD @ SOCK-ABORT NIP DUP _KTCP-IOR !
    DUP 0= SWAP TCP-ACCEPT-E-STALE = OR IF 0 _KTCP-R @ _KTCPC.SD ! THEN ;

\ Run XT, one lower operation, under KDOSNET with _KTCP-R as token.
: _KTCP-WITH  ( op: xt( -- ) -- status )
    _KTCP-R @ SWAP KDOSNET-WITH
    ROT DUP KDOSNET-S-BUSY = IF DROP 2DROP KDOSTCP-S-BUSY EXIT THEN
    IF 2DROP KDOSTCP-S-LOWER EXIT THEN
    OR IF KDOSTCP-S-LOWER ELSE KDOSTCP-S-OK THEN ;

\ ---------------------------------------------------------------------
\ The accepted connection's NIO callbacks, their context its record.
\ ---------------------------------------------------------------------

: _KTCP-NIO-RECV  ( buf: span record -- count: u status: nio-status )
    _KTCP-R ! _KTCP-U ! _KTCP-B !
    _KTCP-R @ _KTCPC.SD @ 0= IF 0 NIO-S-FAILED EXIT THEN
    0 _KTCP-N ! TCPS-ESTABLISHED _KTCP-STATE !
    ['] _KTCP-RECV-OP _KTCP-WITH
    DUP KDOSTCP-S-BUSY = IF DROP 0 NIO-S-OK EXIT THEN
    IF 0 NIO-S-FAILED EXIT THEN
    _KTCP-N @ DUP 0> IF NIO-S-OK EXIT THEN DROP
    _KTCP-STATE @ DUP TCPS-ESTABLISHED = SWAP -2 = OR IF 0 NIO-S-OK EXIT THEN
    _KTCP-STATE @ TCPS-CLOSE-WAIT = IF 0 NIO-S-EOF EXIT THEN
    0 NIO-S-FAILED ;

: _KTCP-NIO-SEND  ( buf: span record -- count: u status: nio-status )
    _KTCP-R ! _KTCP-U ! _KTCP-B !
    _KTCP-R @ _KTCPC.SD @ 0= IF 0 NIO-S-FAILED EXIT THEN
    0 _KTCP-N ! TCPS-ESTABLISHED _KTCP-STATE !
    ['] _KTCP-SEND-OP _KTCP-WITH
    DUP KDOSTCP-S-BUSY = IF DROP 0 NIO-S-OK EXIT THEN
    IF 0 NIO-S-FAILED EXIT THEN
    _KTCP-N @ DUP 0> IF NIO-S-OK EXIT THEN DROP
    _KTCP-STATE @ DUP TCPS-ESTABLISHED = OVER TCPS-CLOSE-WAIT = OR
    SWAP -2 = OR IF 0 NIO-S-OK ELSE 0 NIO-S-FAILED THEN ;

: _KTCP-NIO-POLL  ( record -- )
    _KTCP-R ! ['] _KTCP-POLL-OP _KTCP-WITH DROP ;

\ Reset the connection now.  PENDING while the network is busy.
: _KTCP-ABORT-NOW  ( -- status: nio-status )
    ['] _KTCP-ABORT-OP _KTCP-WITH
    DUP KDOSTCP-S-BUSY = IF DROP NIO-S-PENDING EXIT THEN
    IF NIO-S-FAILED EXIT THEN
    _KTCP-R @ _KTCPC.SD @ IF NIO-S-FAILED ELSE NIO-S-OK THEN ;

\ Wait for the close while its deadline lasts, then reset.  A connection
\ reset because its bytes could not all go is a failed close.
: _KTCP-CLOSE-WAIT  ( -- status: nio-status )
    MS@ _KTCP-R @ _KTCPC.DEADLINE @ - 0< IF NIO-S-PENDING EXIT THEN
    _KTCP-ABORT-NOW DUP NIO-S-OK = IF DROP NIO-S-FAILED THEN ;

: _KTCP-CLOSE-STEP  ( -- status: nio-status )
    ['] _KTCP-CLOSE-OP _KTCP-WITH
    DUP KDOSTCP-S-BUSY = IF DROP _KTCP-CLOSE-WAIT EXIT THEN
    IF _KTCP-ABORT-NOW DUP NIO-S-OK = IF DROP NIO-S-FAILED THEN EXIT THEN
    _KTCP-R @ _KTCPC.SD @ 0= IF NIO-S-OK EXIT THEN
    _KTCP-IOR @ TCP-ACCEPT-E-BUSY = IF _KTCP-CLOSE-WAIT EXIT THEN
    _KTCP-ABORT-NOW DUP NIO-S-OK = IF DROP NIO-S-FAILED THEN ;

: _KTCP-NIO-CLOSE-START  ( record -- status: nio-status )
    DUP _KTCP-R !
    _KTCPC.SD @ 0= IF NIO-S-OK EXIT THEN
    MS@ KDOSTCP-CLOSE-TIMEOUT-MS + _KTCP-R @ _KTCPC.DEADLINE !
    _KTCP-CLOSE-STEP ;

: _KTCP-NIO-CLOSE-POLL  ( record -- status: nio-status )
    DUP _KTCP-R !
    _KTCPC.SD @ 0= IF NIO-S-OK EXIT THEN
    _KTCP-CLOSE-STEP ;

: _KTCP-NIO-CANCEL  ( record -- )
    DUP _KTCP-R !
    _KTCPC.SD @ IF _KTCP-ABORT-NOW DROP THEN ;

\ Make RECORD the connection over the accepted socket SD and open its port.
: _KTCPC-ADOPT  ( sd record -- port )
    DUP KDOSTCPC-SIZE 0 FILL
    _KTCPC-MAGIC OVER _KTCPC.MAGIC !
    TUCK _KTCPC.SD !
    DUP NIO-INIT
    DUP DUP NIO.CONTEXT !
    ['] _KTCP-NIO-RECV OVER NIO.RECV-XT !
    ['] _KTCP-NIO-SEND OVER NIO.SEND-XT !
    ['] _KTCP-NIO-POLL OVER NIO.POLL-XT !
    ['] _KTCP-NIO-CLOSE-START OVER NIO.CLOSE-START-XT !
    ['] _KTCP-NIO-CLOSE-POLL OVER NIO.CLOSE-POLL-XT !
    ['] _KTCP-NIO-CANCEL OVER NIO.CANCEL-XT !
    NIO-OPEN-STATE-OPEN OVER NIO.OPEN-STATE !
    NIO-S-OK OVER NIO.OPEN-STATUS ! ;

\ ---------------------------------------------------------------------
\ The listener
\ ---------------------------------------------------------------------

: _KTCPL-OPEN-OP  ( -- )
    SOCK-TYPE-TCP SOCKET DUP _KTCP-N ! -1 = IF EXIT THEN
    _KTCP-N @ _KTCP-U @ BIND IF
        _KTCP-N @ SOCK-PLAIN-CLOSE-TRY DROP -1 _KTCP-N ! EXIT
    THEN
    _KTCP-N @ LISTEN IF
        _KTCP-N @ SOCK-PLAIN-CLOSE-TRY DROP -1 _KTCP-N !
    THEN ;

\ Listen on TCP port PORT, 1 to 65535.
: KDOSTCPL-OPEN  ( port listener -- status )
    DUP 0= IF 2DROP KDOSTCP-S-INVALID EXIT THEN
    OVER 1 65536 WITHIN 0= IF 2DROP KDOSTCP-S-INVALID EXIT THEN
    DUP KDOSTCPL-SIZE 0 FILL
    _KTCPL-MAGIC OVER _KTCPL.MAGIC !
    2DUP _KTCPL.PORT !
    DUP _KTCP-R ! SWAP _KTCP-U !
    ['] _KTCPL-OPEN-OP _KTCP-WITH ?DUP IF NIP EXIT THEN
    _KTCP-N @ -1 = IF DROP KDOSTCP-S-LOWER EXIT THEN
    _KTCP-N @ OVER _KTCPL.SD !
    KDOSTCPL-STATE-OPEN SWAP _KTCPL.STATE !
    KDOSTCP-S-OK ;

: _KTCPL-ACCEPT-OP  ( -- ) _KTCP-R @ _KTCPL.SD @ SOCK-ACCEPT _KTCP-N ! ;

\ The next accepted connection's open port, or 0 when none waits, the
\ network is busy, or no connection record can be had.
: KDOSTCPL-ACCEPT-PORT  ( listener -- nio-port | 0 )
    DUP KDOSTCPL-OPEN? 0= IF DROP 0 EXIT THEN
    DUP _KTCPL.SPARE @ 0= IF
        KDOSTCPC-SIZE ALLOCATE IF DROP DROP 0 EXIT THEN
        OVER _KTCPL.SPARE !
    THEN
    DUP _KTCP-R ! -1 _KTCP-N !
    ['] _KTCPL-ACCEPT-OP _KTCP-WITH IF DROP 0 EXIT THEN
    _KTCP-N @ -1 = IF DROP 0 EXIT THEN
    1 OVER _KTCPL.ACCEPTED +!
    DUP _KTCPL.SPARE @ 0 ROT _KTCPL.SPARE !
    _KTCP-N @ SWAP _KTCPC-ADOPT ;

: _KTCPL-FREE-RECORD  ( record -- ) DUP KDOSTCPC-SIZE 0 FILL FREE ;

\ Reset a lingering record's socket; free the record once it is retired.
\ Answers the records still lingering, linked again.
: _KTCPL-RETRY-LINGER  ( first -- first' )
    0 SWAP
    BEGIN ?DUP WHILE
        DUP _KTCPC.NEXT @ SWAP
        DUP _KTCP-R ! _KTCP-ABORT-NOW DROP
        DUP _KTCPC.SD @ IF
            ROT OVER _KTCPC.NEXT ! SWAP
        ELSE
            _KTCPL-FREE-RECORD
        THEN
    REPEAT ;

\ The connection over PORT has ended: reset its socket if it still holds
\ one, and free its record, or keep it lingering while the network is busy.
: KDOSTCPL-RELEASE-PORT  ( nio-port listener -- )
    OVER _KTCPC-VALID? 0= IF 2DROP EXIT THEN
    OVER _KTCPC.SD @ IF
        OVER _KTCP-R ! _KTCP-ABORT-NOW DROP
    THEN
    OVER _KTCPC.SD @ IF
        DUP _KTCPL.LINGER @ 2 PICK _KTCPC.NEXT !
        _KTCPL.LINGER !
        EXIT
    THEN
    DROP _KTCPL-FREE-RECORD ;

\ Run the machine's TCP service once and retry lingering resets.
: KDOSTCPL-POLL  ( listener -- )
    DUP KDOSTCPL-OPEN? 0= IF DROP EXIT THEN
    DUP _KTCP-R ! ['] _KTCP-POLL-OP _KTCP-WITH DROP
    DUP _KTCPL.LINGER @ ?DUP IF
        _KTCPL-RETRY-LINGER SWAP _KTCPL.LINGER !
    ELSE
        DROP
    THEN ;

: _KTCPL-CLOSE-OP  ( -- )
    _KTCP-R @ _KTCPL.SD @ SOCK-PLAIN-CLOSE-TRY _KTCP-IOR ! ;

\ Stop listening: close the listening socket, which KDOS's listener close
\ resets with what waits in its backlog, and free the records it kept.
\ The HTTP listener over it ends its connections first.
: KDOSTCPL-CLOSE  ( listener -- status )
    DUP KDOSTCPL-OPEN? 0= IF DROP KDOSTCP-S-STATE EXIT THEN
    DUP _KTCP-R ! 0 _KTCP-IOR !
    ['] _KTCPL-CLOSE-OP _KTCP-WITH
    OVER _KTCPL.LINGER @ DUP IF _KTCPL-RETRY-LINGER THEN
    2 PICK _KTCPL.LINGER !
    OVER _KTCPL.SPARE @ ?DUP IF FREE THEN 0 2 PICK _KTCPL.SPARE !
    KDOSTCPL-STATE-CLOSED 2 PICK _KTCPL.STATE !
    0 ROT _KTCPL.SD !
    ?DUP IF EXIT THEN
    _KTCP-IOR @ IF KDOSTCP-S-LOWER ELSE KDOSTCP-S-OK THEN ;
