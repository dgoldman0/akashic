\ =====================================================================
\ model.f - format-specific web-syndication result models, sized to content
\ =====================================================================
\ JSON Feed retains its typed record here; RSS 2.0 and Atom 1.0 add
\ separate typed records in rss.f and atom.f.  Shared definitions cover
\ the decode outcomes, the records' storage and the cross-format item view;
\ this file deliberately does not define a mostly-null universal schema.
\
\ A decode takes its memory from a chunk arena the caller gives
\ (utils/chunk-arena.f), within the budget the caller set on it.  Records,
\ the strings they name and the lists they hold are carved from that arena
\ as the document is read, so a field is as long as its text and a list as
\ long as the document makes it; past the budget the decode answers
\ SYN-S-CAPACITY and the caller frees the arena.  A string field is two
\ cells, its bytes' address and length.  A list field is three cells, its
\ first and last items and their count; each item's first cell names the
\ next.  A feed's entries also get a table of their addresses once the
\ decode ends, so SYN.FEED.ENTRY finds an entry at once.  Every retained
\ string lives in the arena; none borrows the input document.
\
\ Decoders are non-reentrant: SYN-ARENA names the arena of the decode
\ under way.
\ =====================================================================

PROVIDED akashic-syndication-model

REQUIRE ../utils/memory-span.f
REQUIRE ../utils/chunk-arena.f

0 CONSTANT SYN-S-OK
1 CONSTANT SYN-S-INVALID
2 CONSTANT SYN-S-CAPACITY
3 CONSTANT SYN-S-MISSING
4 CONSTANT SYN-S-TYPE
5 CONSTANT SYN-S-UNSUPPORTED

\ Exact JSON Feed versions retained by the JSON Feed codec.
1 CONSTANT SYN-VERSION-JSON-FEED-1
11 CONSTANT SYN-VERSION-JSON-FEED-1_1

0 CONSTANT SYN-CONTENT-NONE
1 CONSTANT SYN-CONTENT-TEXT
2 CONSTANT SYN-CONTENT-HTML
3 CONSTANT SYN-CONTENT-BOTH

1 CONSTANT SYN-ATTACHMENT-HAS-SIZE
2 CONSTANT SYN-ATTACHMENT-HAS-DURATION

\ ---------------------------------------------------------------------
\ The decode's arena, strings and lists.
\ ---------------------------------------------------------------------

VARIABLE SYN-ARENA

\ U zeroed bytes from the decode's arena.
: SYN-ALLOT  ( u -- a status )
    SYN-ARENA @ CARENA-ALLOT
    DUP IF 2DROP 0 SYN-S-CAPACITY THEN ;

16 CONSTANT SYN-STR-SIZE

: SYN-STR@  ( field -- a u ) DUP @ SWAP 8 + @ ;
: SYN-STR!  ( a u field -- ) TUCK 8 + ! ! ;

\ Copy U bytes at SOURCE into the arena and name them in FIELD.
: SYN-STR-COPY  ( source u field -- status )
    >R DUP SYN-ALLOT ?DUP IF >R 2DROP DROP R> R> DROP EXIT THEN
    SWAP 2DUP R> SYN-STR!
    MOVE SYN-S-OK ;

24 CONSTANT SYN-LIST-SIZE

: SYN-LIST.FIRST  ( list -- a ) ;
: SYN-LIST.LAST   ( list -- a ) 8 + ;
: SYN-LIST.COUNT  ( list -- a ) 16 + ;

\ Append ITEM, whose first cell becomes its link, to LIST.
: SYN-LIST-APPEND  ( item list -- )
    0 2 PICK !
    DUP SYN-LIST.LAST @ ?DUP IF 2 PICK SWAP ! ELSE 2DUP ! THEN
    2DUP SYN-LIST.LAST ! NIP
    1 SWAP SYN-LIST.COUNT +! ;

\ Item INDEX of LIST, or 0.
: SYN-LIST-NTH  ( index list -- item | 0 )
    OVER 0< IF 2DROP 0 EXIT THEN
    2DUP SYN-LIST.COUNT @ < 0= IF 2DROP 0 EXIT THEN
    @ SWAP 0 ?DO @ LOOP ;

