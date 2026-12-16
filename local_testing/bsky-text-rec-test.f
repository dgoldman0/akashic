\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ Focused executable contract for the exact Bluesky text-record encoder.

PROVIDED bluesky-text-record-test

VARIABLE _btrt-failed
VARIABLE _btrt-check
VARIABLE _btrt-expected-u
VARIABLE _btrt-scan-a
VARIABLE _btrt-scan-u
VARIABLE _btrt-scan-byte

CREATE _btrt-work-a-raw BSKY-TEXT-RECORD-WORKSPACE-SIZE 7 + ALLOT
CREATE _btrt-work-b-raw BSKY-TEXT-RECORD-WORKSPACE-SIZE 7 + ALLOT
\ The longest record of a text with no facets: each of its 3,000 bytes as
\ six JSON bytes, and the record's own 75.
18075 CONSTANT _btrt-body-max
CREATE _btrt-output-a _btrt-body-max 1+ ALLOT
CREATE _btrt-output-b 256 ALLOT
CREATE _btrt-expected 256 ALLOT
CREATE _btrt-special 5 ALLOT
CREATE _btrt-malformed 2 ALLOT
CREATE _btrt-max-text BSKY-TEXT-RECORD-TEXT-MAX 1+ ALLOT
CREATE _btrt-adjacent 85 ALLOT

: _btrt-work-a  ( -- workspace )
    _btrt-work-a-raw 7 + -8 AND ;

: _btrt-work-b  ( -- workspace )
    _btrt-work-b-raw 7 + -8 AND ;

: _btrt-assert  ( flag -- )
    1 _btrt-check +!
    0= IF
        -1 _btrt-failed !
        ." BSKY TEXT RECORD ASSERT " _btrt-check @ . CR
    THEN ;

: _btrt-status  ( actual expected -- )
    = _btrt-assert ;

: _btrt-all-byte?  ( address length byte -- flag )
    _btrt-scan-byte !
    _btrt-scan-u !
    _btrt-scan-a !
    _btrt-scan-u @ 0 ?DO
        _btrt-scan-a @ I + C@ _btrt-scan-byte @ <> IF
            0 UNLOOP EXIT
        THEN
    LOOP
    -1 ;

: _btrt-exp-reset  ( -- )
    0 _btrt-expected-u ! ;

: _btrt-exp-char  ( character -- )
    _btrt-expected _btrt-expected-u @ + C!
    1 _btrt-expected-u +! ;

: _btrt-exp-append  ( address length -- )
    DUP >R
    _btrt-expected _btrt-expected-u @ + SWAP MOVE
    R> _btrt-expected-u +! ;

