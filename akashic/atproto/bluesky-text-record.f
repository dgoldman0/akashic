\ =====================================================================
\  bluesky-text-record.f - Exact caller-owned Bluesky post record
\ =====================================================================
\  Encodes one app.bsky.feed.post record of plain text into caller-owned
\  storage: the text, its links, mentions and tags as rich-text facets,
\  and when it was created.  Trusted Unix epoch milliseconds are injected by the
\  caller and formatted as canonical whole-second UTC RFC3339.
\
\  Facets follow app.bsky.richtext.facet: each names a range of the
\  text's UTF-8 bytes and one feature.  A link is a run of non-blank bytes
\  that begins "https://" or "http://" at the text's start, after a blank
\  (space, tab, line feed, carriage return) or after "(", less the punctuation
\  that ends a sentence after it; its feature names the run.  A tag is "#"
\  at the text's start or after a blank, then a run of non-blank bytes
\  less the punctuation after it, not all digits and at most 64 scalars;
\  its feature names the run without the "#".  A tag inside a link is part
\  of the link.  A mention is "@" where a link may start, then a handle
\  (handle.f): the run of letters, digits, dots and hyphens after it, less
\  the dots and hyphens after its last letter or digit.  Its feature names
\  the DID the handle resolves to, which the caller looked up and hands in
\  a mention list, the DIDs in the order the mentions come: each two
\  little-endian bytes of length, then the DID.  Every mention takes the
\  next DID, and a mention with none, a DID left over or one that is no
\  DID refuses the record (MENTION): a mention is never written as plain
\  text, nor a facet with no DID.  BSKY-TEXT-RECORD-MENTION finds the
\  mentions a caller looks up.
\
\  MEASURE answers the exact record's length by running the encoder over
\  a counter, so the measure and the record are one definition.  ENCODE
\  checks that the destination holds that many bytes before it writes
\  one, so a refusal leaves the destination as it was.
\  BSKY-TEXT-RECORD-MAX bounds the record of any text of a length, for a
\  caller that sizes storage before it has the text, and
\  BSKY-TEXT-RECORD-MENTIONS-MAX what a mention list of a length adds.
\ =====================================================================

REQUIRE ../utils/memory-span.f
REQUIRE ../utils/caller-span.f
REQUIRE ../utils/buffer-writer.f
REQUIRE ../utils/json-writer.f
REQUIRE ../utils/datetime.f
REQUIRE handle.f
REQUIRE did.f

PROVIDED akashic-bsky-text-rec

0 CONSTANT BSKY-TEXT-RECORD-S-OK
1 CONSTANT BSKY-TEXT-RECORD-S-INVALID
2 CONSTANT BSKY-TEXT-RECORD-S-CAPACITY
3 CONSTANT BSKY-TEXT-RECORD-S-ALIAS
4 CONSTANT BSKY-TEXT-RECORD-S-UTF8
5 CONSTANT BSKY-TEXT-RECORD-S-TEXT
6 CONSTANT BSKY-TEXT-RECORD-S-RANGE
7 CONSTANT BSKY-TEXT-RECORD-S-PROTECTED
8 CONSTANT BSKY-TEXT-RECORD-S-PLATFORM
9 CONSTANT BSKY-TEXT-RECORD-S-INTERNAL
10 CONSTANT BSKY-TEXT-RECORD-S-MENTION   \ a mention with no DID, or one too many

\ The lexicon's two bounds on a post's text: its UTF-8 bytes, and its
\ characters as extended grapheme clusters, which the record does not
\ count; a caller that offers the text to a person counts them.
3000 CONSTANT BSKY-TEXT-RECORD-TEXT-MAX
300 CONSTANT BSKY-TEXT-RECORD-GRAPHEME-MAX

DT-EPOCH-S-MAX 1000 * 999 + CONSTANT _BSKYTR-EPOCH-MS-MAX

 0 CONSTANT _BSKYTRW-EPOCH-MS
 8 CONSTANT _BSKYTRW-TEXT-A
16 CONSTANT _BSKYTRW-TEXT-U
24 CONSTANT _BSKYTRW-DESTINATION
32 CONSTANT _BSKYTRW-CAPACITY
40 CONSTANT _BSKYTRW-BODY-U
48 CONSTANT _BSKYTRW-COUNTING   \ the encoder counts bytes rather than writing
56 CONSTANT _BSKYTRW-COUNT
64 CONSTANT _BSKYTRW-FROM       \ where the search for facets goes on
72 CONSTANT _BSKYTRW-ANY        \ a facet has been written
80 CONSTANT _BSKYTRW-F-START    \ the facet in hand
88 CONSTANT _BSKYTRW-F-END
96 CONSTANT _BSKYTRW-F-KIND
104 CONSTANT _BSKYTRW-DIDS-A     \ the mention list
112 CONSTANT _BSKYTRW-DIDS-U
120 CONSTANT _BSKYTRW-DID-AT     \ where the next mention's DID is
128 CONSTANT _BSKYTRW-HEADER-SIZE