\ A table of LIST's item addresses, in order, from the arena.
: SYN-LIST-TABLE  ( list -- table status )
    DUP SYN-LIST.COUNT @ 8 * SYN-ALLOT ?DUP IF >R 2DROP 0 R> EXIT THEN
    OVER @ ROT SYN-LIST.COUNT @ 0 ?DO
        DUP 2 PICK I 8 * + ! @
    LOOP
    DROP SYN-S-OK ;

\ Item INDEX of a table of COUNT items, or 0.
: SYN-TABLE-NTH  ( index table count -- item | 0 )
    2 PICK 0< IF 2DROP DROP 0 EXIT THEN
    2 PICK > 0= IF 2DROP 0 EXIT THEN
    SWAP 8 * + @ ;

\ ---------------------------------------------------------------------
\ Author: name, site URL, and avatar URL are the JSON Feed author shape.
\ ---------------------------------------------------------------------

 8 CONSTANT _SYN-AUTHOR-NAME
24 CONSTANT _SYN-AUTHOR-URL
40 CONSTANT _SYN-AUTHOR-AVATAR
56 CONSTANT SYN-AUTHOR-SIZE

: SYN.AUTHOR.NAME    ( author -- a u ) _SYN-AUTHOR-NAME + SYN-STR@ ;
: SYN.AUTHOR.URL     ( author -- a u ) _SYN-AUTHOR-URL + SYN-STR@ ;
: SYN.AUTHOR.AVATAR  ( author -- a u ) _SYN-AUTHOR-AVATAR + SYN-STR@ ;

\ ---------------------------------------------------------------------
\ Attachment: required URL/MIME plus native optional metadata.  Duration
\ is retained as an exact JSON number lexeme so fractional JSON Feed
\ durations are not flattened to an integer.
\ ---------------------------------------------------------------------

 8 CONSTANT _SYN-ATTACHMENT-FLAGS
16 CONSTANT _SYN-ATTACHMENT-SIZE
24 CONSTANT _SYN-ATTACHMENT-DURATION
40 CONSTANT _SYN-ATTACHMENT-URL
56 CONSTANT _SYN-ATTACHMENT-MIME
72 CONSTANT _SYN-ATTACHMENT-TITLE
88 CONSTANT SYN-ATTACHMENT-SIZE

: SYN.ATTACHMENT.FLAGS  ( attachment -- a ) _SYN-ATTACHMENT-FLAGS + ;
: SYN.ATTACHMENT.SIZE-IN-BYTES  ( attachment -- a )
    _SYN-ATTACHMENT-SIZE + ;
: SYN.ATTACHMENT.DURATION  ( attachment -- a u )
    _SYN-ATTACHMENT-DURATION + SYN-STR@ ;
: SYN.ATTACHMENT.URL    ( attachment -- a u ) _SYN-ATTACHMENT-URL + SYN-STR@ ;
: SYN.ATTACHMENT.MIME   ( attachment -- a u ) _SYN-ATTACHMENT-MIME + SYN-STR@ ;
: SYN.ATTACHMENT.TITLE  ( attachment -- a u )
    _SYN-ATTACHMENT-TITLE + SYN-STR@ ;

\ A tag: its link and its text.
 8 CONSTANT _SYN-TAG-TEXT
24 CONSTANT SYN-TAG-SIZE

\ ---------------------------------------------------------------------
\ Entry.  Text and HTML content are independent because JSON Feed permits
\ either or both; CONTENT-REP records which representations were supplied.
\ ---------------------------------------------------------------------

  8 CONSTANT _SYN-ENTRY-CONTENT-REP
 16 CONSTANT _SYN-ENTRY-ID
 32 CONSTANT _SYN-ENTRY-URL
 48 CONSTANT _SYN-ENTRY-TITLE
 64 CONSTANT _SYN-ENTRY-SUMMARY
 80 CONSTANT _SYN-ENTRY-CONTENT-TEXT
 96 CONSTANT _SYN-ENTRY-CONTENT-HTML
112 CONSTANT _SYN-ENTRY-PUBLISHED
128 CONSTANT _SYN-ENTRY-MODIFIED
144 CONSTANT _SYN-ENTRY-AUTHORS
168 CONSTANT _SYN-ENTRY-TAGS
192 CONSTANT _SYN-ENTRY-ATTACHMENTS
216 CONSTANT SYN-ENTRY-SIZE