: _btrt-exp-prefix  ( -- )
    _btrt-exp-reset
    [CHAR] { _btrt-exp-char
    [CHAR] " _btrt-exp-char S" $type" _btrt-exp-append
    [CHAR] " _btrt-exp-char [CHAR] : _btrt-exp-char
    [CHAR] " _btrt-exp-char S" app.bsky.feed.post" _btrt-exp-append
    [CHAR] " _btrt-exp-char [CHAR] , _btrt-exp-char
    [CHAR] " _btrt-exp-char S" text" _btrt-exp-append
    [CHAR] " _btrt-exp-char [CHAR] : _btrt-exp-char
    [CHAR] " _btrt-exp-char ;

: _btrt-exp-suffix  ( timestamp-a timestamp-u -- )
    [CHAR] " _btrt-exp-char [CHAR] , _btrt-exp-char
    [CHAR] " _btrt-exp-char S" createdAt" _btrt-exp-append
    [CHAR] " _btrt-exp-char [CHAR] : _btrt-exp-char
    [CHAR] " _btrt-exp-char
    _btrt-exp-append
    [CHAR] " _btrt-exp-char [CHAR] } _btrt-exp-char ;

: _btrt-exp-record  ( text-a text-u timestamp-a timestamp-u -- )
    2>R _btrt-exp-prefix _btrt-exp-append 2R> _btrt-exp-suffix ;

: _btrt-exact?  ( output written -- flag )
    _btrt-expected _btrt-expected-u @ COMPARE 0= ;

\ A record of a text with no mentions, whose mention list is empty.
: _btrt-encode
  \ ( epoch-ms text-a text-u destination capacity workspace -- written status )
    >R 2>R 0 0 2R> R> BSKY-TEXT-RECORD-ENCODE ;

: _btrt-measure  ( text-a text-u workspace -- written status )
    >R 0 0 R> BSKY-TEXT-RECORD-MEASURE ;

: _btrt-encode-ok
  \ ( epoch-ms text-a text-u destination capacity workspace -- written )
    _btrt-encode
    BSKY-TEXT-RECORD-S-OK _btrt-status ;

: _btrt-setup-bytes  ( -- )
    [CHAR] A _btrt-special C!
    [CHAR] " _btrt-special 1+ C!
    [CHAR] \ _btrt-special 2 + C!
    10 _btrt-special 3 + C!
    1 _btrt-special 4 + C!
    0xC0 _btrt-malformed C!
    0xAF _btrt-malformed 1+ C! ;

: _btrt-test-vocabulary  ( -- )
    BSKY-TEXT-RECORD-TEXT-MAX 3000 = _btrt-assert
    BSKY-TEXT-RECORD-WORKSPACE-SIZE 184 = _btrt-assert
    0 BSKY-TEXT-RECORD-MAX 87 = _btrt-assert
    3000 BSKY-TEXT-RECORD-MAX 143087 = _btrt-assert
    BSKY-TEXT-RECORD-S-OK BSKY-TEXT-RECORD-STATUS-VALID? _btrt-assert
    BSKY-TEXT-RECORD-S-INTERNAL BSKY-TEXT-RECORD-STATUS-VALID? _btrt-assert
    -1 BSKY-TEXT-RECORD-STATUS-VALID? 0= _btrt-assert
    0 0 _btrt-work-a _btrt-measure
    BSKY-TEXT-RECORD-S-OK _btrt-status 75 = _btrt-assert
    S" hello" _btrt-work-a _btrt-measure
    BSKY-TEXT-RECORD-S-OK _btrt-status 80 = _btrt-assert
    _btrt-work-a BSKY-TEXT-RECORD-WORKSPACE-SIZE 0 _btrt-all-byte? _btrt-assert ;

: _btrt-test-exact  ( -- )
    0 0 S" 1970-01-01T00:00:00Z" _btrt-exp-record
    _btrt-output-a 256 165 FILL
    _btrt-work-a BSKY-TEXT-RECORD-WORKSPACE-SIZE 90 FILL
    0 0 0 _btrt-output-a 256 _btrt-work-a _btrt-encode-ok
    DUP _btrt-output-a SWAP _btrt-exact? _btrt-assert
    _btrt-output-a + C@ 165 = _btrt-assert
    _btrt-work-a BSKY-TEXT-RECORD-WORKSPACE-SIZE 0
    _btrt-all-byte? _btrt-assert

    S" hello" S" 2024-06-15T15:30:00Z" _btrt-exp-record
    1718465400123 S" hello" _btrt-output-a 256 _btrt-work-a
    _btrt-encode-ok
    DUP 80 = _btrt-assert
    _btrt-output-a SWAP _btrt-exact? _btrt-assert

    0 0 S" 9999-12-31T23:59:59Z" _btrt-exp-record
    _BSKYTR-EPOCH-MS-MAX 0 0 _btrt-output-a 256 _btrt-work-a
    _btrt-encode-ok
    DUP 75 = _btrt-assert
    _btrt-output-a SWAP _btrt-exact? _btrt-assert ;

: _btrt-test-escaping  ( -- )
    _btrt-exp-prefix
    [CHAR] A _btrt-exp-char
    [CHAR] \ _btrt-exp-char [CHAR] " _btrt-exp-char
    [CHAR] \ _btrt-exp-char [CHAR] \ _btrt-exp-char
    [CHAR] \ _btrt-exp-char [CHAR] n _btrt-exp-char
    [CHAR] \ _btrt-exp-char [CHAR] u _btrt-exp-char
    [CHAR] 0 _btrt-exp-char [CHAR] 0 _btrt-exp-char
    [CHAR] 0 _btrt-exp-char [CHAR] 1 _btrt-exp-char
    S" 1970-01-01T00:00:00Z" _btrt-exp-suffix
    0 _btrt-special 5 _btrt-output-a 256 _btrt-work-a
    _btrt-encode-ok
    _btrt-output-a SWAP _btrt-exact? _btrt-assert

    0xE2 _btrt-special C!
    0x98 _btrt-special 1+ C!
    0x83 _btrt-special 2 + C!
    _btrt-special 3 S" 1970-01-01T00:00:00Z" _btrt-exp-record
    0 _btrt-special 3 _btrt-output-a 256 _btrt-work-a
    _btrt-encode-ok
    _btrt-output-a SWAP _btrt-exact? _btrt-assert ;

: _btrt-test-bounds  ( -- )
    _btrt-output-a 256 165 FILL
    0 S" hello" _btrt-output-a 79 _btrt-work-a
    _btrt-encode
    BSKY-TEXT-RECORD-S-CAPACITY _btrt-status 0= _btrt-assert
    _btrt-output-a 256 165 _btrt-all-byte? _btrt-assert

    0 _btrt-malformed 2 _btrt-output-a 256 _btrt-work-a
    _btrt-encode
    BSKY-TEXT-RECORD-S-UTF8 _btrt-status 0= _btrt-assert
    _btrt-output-a 256 165 _btrt-all-byte? _btrt-assert

    -1 0 0 _btrt-output-a 256 _btrt-work-a
    _btrt-encode
    BSKY-TEXT-RECORD-S-RANGE _btrt-status 0= _btrt-assert
    _BSKYTR-EPOCH-MS-MAX 1+ 0 0 _btrt-output-a 256 _btrt-work-a
    _btrt-encode
    BSKY-TEXT-RECORD-S-RANGE _btrt-status 0= _btrt-assert

    _btrt-max-text BSKY-TEXT-RECORD-TEXT-MAX 1+ [CHAR] a FILL
    0 _btrt-max-text BSKY-TEXT-RECORD-TEXT-MAX 1+
    _btrt-output-a _btrt-body-max _btrt-work-a
    _btrt-encode
    BSKY-TEXT-RECORD-S-TEXT _btrt-status 0= _btrt-assert
    _btrt-output-a 256 165 _btrt-all-byte? _btrt-assert

    0 0 0 _btrt-output-a 256 0 _btrt-encode
    BSKY-TEXT-RECORD-S-INVALID _btrt-status 0= _btrt-assert
    0 0 0 _btrt-output-a 256 _btrt-work-a 1+
    _btrt-encode
    BSKY-TEXT-RECORD-S-INVALID _btrt-status 0= _btrt-assert
    0 0 0 0 75 _btrt-work-a _btrt-encode
    BSKY-TEXT-RECORD-S-INVALID _btrt-status 0= _btrt-assert
    0 0 0 _btrt-output-a -1 _btrt-work-a _btrt-encode
    BSKY-TEXT-RECORD-S-INVALID _btrt-status 0= _btrt-assert
    _btrt-output-a 256 165 _btrt-all-byte? _btrt-assert ;

: _btrt-test-alias-and-adjacency  ( -- )
    S" hi" _btrt-output-a SWAP MOVE
    0 _btrt-output-a 2 _btrt-output-a 80 _btrt-work-a
    _btrt-encode
    BSKY-TEXT-RECORD-S-ALIAS _btrt-status 0= _btrt-assert
    _btrt-output-a C@ [CHAR] h = _btrt-assert

    0 0 0 _btrt-work-a 75 _btrt-work-a _btrt-encode
    BSKY-TEXT-RECORD-S-ALIAS _btrt-status 0= _btrt-assert

    S" hi" _btrt-work-a SWAP MOVE
    0 _btrt-work-a 2
    _btrt-output-a 80 _btrt-work-a _btrt-encode
    BSKY-TEXT-RECORD-S-ALIAS _btrt-status 0= _btrt-assert
    _btrt-work-a 2 _btrt-work-a _btrt-measure
    BSKY-TEXT-RECORD-S-ALIAS _btrt-status 0= _btrt-assert

    S" hello" _btrt-adjacent 80 + SWAP MOVE
    1718465400123 _btrt-adjacent 80 + 5
    _btrt-adjacent 80 _btrt-work-a _btrt-encode-ok
    80 = _btrt-assert
    _btrt-adjacent 80 + 5 S" hello" COMPARE 0= _btrt-assert ;

: _btrt-test-protocol-maximum  ( -- )
    _btrt-max-text BSKY-TEXT-RECORD-TEXT-MAX [CHAR] " FILL
    _btrt-max-text BSKY-TEXT-RECORD-TEXT-MAX _btrt-work-a
    _btrt-measure
    BSKY-TEXT-RECORD-S-OK _btrt-status 6075 = _btrt-assert
    0 _btrt-max-text BSKY-TEXT-RECORD-TEXT-MAX
    _btrt-output-a _btrt-body-max _btrt-work-a
    _btrt-encode-ok 6075 = _btrt-assert
    _btrt-output-a 38 + C@ [CHAR] \ = _btrt-assert
    _btrt-output-a 39 + C@ [CHAR] " = _btrt-assert

    _btrt-max-text BSKY-TEXT-RECORD-TEXT-MAX 0 FILL
    0 _btrt-max-text BSKY-TEXT-RECORD-TEXT-MAX
    _btrt-output-a _btrt-body-max _btrt-work-a
    _btrt-encode-ok
    _btrt-body-max = _btrt-assert
    _btrt-output-a 38 + C@ [CHAR] \ = _btrt-assert
    _btrt-output-a 39 + C@ [CHAR] u = _btrt-assert
    _btrt-output-a 40 + C@ [CHAR] 0 = _btrt-assert ;

\ How many times NEEDLE occurs in TEXT.
VARIABLE _btrt-n
: _btrt-count  ( text-a text-u needle-a needle-u -- n )
    0 _btrt-n !
    2OVER NIP OVER - 1+ 0 MAX 0 ?DO
        3 PICK I + OVER 3 PICK 3 PICK COMPARE 0= IF 1 _btrt-n +! THEN
    LOOP
    2DROP 2DROP _btrt-n @ ;

: _btrt-facet-text  ( -- a u )
    S" Hi #tag see https://example.com/x. #123 #ok! (http://a.b) x#no" ;

\ Links and tags are facets: #tag, the link less its full stop, #ok less
\ its mark, and the link in parentheses less its closing one; #123 is all
\ digits and x#no starts no word.  The record is the length MEASURE says.
: _btrt-test-facets  ( -- )
    _btrt-facet-text _btrt-work-a _btrt-measure
    BSKY-TEXT-RECORD-S-OK _btrt-status 592 = _btrt-assert
    1700000000000 _btrt-facet-text _btrt-output-a 1024 _btrt-work-a
    _btrt-encode-ok DUP 592 = _btrt-assert
    _btrt-output-a SWAP
    2DUP S" facet#tag" _btrt-count 2 = _btrt-assert
    2DUP S" facet#link" _btrt-count 2 = _btrt-assert
    2DUP S" byteStart" _btrt-count 4 = _btrt-assert
    \ The link's value leaves out the full stop the text has after it.
    2DUP S" example.com/x" _btrt-count 2 = _btrt-assert
    2DUP S" example.com/x." _btrt-count 1 = _btrt-assert
    2DUP S" a.b)" _btrt-count 1 = _btrt-assert
    S" #123" _btrt-count 1 = _btrt-assert
    \ A post with neither has no facets.
    0 S" plain" _btrt-output-a 256 _btrt-work-a _btrt-encode-ok
    _btrt-output-a SWAP S" facets" _btrt-count 0= _btrt-assert ;

\ ---- Mentions ----

CREATE _btrt-dids 128 ALLOT
VARIABLE _btrt-dids-u

\ DID-A DID-U joins the mention list: two little-endian bytes of its
\ length, then the DID.
: _btrt-did,  ( did-a did-u -- )
    DUP _btrt-dids _btrt-dids-u @ + C!
    DUP 8 RSHIFT _btrt-dids _btrt-dids-u @ + 1+ C!
    2 _btrt-dids-u +!
    DUP >R _btrt-dids _btrt-dids-u @ + SWAP MOVE R> _btrt-dids-u +! ;

: _btrt-alice$  ( -- a u ) S" did:plc:aaaaaaaaaaaaaaaaaaaaaaaa" ;
: _btrt-bob$  ( -- a u ) S" did:web:bob.test" ;
: _btrt-dids$  ( -- a u ) _btrt-dids _btrt-dids-u @ ;

\ Two mentions with a link between that has an "@" of its own, and a full
\ stop after the second handle.
: _btrt-mention-text  ( -- a u )
    S" Hi @alice.example.com, see https://example.com/@bob and @bob.test." ;

: _btrt-exp-key  ( a u -- )
    [CHAR] " _btrt-exp-char _btrt-exp-append
    [CHAR] " _btrt-exp-char [CHAR] : _btrt-exp-char ;

: _btrt-exp-string  ( a u -- )
    [CHAR] " _btrt-exp-char _btrt-exp-append [CHAR] " _btrt-exp-char ;

\ The facet the first mention is, at bytes 3 to 21, naming alice's DID.
: _btrt-exp-alice  ( -- )
    _btrt-exp-reset
    [CHAR] { _btrt-exp-char S" index" _btrt-exp-key [CHAR] { _btrt-exp-char
    S" byteStart" _btrt-exp-key S" 3" _btrt-exp-append [CHAR] , _btrt-exp-char
    S" byteEnd" _btrt-exp-key S" 21" _btrt-exp-append [CHAR] } _btrt-exp-char
    [CHAR] , _btrt-exp-char S" features" _btrt-exp-key
    [CHAR] [ _btrt-exp-char [CHAR] { _btrt-exp-char
    S" $type" _btrt-exp-key S" app.bsky.richtext.facet#mention" _btrt-exp-string
    [CHAR] , _btrt-exp-char S" did" _btrt-exp-key _btrt-alice$ _btrt-exp-string
    [CHAR] } _btrt-exp-char [CHAR] ] _btrt-exp-char [CHAR] } _btrt-exp-char ;

\ Each mention is found in turn: where its "@" is and where its handle
\ ends.  The link's "@bob" is the link's, and the full stop after bob.test
\ is not the handle's; an address and a lone "@" are no mentions.
: _btrt-test-mention-scan  ( -- )
    0 _btrt-mention-text _btrt-work-a BSKY-TEXT-RECORD-MENTION _btrt-assert
    21 = _btrt-assert 3 = _btrt-assert
    21 _btrt-mention-text _btrt-work-a BSKY-TEXT-RECORD-MENTION _btrt-assert
    65 = _btrt-assert 56 = _btrt-assert
    65 _btrt-mention-text _btrt-work-a BSKY-TEXT-RECORD-MENTION 0= _btrt-assert
    0 S" mail x@alice.example.com, or @ now" _btrt-work-a
        BSKY-TEXT-RECORD-MENTION 0= _btrt-assert
    _btrt-work-a BSKY-TEXT-RECORD-WORKSPACE-SIZE 0 _btrt-all-byte? _btrt-assert ;

\ Each mention names the DID the list gives it, in order, beside the link;
\ the record is the length MEASURE says.
: _btrt-test-mention-record  ( -- )
    0 _btrt-dids-u ! _btrt-alice$ _btrt-did, _btrt-bob$ _btrt-did,
    _btrt-mention-text _btrt-dids$ _btrt-work-a BSKY-TEXT-RECORD-MEASURE
    BSKY-TEXT-RECORD-S-OK _btrt-status
    1700000000000 _btrt-mention-text _btrt-dids$ _btrt-output-a 1024 _btrt-work-a
        BSKY-TEXT-RECORD-ENCODE BSKY-TEXT-RECORD-S-OK _btrt-status
    TUCK = _btrt-assert
    _btrt-output-a SWAP
    2DUP S" facet#mention" _btrt-count 2 = _btrt-assert
    2DUP S" facet#link" _btrt-count 1 = _btrt-assert
    \ The link's run, in the text and as its uri.
    2DUP S" example.com/@bob" _btrt-count 2 = _btrt-assert
    2DUP _btrt-bob$ _btrt-count 1 = _btrt-assert
    2DUP S" byteStart" _btrt-count 3 = _btrt-assert
    _btrt-exp-alice _btrt-expected _btrt-expected-u @ _btrt-count 1 = _btrt-assert
    _btrt-work-a BSKY-TEXT-RECORD-WORKSPACE-SIZE 0 _btrt-all-byte? _btrt-assert ;

\ A mention with no DID left, a DID with no mention, a DID that is none, a
\ list cut short and a list over the record each refuse before a byte is
\ written.
: _btrt-mention-refused  ( -- )
    _btrt-output-a 256 165 FILL
    1700000000000 _btrt-mention-text _btrt-dids$ _btrt-output-a 1024 _btrt-work-a
        BSKY-TEXT-RECORD-ENCODE BSKY-TEXT-RECORD-S-MENTION _btrt-status
    0= _btrt-assert
    _btrt-output-a 256 165 _btrt-all-byte? _btrt-assert ;

: _btrt-test-mention-refusals  ( -- )
    0 _btrt-dids-u ! _btrt-alice$ _btrt-did, _btrt-mention-refused
    _btrt-bob$ _btrt-did, _btrt-alice$ _btrt-did, _btrt-mention-refused
    0 _btrt-dids-u ! _btrt-alice$ _btrt-did, S" nope!" _btrt-did, _btrt-mention-refused
    0 _btrt-dids-u ! _btrt-alice$ _btrt-did, _btrt-bob$ _btrt-did,
    -1 _btrt-dids-u +! _btrt-mention-refused
    0 _btrt-dids-u ! _btrt-mention-refused
    _btrt-mention-text _btrt-dids$ _btrt-work-a BSKY-TEXT-RECORD-MEASURE
    BSKY-TEXT-RECORD-S-MENTION _btrt-status 0= _btrt-assert
    0 _btrt-dids-u ! _btrt-alice$ _btrt-did, _btrt-bob$ _btrt-did,
    1700000000000 _btrt-mention-text _btrt-output-a _btrt-dids-u @
        _btrt-output-a 1024 _btrt-work-a
        BSKY-TEXT-RECORD-ENCODE BSKY-TEXT-RECORD-S-ALIAS _btrt-status
    0= _btrt-assert
    _btrt-work-a BSKY-TEXT-RECORD-WORKSPACE-SIZE 0 _btrt-all-byte? _btrt-assert ;

: _btrt-test-independent-workspaces  ( -- )
    0 S" one" _btrt-output-a 256 _btrt-work-a _btrt-encode-ok DROP
    0 S" two" _btrt-output-b 256 _btrt-work-b _btrt-encode-ok DROP
    _btrt-output-a 78 _btrt-output-b 78 COMPARE 0<> _btrt-assert
    _btrt-work-a BSKY-TEXT-RECORD-WORKSPACE-SIZE 0
    _btrt-all-byte? _btrt-assert
    _btrt-work-b BSKY-TEXT-RECORD-WORKSPACE-SIZE 0
    _btrt-all-byte? _btrt-assert
    0 BSKY-TEXT-RECORD-WORKSPACE-CLEAR
    BSKY-TEXT-RECORD-S-INVALID _btrt-status
    _btrt-work-a 1+ BSKY-TEXT-RECORD-WORKSPACE-CLEAR
    BSKY-TEXT-RECORD-S-INVALID _btrt-status ;

: _BTRT-RUN  ( -- )
    0 _btrt-failed !
    0 _btrt-check !
    _btrt-setup-bytes
    _btrt-test-vocabulary
    _btrt-test-exact
    _btrt-test-escaping
    _btrt-test-bounds
    _btrt-test-alias-and-adjacency
    _btrt-test-protocol-maximum
    _btrt-test-facets
    _btrt-test-mention-scan
    _btrt-test-mention-record
    _btrt-test-mention-refusals
    _btrt-test-independent-workspaces
    DEPTH 0= _btrt-assert
    _btrt-failed @ IF
        ." BSKY TEXT RECORD FAIL" CR
    ELSE
        ." BSKY TEXT RECORD PASS" CR
    THEN ;