_BSKYTRW-HEADER-SIZE CONSTANT _BSKYTRW-WRITER-OFF
_BSKYTRW-WRITER-OFF CBW-SIZE + CONSTANT _BSKYTRW-TIMESTAMP-OFF
_BSKYTRW-TIMESTAMP-OFF DT-RFC3339-UTC-S-LENGTH + 7 + -8 AND
    CONSTANT BSKY-TEXT-RECORD-WORKSPACE-SIZE

: _BSKYTRW.EPOCH-MS     ( workspace -- field ) _BSKYTRW-EPOCH-MS + ;
: _BSKYTRW.TEXT-A       ( workspace -- field ) _BSKYTRW-TEXT-A + ;
: _BSKYTRW.TEXT-U       ( workspace -- field ) _BSKYTRW-TEXT-U + ;
: _BSKYTRW.DESTINATION  ( workspace -- field ) _BSKYTRW-DESTINATION + ;
: _BSKYTRW.CAPACITY     ( workspace -- field ) _BSKYTRW-CAPACITY + ;
: _BSKYTRW.BODY-U       ( workspace -- field ) _BSKYTRW-BODY-U + ;
: _BSKYTRW.COUNTING     ( workspace -- field ) _BSKYTRW-COUNTING + ;
: _BSKYTRW.COUNT        ( workspace -- field ) _BSKYTRW-COUNT + ;
: _BSKYTRW.FROM         ( workspace -- field ) _BSKYTRW-FROM + ;
: _BSKYTRW.ANY          ( workspace -- field ) _BSKYTRW-ANY + ;
: _BSKYTRW.F-START      ( workspace -- field ) _BSKYTRW-F-START + ;
: _BSKYTRW.F-END        ( workspace -- field ) _BSKYTRW-F-END + ;
: _BSKYTRW.F-KIND       ( workspace -- field ) _BSKYTRW-F-KIND + ;
: _BSKYTRW.DIDS-A       ( workspace -- field ) _BSKYTRW-DIDS-A + ;
: _BSKYTRW.DIDS-U       ( workspace -- field ) _BSKYTRW-DIDS-U + ;
: _BSKYTRW.DID-AT       ( workspace -- field ) _BSKYTRW-DID-AT + ;
: _BSKYTRW.WRITER       ( workspace -- writer ) _BSKYTRW-WRITER-OFF + ;
: _BSKYTRW.TIMESTAMP    ( workspace -- address ) _BSKYTRW-TIMESTAMP-OFF + ;

\ The decimal digits of N, at least 0.
: _BSKYTR-DIGITS  ( n -- digits )
    1 SWAP BEGIN DUP 9 > WHILE 10 / SWAP 1+ SWAP REPEAT DROP ;

\ BSKY-TEXT-RECORD-MAX ( text-u -- bytes )
\   The longest record a text of TEXT-U bytes makes.  Each text byte takes
\   at most six JSON bytes, in the text and again in a facet's value, and
\   the record's own members 87 bytes with its facets' list.  A facet
\   covers at least two bytes and starts the text or follows a blank, so a
\   text holds at most (TEXT-U + 1) / 3 of them, each at most 99 bytes
\   beside its value and its two offsets.
: BSKY-TEXT-RECORD-MAX  ( text-u -- bytes )
    0 MAX DUP 12 * 87 +
    OVER 1+ 3 /
    ROT _BSKYTR-DIGITS 2* 99 + * + ;

\ BSKY-TEXT-RECORD-MENTIONS-MAX ( dids-u -- bytes )
\   The most a mention list of DIDS-U bytes adds to a record: each entry
\   takes at least two bytes of length and the shortest DID, and its facet
\   at most 110 bytes beside its DID and its two offsets, which a text's
\   length bounds.
: BSKY-TEXT-RECORD-MENTIONS-MAX  ( dids-u -- bytes )
    0 MAX DUP 2 DID-LENGTH-MIN + / 1+
    BSKY-TEXT-RECORD-TEXT-MAX _BSKYTR-DIGITS 2* 110 + * + ;

: BSKY-TEXT-RECORD-STATUS-VALID?  ( status -- flag )
    DUP BSKY-TEXT-RECORD-S-OK >=
    SWAP BSKY-TEXT-RECORD-S-MENTION <= AND ;

: _BSKYTR-6DUP  ( x1 x2 x3 x4 x5 x6 -- x1 x2 x3 x4 x5 x6 x1 x2 x3 x4 x5 x6 )
    5 PICK 5 PICK 5 PICK 5 PICK 5 PICK 5 PICK ;

: _BSKYTR-DROP6  ( x1 x2 x3 x4 x5 x6 -- )
    2DROP 2DROP 2DROP ;

