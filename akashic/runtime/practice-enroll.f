\ =====================================================================
\  practice-enroll.f - A Practice written from its description
\ =====================================================================
\  A Practice's description is TOML text: the [practice] tables of a
\  configuration file, which the image tool hands to an enrollment boot
\  as they stand when it builds an image (release plan Part 5c), or a
\  check's own.  This module is the description's one reader and
\  checker.  It reads the text with utils/toml.f, fills the builders of
\  the Practice's policy (practice-policy.f), manifest
\  (practice-manifest.f) and binding record (practice-binding.f), and
\  refuses a table, key or value it does not know, or a place on a volume
\  the machine's composition has not reported, saying where.
\  docs/runtime/practice-enroll.md lists the tables.
\
\  PRACTICE-ENROLL writes the Practice a description describes into the
\  home of a place set when that home holds no head: the policy into its
\  first slot, the manifest into its first slot, the binding record,
\  when the description binds anything, into its first slot, and last
\  the head, so no head ever names a record that is not there.  The
\  head's identity is 32 bytes from the machine's entropy source, so each
\  home's Practice is its own; its current root is the SHA3-256 digest of
\  the description, its grant, manifest and binding roots the digests of
\  the records' bytes, the binding root zero when nothing is bound.  A
\  home that holds either head slot is refused: it never replaces a
\  Practice.
\
\  PRACTICE-REENROLL brings the Practice a home holds to its
\  description.  When the head's current root is the description's
\  digest and its grant, manifest and binding roots pin the very records
\  the description reads into, it writes nothing.  Otherwise it writes
\  the new records into the slots the accepted ones are not in and
\  publishes the head's next revision, of the same identity, whose
\  previous root is the old current root; a crash before the head
\  leaves the old head naming the old records.  Records whose format
\  changed under an unchanged description are written again, so a kept
\  home never holds records the code refuses.  A home with no head slot
\  is enrolled as PRACTICE-ENROLL enrolls it, and one whose slots hold
\  no valid head is refused, so a damaged Practice stays Desk's
\  recovery work.
\
\  PENROLL-READ reads a description into its records and writes nothing,
\  for a caller that needs the records themselves.
\  PENROLL-REPORT prints one line that says what enrollment did, or what
\  it refused and why, which the image tool reads.
\
\  Public API:
\    PRACTICE-ENROLL    ( desc-a desc-u set -- status )
\    PRACTICE-REENROLL  ( desc-a desc-u set -- status )
\    PENROLL-READ       ( desc-a desc-u -- policy manifest bindings status )
\    PENROLL-WHY$       ( -- a u )   what the last refusal named
\    PENROLL-REPORT     ( status -- )
\ =====================================================================

PROVIDED akashic-runtime-penroll

REQUIRE practice-head.f
REQUIRE vfs-practice-head.f
REQUIRE practice-policy.f
REQUIRE vfs-practice-policy.f
REQUIRE practice-manifest.f
REQUIRE vfs-practice-manifest.f
REQUIRE practice-binding.f
REQUIRE vfs-practice-binding.f
REQUIRE resident.f
REQUIRE identity.f
REQUIRE ../interop/access-profile.f
REQUIRE ../interop/capability.f
REQUIRE ../interop/mandate.f
REQUIRE ../interop/resource.f
REQUIRE ../interop/scheduled-action.f
REQUIRE ../utils/toml.f
REQUIRE ../utils/string.f
REQUIRE ../utils/record-table.f
REQUIRE ../utils/fs/places.f
REQUIRE ../math/sha3.f
REQUIRE ../math/entropy.f

0 CONSTANT PENROLL-S-OK          \ written, or read
1 CONSTANT PENROLL-S-CURRENT     \ the head already names this description
2 CONSTANT PENROLL-S-REFUSED     \ the description; PENROLL-WHY$ says why
3 CONSTANT PENROLL-S-HELD        \ the home holds a Practice already
4 CONSTANT PENROLL-S-DAMAGED     \ its head slots hold no valid head
5 CONSTANT PENROLL-S-NO-HOME     \ no home, or one that is not there
6 CONSTANT PENROLL-S-READONLY    \ the Practice is read-only
7 CONSTANT PENROLL-S-ENTROPY     \ the entropy source gave no identity
8 CONSTANT PENROLL-S-IO          \ a slot could not be written
9 CONSTANT PENROLL-S-NOMEM

\ =====================================================================
\  The tables a description holds
\ =====================================================================

0 CONSTANT _PEN-T-NONE
1 CONSTANT _PEN-T-PRACTICE       \ [practice]
2 CONSTANT _PEN-T-ENTRY          \ [[practice.entry]]
3 CONSTANT _PEN-T-OFFER          \ [[practice.offer]]
4 CONSTANT _PEN-T-RESIDENT       \ [[practice.resident]]
5 CONSTANT _PEN-T-PRESET         \ [[practice.preset]]
6 CONSTANT _PEN-T-OPERATION      \ [[practice.operation]]
7 CONSTANT _PEN-T-LEND           \ [[practice.lend]]
8 CONSTANT _PEN-T-PUBLISHER      \ [[practice.publisher]]
9 CONSTANT _PEN-T-DISPATCH       \ [practice.dispatch]
10 CONSTANT _PEN-T-HANDLER       \ [[practice.dispatch.handler]]
11 CONSTANT _PEN-T-PLACES        \ [practice.places]
12 CONSTANT _PEN-T-BINDING       \ [[practice.binding]]
\ One more than the last table.
13 CONSTANT _PEN-T-END

\ A table's name, or 0 0 past the last.
: _PEN-T-NAME$  ( table -- a u )
    CASE
        _PEN-T-PRACTICE OF S" practice" ENDOF
        _PEN-T-ENTRY OF S" practice.entry" ENDOF
        _PEN-T-OFFER OF S" practice.offer" ENDOF
        _PEN-T-RESIDENT OF S" practice.resident" ENDOF
        _PEN-T-PRESET OF S" practice.preset" ENDOF
        _PEN-T-OPERATION OF S" practice.operation" ENDOF
        _PEN-T-LEND OF S" practice.lend" ENDOF
        _PEN-T-PUBLISHER OF S" practice.publisher" ENDOF
        _PEN-T-DISPATCH OF S" practice.dispatch" ENDOF
        _PEN-T-HANDLER OF S" practice.dispatch.handler" ENDOF
        _PEN-T-PLACES OF S" practice.places" ENDOF
        _PEN-T-BINDING OF S" practice.binding" ENDOF
        >R 0 0 R>
    ENDCASE ;

\ Whether a table is an array of tables, written [[name]].
: _PEN-T-ARRAY?  ( table -- flag )
    DUP _PEN-T-PRACTICE = OVER _PEN-T-DISPATCH = OR SWAP _PEN-T-PLACES = OR 0= ;

\ The table NAME names, or _PEN-T-NONE.
: _PEN-T-NAMED  ( a u -- table )
    1 BEGIN                                       ( a u t )
        DUP _PEN-T-NAME$ DUP
    WHILE
        4 PICK 4 PICK STR-STR= IF NIP NIP EXIT THEN
        1+
    REPEAT
    2DROP DROP 2DROP _PEN-T-NONE ;

\ What a key's value is: a nonempty string, a whole number, a budget, a
\ result bound, one word of a vocabulary, a set of words, or strings.
 1 CONSTANT _PEN-K-STRING
 2 CONSTANT _PEN-K-UINT         \ a whole number, 0 included
 3 CONSTANT _PEN-K-RESULT
 4 CONSTANT _PEN-K-SELECTOR
 5 CONSTANT _PEN-K-DISPOSITION
 6 CONSTANT _PEN-K-ACTION
 7 CONSTANT _PEN-K-ROLES
 8 CONSTANT _PEN-K-FLAGS
 9 CONSTANT _PEN-K-EFFECTS
10 CONSTANT _PEN-K-PRESETS      \ selectors, as a mask of 1 << selector
11 CONSTANT _PEN-K-SOURCES      \ strings, each a source of scheduled work
12 CONSTANT _PEN-K-BUDGET       \ a positive number, or any for no bound
13 CONSTANT _PEN-K-ACCESS       \ read-only or writable
14 CONSTANT _PEN-K-LIST         \ an array of strings, read at the row's end

\ Each table's keys, by the slot its value takes in the row: the key's
\ name and what its value is, or 0 0 0 past the last.
: _PEN-KEYS-PRACTICE  ( slot -- a u kind )
    CASE
        0 OF S" agent" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

\ An entry lens names a component and may name the binding of the
\ Practice it opens on, which Desk sends it once it opens.
: _PEN-KEYS-ENTRY  ( slot -- a u kind )
    CASE
        0 OF S" component" _PEN-K-STRING ENDOF
        1 OF S" binding" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

