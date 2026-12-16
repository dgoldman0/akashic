\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  http-request.f - Caller-owned bounded HTTP/1.1 request writer
\ =====================================================================
\  The request owns no socket and allocates no memory. Its caller supplies a
\  buffer and a net/io-port transport. Clearing the descriptor zeroes the
\  complete buffer, including any Authorization header copied into it.
\
\  A body is either copied into the buffer after the head (HREQ-BODY) or
\  lent (HREQ-BODY-REF): the buffer then holds the head alone, the send
\  step sends the body from where it lies after the head, and the caller
\  keeps it unchanged until the request is sent or cleared.
\ =====================================================================

PROVIDED akashic-http-request

REQUIRE io-port.f
REQUIRE ../utils/string.f

0 CONSTANT HREQ-STATE-EMPTY
1 CONSTANT HREQ-STATE-BUILDING
2 CONSTANT HREQ-STATE-SEALED
3 CONSTANT HREQ-STATE-SENDING
4 CONSTANT HREQ-STATE-SENT
5 CONSTANT HREQ-STATE-ERROR

0 CONSTANT HREQ-S-OK
1 CONSTANT HREQ-S-INVALID
2 CONSTANT HREQ-S-CAPACITY
3 CONSTANT HREQ-S-STATE
4 CONSTANT HREQ-S-TRANSPORT
5 CONSTANT HREQ-S-CANCELLED

1 CONSTANT HREQ-F-CONNECTION-CLOSE

0 CONSTANT HREQ-PUMP-IDLE
1 CONSTANT HREQ-PUMP-PROGRESS
2 CONSTANT HREQ-PUMP-DONE
3 CONSTANT HREQ-PUMP-ERROR
4 CONSTANT HREQ-PUMP-CANCELLED

 0 CONSTANT _HREQ-BUFFER
 8 CONSTANT _HREQ-CAPACITY
16 CONSTANT _HREQ-LENGTH
24 CONSTANT _HREQ-SENT
32 CONSTANT _HREQ-STATE
40 CONSTANT _HREQ-STATUS
48 CONSTANT _HREQ-FLAGS
56 CONSTANT _HREQ-BODY-A      \ a lent body, sent after the head
64 CONSTANT _HREQ-BODY-U
72 CONSTANT HTTP-REQUEST-SIZE

: HREQ.BUFFER   ( request -- a ) _HREQ-BUFFER + ;
: HREQ.CAPACITY ( request -- a ) _HREQ-CAPACITY + ;
: HREQ.LENGTH   ( request -- a ) _HREQ-LENGTH + ;
: HREQ.SENT     ( request -- a ) _HREQ-SENT + ;
: HREQ.STATE    ( request -- a ) _HREQ-STATE + ;
: HREQ.STATUS   ( request -- a ) _HREQ-STATUS + ;
: HREQ.FLAGS    ( request -- a ) _HREQ-FLAGS + ;
: HREQ.BODY-A   ( request -- a ) _HREQ-BODY-A + ;
: HREQ.BODY-U   ( request -- a ) _HREQ-BODY-U + ;

CREATE _HREQ-CRLF 13 C, 10 C,

VARIABLE _HRI-BUFFER
VARIABLE _HRI-CAPACITY
VARIABLE _HRI-REQUEST

: HREQ-INIT  ( buffer capacity request -- status )
    _HRI-REQUEST ! _HRI-CAPACITY ! _HRI-BUFFER !
    _HRI-REQUEST @ 0= IF HREQ-S-INVALID EXIT THEN
    _HRI-REQUEST @ HTTP-REQUEST-SIZE 0 FILL
    _HRI-BUFFER @ 0= _HRI-CAPACITY @ 64 < OR IF
        HREQ-S-INVALID _HRI-REQUEST @ HREQ.STATUS !
        HREQ-STATE-ERROR _HRI-REQUEST @ HREQ.STATE !
        HREQ-S-INVALID EXIT
    THEN
    _HRI-BUFFER @ _HRI-CAPACITY @ 0 FILL
    _HRI-BUFFER @ _HRI-REQUEST @ HREQ.BUFFER !
    _HRI-CAPACITY @ _HRI-REQUEST @ HREQ.CAPACITY !
    HREQ-S-OK ;

VARIABLE _HRC-REQUEST
VARIABLE _HRC-BUFFER
VARIABLE _HRC-CAPACITY