: _BSKYTR-RETURN6  ( x1 x2 x3 x4 x5 x6 status -- status )
    >R _BSKYTR-DROP6 R> ;

: _BSKYTR-WIPE  ( workspace -- )
    BSKY-TEXT-RECORD-WORKSPACE-SIZE 0 FILL ;

: _BSKYTR-CALLER>STATUS  ( caller-status -- status )
    DUP CALLER-SPAN-S-OK = IF DROP BSKY-TEXT-RECORD-S-OK EXIT THEN
    DUP CALLER-SPAN-S-RANGE = IF DROP BSKY-TEXT-RECORD-S-RANGE EXIT THEN
    DUP CALLER-SPAN-S-PROTECTED = IF
        DROP BSKY-TEXT-RECORD-S-PROTECTED EXIT
    THEN
    DROP BSKY-TEXT-RECORD-S-PLATFORM ;

: _BSKYTR-FIXED-STATUS  ( address length -- status )
    OVER 0= IF 2DROP BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    OVER 7 AND IF 2DROP BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    CALLER-SPAN-STATUS _BSKYTR-CALLER>STATUS ;

: _BSKYTR-OUTPUT-STATUS  ( address capacity -- status )
    DUP 0< IF 2DROP BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    DUP 0= IF 2DROP BSKY-TEXT-RECORD-S-CAPACITY EXIT THEN
    OVER 0= IF 2DROP BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    CALLER-SPAN-STATUS _BSKYTR-CALLER>STATUS ;

: _BSKYTR-TEXT-STATUS  ( address length -- status )
    DUP 0< IF 2DROP BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    DUP BSKY-TEXT-RECORD-TEXT-MAX > IF
        2DROP BSKY-TEXT-RECORD-S-TEXT EXIT
    THEN
    DUP 0= IF 2DROP BSKY-TEXT-RECORD-S-OK EXIT THEN
    OVER 0= IF 2DROP BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    2DUP CALLER-SPAN-STATUS _BSKYTR-CALLER>STATUS
    DUP IF >R 2DROP R> EXIT THEN DROP
    UTF8-VALID? IF
        BSKY-TEXT-RECORD-S-OK
    ELSE
        BSKY-TEXT-RECORD-S-UTF8
    THEN ;

\ ---------------------------------------------------------------------
\  The encoder, writing or counting
\ ---------------------------------------------------------------------

: _BSKYTR-SUBORDINATE-STATUS  ( writer-status -- status )
    CBW-S-OK = IF
        BSKY-TEXT-RECORD-S-OK
    ELSE
        BSKY-TEXT-RECORD-S-INTERNAL
    THEN ;

: _BSKYTR-COUNTING?  ( workspace -- flag ) _BSKYTRW.COUNTING @ 0<> ;

: _BSKYTR-CHAR  ( character workspace -- status )
    DUP _BSKYTR-COUNTING? IF
        NIP 1 SWAP _BSKYTRW.COUNT +! BSKY-TEXT-RECORD-S-OK EXIT
    THEN
    _BSKYTRW.WRITER CBW-CHAR _BSKYTR-SUBORDINATE-STATUS ;

: _BSKYTR-STRING  ( address length workspace -- status )
    DUP _BSKYTR-COUNTING? IF
        >R JSONW-STRING-MEASURE IF DROP R> DROP BSKY-TEXT-RECORD-S-INTERNAL EXIT THEN
        R> _BSKYTRW.COUNT +! BSKY-TEXT-RECORD-S-OK EXIT
    THEN
    _BSKYTRW.WRITER JSONW-STRING _BSKYTR-SUBORDINATE-STATUS ;

: _BSKYTR-NUMBER  ( n workspace -- status )
    DUP _BSKYTR-COUNTING? IF
        SWAP _BSKYTR-DIGITS SWAP _BSKYTRW.COUNT +! BSKY-TEXT-RECORD-S-OK EXIT
    THEN
    _BSKYTRW.WRITER CBW-NUMBER _BSKYTR-SUBORDINATE-STATUS ;

\ ---------------------------------------------------------------------
\  Facets
\ ---------------------------------------------------------------------

1 CONSTANT _BSKYTR-LINK
2 CONSTANT _BSKYTR-TAG
3 CONSTANT _BSKYTR-MENTION
64 CONSTANT _BSKYTR-TAG-SCALARS     \ app.bsky.richtext.facet#tag, maxGraphemes

: _BSKYTR-BLANK?  ( byte -- flag )
    DUP 32 = OVER 9 = OR OVER 10 = OR SWAP 13 = OR ;