\ An offered lens names a component.
: _PEN-KEYS-OFFER  ( slot -- a u kind )
    CASE
        0 OF S" component" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _PEN-KEYS-RESIDENT  ( slot -- a u kind )
    CASE
        0 OF S" component" _PEN-K-STRING ENDOF
        1 OF S" roles" _PEN-K-ROLES ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _PEN-KEYS-PRESET  ( slot -- a u kind )
    CASE
         0 OF S" selector" _PEN-K-SELECTOR ENDOF
         1 OF S" id" _PEN-K-STRING ENDOF
         2 OF S" label" _PEN-K-STRING ENDOF
         3 OF S" flags" _PEN-K-FLAGS ENDOF
         4 OF S" effects" _PEN-K-EFFECTS ENDOF
         5 OF S" disposition" _PEN-K-DISPOSITION ENDOF
         6 OF S" history-items" _PEN-K-UINT ENDOF
         7 OF S" history-bytes" _PEN-K-UINT ENDOF
         8 OF S" time-ms" _PEN-K-BUDGET ENDOF
         9 OF S" memory" _PEN-K-BUDGET ENDOF
        10 OF S" tokens" _PEN-K-BUDGET ENDOF
        11 OF S" tools" _PEN-K-UINT ENDOF
        12 OF S" disclosure" _PEN-K-UINT ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _PEN-KEYS-OPERATION  ( slot -- a u kind )
    CASE
        0 OF S" component" _PEN-K-STRING ENDOF
        1 OF S" operation" _PEN-K-STRING ENDOF
        2 OF S" effects" _PEN-K-EFFECTS ENDOF
        3 OF S" result" _PEN-K-RESULT ENDOF
        4 OF S" presets" _PEN-K-PRESETS ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _PEN-KEYS-LEND  ( slot -- a u kind )
    CASE
        0 OF S" service" _PEN-K-STRING ENDOF
        1 OF S" component" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _PEN-KEYS-PUBLISHER  ( slot -- a u kind )
    CASE
        0 OF S" owner" _PEN-K-STRING ENDOF
        1 OF S" component" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _PEN-KEYS-DISPATCH  ( slot -- a u kind )
    CASE
        0 OF S" sources" _PEN-K-SOURCES ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _PEN-KEYS-HANDLER  ( slot -- a u kind )
    CASE
        0 OF S" action" _PEN-K-ACTION ENDOF
        1 OF S" component" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

\ Who reads and who writes the Practice's bound places, unless a binding
\ names its own.
: _PEN-KEYS-PLACES  ( slot -- a u kind )
    CASE
        0 OF S" readers" _PEN-K-LIST ENDOF
        1 OF S" writers" _PEN-K-LIST ENDOF
        >R 0 0 0 R>
    ENDCASE ;

\ A binding: its name and label, its roles, and then a place's volume,
\ folder, access ceiling and own readers and writers, or a resource's
\ owner and the component that runs it.
: _PEN-KEYS-BINDING  ( slot -- a u kind )
    CASE
        0 OF S" name" _PEN-K-STRING ENDOF
        1 OF S" label" _PEN-K-STRING ENDOF
        2 OF S" volume" _PEN-K-STRING ENDOF
        3 OF S" folder" _PEN-K-STRING ENDOF
        4 OF S" access" _PEN-K-ACCESS ENDOF
        5 OF S" roles" _PEN-K-LIST ENDOF
        6 OF S" readers" _PEN-K-LIST ENDOF
        7 OF S" writers" _PEN-K-LIST ENDOF
        8 OF S" owner" _PEN-K-STRING ENDOF
        9 OF S" component" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

\ Key SLOT of TABLE.
: _PEN-KEY-OF  ( slot table -- a u kind )
    CASE
        _PEN-T-PRACTICE OF _PEN-KEYS-PRACTICE ENDOF
        _PEN-T-ENTRY OF _PEN-KEYS-ENTRY ENDOF
        _PEN-T-OFFER OF _PEN-KEYS-OFFER ENDOF
        _PEN-T-RESIDENT OF _PEN-KEYS-RESIDENT ENDOF
        _PEN-T-PRESET OF _PEN-KEYS-PRESET ENDOF
        _PEN-T-OPERATION OF _PEN-KEYS-OPERATION ENDOF
        _PEN-T-LEND OF _PEN-KEYS-LEND ENDOF
        _PEN-T-PUBLISHER OF _PEN-KEYS-PUBLISHER ENDOF
        _PEN-T-DISPATCH OF _PEN-KEYS-DISPATCH ENDOF
        _PEN-T-HANDLER OF _PEN-KEYS-HANDLER ENDOF
        _PEN-T-PLACES OF _PEN-KEYS-PLACES ENDOF
        _PEN-T-BINDING OF _PEN-KEYS-BINDING ENDOF
        >R DROP 0 0 0 R>
    ENDCASE ;

\ The keys a row of each table must have, a bit for each slot.
: _PEN-REQUIRED-OF  ( table -- mask )
    CASE
        _PEN-T-ENTRY OF 1 ENDOF
        _PEN-T-OFFER OF 1 ENDOF
        _PEN-T-RESIDENT OF 3 ENDOF
        \ every key but flags and effects: each of a preset's numbers is
        \ written out, so none is zero by being left out
        _PEN-T-PRESET OF 0x1FE7 ENDOF
        \ component, operation, effects and result
        _PEN-T-OPERATION OF 15 ENDOF
        _PEN-T-LEND OF 3 ENDOF
        _PEN-T-PUBLISHER OF 3 ENDOF
        _PEN-T-HANDLER OF 3 ENDOF
        \ name and label
        _PEN-T-BINDING OF 3 ENDOF
        >R 0 R>
    ENDCASE ;

\ =====================================================================
\  Vocabularies
\ =====================================================================
\  The words a value may hold, each with what it stands for.  Each
\  vocabulary is one definition, read in both directions.

1 CONSTANT _PEN-V-ROLE
2 CONSTANT _PEN-V-FLAG
3 CONSTANT _PEN-V-EFFECT
4 CONSTANT _PEN-V-DISPOSITION
5 CONSTANT _PEN-V-SELECTOR
6 CONSTANT _PEN-V-BOUND
7 CONSTANT _PEN-V-ACTION        \ the scheduled-action catalog's names
8 CONSTANT _PEN-V-BUDGET
9 CONSTANT _PEN-V-ACCESS

: _PEN-ROLES-OF  ( i -- a u value flag )
    CASE
        0 OF S" notice" RES-ROLE-NOTICE -1 ENDOF
        1 OF S" status" RES-ROLE-STATUS -1 ENDOF
        2 OF S" prompt" RES-ROLE-PROMPT -1 ENDOF
        3 OF S" focus" RES-ROLE-FOCUS -1 ENDOF
        >R 0 0 0 0 R>
    ENDCASE ;

: _PEN-FLAGS-OF  ( i -- a u value flag )
    CASE
        0 OF S" chat-history" AAP-F-CHAT-HISTORY -1 ENDOF
        1 OF S" context-observe" AAP-F-CONTEXT-OBSERVE -1 ENDOF
        2 OF S" review-changes" AAP-F-REVIEW-CHANGES -1 ENDOF
        >R 0 0 0 0 R>
    ENDCASE ;

: _PEN-EFFECTS-OF  ( i -- a u value flag )
    CASE
        0 OF S" observe" CAP-E-OBSERVE -1 ENDOF
        1 OF S" navigate" CAP-E-NAVIGATE -1 ENDOF
        2 OF S" mutate" CAP-E-MUTATE -1 ENDOF
        3 OF S" persist" CAP-E-PERSIST -1 ENDOF
        4 OF S" destructive" CAP-E-DESTRUCTIVE -1 ENDOF
        5 OF S" external" CAP-E-EXTERNAL -1 ENDOF
        >R 0 0 0 0 R>
    ENDCASE ;

: _PEN-DISPOSITIONS-OF  ( i -- a u value flag )
    CASE
        0 OF S" read-only" MAND-D-READ-ONLY -1 ENDOF
        1 OF S" proposal" MAND-D-PROPOSAL -1 ENDOF
        2 OF S" commit" MAND-D-COMMIT -1 ENDOF
        >R 0 0 0 0 R>
    ENDCASE ;

: _PEN-SELECTORS-OF  ( i -- a u value flag )
    CASE
        0 OF S" chat-only" AAP-PRESET-CHAT-ONLY -1 ENDOF
        1 OF S" practice-read" AAP-PRESET-PRACTICE-READ -1 ENDOF
        2 OF S" practice-assist" AAP-PRESET-PRACTICE-ASSIST -1 ENDOF
        3 OF S" practice-library-burrow" AAP-PRESET-PRACTICE-LIBRARY-BURROW -1 ENDOF
        >R 0 0 0 0 R>
    ENDCASE ;

\ A result bound by name: none of the operation's own, or a locator's.
: _PEN-BOUNDS-OF  ( i -- a u value flag )
    CASE
        0 OF S" any" PPOL-RESULT-ANY -1 ENDOF
        1 OF S" locator" IRES-VFS-URI-MAX -1 ENDOF
        >R 0 0 0 0 R>
    ENDCASE ;

\ A preset's budget by name: none of the preset's own, which the
\ preset holds as 0.
: _PEN-BUDGETS-OF  ( i -- a u value flag )
    CASE
        0 OF S" any" 0 -1 ENDOF
        >R 0 0 0 0 R>
    ENDCASE ;

\ The most a bound place allows, or what a grant gives.
: _PEN-ACCESSES-OF  ( i -- a u value flag )
    CASE
        0 OF S" read-only" PLACE-READ-ONLY -1 ENDOF
        1 OF S" writable" PLACE-WRITABLE -1 ENDOF
        >R 0 0 0 0 R>
    ENDCASE ;

: _PEN-VOCAB-OF  ( i vocab -- a u value flag )
    CASE
        _PEN-V-ROLE OF _PEN-ROLES-OF ENDOF
        _PEN-V-FLAG OF _PEN-FLAGS-OF ENDOF
        _PEN-V-EFFECT OF _PEN-EFFECTS-OF ENDOF
        _PEN-V-DISPOSITION OF _PEN-DISPOSITIONS-OF ENDOF
        _PEN-V-SELECTOR OF _PEN-SELECTORS-OF ENDOF
        _PEN-V-BOUND OF _PEN-BOUNDS-OF ENDOF
        _PEN-V-BUDGET OF _PEN-BUDGETS-OF ENDOF
        _PEN-V-ACCESS OF _PEN-ACCESSES-OF ENDOF
        >R DROP 0 0 0 0 R>
    ENDCASE ;

VARIABLE _PEN-VOCAB