: SYN.ENTRY.CONTENT-REP  ( entry -- a ) _SYN-ENTRY-CONTENT-REP + ;
: SYN.ENTRY.AUTHOR-COUNT  ( entry -- a )
    _SYN-ENTRY-AUTHORS + SYN-LIST.COUNT ;
: SYN.ENTRY.TAG-COUNT  ( entry -- a ) _SYN-ENTRY-TAGS + SYN-LIST.COUNT ;
: SYN.ENTRY.ATTACHMENT-COUNT  ( entry -- a )
    _SYN-ENTRY-ATTACHMENTS + SYN-LIST.COUNT ;
: SYN.ENTRY.ID       ( entry -- a u ) _SYN-ENTRY-ID + SYN-STR@ ;
: SYN.ENTRY.URL      ( entry -- a u ) _SYN-ENTRY-URL + SYN-STR@ ;
: SYN.ENTRY.TITLE    ( entry -- a u ) _SYN-ENTRY-TITLE + SYN-STR@ ;
: SYN.ENTRY.SUMMARY  ( entry -- a u ) _SYN-ENTRY-SUMMARY + SYN-STR@ ;
: SYN.ENTRY.CONTENT-TEXT  ( entry -- a u )
    _SYN-ENTRY-CONTENT-TEXT + SYN-STR@ ;
: SYN.ENTRY.CONTENT-HTML  ( entry -- a u )
    _SYN-ENTRY-CONTENT-HTML + SYN-STR@ ;
: SYN.ENTRY.PUBLISHED  ( entry -- a u ) _SYN-ENTRY-PUBLISHED + SYN-STR@ ;
: SYN.ENTRY.MODIFIED   ( entry -- a u ) _SYN-ENTRY-MODIFIED + SYN-STR@ ;

: SYN.ENTRY.AUTHOR  ( index entry -- author | 0 )
    _SYN-ENTRY-AUTHORS + SYN-LIST-NTH ;

: SYN.ENTRY.TAG  ( index entry -- a u )
    _SYN-ENTRY-TAGS + SYN-LIST-NTH
    ?DUP IF _SYN-TAG-TEXT + SYN-STR@ ELSE 0 0 THEN ;

: SYN.ENTRY.ATTACHMENT  ( index entry -- attachment | 0 )
    _SYN-ENTRY-ATTACHMENTS + SYN-LIST-NTH ;

\ ---------------------------------------------------------------------
\ Feed page.  Feed authors remain separate from entry authors so the codec
\ can preserve JSON Feed's inheritance rule without copying synthetic data.
\ ---------------------------------------------------------------------

  0 CONSTANT _SYN-FEED-VERSION
  8 CONSTANT _SYN-FEED-TITLE
 24 CONSTANT _SYN-FEED-HOME
 40 CONSTANT _SYN-FEED-URL
 56 CONSTANT _SYN-FEED-NEXT
 72 CONSTANT _SYN-FEED-DESCRIPTION
 88 CONSTANT _SYN-FEED-AUTHORS
112 CONSTANT _SYN-FEED-ENTRIES
136 CONSTANT _SYN-FEED-TABLE
144 CONSTANT SYN-FEED-SIZE

: SYN.FEED.VERSION  ( feed -- a ) _SYN-FEED-VERSION + ;
: SYN.FEED.COUNT  ( feed -- a ) _SYN-FEED-ENTRIES + SYN-LIST.COUNT ;
: SYN.FEED.AUTHOR-COUNT  ( feed -- a ) _SYN-FEED-AUTHORS + SYN-LIST.COUNT ;
: SYN.FEED.TITLE  ( feed -- a u ) _SYN-FEED-TITLE + SYN-STR@ ;
: SYN.FEED.HOME-URL  ( feed -- a u ) _SYN-FEED-HOME + SYN-STR@ ;
: SYN.FEED.FEED-URL  ( feed -- a u ) _SYN-FEED-URL + SYN-STR@ ;
: SYN.FEED.NEXT-URL  ( feed -- a u ) _SYN-FEED-NEXT + SYN-STR@ ;
: SYN.FEED.DESCRIPTION  ( feed -- a u ) _SYN-FEED-DESCRIPTION + SYN-STR@ ;