\ Punctuation that ends a sentence after a link or a tag.
: _BSKYTR-TRAILING?  ( byte -- flag )
    CASE
        [CHAR] . OF -1 ENDOF  [CHAR] , OF -1 ENDOF  [CHAR] ; OF -1 ENDOF
        [CHAR] : OF -1 ENDOF  [CHAR] ! OF -1 ENDOF  [CHAR] ? OF -1 ENDOF
        34 OF -1 ENDOF        39 OF -1 ENDOF        [CHAR] ) OF -1 ENDOF
        [CHAR] ] OF -1 ENDOF  [CHAR] } OF -1 ENDOF
        >R 0 R>
    ENDCASE ;

: _BSF-BYTE  ( i workspace -- byte ) _BSKYTRW.TEXT-A @ + C@ ;

\ Whether a facet may start at I: the text's start or after a blank, and
\ a link after an opening parenthesis too.
: _BSF-START?  ( i workspace -- flag )
    OVER 0= IF 2DROP -1 EXIT THEN SWAP 1- SWAP _BSF-BYTE _BSKYTR-BLANK? ;
: _BSF-LINK-START?  ( i workspace -- flag )
    2DUP _BSF-START? IF 2DROP -1 EXIT THEN SWAP 1- SWAP _BSF-BYTE 40 = ;

\ The end of the run of non-blank bytes from I, less trailing punctuation,
\ but never before LEAST.
: _BSF-RUN-END  ( i least workspace -- end )
    >R SWAP
    BEGIN
        DUP R@ _BSKYTRW.TEXT-U @ < IF DUP R@ _BSF-BYTE _BSKYTR-BLANK? 0= ELSE 0 THEN
    WHILE 1+ REPEAT
    BEGIN 2DUP < IF DUP 1- R@ _BSF-BYTE _BSKYTR-TRAILING? ELSE 0 THEN WHILE 1- REPEAT
    NIP R> DROP ;

\ Whether the text at I begins with A U.
: _BSF-PREFIX?  ( i a u workspace -- flag )
    >R ROT 2DUP + R@ _BSKYTRW.TEXT-U @ > IF DROP 2DROP R> DROP 0 EXIT THEN
    R> _BSKYTRW.TEXT-A @ + OVER COMPARE 0= ;

\ The link that starts at I: its end, or 0.
: _BSF-LINK  ( i workspace -- end | 0 )
    >R
    DUP S" https://" R@ _BSF-PREFIX? IF 8 ELSE
        DUP S" http://" R@ _BSF-PREFIX? IF 7 ELSE R> 2DROP 0 EXIT THEN
    THEN
    OVER + TUCK R> _BSF-RUN-END
    TUCK < 0= IF DROP 0 THEN ;

\ Whether the text's bytes from A to B name a tag: some not a digit, and at
\ most 64 scalars.
: _BSF-TAG-BODY?  ( a b workspace -- flag )
    _BSKYTRW.TEXT-A @ TUCK + >R + R>
    0 0 2SWAP SWAP ?DO
        I C@ DUP [CHAR] 0 [CHAR] 9 1+ WITHIN 0= IF ROT DROP -1 -ROT THEN
        0xC0 AND 0x80 <> IF 1+ THEN
    LOOP
    _BSKYTR-TAG-SCALARS > 0= AND ;

\ The tag that starts at I: its end, or 0.
: _BSF-TAG  ( i workspace -- end | 0 )
    >R
    DUP R@ _BSF-BYTE [CHAR] # <> IF R> 2DROP 0 EXIT THEN
    DUP 1+ DUP R@ _BSF-RUN-END
    OVER 1+ OVER R@ _BSF-TAG-BODY? 0= IF R> DROP 2DROP 0 EXIT THEN
    NIP R> DROP ;

\ Whether BYTE may be in a handle: a letter, a digit, a dot or a hyphen.
: _BSKYTR-HANDLE-BYTE?  ( byte -- flag )
    DUP [CHAR] a [CHAR] z 1+ WITHIN OVER [CHAR] A [CHAR] Z 1+ WITHIN OR
    OVER [CHAR] 0 [CHAR] 9 1+ WITHIN OR OVER [CHAR] . = OR SWAP [CHAR] - = OR ;

\ The mention that starts at I: "@" and a handle, less the dots and
\ hyphens after its last letter or digit; its end, or 0.
: _BSF-MENTION  ( i workspace -- end | 0 )
    >R
    DUP R@ _BSF-BYTE [CHAR] @ <> IF R> 2DROP 0 EXIT THEN
    1+ DUP
    BEGIN
        DUP R@ _BSKYTRW.TEXT-U @ < IF DUP R@ _BSF-BYTE _BSKYTR-HANDLE-BYTE? ELSE 0 THEN
    WHILE 1+ REPEAT
    BEGIN
        2DUP < IF DUP 1- R@ _BSF-BYTE DUP [CHAR] . = SWAP [CHAR] - = OR ELSE 0 THEN
    WHILE 1- REPEAT
    2DUP < 0= IF 2DROP R> DROP 0 EXIT THEN
    OVER R@ _BSKYTRW.TEXT-A @ + OVER 3 PICK - AT-HANDLE-VALID? 0= IF
        2DROP R> DROP 0 EXIT
    THEN
    NIP R> DROP ;