\ What the word A U stands for in VOCAB, and whether VOCAB has it.
: _PEN-WORD  ( a u vocab -- value flag )
    DUP _PEN-V-ACTION = IF DROP SACT-NAMED DUP 0<> EXIT THEN
    _PEN-VOCAB !
    0 BEGIN                                       ( a u i )
        DUP _PEN-VOCAB @ _PEN-VOCAB-OF            ( a u i wa wu value flag )
    WHILE
        >R 4 PICK 4 PICK STR-STR= IF              ( a u i )
            DROP 2DROP R> -1 EXIT
        THEN
        R> DROP 1+
    REPEAT
    DROP 2DROP DROP 2DROP 0 0 ;

\ The word VALUE stands for in VOCAB, or 0 0.
: _PEN-WORD$  ( value vocab -- a u )
    _PEN-VOCAB !
    0 BEGIN                                       ( value i )
        DUP _PEN-VOCAB @ _PEN-VOCAB-OF            ( value i wa wu v flag )
    WHILE
        4 PICK = IF ROT DROP ROT DROP EXIT THEN
        2DROP 1+
    REPEAT
    2DROP 2DROP DROP 0 0 ;

: _PEN-UNKNOWN$  ( vocab -- a u )
    CASE
        _PEN-V-ROLE OF S" not a role" ENDOF
        _PEN-V-FLAG OF S" not a preset flag" ENDOF
        _PEN-V-EFFECT OF S" not an effect" ENDOF
        _PEN-V-DISPOSITION OF S" not a disposition" ENDOF
        _PEN-V-SELECTOR OF S" not one of the Agent's presets" ENDOF
        _PEN-V-ACTION OF S" not an action of the scheduled-action catalog" ENDOF
        _PEN-V-ACCESS OF S" not an access: read-only or writable" ENDOF
        >R S" not a word this key takes" R>
    ENDCASE ;

\ =====================================================================
\  Reading state
\ =====================================================================

VARIABLE _PEN-DESC-A         \ the description being read
VARIABLE _PEN-DESC-U
VARIABLE _PEN-STATUS         \ the reader's first refusal, or 0
VARIABLE _PEN-TABLE          \ the table being read
VARIABLE _PEN-INDEX          \ its row in its array, or -1 for a table
VARIABLE _PEN-KEY-A          \ the key being read, borrowed
VARIABLE _PEN-KEY-U
VARIABLE _PEN-SEEN           \ a bit for each slot the row has set
VARIABLE _PEN-WHY-A          \ what a refusal says, in a buffer that grows
VARIABLE _PEN-WHY-U
VARIABLE _PEN-WHY-CAP
VARIABLE _PEN-ARENA          \ room for decoded strings, or 0
VARIABLE _PEN-ARENA-AT

\ The row being read: two cells for each of a table's slots, the most
\ any table of the description has.
13 CONSTANT _PEN-SLOTS
CREATE _PEN-ROW-RAW _PEN-SLOTS 16 * ALLOT
: _PEN-ROW  ( slot -- a ) 16 * _PEN-ROW-RAW + ;
: _PEN-STR@  ( slot -- a u ) _PEN-ROW 2@ ;
: _PEN-VAL@  ( slot -- n ) _PEN-ROW 2@ DROP ;

\ Rows read so far of each table, for the index a refusal names.
CREATE _PEN-ROWS-RAW _PEN-T-END CELLS ALLOT
: _PEN-ROWS  ( table -- a ) CELLS _PEN-ROWS-RAW + ;

CREATE _PEN-POLICY-B-RAW PPB-SIZE 7 + ALLOT
: _PEN-POLICY-B  ( -- builder ) _PEN-POLICY-B-RAW 7 + -8 AND ;
CREATE _PEN-MANIFEST-B-RAW PMB-SIZE 7 + ALLOT
: _PEN-MANIFEST-B  ( -- builder ) _PEN-MANIFEST-B-RAW 7 + -8 AND ;
CREATE _PEN-BINDINGS-B-RAW PBB-SIZE 7 + ALLOT
: _PEN-BINDINGS-B  ( -- builder ) _PEN-BINDINGS-B-RAW 7 + -8 AND ;
CREATE _PEN-PROFILE-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT
: _PEN-PROFILE  ( -- profile ) _PEN-PROFILE-RAW 7 + -8 AND ;

\ Each preset membership the policy's builder holds, in its order: the
\ operation row it came from and the preset's selector, so a refusal of
\ the membership names that row.
CREATE _PEN-MEMBERS RTAB-SIZE ALLOT
16 CONSTANT _PEN-MEMBER-SIZE

\ Each lens the manifest's builder holds, in its order: the table and
\ the row it came from, so a refusal of the lens names that row.
CREATE _PEN-LENSES RTAB-SIZE ALLOT
16 CONSTANT _PEN-LENS-SIZE

\ Where each entry the binding record's builder holds came from, by the
\ record's table: the description's table, the row and the key's slot,
\ or -1 for the row itself, so a refusal of the entry names them.
CREATE _PEN-ORIGINS PBND-ROLES 1+ RTAB-SIZE * ALLOT
24 CONSTANT _PEN-ORIGIN-SIZE
: _PEN-ORIGIN  ( table -- rtab ) RTAB-SIZE * _PEN-ORIGINS + ;

: _PEN-FAIL  ( status -- )
    _PEN-STATUS @ IF DROP ELSE _PEN-STATUS ! THEN ;

\ =====================================================================
\  What a refusal says
\ =====================================================================

\ Room in the refusal's buffer for NEED bytes.
: _PEN-WHY-ROOM  ( need -- flag )
    DUP _PEN-WHY-CAP @ > 0= IF DROP -1 EXIT THEN
    2* 64 MAX DUP ALLOCATE IF 2DROP 0 EXIT THEN    ( cap new )
    _PEN-WHY-A @ OVER _PEN-WHY-U @ MOVE
    _PEN-WHY-A @ ?DUP IF FREE THEN
    _PEN-WHY-A ! _PEN-WHY-CAP ! -1 ;

\ Adds text to the refusal; without memory for it the reader answers
\ NOMEM.
: _PEN-WHY+  ( a u -- )
    _PEN-WHY-U @ OVER + _PEN-WHY-ROOM 0= IF
        2DROP PENROLL-S-NOMEM _PEN-FAIL EXIT
    THEN
    _PEN-WHY-A @ _PEN-WHY-U @ + SWAP DUP _PEN-WHY-U +! MOVE ;

\ Refuses the description: where the reader is, the table, its row and
\ the key, then what is wrong.  Only the first refusal is kept.
: _PEN-REFUSE  ( what-a what-u -- )
    _PEN-STATUS @ IF 2DROP EXIT THEN
    0 _PEN-WHY-U !
    _PEN-TABLE @ _PEN-T-NAME$ DUP 0= IF 2DROP S" the description" THEN _PEN-WHY+
    _PEN-INDEX @ 0< 0= IF
        S" [" _PEN-WHY+ _PEN-INDEX @ NUM>STR _PEN-WHY+ S" ]" _PEN-WHY+
    THEN
    _PEN-KEY-U @ IF S" ." _PEN-WHY+ _PEN-KEY-A @ _PEN-KEY-U @ _PEN-WHY+ THEN
    S" : " _PEN-WHY+ _PEN-WHY+
    PENROLL-S-REFUSED _PEN-FAIL ;

\ Refuses with what is wrong and the word or text it is about.
: _PEN-REFUSE-NAMED  ( value-a value-u what-a what-u -- )
    _PEN-STATUS @ IF 2DROP 2DROP EXIT THEN
    _PEN-REFUSE S"  '" _PEN-WHY+ _PEN-WHY+ S" '" _PEN-WHY+ ;

\ What the last refusal named.
: PENROLL-WHY$  ( -- a u ) _PEN-WHY-A @ _PEN-WHY-U @ ;

\ =====================================================================
\  Values
\ =====================================================================

: _PEN-KIND?  ( vaddr vlen type -- flag ) >R TOML-TYPE? R> = ;

\ A string with escapes, decoded into room that the description's own
\ length bounds, since decoding never lengthens a string.  The builders
\ borrow it until the records are built.
: _PEN-DECODE  ( a u -- a' u' )
    _PEN-ARENA @ 0= IF
        _PEN-DESC-U @ ALLOCATE IF
            DROP 2DROP PENROLL-S-NOMEM _PEN-FAIL 0 0 EXIT
        THEN
        _PEN-ARENA ! 0 _PEN-ARENA-AT !
    THEN
    _PEN-ARENA @ _PEN-ARENA-AT @ +
    DUP >R _PEN-DESC-U @ _PEN-ARENA-AT @ -
    TOML-UNESCAPE
    DUP _PEN-ARENA-AT +! R> SWAP ;

\ The nonempty string at VADDR, its escapes decoded.
: _PEN-STRING  ( vaddr vlen -- a u ok? )
    TOML-SKIP-WS
    2DUP TOML-T-STRING _PEN-KIND? 0= IF
        2DROP S" a string is needed" _PEN-REFUSE 0 0 0 EXIT
    THEN
    OVER C@ >R TOML-CLEAR-ERR TOML-GET-STRING
    TOML-OK? 0= IF
        R> DROP 2DROP S" the string does not end" _PEN-REFUSE 0 0 0 EXIT
    THEN
    R> 34 = IF 2DUP 92 STR-INDEX 0< 0= IF _PEN-DECODE THEN THEN
    DUP 0= IF S" the string is empty" _PEN-REFUSE 0 EXIT THEN
    _PEN-STATUS @ 0= ;

VARIABLE _PEN-N