: HREQ-CLEAR  ( request -- )
    DUP 0= IF DROP EXIT THEN
    DUP _HRC-REQUEST !
    DUP HREQ.BUFFER @ _HRC-BUFFER !
    HREQ.CAPACITY @ _HRC-CAPACITY !
    _HRC-BUFFER @ ?DUP IF _HRC-CAPACITY @ 0 FILL THEN
    _HRC-REQUEST @ HTTP-REQUEST-SIZE 0 FILL
    _HRC-BUFFER @ _HRC-REQUEST @ HREQ.BUFFER !
    _HRC-CAPACITY @ _HRC-REQUEST @ HREQ.CAPACITY ! ;

: _HREQ-FAIL  ( status request -- status )
    >R DUP R@ HREQ.STATUS ! HREQ-STATE-ERROR R> HREQ.STATE ! ;

VARIABLE _HRA-A
VARIABLE _HRA-U
VARIABLE _HRA-R

: _HRA-CLEAR  ( -- )
    0 _HRA-A !
    0 _HRA-U !
    0 _HRA-R ! ;

: _HREQ-APPEND  ( addr len request -- status )
    _HRA-R ! _HRA-U ! _HRA-A !
    _HRA-U @ 0< _HRA-A @ 0= _HRA-U @ 0> AND OR IF
        HREQ-S-INVALID _HRA-R @ _HREQ-FAIL EXIT
    THEN
    _HRA-R @ HREQ.LENGTH @ _HRA-U @ +
    _HRA-R @ HREQ.CAPACITY @ > IF
        HREQ-S-CAPACITY _HRA-R @ _HREQ-FAIL EXIT
    THEN
    _HRA-U @ IF
        _HRA-A @ _HRA-R @ HREQ.BUFFER @ _HRA-R @ HREQ.LENGTH @ +
        _HRA-U @ CMOVE
        _HRA-U @ _HRA-R @ HREQ.LENGTH +!
    THEN
    HREQ-S-OK ;

CREATE _HREQ-SEPARATORS
    40 C, 41 C, 60 C, 62 C, 64 C, 44 C, 59 C, 58 C, 92 C,
    34 C, 47 C, 91 C, 93 C, 63 C, 61 C, 123 C, 125 C,
17 CONSTANT _HREQ-SEPARATOR-COUNT

: _HREQ-TOKEN-CHAR?  ( c -- flag )
    DUP 33 < OVER 126 > OR IF DROP 0 EXIT THEN
    _HREQ-SEPARATORS _HREQ-SEPARATOR-COUNT ROT STR-INDEX 0< ;