\ _BSKYTR-FACET ( from workspace -- start end kind true | false )
\   The text's first facet at or after FROM.
: _BSKYTR-FACET  ( from workspace -- start end kind true | false )
    >R
    BEGIN DUP R@ _BSKYTRW.TEXT-U @ < WHILE
        DUP R@ _BSF-LINK-START? IF
            DUP R@ _BSF-LINK ?DUP IF R> DROP _BSKYTR-LINK -1 EXIT THEN
            DUP R@ _BSF-MENTION ?DUP IF R> DROP _BSKYTR-MENTION -1 EXIT THEN
        THEN
        DUP R@ _BSF-START? IF
            DUP R@ _BSF-TAG ?DUP IF R> DROP _BSKYTR-TAG -1 EXIT THEN
        THEN
        1+
    REPEAT
    R> 2DROP 0 ;

: _BSKYTR-KEY  ( key-a key-u workspace -- status )
    DUP >R _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
    [CHAR] : R> _BSKYTR-CHAR ;

\ The next DID of the mention list, which must be one: true and the DID,
\ or false when the list holds none.
: _BSKYTR-NEXT-DID  ( workspace -- did-a did-u true | false )
    >R
    R@ _BSKYTRW.DID-AT @ 2 + R@ _BSKYTRW.DIDS-U @ > IF R> DROP 0 EXIT THEN
    R@ _BSKYTRW.DIDS-A @ R@ _BSKYTRW.DID-AT @ +
    DUP C@ OVER 1+ C@ 8 LSHIFT OR SWAP 2 + SWAP     ( did-a did-u )
    R@ _BSKYTRW.DID-AT @ 2 + OVER + R@ _BSKYTRW.DIDS-U @ > IF
        2DROP R> DROP 0 EXIT
    THEN
    2DUP DID-VALIDATE DID-S-OK <> IF 2DROP R> DROP 0 EXIT THEN
    DUP 2 + R@ _BSKYTRW.DID-AT +!
    R> DROP -1 ;

\ One facet: { "index": { "byteStart", "byteEnd" }, "features": [ feature ] }
: _BSKYTR-EMIT-FACET  ( start end kind workspace -- status )
    >R R@ _BSKYTRW.F-KIND ! R@ _BSKYTRW.F-END ! R@ _BSKYTRW.F-START !
    [CHAR] { R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    S" index" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
    [CHAR] { R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    S" byteStart" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
    R@ _BSKYTRW.F-START @ R@ _BSKYTR-NUMBER ?DUP IF R> DROP EXIT THEN
    [CHAR] , R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    S" byteEnd" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
    R@ _BSKYTRW.F-END @ R@ _BSKYTR-NUMBER ?DUP IF R> DROP EXIT THEN
    [CHAR] } R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    [CHAR] , R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    S" features" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
    [CHAR] [ R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    [CHAR] { R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    S" $type" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
    R@ _BSKYTRW.F-KIND @ _BSKYTR-MENTION = IF
        S" app.bsky.richtext.facet#mention" R@ _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
        [CHAR] , R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
        S" did" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
        R@ _BSKYTR-NEXT-DID 0= IF R> DROP BSKY-TEXT-RECORD-S-MENTION EXIT THEN
        R@ _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
        [CHAR] } R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
        [CHAR] ] R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
        [CHAR] } R> _BSKYTR-CHAR EXIT
    THEN
    R@ _BSKYTRW.F-KIND @ _BSKYTR-LINK = IF
        S" app.bsky.richtext.facet#link" R@ _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
        [CHAR] , R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
        S" uri" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
        R@ _BSKYTRW.F-START @
    ELSE
        S" app.bsky.richtext.facet#tag" R@ _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
        [CHAR] , R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
        S" tag" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
        R@ _BSKYTRW.F-START @ 1+
    THEN
    R@ _BSKYTRW.TEXT-A @ OVER + SWAP R@ _BSKYTRW.F-END @ SWAP -
    R@ _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
    [CHAR] } R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    [CHAR] ] R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    [CHAR] } R> _BSKYTR-CHAR ;