: SYN.FEED.AUTHOR  ( index feed -- author | 0 )
    _SYN-FEED-AUTHORS + SYN-LIST-NTH ;

\ Entry INDEX, from the table the decode built, or 0.
: SYN.FEED.ENTRY  ( index feed -- entry | 0 )
    DUP _SYN-FEED-TABLE + @ SWAP SYN.FEED.COUNT @ SYN-TABLE-NTH ;

\ ---------------------------------------------------------------------
\ Deliberately narrow cross-format item view.
\ ---------------------------------------------------------------------
\ The view borrows strings from one successfully decoded format model.  It
\ contains only semantics genuinely shared by RSS, Atom, and JSON Feed;
\ authors, categories, links/relations, enclosures, and feed metadata remain
\ available exclusively through their format-specific typed records.

1 CONSTANT SYN-FORMAT-JSON-FEED
2 CONSTANT SYN-FORMAT-RSS-2
3 CONSTANT SYN-FORMAT-ATOM-1

0 CONSTANT _SYN-PROJ-FORMAT
8 CONSTANT _SYN-PROJ-ID-A
16 CONSTANT _SYN-PROJ-ID-U
24 CONSTANT _SYN-PROJ-TITLE-A
32 CONSTANT _SYN-PROJ-TITLE-U
40 CONSTANT _SYN-PROJ-URL-A
48 CONSTANT _SYN-PROJ-URL-U
56 CONSTANT _SYN-PROJ-SUMMARY-A
64 CONSTANT _SYN-PROJ-SUMMARY-U
72 CONSTANT _SYN-PROJ-CONTENT-A
80 CONSTANT _SYN-PROJ-CONTENT-U
88 CONSTANT _SYN-PROJ-PUBLISHED-A
96 CONSTANT _SYN-PROJ-PUBLISHED-U
104 CONSTANT _SYN-PROJ-MODIFIED-A
112 CONSTANT _SYN-PROJ-MODIFIED-U
120 CONSTANT SYN-PROJECTION-SIZE

: SYN.PROJECTION.FORMAT  ( view -- format ) _SYN-PROJ-FORMAT + @ ;
: SYN.PROJECTION.NATIVE-ID  ( view -- a u )
    DUP _SYN-PROJ-ID-A + @ SWAP _SYN-PROJ-ID-U + @ ;
: SYN.PROJECTION.TITLE  ( view -- a u )
    DUP _SYN-PROJ-TITLE-A + @ SWAP _SYN-PROJ-TITLE-U + @ ;
: SYN.PROJECTION.URL  ( view -- a u )
    DUP _SYN-PROJ-URL-A + @ SWAP _SYN-PROJ-URL-U + @ ;
: SYN.PROJECTION.SUMMARY  ( view -- a u )
    DUP _SYN-PROJ-SUMMARY-A + @ SWAP _SYN-PROJ-SUMMARY-U + @ ;
: SYN.PROJECTION.CONTENT  ( view -- a u )
    DUP _SYN-PROJ-CONTENT-A + @ SWAP _SYN-PROJ-CONTENT-U + @ ;
: SYN.PROJECTION.PUBLISHED  ( view -- a u )
    DUP _SYN-PROJ-PUBLISHED-A + @ SWAP _SYN-PROJ-PUBLISHED-U + @ ;
: SYN.PROJECTION.MODIFIED  ( view -- a u )
    DUP _SYN-PROJ-MODIFIED-A + @ SWAP _SYN-PROJ-MODIFIED-U + @ ;
: SYN-PROJECTION-INIT  ( view -- ) SYN-PROJECTION-SIZE 0 FILL ;

: SYN-SPAN-VALID?  ( address length -- flag )
    OVER 0= IF 2DROP 0 EXIT THEN
    MSPAN-NONWRAPPING? ;

\ Whether a decode may start: a document span apart from the chunk
\ arena's descriptor, which the decode writes as it takes memory.
: SYN-DECODE-ARGS?  ( document-a document-u arena -- flag )
    DUP 0= IF DROP 2DROP 0 EXIT THEN
    OVER 0< IF DROP 2DROP 0 EXIT THEN
    >R 2DUP SYN-SPAN-VALID? 0= IF 2DROP R> DROP 0 EXIT THEN
    R> CARENA-SIZE MSPAN-OVERLAP? 0= ;