\ The whole number at VADDR, in decimal digits that may be grouped by
\ underscores, and whether a cell holds it.
: _PEN-UINT  ( vaddr vlen -- n ok? )
    TOML-SKIP-WS
    2DUP TOML-T-INTEGER _PEN-KIND? 0= IF
        2DROP S" a whole number is needed" _PEN-REFUSE 0 0 EXIT
    THEN
    TOML-GET-FLOAT-STR 0 _PEN-N !
    OVER C@ 95 = IF 2DROP S" not a whole number" _PEN-REFUSE 0 0 EXIT THEN
    BEGIN DUP 0> WHILE
        OVER C@ DUP 95 <> IF
            48 - DUP 0< OVER 9 > OR IF
                DROP 2DROP S" not a whole number in decimal digits" _PEN-REFUSE
                0 0 EXIT
            THEN
            _PEN-N @ 0x7FFFFFFFFFFFFFFF 2 PICK - 10 / > IF
                DROP 2DROP S" too large a number" _PEN-REFUSE 0 0 EXIT
            THEN
            _PEN-N @ 10 * + _PEN-N !
        ELSE
            DROP
        THEN
        1 /STRING
    REPEAT
    2DROP _PEN-N @ -1 ;

\ One word of VOCAB, at VADDR.
: _PEN-ONE  ( vaddr vlen vocab -- value ok? )
    >R _PEN-STRING 0= IF R> DROP 2DROP 0 0 EXIT THEN
    2DUP R@ _PEN-WORD IF NIP NIP R> DROP -1 EXIT THEN
    DROP R> _PEN-UNKNOWN$ _PEN-REFUSE-NAMED 0 0 ;

\ A result bound: a whole number, or a bound's name.
: _PEN-RESULT  ( vaddr vlen -- n ok? )
    TOML-SKIP-WS
    2DUP TOML-T-STRING _PEN-KIND? IF
        _PEN-STRING 0= IF 2DROP 0 0 EXIT THEN
        2DUP _PEN-V-BOUND _PEN-WORD IF NIP NIP -1 EXIT THEN
        DROP S" not a bound: a whole number, any or locator" _PEN-REFUSE-NAMED 0 0 EXIT
    THEN
    _PEN-UINT ;

\ A budget whose 0 the Mandate reads as no bound: a positive whole
\ number, or any for no bound of the preset's own, held as 0.  The
\ reader refuses 0 itself, so no budget is unbounded unless it says so.
: _PEN-BUDGET  ( vaddr vlen -- n ok? )
    TOML-SKIP-WS
    2DUP TOML-T-STRING _PEN-KIND? IF
        _PEN-STRING 0= IF 2DROP 0 0 EXIT THEN
        2DUP _PEN-V-BUDGET _PEN-WORD IF NIP NIP -1 EXIT THEN
        DROP S" not a budget: a positive whole number, or any for no bound"
        _PEN-REFUSE-NAMED 0 0 EXIT
    THEN
    _PEN-UINT DUP 0= IF EXIT THEN DROP
    DUP IF -1 EXIT THEN
    S" 0 is not a budget: a positive whole number, or any for no bound" _PEN-REFUSE 0 ;

\ Whether the array cursor A U is at an element.
: _PEN-ELEMENT?  ( a u -- a u flag )
    DUP 0> IF OVER C@ 93 <> ELSE 0 THEN _PEN-STATUS @ 0= AND ;

VARIABLE _PEN-MASK

\ The words of VOCAB in the array at VADDR, as one mask, each at most
\ once; selectors are counted as 1 shifted by each.
: _PEN-SET  ( vaddr vlen vocab -- mask ok? )
    _PEN-VOCAB ! 0 _PEN-MASK !
    TOML-SKIP-WS
    2DUP TOML-T-ARRAY _PEN-KIND? 0= IF
        2DROP S" an array is needed" _PEN-REFUSE 0 0 EXIT
    THEN
    TOML-ENTER
    BEGIN _PEN-ELEMENT? WHILE
        2DUP _PEN-STRING IF                       ( c-a c-u s-a s-u )
            2DUP _PEN-VOCAB @ DUP >R _PEN-WORD IF
                R> _PEN-V-SELECTOR = IF 1 SWAP LSHIFT THEN
                DUP _PEN-MASK @ AND IF
                    DROP S" named twice" _PEN-REFUSE-NAMED
                ELSE
                    _PEN-MASK @ OR _PEN-MASK ! 2DROP
                THEN
            ELSE
                DROP R> _PEN-UNKNOWN$ _PEN-REFUSE-NAMED
            THEN
        ELSE
            2DROP
        THEN
        TOML-NEXT DROP
    REPEAT
    2DROP _PEN-MASK @ _PEN-STATUS @ 0= ;

\ The strings of the array at VADDR, each nonempty and each naming a
\ component that may hand scheduled work to Desk's broker.
: _PEN-SOURCES  ( vaddr vlen -- ok? )
    TOML-SKIP-WS
    2DUP TOML-T-ARRAY _PEN-KIND? 0= IF
        2DROP S" an array is needed" _PEN-REFUSE 0 EXIT
    THEN
    TOML-ENTER
    BEGIN _PEN-ELEMENT? WHILE
        2DUP _PEN-STRING IF
            _PEN-POLICY-B PPB-SOURCE+ IF PENROLL-S-NOMEM _PEN-FAIL THEN
        ELSE
            2DROP
        THEN
        TOML-NEXT DROP
    REPEAT
    2DROP _PEN-STATUS @ 0= ;

\ An array, whose strings the row's end reads, kept as where it starts.
: _PEN-LIST-AT  ( vaddr vlen -- vaddr vlen ok? )
    TOML-SKIP-WS
    2DUP TOML-T-ARRAY _PEN-KIND? 0= IF
        2DROP S" an array is needed" _PEN-REFUSE 0 0 0 EXIT
    THEN
    -1 ;

\ The value at VADDR as KIND reads it: two cells, a string's address
\ and length or a number and 0, and whether it reads.
: _PEN-READ  ( vaddr vlen kind -- x y ok? )
    CASE
        _PEN-K-STRING OF _PEN-STRING ENDOF
        _PEN-K-UINT OF _PEN-UINT 0 SWAP ENDOF
        _PEN-K-BUDGET OF _PEN-BUDGET 0 SWAP ENDOF
        _PEN-K-RESULT OF _PEN-RESULT 0 SWAP ENDOF
        _PEN-K-SELECTOR OF _PEN-V-SELECTOR _PEN-ONE 0 SWAP ENDOF
        _PEN-K-DISPOSITION OF _PEN-V-DISPOSITION _PEN-ONE 0 SWAP ENDOF
        _PEN-K-ACTION OF _PEN-V-ACTION _PEN-ONE 0 SWAP ENDOF
        _PEN-K-ROLES OF _PEN-V-ROLE _PEN-SET 0 SWAP ENDOF
        _PEN-K-FLAGS OF _PEN-V-FLAG _PEN-SET 0 SWAP ENDOF
        _PEN-K-EFFECTS OF _PEN-V-EFFECT _PEN-SET 0 SWAP ENDOF
        _PEN-K-PRESETS OF _PEN-V-SELECTOR _PEN-SET 0 SWAP ENDOF
        _PEN-K-SOURCES OF _PEN-SOURCES 0 0 ROT ENDOF
        _PEN-K-ACCESS OF _PEN-V-ACCESS _PEN-ONE 0 SWAP ENDOF
        _PEN-K-LIST OF _PEN-LIST-AT ENDOF
        >R 2DROP 0 0 0 R>
    ENDCASE ;

\ =====================================================================
\  Rows
\ =====================================================================

VARIABLE _PEN-SLOT
VARIABLE _PEN-KIND

\ The slot of the key A U in the table being read, and what its value is;
\ 0 0 when the table has no such key.
: _PEN-FIND-KEY  ( a u -- slot kind )
    0 BEGIN                                       ( a u slot )
        DUP _PEN-TABLE @ _PEN-KEY-OF DUP          ( a u slot ka ku kind kind )
    WHILE
        >R 4 PICK 4 PICK STR-STR= IF              ( a u slot )
            NIP NIP R> EXIT
        THEN
        R> DROP 1+
    REPEAT
    DROP 2DROP DROP 2DROP 0 0 ;

\ Reads the value at VADDR of the key A U into its slot of the row.
: _PEN-KEY  ( vaddr vlen a u -- vaddr vlen )
    _PEN-KEY-U ! _PEN-KEY-A !
    _PEN-TABLE @ 0= IF S" a key outside the [practice] tables" _PEN-REFUSE EXIT THEN
    _PEN-KEY-A @ _PEN-KEY-U @ _PEN-FIND-KEY _PEN-KIND ! _PEN-SLOT !
    _PEN-KIND @ 0= IF S" not a key of this table" _PEN-REFUSE EXIT THEN
    1 _PEN-SLOT @ LSHIFT _PEN-SEEN @ AND IF S" set twice" _PEN-REFUSE EXIT THEN
    2DUP _PEN-KIND @ _PEN-READ IF
        _PEN-SLOT @ _PEN-ROW 2!
        1 _PEN-SLOT @ LSHIFT _PEN-SEEN @ OR _PEN-SEEN !
    ELSE
        2DROP
    THEN ;

\ Refuses each key MASK names that the row lacks.
: _PEN-REQUIRED  ( mask -- )
    0 BEGIN OVER WHILE                            ( mask slot )
        OVER 1 AND IF
            1 OVER LSHIFT _PEN-SEEN @ AND 0= IF
                DUP _PEN-TABLE @ _PEN-KEY-OF DROP _PEN-KEY-U ! _PEN-KEY-A !
                S" missing" _PEN-REFUSE
            THEN
        THEN
        SWAP 1 RSHIFT SWAP 1+
    REPEAT
    2DROP ;

\ A builder's answer to an entry added: memory is all it can refuse.
: _PEN-ADDED  ( status -- ) IF PENROLL-S-NOMEM _PEN-FAIL THEN ;

\ Whether the row sets the key in SLOT.
: _PEN-SET?  ( slot -- flag ) 1 SWAP LSHIFT _PEN-SEEN @ AND 0<> ;

: _PEN-END-PRACTICE  ( -- )
    1 _PEN-SEEN @ AND IF 0 _PEN-STR@ _PEN-POLICY-B PPB-PRINCIPAL! THEN ;