\ , "facets": [ facet, ... ], when the text has one.  Each pass takes the
\ mention list from its first DID, and leaves none.
: _BSKYTR-EMIT-FACETS  ( workspace -- status )
    >R 0 R@ _BSKYTRW.FROM ! 0 R@ _BSKYTRW.ANY ! 0 R@ _BSKYTRW.DID-AT !
    BEGIN R@ _BSKYTRW.FROM @ R@ _BSKYTR-FACET WHILE
        OVER R@ _BSKYTRW.FROM !
        R@ _BSKYTRW.ANY @ IF
            [CHAR] , R@ _BSKYTR-CHAR ?DUP IF NIP NIP NIP R> DROP EXIT THEN
        ELSE
            -1 R@ _BSKYTRW.ANY !
            [CHAR] , R@ _BSKYTR-CHAR ?DUP IF NIP NIP NIP R> DROP EXIT THEN
            S" facets" R@ _BSKYTR-KEY ?DUP IF NIP NIP NIP R> DROP EXIT THEN
            [CHAR] [ R@ _BSKYTR-CHAR ?DUP IF NIP NIP NIP R> DROP EXIT THEN
        THEN
        R@ _BSKYTR-EMIT-FACET ?DUP IF R> DROP EXIT THEN
    REPEAT
    R@ _BSKYTRW.DID-AT @ R@ _BSKYTRW.DIDS-U @ <> IF
        R> DROP BSKY-TEXT-RECORD-S-MENTION EXIT
    THEN
    R@ _BSKYTRW.ANY @ IF [CHAR] ] R> _BSKYTR-CHAR EXIT THEN
    R> DROP BSKY-TEXT-RECORD-S-OK ;

\ The record: { "$type", "text", "facets"?, "createdAt" }.
: _BSKYTR-EMIT  ( workspace -- status )
    >R
    [CHAR] { R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    S" $type" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
    S" app.bsky.feed.post" R@ _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
    [CHAR] , R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    S" text" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
    R@ _BSKYTRW.TEXT-A @ R@ _BSKYTRW.TEXT-U @
    R@ _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
    R@ _BSKYTR-EMIT-FACETS ?DUP IF R> DROP EXIT THEN
    [CHAR] , R@ _BSKYTR-CHAR ?DUP IF R> DROP EXIT THEN
    S" createdAt" R@ _BSKYTR-KEY ?DUP IF R> DROP EXIT THEN
    R@ _BSKYTRW.TIMESTAMP DT-RFC3339-UTC-S-LENGTH
    R@ _BSKYTR-STRING ?DUP IF R> DROP EXIT THEN
    [CHAR] } R> _BSKYTR-CHAR ;

\ The timestamp of the workspace's epoch milliseconds.
: _BSKYTR-TIMESTAMP!  ( workspace -- status )
    DUP _BSKYTRW.EPOCH-MS @ 1000 /
    SWAP _BSKYTRW.TIMESTAMP DT-RFC3339-UTC-S-LENGTH
    DT-RFC3339-UTC-S
    IF DROP BSKY-TEXT-RECORD-S-INTERNAL EXIT THEN
    DT-RFC3339-UTC-S-LENGTH = IF BSKY-TEXT-RECORD-S-OK ELSE BSKY-TEXT-RECORD-S-INTERNAL THEN ;

\ Counts the record of the text the workspace holds, made at its epoch
\ milliseconds, leaving the workspace's other fields as they are.
: _BSKYTR-COUNT  ( workspace -- written status )
    >R
    -1 R@ _BSKYTRW.COUNTING !  0 R@ _BSKYTRW.COUNT !
    R@ _BSKYTR-TIMESTAMP! ?DUP IF 0 R@ _BSKYTRW.COUNTING ! R> DROP 0 SWAP EXIT THEN
    R@ _BSKYTR-EMIT
    0 R@ _BSKYTRW.COUNTING !
    ?DUP IF R> DROP 0 SWAP EXIT THEN
    R> _BSKYTRW.COUNT @ BSKY-TEXT-RECORD-S-OK ;

\ The mention list's span: empty, or one the caller may read.
: _BSKYTR-DIDS-STATUS  ( address length -- status )
    DUP 0< IF 2DROP BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    DUP 0= IF 2DROP BSKY-TEXT-RECORD-S-OK EXIT THEN
    OVER 0= IF 2DROP BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    CALLER-SPAN-STATUS _BSKYTR-CALLER>STATUS ;

\ The mention list into WORKSPACE, where each step of a measure or an
\ encode reads it: once the list is one the caller may read, and neither
\ it nor the text lies in the workspace, which is one the module can use.
: _BSKYTR-DIDS!  ( text-a text-u dids-a dids-u workspace -- status )
    >R
    2DUP _BSKYTR-DIDS-STATUS ?DUP IF >R 2DROP 2DROP R> R> DROP EXIT THEN
    2OVER R@ BSKY-TEXT-RECORD-WORKSPACE-SIZE MSPAN-OVERLAP? IF
        2DROP 2DROP R> DROP BSKY-TEXT-RECORD-S-ALIAS EXIT
    THEN
    DUP IF
        2DUP R@ BSKY-TEXT-RECORD-WORKSPACE-SIZE MSPAN-OVERLAP? IF
            2DROP 2DROP R> DROP BSKY-TEXT-RECORD-S-ALIAS EXIT
        THEN
    THEN
    R@ _BSKYTRW.DIDS-U ! R@ _BSKYTRW.DIDS-A ! 2DROP
    R> DROP BSKY-TEXT-RECORD-S-OK ;