: _HREQ-TOKEN?  ( addr len -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    0 ?DO
        DUP I + C@ _HREQ-TOKEN-CHAR? 0= IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

: _HREQ-PATH?  ( addr len -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    OVER C@ 47 <> IF 2DROP 0 EXIT THEN
    0 ?DO
        DUP I + C@ DUP 33 < SWAP 126 > OR IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

: _HREQ-VALUE?  ( addr len -- flag )
    0 ?DO
        DUP I + C@ DUP 9 = IF DROP ELSE
            DUP 32 < SWAP 127 = OR IF DROP 0 UNLOOP EXIT THEN
        THEN
    LOOP
    DROP -1 ;

: _HREQ-BEARER?  ( addr len -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN
    0 ?DO
        DUP I + C@ DUP 33 < SWAP 126 > OR IF DROP 0 UNLOOP EXIT THEN
    LOOP
    DROP -1 ;

VARIABLE _HCT-VA
VARIABLE _HCT-VU
VARIABLE _HCT-TA
VARIABLE _HCT-TU
VARIABLE _HCT-PA
VARIABLE _HCT-PU
VARIABLE _HCT-RA
VARIABLE _HCT-RU
VARIABLE _HCT-FOUND

: HTTP-COMMA-TOKEN?  ( value-a value-u token-a token-u -- flag )
    _HCT-TU ! _HCT-TA ! _HCT-VU ! _HCT-VA !
    _HCT-TU @ 0= IF 0 EXIT THEN
    BEGIN
        _HCT-VA @ _HCT-VU @ [CHAR] , STR-SPLIT
        _HCT-FOUND ! _HCT-RU ! _HCT-RA ! _HCT-PU ! _HCT-PA !
        _HCT-PA @ _HCT-PU @ STR-TRIM
        _HCT-TA @ _HCT-TU @ STR-STRI= IF -1 EXIT THEN
        _HCT-FOUND @ 0= IF 0 EXIT THEN
        _HCT-RA @ _HCT-VA ! _HCT-RU @ _HCT-VU !
    AGAIN ;

VARIABLE _HRB-MA
VARIABLE _HRB-MU
VARIABLE _HRB-PA
VARIABLE _HRB-PU
VARIABLE _HRB-R

: HREQ-BEGIN  ( method-a method-u path-a path-u request -- status )
    _HRB-R ! _HRB-PU ! _HRB-PA ! _HRB-MU ! _HRB-MA !
    _HRB-R @ 0= IF HREQ-S-INVALID EXIT THEN
    _HRB-R @ HREQ.STATE @ HREQ-STATE-EMPTY <> IF
        HREQ-S-STATE _HRB-R @ _HREQ-FAIL EXIT
    THEN
    _HRB-MA @ _HRB-MU @ _HREQ-TOKEN? 0=
    _HRB-PA @ _HRB-PU @ _HREQ-PATH? 0= OR IF
        HREQ-S-INVALID _HRB-R @ _HREQ-FAIL EXIT
    THEN
    HREQ-STATE-BUILDING _HRB-R @ HREQ.STATE !
    _HRB-MA @ _HRB-MU @ _HRB-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    S"  " _HRB-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HRB-PA @ _HRB-PU @ _HRB-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    S"  HTTP/1.1" _HRB-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HREQ-CRLF 2 _HRB-R @ _HREQ-APPEND ;

VARIABLE _HRH-NA
VARIABLE _HRH-NU
VARIABLE _HRH-VA
VARIABLE _HRH-VU
VARIABLE _HRH-R

: HREQ-HEADER  ( name-a name-u value-a value-u request -- status )
    _HRH-R ! _HRH-VU ! _HRH-VA ! _HRH-NU ! _HRH-NA !
    _HRH-R @ HREQ.STATE @ HREQ-STATE-BUILDING <> IF
        HREQ-S-STATE _HRH-R @ _HREQ-FAIL EXIT
    THEN
    _HRH-NA @ _HRH-NU @ _HREQ-TOKEN? 0=
    _HRH-VA @ _HRH-VU @ _HREQ-VALUE? 0= OR IF
        HREQ-S-INVALID _HRH-R @ _HREQ-FAIL EXIT
    THEN
    _HRH-NA @ _HRH-NU @ _HRH-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    S" : " _HRH-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HRH-VA @ _HRH-VU @ _HRH-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HREQ-CRLF 2 _HRH-R @ _HREQ-APPEND DUP 0= IF
        _HRH-NA @ _HRH-NU @ S" Connection" STR-STRI= IF
            _HRH-VA @ _HRH-VU @ S" close" HTTP-COMMA-TOKEN? IF
                _HRH-R @ HREQ.FLAGS DUP @ HREQ-F-CONNECTION-CLOSE OR SWAP !
            THEN
        THEN
    THEN ;

: HREQ-HOST  ( value-a value-u request -- status )
    >R S" Host" 2SWAP R> HREQ-HEADER ;

: HREQ-ACCEPT  ( value-a value-u request -- status )
    >R S" Accept" 2SWAP R> HREQ-HEADER ;

: HREQ-CONTENT-TYPE  ( value-a value-u request -- status )
    >R S" Content-Type" 2SWAP R> HREQ-HEADER ;

: HREQ-USER-AGENT  ( value-a value-u request -- status )
    >R S" User-Agent" 2SWAP R> HREQ-HEADER ;

: HREQ-CONNECTION-CLOSE  ( request -- status )
    >R S" Connection" S" close" R> HREQ-HEADER ;

VARIABLE _HRAU-SA
VARIABLE _HRAU-SU
VARIABLE _HRAU-CA
VARIABLE _HRAU-CU
VARIABLE _HRAU-R

: _HRAU-CLEAR  ( -- )
    0 _HRAU-SA !
    0 _HRAU-SU !
    0 _HRAU-CA !
    0 _HRAU-CU !
    0 _HRAU-R !
    _HRA-CLEAR ;

\ Append a bounded RFC 7235-style Authorization field without requiring
\ callers to join the scheme and credential in temporary storage.  The
\ credential syntax deliberately retains the existing bearer-token policy:
\ one or more visible ASCII bytes with no whitespace or controls.
: _HRAU-BUILD  ( -- status )
    _HRAU-SA @ _HRAU-SU @ _HREQ-TOKEN? 0=
    _HRAU-CA @ _HRAU-CU @ _HREQ-BEARER? 0= OR IF
        HREQ-S-INVALID _HRAU-R @ _HREQ-FAIL EXIT
    THEN
    _HRAU-R @ HREQ.STATE @ HREQ-STATE-BUILDING <> IF
        HREQ-S-STATE _HRAU-R @ _HREQ-FAIL EXIT
    THEN
    S" Authorization: " _HRAU-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HRAU-SA @ _HRAU-SU @ _HRAU-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    S"  " _HRAU-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HRAU-CA @ _HRAU-CU @ _HRAU-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HREQ-CRLF 2 _HRAU-R @ _HREQ-APPEND ;

: HREQ-AUTHORIZATION
  ( scheme-a scheme-u credential-a credential-u request -- status )
    _HRAU-R ! _HRAU-CU ! _HRAU-CA ! _HRAU-SU ! _HRAU-SA !
    ['] _HRAU-BUILD CATCH
    DUP IF
        >R _HRAU-CLEAR R> THROW
    THEN
    DROP
    >R _HRAU-CLEAR R> ;

: HREQ-AUTH-BEARER  ( token-a token-u request -- status )
    >R S" Bearer" 2SWAP R> HREQ-AUTHORIZATION ;

VARIABLE _HRSH-NA
VARIABLE _HRSH-NU
VARIABLE _HRSH-SA
VARIABLE _HRSH-SU
VARIABLE _HRSH-R

: _HRSH-CLEAR  ( -- )
    0 _HRSH-NA ! 0 _HRSH-NU ! 0 _HRSH-SA ! 0 _HRSH-SU ! 0 _HRSH-R !
    _HRA-CLEAR ;

: _HRSH-BUILD  ( -- status )
    _HRSH-NA @ _HRSH-NU @ _HREQ-TOKEN? 0=
    _HRSH-SA @ _HRSH-SU @ _HREQ-BEARER? 0= OR IF
        HREQ-S-INVALID _HRSH-R @ _HREQ-FAIL EXIT
    THEN
    _HRSH-R @ HREQ.STATE @ HREQ-STATE-BUILDING <> IF
        HREQ-S-STATE _HRSH-R @ _HREQ-FAIL EXIT
    THEN
    _HRSH-NA @ _HRSH-NU @ _HRSH-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    S" : " _HRSH-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HRSH-SA @ _HRSH-SU @ _HRSH-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HREQ-CRLF 2 _HRSH-R @ _HREQ-APPEND ;

\ A field whose value is a secret, such as an API key: one or more visible
\ ASCII bytes with no whitespace or controls, as a bearer credential is.
\ Like the Authorization field, it leaves no address of the secret behind.
: HREQ-SECRET-HEADER  ( name-a name-u secret-a secret-u request -- status )
    _HRSH-R ! _HRSH-SU ! _HRSH-SA ! _HRSH-NU ! _HRSH-NA !
    ['] _HRSH-BUILD CATCH
    DUP IF
        >R _HRSH-CLEAR R> THROW
    THEN
    DROP
    >R _HRSH-CLEAR R> ;

: HREQ-CONTENT-LENGTH  ( length request -- status )
    >R DUP 0< IF DROP HREQ-S-INVALID R> _HREQ-FAIL EXIT THEN
    NUM>STR R> >R S" Content-Length" 2SWAP R> HREQ-HEADER ;

: HREQ-SEAL  ( request -- status )
    DUP HREQ.STATE @ HREQ-STATE-BUILDING <> IF
        HREQ-S-STATE SWAP _HREQ-FAIL EXIT
    THEN
    >R _HREQ-CRLF 2 R@ _HREQ-APPEND DUP 0= IF
        HREQ-STATE-SEALED R@ HREQ.STATE !
    THEN
    R> DROP ;

VARIABLE _HRE-A
VARIABLE _HRE-U
VARIABLE _HRE-R

: HREQ-BODY  ( body-a body-u request -- status )
    _HRE-R ! _HRE-U ! _HRE-A !
    _HRE-R @ HREQ.STATE @ HREQ-STATE-BUILDING <> IF
        HREQ-S-STATE _HRE-R @ _HREQ-FAIL EXIT
    THEN
    _HRE-A @ 0= _HRE-U @ 0> AND IF
        HREQ-S-INVALID _HRE-R @ _HREQ-FAIL EXIT
    THEN
    _HRE-U @ _HRE-R @ HREQ-CONTENT-LENGTH ?DUP IF EXIT THEN
    _HREQ-CRLF 2 _HRE-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HRE-A @ _HRE-U @ _HRE-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    HREQ-STATE-SEALED _HRE-R @ HREQ.STATE !
    HREQ-S-OK ;

\ Seals the request around a lent body: the head gets its Content-Length,
\ and the send step sends the body from BODY-A after the head.
: HREQ-BODY-REF  ( body-a body-u request -- status )
    _HRE-R ! _HRE-U ! _HRE-A !
    _HRE-R @ HREQ.STATE @ HREQ-STATE-BUILDING <> IF
        HREQ-S-STATE _HRE-R @ _HREQ-FAIL EXIT
    THEN
    _HRE-U @ 0< _HRE-A @ 0= _HRE-U @ 0> AND OR IF
        HREQ-S-INVALID _HRE-R @ _HREQ-FAIL EXIT
    THEN
    _HRE-U @ _HRE-R @ HREQ-CONTENT-LENGTH ?DUP IF EXIT THEN
    _HREQ-CRLF 2 _HRE-R @ _HREQ-APPEND ?DUP IF EXIT THEN
    _HRE-A @ _HRE-R @ HREQ.BODY-A !
    _HRE-U @ _HRE-R @ HREQ.BODY-U !
    HREQ-STATE-SEALED _HRE-R @ HREQ.STATE !
    HREQ-S-OK ;

\ All the bytes the request sends: its buffer, then any lent body.
: _HREQ-TOTAL  ( request -- u )
    DUP HREQ.LENGTH @ SWAP HREQ.BODY-U @ + ;

\ The bytes to send next: the rest of the buffer, then the rest of the
\ lent body.
: _HREQ-NEXT  ( request -- address count )
    DUP HREQ.SENT @ OVER HREQ.LENGTH @ < IF
        DUP HREQ.BUFFER @ OVER HREQ.SENT @ +
        SWAP DUP HREQ.LENGTH @ SWAP HREQ.SENT @ - EXIT
    THEN
    DUP HREQ.BODY-A @ OVER HREQ.SENT @ + OVER HREQ.LENGTH @ -
    SWAP DUP _HREQ-TOTAL SWAP HREQ.SENT @ - ;

VARIABLE _HRP-PORT
VARIABLE _HRP-R
VARIABLE _HRP-N
VARIABLE _HRP-IO
VARIABLE _HRP-REMAINING

: HREQ-SEND-STEP  ( port request -- pump-status )
    _HRP-R ! _HRP-PORT !
    _HRP-R @ HREQ.STATE @ DUP HREQ-STATE-SENT = IF
        DROP HREQ-PUMP-DONE EXIT
    THEN
    DUP HREQ-STATE-SEALED <> SWAP HREQ-STATE-SENDING <> AND IF
        HREQ-S-STATE _HRP-R @ _HREQ-FAIL DROP HREQ-PUMP-ERROR EXIT
    THEN
    _HRP-R @ _HREQ-TOTAL _HRP-R @ HREQ.SENT @ -
    DUP 0< SWAP 0= OR IF
        HREQ-STATE-SENT _HRP-R @ HREQ.STATE ! HREQ-PUMP-DONE EXIT
    THEN
    HREQ-STATE-SENDING _HRP-R @ HREQ.STATE !
    _HRP-PORT @ NIO-POLL
    _HRP-R @ _HREQ-NEXT DUP _HRP-REMAINING !
    _HRP-PORT @ NIO-SEND
    _HRP-IO ! _HRP-N !
    _HRP-IO @ NIO-S-CANCELLED = IF
        HREQ-S-CANCELLED _HRP-R @ _HREQ-FAIL DROP HREQ-PUMP-CANCELLED EXIT
    THEN
    _HRP-IO @ NIO-S-OK <> IF
        HREQ-S-TRANSPORT _HRP-R @ _HREQ-FAIL DROP HREQ-PUMP-ERROR EXIT
    THEN
    _HRP-N @ 0< _HRP-N @ _HRP-REMAINING @ > OR IF
        HREQ-S-TRANSPORT _HRP-R @ _HREQ-FAIL DROP HREQ-PUMP-ERROR EXIT
    THEN
    _HRP-N @ 0= IF HREQ-PUMP-IDLE EXIT THEN
    _HRP-N @ _HRP-R @ HREQ.SENT +!
    _HRP-R @ HREQ.SENT @ _HRP-R @ _HREQ-TOTAL = IF
        HREQ-STATE-SENT _HRP-R @ HREQ.STATE ! HREQ-PUMP-DONE
    ELSE
        HREQ-PUMP-PROGRESS
    THEN ;