: _PEN-END-RESIDENT  ( -- )
    0 _PEN-STR@ 1 _PEN-VAL@ _PEN-MANIFEST-B PMB-RESIDENT+ _PEN-ADDED ;

\ Adds the row's component as a lens used as FLAGS says, on the binding
\ the row names if any, after those already named, and notes the row it
\ came from.
: _PEN-LENS+  ( flags -- )
    _PEN-LENSES _PEN-LENS-SIZE RTAB-RESERVE IF
        DROP PENROLL-S-NOMEM _PEN-FAIL EXIT
    THEN
    >R 0 _PEN-STR@ R> 1 _PEN-SET? IF 1 _PEN-STR@ ELSE 0 0 THEN
    _PEN-MANIFEST-B PMB-LENS+ IF
        PENROLL-S-NOMEM _PEN-FAIL EXIT
    THEN
    _PEN-LENSES RTAB-COUNT@ _PEN-LENSES _PEN-LENS-SIZE RTAB-INSERT
    _PEN-TABLE @ OVER ! _PEN-INDEX @ SWAP 8 + ! ;

\ An entry lens opens when the Practice activates and is offered on
\ Desk's launcher too, so a person who closes it can open it again; an
\ offered lens is only offered.
: _PEN-END-ENTRY  ( -- ) PMAN-LENS-F-ENTRY PMAN-LENS-F-OFFER OR _PEN-LENS+ ;
: _PEN-END-OFFER  ( -- ) PMAN-LENS-F-OFFER _PEN-LENS+ ;

: _PEN-END-PRESET  ( -- )
    _PEN-PROFILE AAP-INIT
    0 _PEN-VAL@ _PEN-PROFILE AAP.PRESET !
    1 _PEN-STR@ _PEN-PROFILE AAP.ID-U ! _PEN-PROFILE AAP.ID-A !
    2 _PEN-STR@ _PEN-PROFILE AAP.LABEL-U ! _PEN-PROFILE AAP.LABEL-A !
    3 _PEN-VAL@ _PEN-PROFILE AAP.FLAGS !
    4 _PEN-VAL@ _PEN-PROFILE AAP.EFFECTS !
    5 _PEN-VAL@ _PEN-PROFILE AAP.DISPOSITION !
    6 _PEN-VAL@ _PEN-PROFILE AAP.HISTORY-ITEMS !
    7 _PEN-VAL@ _PEN-PROFILE AAP.HISTORY-BYTES !
    8 _PEN-VAL@ _PEN-PROFILE AAP.TIME-BUDGET-MS !
    9 _PEN-VAL@ _PEN-PROFILE AAP.MEMORY-BUDGET !
    10 _PEN-VAL@ _PEN-PROFILE AAP.TOKEN-BUDGET !
    11 _PEN-VAL@ _PEN-PROFILE AAP.TOOL-BUDGET !
    12 _PEN-VAL@ _PEN-PROFILE AAP.DISCLOSURE-BUDGET !
    0 _PEN-VAL@ _PEN-PROFILE _PEN-POLICY-B PPB-PRESET+ _PEN-ADDED ;

VARIABLE _PEN-OPERATION

\ Adds the operation's membership of the preset SELECTOR.
: _PEN-MEMBER+  ( selector -- )
    _PEN-MEMBERS _PEN-MEMBER-SIZE RTAB-RESERVE IF
        DROP PENROLL-S-NOMEM _PEN-FAIL EXIT
    THEN
    DUP _PEN-OPERATION @ _PEN-POLICY-B PPB-INCLUDE IF
        DROP PENROLL-S-NOMEM _PEN-FAIL EXIT
    THEN
    _PEN-MEMBERS RTAB-COUNT@ _PEN-MEMBERS _PEN-MEMBER-SIZE RTAB-INSERT
    TUCK 8 + ! _PEN-INDEX @ SWAP ! ;

\ An operation that only observes is one the Agent makes on its own; one
\ that navigates, mutates or persists is a change a person reviews.
: _PEN-END-OPERATION  ( -- )
    0 _PEN-STR@ 1 _PEN-STR@ 2 _PEN-VAL@
    DUP CAP-E-OBSERVE = IF PPOL-OBSERVE-FLAGS ELSE PPOL-REVIEW-FLAGS THEN
    3 _PEN-VAL@ _PEN-POLICY-B PPB-OPERATION+
    IF DROP PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    _PEN-OPERATION !
    4 _PEN-VAL@ 0 BEGIN OVER WHILE                ( mask selector )
        OVER 1 AND IF DUP _PEN-MEMBER+ THEN
        SWAP 1 RSHIFT SWAP 1+
    REPEAT
    2DROP ;

: _PEN-END-LEND  ( -- )
    0 _PEN-STR@ 1 _PEN-STR@ _PEN-POLICY-B PPB-LEND+ _PEN-ADDED ;

: _PEN-END-PUBLISHER  ( -- )
    0 _PEN-STR@ 1 _PEN-STR@ _PEN-POLICY-B PPB-PUBLISHER+ _PEN-ADDED ;

: _PEN-END-HANDLER  ( -- )
    0 _PEN-VAL@ 1 _PEN-STR@ _PEN-POLICY-B PPB-HANDLER+ _PEN-ADDED ;

\ Bindings.

\ Names the key in SLOT of the table being read as the one a refusal is
\ about.
: _PEN-KEY-AT  ( slot -- )
    _PEN-TABLE @ _PEN-KEY-OF DROP _PEN-KEY-U ! _PEN-KEY-A ! ;

\ Notes that the entry the binding record's builder last added to TABLE
\ came from key SLOT of the row being read, or the row itself for -1.
: _PEN-NOTE  ( slot table -- )
    _PEN-ORIGIN DUP _PEN-ORIGIN-SIZE RTAB-RESERVE IF
        2DROP PENROLL-S-NOMEM _PEN-FAIL EXIT
    THEN
    DUP RTAB-COUNT@ SWAP _PEN-ORIGIN-SIZE RTAB-INSERT       ( slot entry )
    _PEN-TABLE @ OVER ! _PEN-INDEX @ OVER 8 + ! 16 + ! ;

VARIABLE _PEN-LIST-XT  ( holds: xt( a u -- ) )

\ Gives XT ( a u -- ) each string of the array the row's key SLOT holds,
\ refusing an element that is not a nonempty string, named as that key's.
: _PEN-EACH  ( slot xt -- )
    _PEN-LIST-XT ! DUP _PEN-KEY-AT _PEN-STR@ TOML-ENTER
    BEGIN _PEN-ELEMENT? WHILE
        2DUP _PEN-STRING IF _PEN-LIST-XT @ EXECUTE ELSE 2DROP THEN
        TOML-NEXT DROP
    REPEAT
    2DROP ;

VARIABLE _PEN-GRANT-PLACE    \ a bound place's index, or PBND-DEFAULT
VARIABLE _PEN-GRANT-ACCESS
VARIABLE _PEN-GRANT-SLOT
VARIABLE _PEN-BINDING        \ the binding the row added: its index
VARIABLE _PEN-BINDING-TABLE  \ and its table

\ Gives the component A U names the access the list being read gives,
\ on the place it is for.
: _PEN-GRANT  ( a u -- )
    >R >R _PEN-GRANT-PLACE @ R> R> _PEN-GRANT-ACCESS @
    _PEN-BINDINGS-B PBB-GRANT+ IF PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    _PEN-GRANT-SLOT @ PBND-GRANTS _PEN-NOTE ;