\ The text's record counted in WORKSPACE, with the mention list it holds,
\ which a wipe of the rest keeps.
: _BSKYTR-MEASURE  ( text-a text-u workspace -- written status )
    DUP BSKY-TEXT-RECORD-WORKSPACE-SIZE _BSKYTR-FIXED-STATUS
    ?DUP IF >R 2DROP DROP 0 R> EXIT THEN
    >R
    2DUP _BSKYTR-TEXT-STATUS ?DUP IF >R 2DROP R> R> DROP 0 SWAP EXIT THEN
    R@ _BSKYTRW.DIDS-A @ R@ _BSKYTRW.DIDS-U @ R@ _BSKYTR-WIPE
    R@ _BSKYTRW.DIDS-U ! R@ _BSKYTRW.DIDS-A !
    R@ _BSKYTRW.TEXT-U ! R@ _BSKYTRW.TEXT-A !
    R> _BSKYTR-COUNT ;

\ BSKY-TEXT-RECORD-MEASURE ( text-a text-u dids-a dids-u workspace
\   -- written status )
\   The exact length of the text's record with the DIDS of its mentions,
\   counted in WORKSPACE, which it leaves cleared.
: BSKY-TEXT-RECORD-MEASURE  ( text-a text-u dids-a dids-u workspace -- written status )
    DUP BSKY-TEXT-RECORD-WORKSPACE-SIZE _BSKYTR-FIXED-STATUS ?DUP IF
        >R 2DROP 2DROP DROP 0 R> EXIT
    THEN
    >R 2OVER 2SWAP R@ _BSKYTR-DIDS! ?DUP IF >R 2DROP R> R> DROP 0 SWAP EXIT THEN
    R@ _BSKYTR-MEASURE R> _BSKYTR-WIPE ;

\ BSKY-TEXT-RECORD-MENTION ( from text-a text-u workspace
\   -- start end true | false )
\   The text's first mention at or after FROM: where its "@" is and where
\   its handle ends.  Links come first, so a mention inside a link is part
\   of it.  WORKSPACE is left cleared.
: BSKY-TEXT-RECORD-MENTION  ( from text-a text-u workspace -- start end true | false )
    DUP BSKY-TEXT-RECORD-WORKSPACE-SIZE _BSKYTR-FIXED-STATUS IF 2DROP 2DROP 0 EXIT THEN
    >R
    2DUP _BSKYTR-TEXT-STATUS IF 2DROP DROP R> DROP 0 EXIT THEN
    R@ _BSKYTR-WIPE
    R@ _BSKYTRW.TEXT-U ! R@ _BSKYTRW.TEXT-A !
    BEGIN DUP R@ _BSKYTR-FACET WHILE
        _BSKYTR-MENTION = IF ROT DROP R> _BSKYTR-WIPE -1 EXIT THEN
        NIP NIP
    REPEAT
    DROP R> _BSKYTR-WIPE 0 ;

: _BSKYTR-EPOCH-MS-VALID?  ( epoch-ms -- flag )
    DUP 0< IF DROP 0 EXIT THEN
    _BSKYTR-EPOCH-MS-MAX <= ;

: _BSKYTR-GEOMETRY
  \ ( epoch-ms text-a text-u destination capacity workspace -- status )
    DUP BSKY-TEXT-RECORD-WORKSPACE-SIZE _BSKYTR-FIXED-STATUS
    ?DUP IF _BSKYTR-RETURN6 EXIT THEN
    4 PICK 4 PICK _BSKYTR-TEXT-STATUS
    ?DUP IF _BSKYTR-RETURN6 EXIT THEN
    5 PICK _BSKYTR-EPOCH-MS-VALID? 0= IF
        _BSKYTR-DROP6 BSKY-TEXT-RECORD-S-RANGE EXIT
    THEN
    OVER 0< IF _BSKYTR-DROP6 BSKY-TEXT-RECORD-S-INVALID EXIT THEN
    4 PICK 4 PICK 2 PICK _BSKYTR-MEASURE
    DUP IF
        >R DROP R> _BSKYTR-RETURN6 EXIT
    THEN
    DROP
    2 PICK OVER < IF
        DROP _BSKYTR-DROP6 BSKY-TEXT-RECORD-S-CAPACITY EXIT
    THEN
    DROP
    2 PICK 2 PICK _BSKYTR-OUTPUT-STATUS
    ?DUP IF _BSKYTR-RETURN6 EXIT THEN

    2 PICK 2 PICK 2 PICK BSKY-TEXT-RECORD-WORKSPACE-SIZE
    MSPAN-OVERLAP? IF
        _BSKYTR-DROP6 BSKY-TEXT-RECORD-S-ALIAS EXIT
    THEN
    4 PICK 4 PICK 4 PICK 4 PICK MSPAN-OVERLAP? IF
        _BSKYTR-DROP6 BSKY-TEXT-RECORD-S-ALIAS EXIT
    THEN
    4 PICK 4 PICK 2 PICK BSKY-TEXT-RECORD-WORKSPACE-SIZE
    MSPAN-OVERLAP? IF
        _BSKYTR-DROP6 BSKY-TEXT-RECORD-S-ALIAS EXIT
    THEN
    _BSKYTR-DROP6 BSKY-TEXT-RECORD-S-OK ;