\ Gives the readers, PLACE-READ-ONLY, and the writers, PLACE-WRITABLE,
\ the lists in slots READERS and READERS+1 name on PLACE, an index or
\ PBND-DEFAULT.
: _PEN-GRANTS  ( place readers -- )
    SWAP _PEN-GRANT-PLACE !
    DUP _PEN-SET? IF
        PLACE-READ-ONLY _PEN-GRANT-ACCESS ! DUP _PEN-GRANT-SLOT !
        DUP ['] _PEN-GRANT _PEN-EACH
    THEN
    1+ DUP _PEN-SET? IF
        PLACE-WRITABLE _PEN-GRANT-ACCESS ! DUP _PEN-GRANT-SLOT !
        DUP ['] _PEN-GRANT _PEN-EACH
    THEN
    DROP ;

\ The Practice's default readers and writers of its bound places.
: _PEN-END-PLACES  ( -- ) PBND-DEFAULT 0 _PEN-GRANTS ;

\ Gives the binding the row added the role A U names.
: _PEN-ROLE  ( a u -- )
    2DUP PLACE-NAME-VALID? 0= IF
        S" not a role's name: lowercase letters, digits, '-', '.' and '_'"
        _PEN-REFUSE-NAMED EXIT
    THEN
    >R >R _PEN-BINDING-TABLE @ _PEN-BINDING @ R> R>
    _PEN-BINDINGS-B PBB-ROLE+ IF PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    5 PBND-ROLES _PEN-NOTE ;

\ Adds the row's binding to TABLE, named and labelled, and gives it its
\ roles; the index it takes in _PEN-BINDING.
: _PEN-BINDING+  ( table -- )
    0 _PEN-STR@ PLACE-NAME-VALID? 0= IF
        DROP 0 _PEN-KEY-AT
        0 _PEN-STR@ S" not a binding's name: lowercase letters, digits, '-', '.' and '_'"
        _PEN-REFUSE-NAMED EXIT
    THEN
    DUP _PEN-BINDING-TABLE !
    >R 0 _PEN-STR@ 1 _PEN-STR@ R> _PEN-BINDINGS-B PBB-BINDING+
    IF DROP PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    _PEN-BINDING !
    -1 _PEN-BINDING-TABLE @ _PEN-NOTE ;

\ A bound place: a volume the machine's composition reported, a folder
\ by the rule a place's declaration applies, and an access ceiling, with
\ readers and writers of its own when the row names any, which replace
\ the Practice's default ones.
: _PEN-END-PLACE  ( -- )
    8 _PEN-SET? 9 _PEN-SET? OR IF
        S" a binding is a place or a resource, not both" _PEN-REFUSE EXIT
    THEN
    0x1C _PEN-REQUIRED _PEN-STATUS @ IF EXIT THEN
    2 _PEN-STR@ PLACES-VOLUME? 0= IF
        2 _PEN-KEY-AT 2 _PEN-STR@ S" not one of the image's volumes" _PEN-REFUSE-NAMED EXIT
    THEN
    3 _PEN-STR@ PLACE-FOLDER-VALID? 0= IF
        3 _PEN-KEY-AT 3 _PEN-STR@
        S" not a folder: a path from the volume's root, such as /documents"
        _PEN-REFUSE-NAMED EXIT
    THEN
    PBND-PLACES _PEN-BINDING+ _PEN-STATUS @ IF EXIT THEN
    2 _PEN-STR@ 3 _PEN-STR@ 4 _PEN-VAL@
    6 _PEN-SET? 7 _PEN-SET? OR IF PBND-PLACE-F-OWN ELSE 0 THEN
    _PEN-BINDING @ _PEN-BINDINGS-B PBB-PLACE!
    5 _PEN-SET? IF 5 ['] _PEN-ROLE _PEN-EACH THEN
    _PEN-BINDING @ 6 _PEN-GRANTS ;

\ A bound resource: its owner realizes it when the Practice is enrolled,
\ through a realize word of the component the row names, which no
\ component of the image has.
: _PEN-END-RESOURCE  ( -- )
    6 _PEN-SET? 7 _PEN-SET? OR IF
        S" readers and writers are a bound place's" _PEN-REFUSE EXIT
    THEN
    0x300 _PEN-REQUIRED _PEN-STATUS @ IF EXIT THEN
    8 _PEN-KEY-AT 8 _PEN-STR@
    S" no component of this image realizes a resource of this owner"
    _PEN-REFUSE-NAMED ;

\ A binding is a place, with a volume, a folder and an access, or a
\ resource, with an owner and the component that runs it.
: _PEN-END-BINDING  ( -- )
    2 _PEN-SET? 3 _PEN-SET? OR 4 _PEN-SET? OR IF _PEN-END-PLACE EXIT THEN
    8 _PEN-SET? 9 _PEN-SET? OR IF _PEN-END-RESOURCE EXIT THEN
    S" a place's volume, folder and access, or an owner and its component, are needed"
    _PEN-REFUSE ;

\ The row read is whole: its keys are there and it goes to its builder.
\ The dispatch table's sources went to the builder as they were read.
: _PEN-ROW-END  ( -- )
    _PEN-STATUS @ IF EXIT THEN
    0 _PEN-KEY-U !
    _PEN-TABLE @ _PEN-REQUIRED-OF _PEN-REQUIRED
    _PEN-STATUS @ IF EXIT THEN
    _PEN-TABLE @ CASE
        _PEN-T-PRACTICE OF _PEN-END-PRACTICE ENDOF
        _PEN-T-ENTRY OF _PEN-END-ENTRY ENDOF
        _PEN-T-OFFER OF _PEN-END-OFFER ENDOF
        _PEN-T-RESIDENT OF _PEN-END-RESIDENT ENDOF
        _PEN-T-PRESET OF _PEN-END-PRESET ENDOF
        _PEN-T-OPERATION OF _PEN-END-OPERATION ENDOF
        _PEN-T-LEND OF _PEN-END-LEND ENDOF
        _PEN-T-PUBLISHER OF _PEN-END-PUBLISHER ENDOF
        _PEN-T-HANDLER OF _PEN-END-HANDLER ENDOF
        _PEN-T-PLACES OF _PEN-END-PLACES ENDOF
        _PEN-T-BINDING OF _PEN-END-BINDING ENDOF
    ENDCASE ;

\ =====================================================================
\  Headers and the walk
\ =====================================================================

VARIABLE _PEN-ARRAY
VARIABLE _PEN-NAME-A
VARIABLE _PEN-NAME-U

\ Reads the header at ADDR, [name] or [[name]], up to the end of its
\ line, and opens the row it starts.
: _PEN-HEADER  ( addr len -- addr' len' )
    _PEN-ROW-END
    _PEN-T-NONE _PEN-TABLE ! -1 _PEN-INDEX ! 0 _PEN-KEY-U !
    0 _PEN-ARRAY ! 1 /STRING
    DUP 0> IF OVER C@ 91 = IF -1 _PEN-ARRAY ! 1 /STRING THEN THEN
    OVER _PEN-NAME-A ! 0 _PEN-NAME-U !
    BEGIN
        DUP 0> IF OVER C@ DUP 93 <> SWAP 10 <> AND ELSE 0 THEN
    WHILE
        1 /STRING 1 _PEN-NAME-U +!
    REPEAT
    DUP 0> IF OVER C@ 93 = ELSE 0 THEN 0= IF
        S" a header that does not end" _PEN-REFUSE EXIT
    THEN
    1 /STRING
    _PEN-ARRAY @ IF
        DUP 0> IF OVER C@ 93 = ELSE 0 THEN 0= IF
            S" a header that does not end" _PEN-REFUSE EXIT
        THEN
        1 /STRING
    THEN
    TOML-SKIP-WS TOML-SKIP-COMMENT
    DUP 0> IF OVER C@ DUP 10 <> SWAP 13 <> AND ELSE 0 THEN IF
        S" text after a header" _PEN-REFUSE EXIT
    THEN
    _PEN-NAME-A @ _PEN-NAME-U @ STR-TRIM 2DUP _PEN-T-NAMED     ( a u name-a name-u t )
    DUP _PEN-T-NONE = IF
        DROP S" not a table of a Practice's description" _PEN-REFUSE-NAMED EXIT
    THEN
    DUP _PEN-T-ARRAY? _PEN-ARRAY @ 0<> <> IF
        DROP _PEN-ARRAY @ IF
            S" a table, written with single brackets" ELSE
            S" an array of tables, written with double brackets"
        THEN _PEN-REFUSE-NAMED EXIT
    THEN
    DUP _PEN-T-ARRAY? 0= OVER _PEN-ROWS @ 0<> AND IF
        DROP S" a table given twice" _PEN-REFUSE-NAMED EXIT
    THEN
    NIP NIP
    DUP _PEN-TABLE !
    DUP _PEN-T-ARRAY? IF DUP _PEN-ROWS @ _PEN-INDEX ! THEN
    1 SWAP _PEN-ROWS +!
    _PEN-ROW-RAW _PEN-SLOTS 16 * 0 FILL 0 _PEN-SEEN ! ;

\ Reads the key lines at ADDR up to the next header.
: _PEN-KEYS  ( addr len -- addr' len' )
    BEGIN
        _PEN-STATUS @ IF EXIT THEN
        TOML-EACH-KEY
    WHILE
        _PEN-KEY TOML-SKIP-VALUE
    REPEAT
    2DROP ;

\ Reads the whole description into the builders.
: _PEN-WALK  ( -- )
    _PEN-DESC-A @ _PEN-DESC-U @
    BEGIN
        TOML-SKIP-NL
        DUP 0> _PEN-STATUS @ 0= AND
    WHILE
        OVER C@ 91 = IF _PEN-HEADER ELSE _PEN-KEYS THEN
    REPEAT
    2DROP _PEN-ROW-END ;

\ =====================================================================
\  Building the records
\ =====================================================================

\ Points the refusal at the row of TABLE whose entry INDEX the policy's
\ checks refused, or at the agent principal.
: _PEN-POLICY-AT  ( table index -- )
    0 _PEN-KEY-U !
    OVER PPOL-MEMBERS = IF
        NIP _PEN-MEMBERS _PEN-MEMBER-SIZE RTAB-NTH
        DUP @ _PEN-INDEX ! _PEN-T-OPERATION _PEN-TABLE !
        S" presets" _PEN-KEY-U ! _PEN-KEY-A !
        8 + @ _PEN-V-SELECTOR _PEN-WORD$
        S" the operation does not fit the preset" _PEN-REFUSE-NAMED EXIT
    THEN
    OVER PPOL-PRINCIPAL-AT = IF
        2DROP _PEN-T-PRACTICE _PEN-TABLE ! -1 _PEN-INDEX !
        S" agent" _PEN-KEY-U ! _PEN-KEY-A !
        S" not a component's id" _PEN-REFUSE EXIT
    THEN
    _PEN-INDEX !
    CASE
        PPOL-OPERATIONS OF _PEN-T-OPERATION ENDOF
        PPOL-PRESETS OF _PEN-T-PRESET ENDOF
        PPOL-LENDS OF _PEN-T-LEND ENDOF
        PPOL-PUBLISHERS OF _PEN-T-PUBLISHER ENDOF
        PPOL-SOURCES OF
            -1 _PEN-INDEX ! S" sources" _PEN-KEY-U ! _PEN-KEY-A ! _PEN-T-DISPATCH
        ENDOF
        PPOL-HANDLERS OF _PEN-T-HANDLER ENDOF
        >R -1 _PEN-INDEX ! _PEN-T-NONE R>
    ENDCASE
    _PEN-TABLE !
    S" the policy's checks refuse it" _PEN-REFUSE ;

\ Points the refusal at the row of the resident or lens the manifest's
\ checks refused, or at the description for the header.
: _PEN-MANIFEST-AT  ( table index -- )
    0 _PEN-KEY-U !
    OVER PMAN-RESIDENTS = IF
        NIP _PEN-INDEX ! _PEN-T-RESIDENT _PEN-TABLE !
    ELSE OVER PMAN-LENSES = IF
        NIP _PEN-LENSES _PEN-LENS-SIZE RTAB-NTH
        DUP @ _PEN-TABLE ! 8 + @ _PEN-INDEX !
    ELSE
        2DROP -1 _PEN-INDEX ! _PEN-T-NONE _PEN-TABLE !
    THEN THEN
    S" the manifest's checks refuse it" _PEN-REFUSE ;

\ Points the refusal at the row, and the key when there is one, of the
\ entry the binding record's checks refused.
: _PEN-BINDINGS-AT  ( table index -- )
    0 _PEN-KEY-U !
    OVER 0< IF
        2DROP -1 _PEN-INDEX ! _PEN-T-NONE _PEN-TABLE !
    ELSE
        SWAP _PEN-ORIGIN _PEN-ORIGIN-SIZE RTAB-NTH
        DUP @ _PEN-TABLE ! DUP 8 + @ _PEN-INDEX !
        16 + @ DUP 0< IF DROP ELSE _PEN-KEY-AT THEN
    THEN
    S" the binding record's checks refuse it" _PEN-REFUSE ;

\ Whether the binding record's builder holds any entry, and whether it
\ binds anything: a place or a resource.
: _PEN-BINDING-ROWS?  ( -- flag )
    0 PBND-ROLES 1+ 0 DO I _PEN-BINDINGS-B PBB-COUNT + LOOP 0<> ;
: _PEN-BINDS?  ( -- flag )
    PBND-PLACES _PEN-BINDINGS-B PBB-COUNT
    PBND-RESOURCES _PEN-BINDINGS-B PBB-COUNT + 0<> ;

VARIABLE _PEN-BUILT-POLICY
VARIABLE _PEN-BUILT-MANIFEST
VARIABLE _PEN-BUILT-BINDINGS

\ Whether every lens that names a binding names one of the binding record
\ the description reads into; else the refusal names the first lens's row
\ and its binding key.
: _PEN-LENS-BINDINGS?  ( -- ok? )
    PMAN-LENSES _PEN-BUILT-MANIFEST @ PMAN-COUNT 0 ?DO
        I _PEN-BUILT-MANIFEST @ PMAN-LENS-BINDING$ DUP IF
            _PEN-BUILT-BINDINGS @ ?DUP IF PBND-FIND NIP ELSE 2DROP -1 THEN
            0< IF
                I _PEN-LENSES _PEN-LENS-SIZE RTAB-NTH
                DUP @ _PEN-TABLE ! 8 + @ _PEN-INDEX ! 1 _PEN-KEY-AT
                I _PEN-BUILT-MANIFEST @ PMAN-LENS-BINDING$
                S" not a binding of this Practice" _PEN-REFUSE-NAMED
                0 UNLOOP EXIT
            THEN
        ELSE
            2DROP
        THEN
    LOOP
    -1 ;

\ The records the builders hold, the binding record 0 when the
\ description binds nothing, or 0 0 0 with the refusal.  The Practice's
\ default readers and writers are checked even when nothing is bound.
: _PEN-BUILD  ( -- policy manifest bindings status )
    _PEN-STATUS @ ?DUP IF >R 0 0 0 R> EXIT THEN
    _PEN-POLICY-B PPB-BUILD ?DUP IF
        NIP NIP PPOL-S-NOMEM = IF
            PENROLL-S-NOMEM
        ELSE
            PPOL-REFUSED _PEN-POLICY-AT _PEN-STATUS @
        THEN
        >R 0 0 0 R> EXIT
    THEN
    DROP _PEN-BUILT-POLICY !
    _PEN-MANIFEST-B PMB-BUILD ?DUP IF
        NIP NIP _PEN-BUILT-POLICY @ PPOL-FREE PMAN-S-NOMEM = IF
            PENROLL-S-NOMEM
        ELSE
            PMAN-REFUSED _PEN-MANIFEST-AT _PEN-STATUS @
        THEN
        >R 0 0 0 R> EXIT
    THEN
    DROP _PEN-BUILT-MANIFEST !
    _PEN-BINDING-ROWS? 0= IF
        0 _PEN-BUILT-BINDINGS !
        _PEN-LENS-BINDINGS? 0= IF
            _PEN-BUILT-POLICY @ PPOL-FREE _PEN-BUILT-MANIFEST @ PMAN-FREE
            0 0 0 _PEN-STATUS @ EXIT
        THEN
        _PEN-BUILT-POLICY @ _PEN-BUILT-MANIFEST @ 0 PENROLL-S-OK EXIT
    THEN
    _PEN-BINDINGS-B PBB-BUILD ?DUP IF
        NIP NIP _PEN-BUILT-POLICY @ PPOL-FREE _PEN-BUILT-MANIFEST @ PMAN-FREE
        PBND-S-NOMEM = IF
            PENROLL-S-NOMEM
        ELSE
            PBND-REFUSED _PEN-BINDINGS-AT _PEN-STATUS @
        THEN
        >R 0 0 0 R> EXIT
    THEN
    DROP _PEN-BINDS? 0= IF PBND-FREE 0 THEN
    DUP _PEN-BUILT-BINDINGS !
    _PEN-LENS-BINDINGS? 0= IF
        PBND-FREE _PEN-BUILT-POLICY @ PPOL-FREE _PEN-BUILT-MANIFEST @ PMAN-FREE
        0 0 0 _PEN-STATUS @ EXIT
    THEN
    >R _PEN-BUILT-POLICY @ _PEN-BUILT-MANIFEST @ R> PENROLL-S-OK ;

\ Reads the description DESC into its policy, manifest and binding
\ records, each allocated, which the caller frees with PPOL-FREE,
\ PMAN-FREE and PBND-FREE; the binding record is 0 when the description
\ binds nothing.  Or 0 0 0 with PENROLL-S-REFUSED, PENROLL-WHY$ saying
\ where and why, or PENROLL-S-NOMEM.  It writes nothing.
: PENROLL-READ  ( desc-a desc-u -- policy manifest bindings status )
    _PEN-DESC-U ! _PEN-DESC-A !
    0 _PEN-STATUS ! 0 _PEN-WHY-U !
    _PEN-T-NONE _PEN-TABLE ! -1 _PEN-INDEX ! 0 _PEN-KEY-U ! 0 _PEN-SEEN !
    _PEN-ROWS-RAW _PEN-T-END CELLS 0 FILL
    _PEN-POLICY-B PPB-INIT _PEN-MANIFEST-B PMB-INIT _PEN-BINDINGS-B PBB-INIT
    _PEN-MEMBERS RTAB-SIZE 0 FILL _PEN-LENSES RTAB-SIZE 0 FILL
    _PEN-ORIGINS PBND-ROLES 1+ RTAB-SIZE * 0 FILL
    0 _PEN-ARENA ! 0 _PEN-ARENA-AT !
    TOML-ABORT-ON-ERROR @ >R 0 TOML-ABORT-ON-ERROR !
    _PEN-WALK
    R> TOML-ABORT-ON-ERROR !
    _PEN-BUILD
    _PEN-POLICY-B PPB-FREE _PEN-MANIFEST-B PMB-FREE _PEN-BINDINGS-B PBB-FREE
    _PEN-MEMBERS _PEN-MEMBER-SIZE RTAB-FREE _PEN-LENSES _PEN-LENS-SIZE RTAB-FREE
    PBND-ROLES 1+ 0 DO I _PEN-ORIGIN _PEN-ORIGIN-SIZE RTAB-FREE LOOP
    _PEN-ARENA @ ?DUP IF FREE THEN 0 _PEN-ARENA ! ;

\ =====================================================================
\  Writing a Practice
\ =====================================================================

CREATE _PEN-HEAD-RAW PHEAD-SIZE 7 + ALLOT
: _PEN-HEAD  ( -- head ) _PEN-HEAD-RAW 7 + -8 AND ;
CREATE _PEN-OLD-RAW PHEAD-SIZE 7 + ALLOT
: _PEN-OLD  ( -- head ) _PEN-OLD-RAW 7 + -8 AND ;
CREATE _PEN-HEADS-RAW PHEADVFS-SIZE 7 + ALLOT
: _PEN-HEADS  ( -- store ) _PEN-HEADS-RAW 7 + -8 AND ;
CREATE _PEN-RECORDS-RAW PRECVFS-SIZE 7 + ALLOT
: _PEN-RECORDS  ( -- store ) _PEN-RECORDS-RAW 7 + -8 AND ;
CREATE _PEN-SUM RID-SIZE ALLOT
CREATE _PEN-NONE RID-SIZE ALLOT  _PEN-NONE RID-CLEAR
VARIABLE _PEN-HOME
VARIABLE _PEN-POLICY
VARIABLE _PEN-MANIFEST
VARIABLE _PEN-BINDINGS        \ the binding record, or 0 when none
VARIABLE _PEN-DONE            \ what an enrollment that succeeded did

1 CONSTANT _PEN-ENROLLED
2 CONSTANT _PEN-UPDATED

\ The home of SET, when SET has one and it is there.
: _PEN-HOME!  ( set -- flag )
    DUP 0= IF EXIT THEN
    PLSET-HOME DUP 0= IF EXIT THEN
    DUP PLACE-STATUS IF DROP 0 EXIT THEN
    _PEN-HOME ! -1 ;

\ The SHA3-256 digest of DESC at _PEN-SUM.
: _PEN-DIGEST  ( desc-a desc-u -- )
    SHA3-256-BEGIN SHA3-256-ADD _PEN-SUM SHA3-256-END ;

: _PEN-FREE-RECORDS  ( -- )
    _PEN-POLICY @ PPOL-FREE 0 _PEN-POLICY !
    _PEN-MANIFEST @ PMAN-FREE 0 _PEN-MANIFEST !
    _PEN-BINDINGS @ PBND-FREE 0 _PEN-BINDINGS ! ;

\ Saves RECORD into the slot the record PIN names is not in, through
\ _PEN-RECORDS, which its kind's init bound to the home, answering
\ INIT-STATUS.  A pin no slot holds, or none, leaves the first slot.
: _PEN-SAVE  ( record pin init-status -- status )
    IF 2DROP PENROLL-S-IO EXIT THEN
    _PEN-RECORDS PRECVFS-LOAD PRECVFS-S-NOMEM = IF
        DROP _PEN-RECORDS PRECVFS-CLOSE PENROLL-S-NOMEM EXIT
    THEN
    _PEN-RECORDS PRECVFS-SAVE _PEN-RECORDS PRECVFS-CLOSE
    CASE
        PRECVFS-S-OK OF PENROLL-S-OK ENDOF
        PRECVFS-S-NOMEM OF PENROLL-S-NOMEM ENDOF
        >R PENROLL-S-IO R>
    ENDCASE ;

\ Saves the records beside the ones _PEN-OLD's roots name, the binding
\ record when the description binds anything.
: _PEN-SAVE-RECORDS  ( -- status )
    _PEN-POLICY @ _PEN-OLD PHEAD.GRANT-ROOT
        _PEN-HOME @ _PEN-RECORDS PPOLVFS-INIT _PEN-SAVE
    ?DUP IF EXIT THEN
    _PEN-MANIFEST @ _PEN-OLD PHEAD.MANIFEST-ROOT
        _PEN-HOME @ _PEN-RECORDS PMANVFS-INIT _PEN-SAVE
    ?DUP IF EXIT THEN
    _PEN-BINDINGS @ 0= IF PENROLL-S-OK EXIT THEN
    _PEN-BINDINGS @ _PEN-OLD PHEAD.BINDING-ROOT
        _PEN-HOME @ _PEN-RECORDS PBNDVFS-INIT _PEN-SAVE ;

\ Fills _PEN-HEAD's roots: the description's digest and the records',
\ the binding root zero when the description binds nothing.
: _PEN-ROOTS!  ( -- )
    _PEN-SUM _PEN-HEAD PHEAD.CURRENT-ROOT RID-COPY
    _PEN-POLICY @ _PEN-HEAD PHEAD.GRANT-ROOT PPOL-DIGEST
    _PEN-MANIFEST @ _PEN-HEAD PHEAD.MANIFEST-ROOT PMAN-DIGEST
    _PEN-BINDINGS @ ?DUP IF
        _PEN-HEAD PHEAD.BINDING-ROOT PBND-DIGEST
    ELSE
        _PEN-HEAD PHEAD.BINDING-ROOT RID-CLEAR
    THEN ;

: _PEN-HEAD-STATUS  ( pheadvfs-status -- status )
    CASE
        PHEADVFS-S-OK OF PENROLL-S-OK ENDOF
        PHEADVFS-S-READONLY OF PENROLL-S-READONLY ENDOF
        PHEADVFS-S-NOMEM OF PENROLL-S-NOMEM ENDOF
        >R PENROLL-S-IO R>
    ENDCASE ;

\ Writes the records into a home that holds no head: the records' first
\ slots, then a head of a new identity in both of its slots.
: _PEN-WRITE-NEW  ( -- status )
    _PEN-HOME @ _PEN-HEADS PHEADVFS-INIT IF PENROLL-S-IO EXIT THEN
    _PEN-OLD _PEN-HEADS PHEADVFS-LOAD DUP PHEADVFS-S-NOMEM = IF
        DROP PENROLL-S-NOMEM EXIT
    THEN
    PHEADVFS-S-RECOVERY <> IF PENROLL-S-HELD EXIT THEN
    _PEN-HEAD PHEAD-INIT
    _PEN-HEAD PHEAD.ID RID-SIZE ENTROPY-FILL IF PENROLL-S-ENTROPY EXIT THEN
    _PEN-HEAD PHEAD.ID RID-PRESENT? 0= IF PENROLL-S-ENTROPY EXIT THEN
    _PEN-OLD PHEAD-INIT
    _PEN-SAVE-RECORDS ?DUP IF EXIT THEN
    _PEN-ROOTS!
    _PEN-HEAD _PEN-HEADS PHEADVFS-REINITIALIZE _PEN-HEAD-STATUS ;

\ Writes the records beside the ones the loaded head _PEN-OLD names, and
\ its next revision, of the same identity.
: _PEN-WRITE-UPDATE  ( -- status )
    _PEN-OLD PHEAD-READONLY? IF PENROLL-S-READONLY EXIT THEN
    _PEN-SAVE-RECORDS ?DUP IF EXIT THEN
    _PEN-OLD _PEN-HEAD PHEAD-COPY
    1 _PEN-HEAD PHEAD.REVISION +!
    _PEN-OLD PHEAD.CURRENT-ROOT _PEN-HEAD PHEAD.PREVIOUS-ROOT RID-COPY
    _PEN-ROOTS!
    _PEN-HEAD _PEN-HEADS PHEADVFS-SAVE _PEN-HEAD-STATUS ;

\ Reads DESC into the records to write.
: _PEN-TAKE  ( desc-a desc-u -- status )
    PENROLL-READ ?DUP IF >R DROP 2DROP R> EXIT THEN
    _PEN-BINDINGS ! _PEN-MANIFEST ! _PEN-POLICY ! PENROLL-S-OK ;

\ Whether the loaded head _PEN-OLD pins what the description read makes:
\ its current root the description's digest, its grant, manifest and
\ binding roots the digests of the records read.  The roots are worked
\ out in _PEN-HEAD, which an update fills anew from _PEN-OLD.
: _PEN-PINNED?  ( -- flag )
    _PEN-ROOTS!
    _PEN-HEAD PHEAD.CURRENT-ROOT _PEN-OLD PHEAD.CURRENT-ROOT RID=
    _PEN-HEAD PHEAD.GRANT-ROOT _PEN-OLD PHEAD.GRANT-ROOT RID= AND
    _PEN-HEAD PHEAD.MANIFEST-ROOT _PEN-OLD PHEAD.MANIFEST-ROOT RID= AND
    _PEN-HEAD PHEAD.BINDING-ROOT _PEN-OLD PHEAD.BINDING-ROOT RID= AND ;

\ Writes the Practice DESC describes into SET's home when that home is
\ there and holds no head slot.
: PRACTICE-ENROLL  ( desc-a desc-u set -- status )
    0 _PEN-DONE !
    _PEN-HOME! 0= IF 2DROP PENROLL-S-NO-HOME EXIT THEN
    _PEN-HOME @ PHEADVFS-HELD? IF 2DROP PENROLL-S-HELD EXIT THEN
    2DUP _PEN-DIGEST
    _PEN-TAKE ?DUP IF EXIT THEN
    _PEN-WRITE-NEW _PEN-FREE-RECORDS
    DUP 0= IF _PEN-ENROLLED _PEN-DONE ! THEN ;

\ Brings the Practice SET's home holds to DESC: nothing when the head
\ pins DESC's digest and the records DESC reads into, else a new
\ revision; a home with no head slot is enrolled.
: PRACTICE-REENROLL  ( desc-a desc-u set -- status )
    DUP _PEN-HOME! 0= IF DROP 2DROP 0 _PEN-DONE ! PENROLL-S-NO-HOME EXIT THEN
    _PEN-HOME @ PHEADVFS-HELD? 0= IF PRACTICE-ENROLL EXIT THEN
    DROP 0 _PEN-DONE !
    _PEN-HOME @ _PEN-HEADS PHEADVFS-INIT IF 2DROP PENROLL-S-IO EXIT THEN
    _PEN-OLD _PEN-HEADS PHEADVFS-LOAD ?DUP IF
        >R 2DROP R> PHEADVFS-S-NOMEM = IF
            PENROLL-S-NOMEM
        ELSE
            PENROLL-S-DAMAGED
        THEN
        EXIT
    THEN
    2DUP _PEN-DIGEST
    _PEN-TAKE ?DUP IF EXIT THEN
    _PEN-PINNED? IF _PEN-FREE-RECORDS PENROLL-S-CURRENT EXIT THEN
    _PEN-WRITE-UPDATE _PEN-FREE-RECORDS
    DUP 0= IF _PEN-UPDATED _PEN-DONE ! THEN ;

\ =====================================================================
\  The outcome line
\ =====================================================================

\ Types text with each control character as a question mark, so the
\ outcome stays one line.
: _PEN-TYPE  ( a u -- )
    0 ?DO DUP I + C@ DUP 32 < IF DROP 63 THEN EMIT LOOP DROP ;

: _PEN-STATUS$  ( status -- a u )
    CASE
        PENROLL-S-REFUSED OF PENROLL-WHY$ ENDOF
        PENROLL-S-HELD OF S" the home holds a Practice already" ENDOF
        PENROLL-S-DAMAGED OF S" the home's Practice head is damaged; Desk starts it in recovery" ENDOF
        PENROLL-S-NO-HOME OF S" the place set has no home, or its home is not there" ENDOF
        PENROLL-S-READONLY OF S" the Practice is read-only" ENDOF
        PENROLL-S-ENTROPY OF S" the entropy source gave no identity" ENDOF
        PENROLL-S-IO OF S" a record could not be written" ENDOF
        PENROLL-S-NOMEM OF S" memory ran out" ENDOF
        >R S" an unknown status" R>
    ENDCASE ;

\ Prints one line: PRACTICE ENROLLED, PRACTICE UPDATED or PRACTICE
\ CURRENT, or PRACTICE REFUSED and why.
: PENROLL-REPORT  ( status -- )
    ." PRACTICE "
    DUP PENROLL-S-OK = IF
        DROP _PEN-DONE @ _PEN-UPDATED = IF ." UPDATED" ELSE ." ENROLLED" THEN CR EXIT
    THEN
    DUP PENROLL-S-CURRENT = IF DROP ." CURRENT" CR EXIT THEN
    ." REFUSED " _PEN-STATUS$ _PEN-TYPE CR ;