: BSKY-TEXT-RECORD-WORKSPACE-CLEAR  ( workspace -- status )
    DUP BSKY-TEXT-RECORD-WORKSPACE-SIZE _BSKYTR-FIXED-STATUS
    DUP IF NIP EXIT THEN DROP
    _BSKYTR-WIPE BSKY-TEXT-RECORD-S-OK ;

\ The call's arguments into the workspace, beside its mention list.
: _BSKYTR-SAVE  ( epoch-ms text-a text-u destination capacity workspace -- workspace )
    >R
    R@ _BSKYTRW.DIDS-A @ R@ _BSKYTRW.DIDS-U @ R@ _BSKYTR-WIPE
    R@ _BSKYTRW.DIDS-U ! R@ _BSKYTRW.DIDS-A !
    R@ _BSKYTRW.CAPACITY !
    R@ _BSKYTRW.DESTINATION !
    R@ _BSKYTRW.TEXT-U !
    R@ _BSKYTRW.TEXT-A !
    R@ _BSKYTRW.EPOCH-MS !
    R> ;

\ Writes the record into the destination, which holds BODY-U bytes; an
\ internal failure, which the checks before it rule out, wipes what it
\ wrote.
: _BSKYTR-OP  ( workspace -- written status )
    >R
    R@ _BSKYTR-TIMESTAMP! ?DUP IF R> DROP 0 SWAP EXIT THEN
    R@ _BSKYTRW.DESTINATION @ R@ _BSKYTRW.BODY-U @
    R@ _BSKYTRW.WRITER CBW-INIT CBW-S-OK <> IF
        R> DROP 0 BSKY-TEXT-RECORD-S-INTERNAL EXIT
    THEN
    R@ _BSKYTR-EMIT ?DUP 0= IF
        R@ _BSKYTRW.WRITER CBW-RESULT CBW-S-OK = IF
            NIP DUP R@ _BSKYTRW.BODY-U @ = IF
                R> DROP BSKY-TEXT-RECORD-S-OK EXIT
            THEN
        ELSE
            2DROP 0
        THEN
        DROP BSKY-TEXT-RECORD-S-INTERNAL
    THEN
    R@ _BSKYTRW.DESTINATION @ R@ _BSKYTRW.BODY-U @ 0 FILL
    R> DROP 0 SWAP ;

\ Whether the destination lies over the workspace or the mention list.
: _BSKYTR-DESTINATION-ALIAS?  ( dids-a dids-u destination capacity workspace -- flag )
    >R 2DUP R> BSKY-TEXT-RECORD-WORKSPACE-SIZE MSPAN-OVERLAP? IF 2DROP 2DROP -1 EXIT THEN
    2 PICK IF 2SWAP MSPAN-OVERLAP? EXIT THEN
    2DROP 2DROP 0 ;

: BSKY-TEXT-RECORD-ENCODE
  \ ( epoch-ms text-a text-u dids-a dids-u destination capacity workspace
  \   -- written status )
    DUP BSKY-TEXT-RECORD-WORKSPACE-SIZE _BSKYTR-FIXED-STATUS ?DUP IF
        >R 2DROP 2DROP 2DROP 2DROP 0 R> EXIT
    THEN
    \ A destination over the workspace or the mention list is refused
    \ before anything is written or read.
    OVER 0< 0= IF
        4 PICK 4 PICK 4 PICK 4 PICK 4 PICK _BSKYTR-DESTINATION-ALIAS? IF
            2DROP 2DROP 2DROP 2DROP 0 BSKY-TEXT-RECORD-S-ALIAS EXIT
        THEN
    THEN
    ROT ROT 2>R >R 2OVER 2SWAP R@ _BSKYTR-DIDS! ?DUP IF
        >R 2DROP DROP R> R> DROP 2R> 2DROP 0 SWAP EXIT
    THEN
    R> 2R> ROT
    _BSKYTR-6DUP _BSKYTR-GEOMETRY
    DUP IF >R DUP _BSKYTR-WIPE _BSKYTR-DROP6 0 R> EXIT THEN DROP
    _BSKYTR-SAVE
    DUP _BSKYTR-COUNT
    DUP IF
        >R DROP _BSKYTR-WIPE 0 R> EXIT
    THEN
    DROP OVER _BSKYTRW.BODY-U !
    DUP _BSKYTR-OP
    2>R _BSKYTR-WIPE 2R> ;
