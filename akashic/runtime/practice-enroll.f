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
\  home of a place set when that home holds no head.  It reads and checks
\  the whole description first, then draws the head's identity from the
\  machine's entropy source, so each home's Practice is its own; takes
\  each bound place, making a writable folder that is not there and
\  refusing a read-only one; asks each bound resource's owner to realize
\  it (runtime/practice-realize.f), under that identity, in the home of
\  its component's stores, with what its seed imports, and keeps the
\  locator the owner answers; and writes the policy, the manifest and the
\  binding record into their first slots and last the head, so no head
\  ever names a record that is not there.  The head's current root is the
\  SHA3-256 digest of the description, its grant, manifest and binding
\  roots the digests of the records' bytes, the binding root zero when
\  nothing is bound.  A home that holds either head slot is refused: it
\  never replaces a Practice.
\
\  PRACTICE-REENROLL brings the Practice a home holds to its
\  description.  It compares the description's bindings with the
\  Practice's by name: one in both keeps what the Practice holds, a
\  resource its locator, so a seed runs once; a new one is taken or
\  realized as at enrollment; one the description dropped leaves the
\  record, its folder and its resource where they are; and a name whose
\  kind, owner, volume or folder changed is refused.  When the head's
\  current root is the description's digest and its grant, manifest and
\  binding roots pin the very records that makes, it writes nothing.
\  Otherwise it writes the new records into the slots the accepted ones
\  are not in and publishes the head's next revision, of the same
\  identity, whose previous root is the old current root; a crash before
\  the head leaves the old head naming the old records.  Records whose
\  format changed under an unchanged description are written again, so a
\  kept home never holds records the code refuses.  A home with no head
\  slot is enrolled as PRACTICE-ENROLL enrolls it, and one whose slots
\  hold no valid head is refused, so a damaged Practice stays Desk's
\  recovery work.
\
\  PENROLL-READ reads a description into its records and writes nothing,
\  for a caller that needs the records themselves; it realizes nothing,
\  so it refuses a description that binds a resource.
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
REQUIRE practice-realize.f
REQUIRE practice-activation.f
REQUIRE resident.f
REQUIRE identity.f
REQUIRE ../interop/access-profile.f
REQUIRE ../interop/capability.f
REQUIRE ../interop/mandate.f
REQUIRE ../interop/resource.f
REQUIRE ../interop/qualified-locator.f
REQUIRE ../interop/scheduled-action.f
REQUIRE ../utils/toml.f
REQUIRE ../utils/string.f
REQUIRE ../utils/record-table.f
REQUIRE ../utils/fs/places.f
REQUIRE ../math/sha3.f
REQUIRE ../math/entropy.f
REQUIRE ../text/utf8.f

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
10 CONSTANT PENROLL-S-LOST       \ no slot holds the binding record the head pins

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
13 CONSTANT _PEN-T-SCOPE         \ [[practice.operation.scope]]
\ One more than the last table.
14 CONSTANT _PEN-T-END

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
        _PEN-T-SCOPE OF S" practice.operation.scope" ENDOF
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
15 CONSTANT _PEN-K-REACH        \ any: whatever the operation's owner allows

\ Each table's keys, by the slot its value takes in the row: the key's
\ name and what its value is, or 0 0 0 past the last.
: _PEN-KEYS-PRACTICE  ( slot -- a u kind )
    CASE
        0 OF S" agent" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

\ A lens, entry or offered, names a component and may name the binding
\ of the Practice it opens on, which Desk sends it however it opens.
: _PEN-KEYS-ENTRY  ( slot -- a u kind )
    CASE
        0 OF S" component" _PEN-K-STRING ENDOF
        1 OF S" binding" _PEN-K-STRING ENDOF
        >R 0 0 0 R>
    ENDCASE ;

: _PEN-KEYS-OFFER  ( slot -- a u kind ) _PEN-KEYS-ENTRY ;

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

\ An operation, and its reach: scope = "any" for whatever its owner
\ allows, or the terms of the [[practice.operation.scope]] tables after
\ its row.
: _PEN-KEYS-OPERATION  ( slot -- a u kind )
    CASE
        0 OF S" component" _PEN-K-STRING ENDOF
        1 OF S" operation" _PEN-K-STRING ENDOF
        2 OF S" effects" _PEN-K-EFFECTS ENDOF
        3 OF S" result" _PEN-K-RESULT ENDOF
        4 OF S" presets" _PEN-K-PRESETS ENDOF
        5 OF S" scope" _PEN-K-REACH ENDOF
        >R 0 0 0 R>
    ENDCASE ;

\ A term of the operation row before it: every resource the operand at
\ key names lies within one of the bindings named, and the keys of the
\ operands that carry a bound resource's domain revision and digest.
: _PEN-KEYS-SCOPE  ( slot -- a u kind )
    CASE
        0 OF S" key" _PEN-K-STRING ENDOF
        1 OF S" bindings" _PEN-K-LIST ENDOF
        2 OF S" revision" _PEN-K-STRING ENDOF
        3 OF S" digest" _PEN-K-STRING ENDOF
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
\ owner, the component that runs it, and its seed: a file or folder it
\ imports, or a URL it names.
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
        10 OF S" import" _PEN-K-STRING ENDOF
        11 OF S" url" _PEN-K-STRING ENDOF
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
        _PEN-T-SCOPE OF _PEN-KEYS-SCOPE ENDOF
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
        \ key and bindings
        _PEN-T-SCOPE OF 3 ENDOF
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
10 CONSTANT _PEN-V-REACH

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

\ An operation's reach when it has no terms.
: _PEN-REACHES-OF  ( i -- a u value flag )
    CASE
        0 OF S" any" PPOL-REACH-ANY -1 ENDOF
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
        _PEN-V-REACH OF _PEN-REACHES-OF ENDOF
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
        _PEN-V-REACH OF S" not a reach: any, or terms in [[practice.operation.scope]] tables" ENDOF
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

\ Each operation row's reach as the reader found it: 0 none yet, 1 any,
\ 2 terms; and each scope row the policy's builder holds, in its order:
\ the [[practice.operation.scope]] row it came from.
CREATE _PEN-REACHES RTAB-SIZE ALLOT
CREATE _PEN-SCOPE-ROWS RTAB-SIZE ALLOT
: _PEN-REACH  ( operation -- a ) _PEN-REACHES 8 RTAB-NTH ;
: _PEN-SCOPE-ROW  ( scope -- row ) _PEN-SCOPE-ROWS 8 RTAB-NTH @ ;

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

\ Each resource binding the reader added, in the description's order: its
\ index among the binding record's resources, the owner and the component
\ it names, what its seed imports or nothing, the URL its seed names or
\ nothing, whether an update keeps the locator the Practice holds, and the
\ locator.
 0 CONSTANT _PEN-P-INDEX
 8 CONSTANT _PEN-P-OWNER       \ address, length
24 CONSTANT _PEN-P-COMPONENT
40 CONSTANT _PEN-P-IMPORT
56 CONSTANT _PEN-P-URL
72 CONSTANT _PEN-P-KEPT
80 CONSTANT _PEN-P-LOCATOR     \ QLOC-SIZE bytes
_PEN-P-LOCATOR QLOC-SIZE + CONSTANT _PEN-PENDING-SIZE
CREATE _PEN-PENDING RTAB-SIZE ALLOT
: _PEN-PENDING#  ( -- n ) _PEN-PENDING RTAB-COUNT@ ;
: _PEN-PENDING@  ( i -- entry ) _PEN-PENDING _PEN-PENDING-SIZE RTAB-NTH ;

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
        _PEN-K-REACH OF _PEN-V-REACH _PEN-ONE 0 SWAP ENDOF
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

\ Notes the reach of the operation row just added: 1 for any, else 0
\ until a term follows.
: _PEN-REACH+  ( reach -- )
    _PEN-REACHES 8 RTAB-RESERVE IF DROP PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    _PEN-REACHES RTAB-COUNT@ _PEN-REACHES 8 RTAB-INSERT ! ;

\ An operation that only observes is one the Agent makes on its own; one
\ that navigates, mutates or persists is a change a person reviews.
: _PEN-END-OPERATION  ( -- )
    0 _PEN-STR@ 1 _PEN-STR@ 2 _PEN-VAL@
    DUP CAP-E-OBSERVE = IF PPOL-OBSERVE-FLAGS ELSE PPOL-REVIEW-FLAGS THEN
    3 _PEN-VAL@ _PEN-POLICY-B PPB-OPERATION+
    IF DROP PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    _PEN-OPERATION !
    5 _PEN-SET? IF _PEN-OPERATION @ _PEN-POLICY-B PPB-REACH-ANY 1 ELSE 0 THEN
    _PEN-REACH+ _PEN-STATUS @ IF EXIT THEN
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

\ Names the key in SLOT of the table being read as the one a refusal is
\ about.
: _PEN-KEY-AT  ( slot -- )
    _PEN-TABLE @ _PEN-KEY-OF DROP _PEN-KEY-U ! _PEN-KEY-A ! ;

\ Bindings.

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

\ Scope terms.

VARIABLE _PEN-TERM-N          \ the bindings the term names

\ Adds a row of the term being read for the binding A U names.
: _PEN-SCOPE-BINDING  ( a u -- )
    2DUP PLACE-NAME-VALID? 0= IF
        S" not a binding's name: lowercase letters, digits, '-', '.' and '_'"
        _PEN-REFUSE-NAMED EXIT
    THEN
    1 _PEN-TERM-N +!
    _PEN-SCOPE-ROWS 8 RTAB-RESERVE IF 2DROP PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    >R >R _PEN-OPERATION @ 0 _PEN-STR@ R> R> _PEN-POLICY-B PPB-SCOPE+
    IF DROP PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    >R 2 _PEN-SET? IF 2 _PEN-STR@ ELSE 0 0 THEN
    3 _PEN-SET? IF 3 _PEN-STR@ ELSE 0 0 THEN R> _PEN-POLICY-B PPB-SCOPE-STATE!
    _PEN-INDEX @ _PEN-SCOPE-ROWS RTAB-COUNT@ _PEN-SCOPE-ROWS 8 RTAB-INSERT ! ;

\ A term of the last operation row: an operand key and the bindings it
\ lies within, one row of the policy's Scopes table for each.
: _PEN-END-SCOPE  ( -- )
    _PEN-T-OPERATION _PEN-ROWS @ 0= IF
        S" a term belongs to the [[practice.operation]] row before it" _PEN-REFUSE EXIT
    THEN
    _PEN-OPERATION @ _PEN-REACH @ 1 = IF
        S" an operation whose scope is any has no terms" _PEN-REFUSE EXIT
    THEN
    0 _PEN-TERM-N !
    1 ['] _PEN-SCOPE-BINDING _PEN-EACH _PEN-STATUS @ IF EXIT THEN
    _PEN-TERM-N @ 0= IF S" a term names at least one binding" _PEN-REFUSE EXIT THEN
    2 _PEN-OPERATION @ _PEN-REACH ! ;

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
    10 _PEN-SET? IF 10 _PEN-KEY-AT S" a bound resource's seed imports, a place does not" _PEN-REFUSE EXIT THEN
    11 _PEN-SET? IF 11 _PEN-KEY-AT S" a bound resource's seed names a URL, a place does not" _PEN-REFUSE EXIT THEN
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

\ Notes the resource binding the row added, whose locator its owner gives
\ when the Practice is enrolled.
: _PEN-PENDING+  ( -- )
    _PEN-PENDING _PEN-PENDING-SIZE RTAB-RESERVE IF PENROLL-S-NOMEM _PEN-FAIL EXIT THEN
    _PEN-PENDING# _PEN-PENDING _PEN-PENDING-SIZE RTAB-INSERT >R
    R@ _PEN-PENDING-SIZE 0 FILL
    _PEN-BINDING @ R@ _PEN-P-INDEX + !
    8 _PEN-STR@ R@ _PEN-P-OWNER + 2!
    9 _PEN-STR@ R@ _PEN-P-COMPONENT + 2!
    10 _PEN-SET? IF 10 _PEN-STR@ R@ _PEN-P-IMPORT + 2! THEN
    11 _PEN-SET? IF 11 _PEN-STR@ R@ _PEN-P-URL + 2! THEN
    R> _PEN-P-LOCATOR + QLOC-INIT ;

\ A bound resource: the owner the row names, which the row's component
\ runs, realizes it when the Practice is enrolled, through the realize
\ word that component registered (runtime/practice-realize.f).  Its seed
\ may import a file or a folder of a place the Practice binds, named by
\ its locator, vfs://<binding>/<path>, or name a URL, such as a feed's,
\ which the owner checks.
: _PEN-END-RESOURCE  ( -- )
    6 _PEN-SET? 7 _PEN-SET? OR IF
        S" readers and writers are a bound place's" _PEN-REFUSE EXIT
    THEN
    0x300 _PEN-REQUIRED _PEN-STATUS @ IF EXIT THEN
    8 _PEN-STR@ DUP QLOC-OWNER-MAX > >R UTF8-VALID? 0= R> OR IF
        8 _PEN-KEY-AT 8 _PEN-STR@ S" not an owner's id: UTF-8 text of at most 64 bytes"
        _PEN-REFUSE-NAMED EXIT
    THEN
    9 _PEN-STR@ PREALIZE-FIND 0= IF
        9 _PEN-KEY-AT 9 _PEN-STR@ S" no realize word of this component is in the image"
        _PEN-REFUSE-NAMED EXIT
    THEN
    10 _PEN-SET? IF
        10 _PEN-STR@ IRES-VFS-PARSE NIP NIP NIP NIP 0= IF
            10 _PEN-KEY-AT 10 _PEN-STR@
            S" not a locator in a place: vfs://<binding>/<path>" _PEN-REFUSE-NAMED EXIT
        THEN
    THEN
    PBND-RESOURCES _PEN-BINDING+ _PEN-STATUS @ IF EXIT THEN
    5 _PEN-SET? IF 5 ['] _PEN-ROLE _PEN-EACH THEN
    _PEN-PENDING+ ;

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
        _PEN-T-SCOPE OF _PEN-END-SCOPE ENDOF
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
        PPOL-SCOPES OF _PEN-INDEX @ _PEN-SCOPE-ROW _PEN-INDEX ! _PEN-T-SCOPE ENDOF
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

\ Points the refusal at the row, and the key when there is one, that
\ entry INDEX of TABLE of the binding record came from, or at the
\ description itself for the record's header (TABLE -1).
: _PEN-AT-ORIGIN  ( table index -- )
    0 _PEN-KEY-U !
    OVER 0< IF
        2DROP -1 _PEN-INDEX ! _PEN-T-NONE _PEN-TABLE ! EXIT
    THEN
    SWAP _PEN-ORIGIN _PEN-ORIGIN-SIZE RTAB-NTH
    DUP @ _PEN-TABLE ! DUP 8 + @ _PEN-INDEX !
    16 + @ DUP 0< IF DROP ELSE _PEN-KEY-AT THEN ;

\ Points the refusal at the row of the entry the binding record's checks
\ refused.
: _PEN-BINDINGS-AT  ( table index -- )
    _PEN-AT-ORIGIN S" the binding record's checks refuse it" _PEN-REFUSE ;

\ Whether the binding record's builder holds any entry, and whether it
\ binds anything: a place or a resource.
: _PEN-BINDING-ROWS?  ( -- flag )
    0 PBND-ROLES 1+ 0 DO I _PEN-BINDINGS-B PBB-COUNT + LOOP 0<> ;
: _PEN-BINDS?  ( -- flag )
    PBND-PLACES _PEN-BINDINGS-B PBB-COUNT
    PBND-RESOURCES _PEN-BINDINGS-B PBB-COUNT + 0<> ;

VARIABLE _PEN-POLICY          \ the records the description reads into
VARIABLE _PEN-MANIFEST
VARIABLE _PEN-TRIAL           \ the binding record the checks read, or 0
VARIABLE _PEN-BINDINGS        \ the binding record to write, or 0 for none

\ Whether every lens that names a binding names one of the binding record
\ the description reads into; else the refusal names the first lens's row
\ and its binding key.
: _PEN-LENS-BINDINGS?  ( -- ok? )
    PMAN-LENSES _PEN-MANIFEST @ PMAN-COUNT 0 ?DO
        I _PEN-MANIFEST @ PMAN-LENS-BINDING$ DUP IF
            _PEN-TRIAL @ ?DUP IF PBND-FIND NIP ELSE 2DROP -1 THEN
            0< IF
                I _PEN-LENSES _PEN-LENS-SIZE RTAB-NTH
                DUP @ _PEN-TABLE ! 8 + @ _PEN-INDEX ! 1 _PEN-KEY-AT
                I _PEN-MANIFEST @ PMAN-LENS-BINDING$
                S" not a binding of this Practice" _PEN-REFUSE-NAMED
                0 UNLOOP EXIT
            THEN
        ELSE
            2DROP
        THEN
    LOOP
    -1 ;

\ Whether every operation row states its reach, scope = "any" or terms;
\ else the refusal names the first row without.
: _PEN-REACHES?  ( -- ok? )
    _PEN-REACHES RTAB-COUNT@ 0 ?DO
        I _PEN-REACH @ 0= IF
            _PEN-T-OPERATION _PEN-TABLE ! I _PEN-INDEX ! S" scope" _PEN-KEY-U ! _PEN-KEY-A !
            S" missing: any, or terms in [[practice.operation.scope]] tables after the row"
            _PEN-REFUSE 0 UNLOOP EXIT
        THEN
    LOOP
    -1 ;

\ Whether every binding a term names is a binding of the description;
\ else the refusal names the first term's bindings.
: _PEN-TERM-BINDINGS?  ( -- ok? )
    PPOL-SCOPES _PEN-POLICY @ PPOL-COUNT 0 ?DO
        I PPOL-SCOPES _PEN-POLICY @ PPOL-ENTRY PPOL-SCOPE.BINDING _PEN-POLICY @ PPOL-STR
        2DUP _PEN-TRIAL @ ?DUP IF PBND-FIND NIP ELSE 2DROP -1 THEN
        0< IF
            _PEN-T-SCOPE _PEN-TABLE ! I _PEN-SCOPE-ROW _PEN-INDEX ! 1 _PEN-KEY-AT
            S" not a binding of this Practice" _PEN-REFUSE-NAMED 0 UNLOOP EXIT
        THEN
        2DROP
    LOOP
    -1 ;

\ Whether the import of each resource binding names a place the
\ description binds; else the refusal names the first row's import.
: _PEN-IMPORTS?  ( -- ok? )
    _PEN-PENDING# 0 ?DO
        I _PEN-PENDING@ _PEN-P-IMPORT + 2@ DUP IF
            IRES-VFS-PARSE DROP 2DROP                 ( place-a place-u )
            2DUP _PEN-TRIAL @ PBND-FIND DROP PBND-PLACES <> IF
                PBND-RESOURCES I _PEN-PENDING@ _PEN-P-INDEX + @ _PEN-AT-ORIGIN
                10 _PEN-KEY-AT S" not a place this Practice binds" _PEN-REFUSE-NAMED
                0 UNLOOP EXIT
            THEN
            2DROP
        ELSE
            2DROP
        THEN
    LOOP
    -1 ;

CREATE _PEN-TRIAL-REF-RAW RREF-SIZE 7 + ALLOT
: _PEN-TRIAL-REF  ( -- ref ) _PEN-TRIAL-REF-RAW 7 + -8 AND ;

\ Gives each resource binding a locator of its owner under a placeholder
\ identity, so that the binding record's checks read the description
\ whole before any owner writes; the record they check is never kept.
: _PEN-PLACEHOLDERS  ( -- )
    _PEN-TRIAL-REF RREF-INIT _PEN-TRIAL-REF RREF.ID RID-SIZE 1 FILL
    _PEN-PENDING# 0 ?DO
        I _PEN-PENDING@ >R
        R@ _PEN-P-OWNER + 2@ _PEN-TRIAL-REF R@ _PEN-P-LOCATOR + QLOC-IDENTITY! DROP
        R@ _PEN-P-COMPONENT + 2@ R@ _PEN-P-LOCATOR + R@ _PEN-P-INDEX + @
            _PEN-BINDINGS-B PBB-RESOURCE!
        R> DROP
    LOOP ;

\ Frees what _PEN-CHECK built.
: _PEN-UNCHECK  ( -- )
    _PEN-POLICY @ PPOL-FREE 0 _PEN-POLICY !
    _PEN-MANIFEST @ PMAN-FREE 0 _PEN-MANIFEST !
    _PEN-TRIAL @ PBND-FREE 0 _PEN-TRIAL ! ;

\ Builds and checks the records the builders hold: the policy and the
\ manifest, in _PEN-POLICY and _PEN-MANIFEST, and the binding record, with
\ a placeholder locator for each bound resource until its owner realizes
\ it, in _PEN-TRIAL: 0 when the description binds nothing, though the
\ Practice's default readers and writers are checked even then.  Then
\ every lens's binding and every seed's import.  A refusal frees what
\ was built.
: _PEN-CHECK  ( -- status )
    0 _PEN-POLICY ! 0 _PEN-MANIFEST ! 0 _PEN-TRIAL ! 0 _PEN-BINDINGS !
    _PEN-STATUS @ ?DUP IF EXIT THEN
    _PEN-REACHES? 0= IF _PEN-STATUS @ EXIT THEN
    _PEN-POLICY-B PPB-BUILD ?DUP IF
        NIP NIP PPOL-S-NOMEM = IF
            PENROLL-S-NOMEM
        ELSE
            PPOL-REFUSED _PEN-POLICY-AT _PEN-STATUS @
        THEN
        EXIT
    THEN
    DROP _PEN-POLICY !
    _PEN-MANIFEST-B PMB-BUILD ?DUP IF
        NIP NIP PMAN-S-NOMEM = IF
            PENROLL-S-NOMEM
        ELSE
            PMAN-REFUSED _PEN-MANIFEST-AT _PEN-STATUS @
        THEN
        _PEN-UNCHECK EXIT
    THEN
    DROP _PEN-MANIFEST !
    _PEN-BINDING-ROWS? IF
        _PEN-PLACEHOLDERS
        _PEN-BINDINGS-B PBB-BUILD ?DUP IF
            NIP NIP PBND-S-NOMEM = IF
                PENROLL-S-NOMEM
            ELSE
                PBND-REFUSED _PEN-BINDINGS-AT _PEN-STATUS @
            THEN
            _PEN-UNCHECK EXIT
        THEN
        DROP _PEN-BINDS? IF _PEN-TRIAL ! ELSE PBND-FREE THEN
    THEN
    _PEN-LENS-BINDINGS? 0= IF _PEN-STATUS @ _PEN-UNCHECK EXIT THEN
    _PEN-TERM-BINDINGS? 0= IF _PEN-STATUS @ _PEN-UNCHECK EXIT THEN
    _PEN-IMPORTS? 0= IF _PEN-STATUS @ _PEN-UNCHECK EXIT THEN
    PENROLL-S-OK ;

\ Builds the binding record to write, into _PEN-BINDINGS, 0 when the
\ description binds nothing: the record checked, when it binds no
\ resource, or else one with each resource's own locator, which its
\ owner answered or an update keeps.
: _PEN-FINAL  ( -- status )
    _PEN-PENDING# 0= IF
        _PEN-TRIAL @ _PEN-BINDINGS ! 0 _PEN-TRIAL ! PENROLL-S-OK EXIT
    THEN
    _PEN-PENDING# 0 ?DO
        I _PEN-PENDING@ >R
        R@ _PEN-P-COMPONENT + 2@ R@ _PEN-P-LOCATOR + R@ _PEN-P-INDEX + @
            _PEN-BINDINGS-B PBB-RESOURCE!
        R> DROP
    LOOP
    _PEN-BINDINGS-B PBB-BUILD ?DUP IF
        NIP NIP PBND-S-NOMEM = IF
            PENROLL-S-NOMEM
        ELSE
            PBND-REFUSED _PEN-BINDINGS-AT _PEN-STATUS @
        THEN
        EXIT
    THEN
    DROP _PEN-BINDINGS ! PENROLL-S-OK ;

\ Starts reading DESC: empty builders and notes, then the walk.
: _PEN-BEGIN  ( desc-a desc-u -- )
    _PEN-DESC-U ! _PEN-DESC-A !
    0 _PEN-STATUS ! 0 _PEN-WHY-U !
    _PEN-T-NONE _PEN-TABLE ! -1 _PEN-INDEX ! 0 _PEN-KEY-U ! 0 _PEN-SEEN !
    _PEN-ROWS-RAW _PEN-T-END CELLS 0 FILL
    _PEN-POLICY-B PPB-INIT _PEN-MANIFEST-B PMB-INIT _PEN-BINDINGS-B PBB-INIT
    _PEN-MEMBERS RTAB-SIZE 0 FILL _PEN-LENSES RTAB-SIZE 0 FILL
    _PEN-ORIGINS PBND-ROLES 1+ RTAB-SIZE * 0 FILL
    _PEN-PENDING RTAB-SIZE 0 FILL
    _PEN-REACHES RTAB-SIZE 0 FILL _PEN-SCOPE-ROWS RTAB-SIZE 0 FILL
    0 _PEN-ARENA ! 0 _PEN-ARENA-AT !
    0 _PEN-POLICY ! 0 _PEN-MANIFEST ! 0 _PEN-TRIAL ! 0 _PEN-BINDINGS !
    TOML-ABORT-ON-ERROR @ >R 0 TOML-ABORT-ON-ERROR !
    _PEN-WALK
    R> TOML-ABORT-ON-ERROR ! ;

VARIABLE _PEN-BOUND           \ the set of the bound places enrollment took

\ Ends a reading: frees the builders, the notes, the decoded strings, the
\ record the checks read and the set of the places enrollment took.  The
\ records the reading made stay.
: _PEN-END  ( -- )
    _PEN-POLICY-B PPB-FREE _PEN-MANIFEST-B PMB-FREE _PEN-BINDINGS-B PBB-FREE
    _PEN-MEMBERS _PEN-MEMBER-SIZE RTAB-FREE _PEN-LENSES _PEN-LENS-SIZE RTAB-FREE
    PBND-ROLES 1+ 0 DO I _PEN-ORIGIN _PEN-ORIGIN-SIZE RTAB-FREE LOOP
    _PEN-PENDING _PEN-PENDING-SIZE RTAB-FREE
    _PEN-REACHES 8 RTAB-FREE _PEN-SCOPE-ROWS 8 RTAB-FREE
    _PEN-ARENA @ ?DUP IF FREE THEN 0 _PEN-ARENA !
    _PEN-TRIAL @ PBND-FREE 0 _PEN-TRIAL !
    _PEN-BOUND @ ?DUP IF PLSET-FREE THEN 0 _PEN-BOUND ! ;

\ Refuses with WHAT about binding INDEX of TABLE of the description, named
\ by its row and the binding's name.
: _PEN-BINDING-REFUSE  ( table index what-a what-u -- )
    _PEN-STATUS @ IF 2DROP 2DROP EXIT THEN
    2>R 2DUP _PEN-AT-ORIGIN SWAP _PEN-TRIAL @ PBND-NAME$ 2R> _PEN-REFUSE-NAMED ;

\ Reads the description DESC into its policy, manifest and binding
\ records, each allocated, which the caller frees with PPOL-FREE,
\ PMAN-FREE and PBND-FREE; the binding record is 0 when the description
\ binds nothing.  Or 0 0 0 with PENROLL-S-REFUSED, PENROLL-WHY$ saying
\ where and why, or PENROLL-S-NOMEM.  It writes nothing, so it realizes
\ no resource, and a description that binds one is refused: only its
\ owner, when the Practice is enrolled, answers a bound resource's
\ locator.
: PENROLL-READ  ( desc-a desc-u -- policy manifest bindings status )
    _PEN-BEGIN _PEN-CHECK
    DUP 0= _PEN-PENDING# 0<> AND IF
        DROP PBND-RESOURCES 0 _PEN-PENDING@ _PEN-P-INDEX + @
        S" a bound resource is realized only when the Practice is enrolled"
        _PEN-BINDING-REFUSE
        _PEN-UNCHECK _PEN-STATUS @
    THEN
    ?DUP IF _PEN-END >R 0 0 0 R> EXIT THEN
    _PEN-FINAL DROP
    _PEN-POLICY @ _PEN-MANIFEST @ _PEN-BINDINGS @
    0 _PEN-POLICY ! 0 _PEN-MANIFEST ! 0 _PEN-BINDINGS !
    _PEN-END PENROLL-S-OK ;

\ =====================================================================
\  Bound places and bound resources
\ =====================================================================
\  Before it writes a record, enrollment takes each bound place and asks
\  each bound resource's owner to realize it.  A place is declared as the
\  activation will declare it (PACT-BIND); its writable folder is made
\  when it is not there, and a read-only folder that is not there is
\  refused.  A resource is realized by the realize word its component
\  registered (runtime/practice-realize.f), under the Practice's
\  identity, in the home of the component's stores; the owner's answer
\  must be a locator of the binding's owner.

VARIABLE _PEN-SET             \ the place set whose home enrollment writes
VARIABLE _PEN-I
VARIABLE _PEN-E

: _PEN-TRIAL-STR  ( field -- a u ) _PEN-TRIAL @ PBND-STR ;
: _PEN-PLACE-REFUSE  ( what-a what-u -- ) >R >R PBND-PLACES _PEN-I @ R> R> _PEN-BINDING-REFUSE ;

\ Takes place binding _PEN-I.  A place the set declared under that name
\ is the set's own, whose folder its composition made.  Any other is held
\ in _PEN-BOUND at its ceiling: its writable folder is made when it is not
\ there, and its read-only folder refused then.  A place on a volume the
\ boot reported without attaching it, as the enrollment boot reports the
\ system volume, is held as it is: its folders are that volume's content.
: _PEN-TAKE-PLACE  ( -- )
    _PEN-I @ PBND-PLACES _PEN-TRIAL @ PBND-ENTRY _PEN-E !
    _PEN-E @ PBND-P.VOLUME _PEN-TRIAL-STR PLACES-VOLUME IF
        DROP S" its volume is not one of the machine's" _PEN-PLACE-REFUSE EXIT
    THEN
    >R _PEN-E @ PBND-E.NAME _PEN-TRIAL-STR _PEN-E @ PBND-P.FOLDER _PEN-TRIAL-STR
    _PEN-E @ PBND-P.ACCESS @ R> PLACES-DECLARE-SAME IF
        DROP S" the machine has another place of this name" _PEN-PLACE-REFUSE EXIT
    THEN
    _PEN-E @ PBND-E.NAME _PEN-TRIAL-STR _PEN-SET @ PLSET-FIND IF DROP EXIT THEN
    _PEN-E @ PBND-P.ACCESS @ SWAP _PEN-BOUND @ PLSET-GRANT IF
        DROP S" its place cannot be held" _PEN-PLACE-REFUSE EXIT
    THEN
    DUP PLACE-STATUS VFS-IOR-REASON
    DUP 0= OVER VFS-R-NOVOLUME = OR IF 2DROP EXIT THEN
    VFS-R-NOENT <> IF DROP S" its volume cannot be used" _PEN-PLACE-REFUSE EXIT THEN
    _PEN-E @ PBND-P.ACCESS @ PLACE-WRITABLE <> IF
        DROP S" its read-only folder is not on its volume" _PEN-PLACE-REFUSE EXIT
    THEN
    PLACE-FOLDER-MAKE IF S" its folder could not be made" _PEN-PLACE-REFUSE THEN ;

\ Takes every place binding of the description.
: _PEN-TAKE-PLACES  ( -- status )
    _PEN-TRIAL @ 0= IF PENROLL-S-OK EXIT THEN
    PLSET-NEW IF DROP PENROLL-S-NOMEM EXIT THEN _PEN-BOUND !
    PBND-PLACES _PEN-TRIAL @ PBND-COUNT 0 ?DO
        I _PEN-I ! _PEN-TAKE-PLACE
        _PEN-STATUS @ IF UNLOOP _PEN-STATUS @ EXIT THEN
    LOOP
    PENROLL-S-OK ;

CREATE _PEN-REQUEST-RAW PRQ-SIZE 7 + ALLOT
: _PEN-REQUEST  ( -- request ) _PEN-REQUEST-RAW 7 + -8 AND ;
VARIABLE _PEN-ID              \ the identity resources are realized under
VARIABLE _PEN-P               \ the resource binding being realized
VARIABLE _PEN-REALIZER  ( holds: xt( request -- status ) )

: _PEN-P-INDEX@  ( -- index ) _PEN-P @ _PEN-P-INDEX + @ ;
: _PEN-P-REFUSE  ( what-a what-u -- ) >R >R PBND-RESOURCES _PEN-P-INDEX@ R> R> _PEN-BINDING-REFUSE ;

\ The place a place binding of the description holds under NAME: the
\ set's own, or one enrollment took.
: _PEN-PLACE-OF  ( name-a name-u -- place | 0 )
    2DUP _PEN-SET @ PLSET-FIND ?DUP IF NIP NIP EXIT THEN
    _PEN-BOUND @ ?DUP IF PLSET-FIND ELSE 2DROP 0 THEN ;

\ The owner's answer: a valid locator of the binding's owner, which the
\ binding keeps.
: _PEN-ANSWER  ( -- )
    _PEN-REQUEST PRQ.LOCATOR DUP QLOC-VALID? IF
        QLOC-OWNER$ _PEN-P @ _PEN-P-OWNER + 2@ STR-STR= IF
            _PEN-REQUEST PRQ.LOCATOR _PEN-P @ _PEN-P-LOCATOR + QLOC-COPY DROP EXIT
        THEN
    ELSE
        DROP
    THEN
    S" its owner's answer is not a locator of the binding's owner" _PEN-P-REFUSE ;

\ Asks the owner of resource binding _PEN-P to realize it under the
\ identity _PEN-ID, in the home of its component's stores, with what its
\ seed imports, and keeps the locator it answers.
: _PEN-REALIZE-ONE  ( -- )
    _PEN-REQUEST PRQ-INIT
    _PEN-ID @ _PEN-REQUEST PRQ.ID !
    _PEN-P @ _PEN-P-COMPONENT + 2@ _PEN-SET @ PACT-STORE-SET
    DUP 0= IF DROP S" the home of its owner's stores cannot be made" _PEN-P-REFUSE EXIT THEN
    _PEN-REQUEST PRQ.STORE !
    _PEN-P-INDEX@ PBND-RESOURCES _PEN-TRIAL @ PBND-NAME$ _PEN-REQUEST PRQ-NAME!
    _PEN-P-INDEX@ PBND-RESOURCES _PEN-TRIAL @ PBND-LABEL$ _PEN-REQUEST PRQ-LABEL!
    _PEN-P @ _PEN-P-OWNER + 2@ _PEN-REQUEST PRQ-OWNER!
    _PEN-P @ _PEN-P-IMPORT + 2@ DUP IF
        IRES-VFS-PARSE DROP _PEN-REQUEST PRQ-PATH!
        _PEN-PLACE-OF _PEN-REQUEST PRQ.IMPORT !
    ELSE
        2DROP
    THEN
    _PEN-P @ _PEN-P-URL + 2@ _PEN-REQUEST PRQ-URL!
    _PEN-P @ _PEN-P-COMPONENT + 2@ PREALIZE-FIND _PEN-REALIZER !
    _PEN-REQUEST _PEN-REALIZER @ EXECUTE
    _PEN-REQUEST PRQ.STORE @ PLSET-FREE
    CASE
        PREALIZE-S-OK OF _PEN-ANSWER ENDOF
        PREALIZE-S-NOMEM OF PENROLL-S-NOMEM _PEN-FAIL ENDOF
        PREALIZE-S-REFUSED OF
            S" its owner refuses to realize it" _PEN-P-REFUSE
            S" : " _PEN-WHY+ _PEN-REQUEST PRQ-WHY$ _PEN-WHY+
        ENDOF
        >R S" its owner's store could not be written" _PEN-P-REFUSE R>
    ENDCASE ;

\ Realizes every resource binding an update does not keep, under the
\ identity ID.
: _PEN-REALIZE  ( id -- status )
    _PEN-ID !
    _PEN-PENDING# 0 ?DO
        I _PEN-PENDING@ DUP _PEN-P ! _PEN-P-KEPT + @ 0= IF _PEN-REALIZE-ONE THEN
        _PEN-STATUS @ IF UNLOOP _PEN-STATUS @ EXIT THEN
    LOOP
    PENROLL-S-OK ;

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
CREATE _PEN-ACCEPTED-RAW PRECVFS-SIZE 7 + ALLOT
: _PEN-ACCEPTED  ( -- store ) _PEN-ACCEPTED-RAW 7 + -8 AND ;
CREATE _PEN-SUM RID-SIZE ALLOT
CREATE _PEN-NONE RID-SIZE ALLOT  _PEN-NONE RID-CLEAR
VARIABLE _PEN-HOME
VARIABLE _PEN-DONE            \ what an enrollment that succeeded did

1 CONSTANT _PEN-ENROLLED
2 CONSTANT _PEN-UPDATED

\ The home of SET, when SET has one and it is there.
: _PEN-HOME!  ( set -- flag )
    DUP _PEN-SET !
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

\ Writes the Practice into a home that holds no head: draws its identity,
\ takes its bound places and has their owners realize its bound
\ resources, then the records' first slots and a head of that identity
\ in both of its slots.
: _PEN-WRITE-NEW  ( -- status )
    _PEN-HOME @ _PEN-HEADS PHEADVFS-INIT IF PENROLL-S-IO EXIT THEN
    _PEN-OLD _PEN-HEADS PHEADVFS-LOAD DUP PHEADVFS-S-NOMEM = IF
        DROP PENROLL-S-NOMEM EXIT
    THEN
    PHEADVFS-S-RECOVERY <> IF PENROLL-S-HELD EXIT THEN
    _PEN-HEAD PHEAD-INIT
    _PEN-HEAD PHEAD.ID RID-SIZE ENTROPY-FILL IF PENROLL-S-ENTROPY EXIT THEN
    _PEN-HEAD PHEAD.ID RID-PRESENT? 0= IF PENROLL-S-ENTROPY EXIT THEN
    _PEN-TAKE-PLACES ?DUP IF EXIT THEN
    _PEN-HEAD PHEAD.ID _PEN-REALIZE ?DUP IF EXIT THEN
    _PEN-FINAL ?DUP IF EXIT THEN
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

\ The update's comparison of bindings.  A binding of the description that
\ the Practice holds under the same name keeps what the Practice holds:
\ a resource its realized locator, so its seed does not run again, and
\ both take the description's label, roles, grants and ceiling.  A new
\ binding is taken or realized as at enrollment, and one the description
\ dropped leaves the record while its folder and its resource stay where
\ they are.  A name whose kind, owner, volume or folder changed is
\ refused: data never moves to follow a description, and a new name
\ binds a new thing.

VARIABLE _PEN-OLD-BINDINGS    \ the binding record the Practice holds, or 0
VARIABLE _PEN-C-TABLE         \ the description's binding being compared
VARIABLE _PEN-C-INDEX
VARIABLE _PEN-C-NEW           \ its entry, and the Practice's of that name
VARIABLE _PEN-C-OLD

\ Loads the binding record the head _PEN-OLD pins, into _PEN-ACCEPTED;
\ _PEN-OLD-BINDINGS 0 when the head binds nothing.
: _PEN-LOAD-BINDINGS  ( -- status )
    0 _PEN-OLD-BINDINGS !
    _PEN-OLD PHEAD.BINDING-ROOT RID-PRESENT? 0= IF PENROLL-S-OK EXIT THEN
    _PEN-HOME @ _PEN-ACCEPTED PBNDVFS-INIT IF PENROLL-S-IO EXIT THEN
    _PEN-OLD PHEAD.BINDING-ROOT _PEN-ACCEPTED PRECVFS-LOAD CASE
        PRECVFS-S-OK OF
            _PEN-ACCEPTED PRECVFS-RECORD _PEN-OLD-BINDINGS ! PENROLL-S-OK
        ENDOF
        PRECVFS-S-NOMEM OF _PEN-ACCEPTED PRECVFS-CLOSE PENROLL-S-NOMEM ENDOF
        >R _PEN-ACCEPTED PRECVFS-CLOSE PENROLL-S-LOST R>
    ENDCASE ;

: _PEN-OLD-CLOSE  ( -- )
    _PEN-OLD-BINDINGS @ IF _PEN-ACCEPTED PRECVFS-CLOSE THEN 0 _PEN-OLD-BINDINGS ! ;

\ Appends what binding INDEX of TABLE in RECORD binds: a place's volume
\ and folder, or a resource's owner.
: _PEN-BOUND-WHAT+  ( table index record -- )
    >R SWAP PBND-PLACES = IF
        PBND-PLACES R@ PBND-ENTRY DUP PBND-P.VOLUME R@ PBND-STR _PEN-WHY+
        S" :" _PEN-WHY+ PBND-P.FOLDER R> PBND-STR _PEN-WHY+ EXIT
    THEN
    PBND-RESOURCES R@ PBND-ENTRY PBND-R.OWNER R> PBND-STR
    S" the owner " _PEN-WHY+ _PEN-WHY+ ;

\ Refuses the description's binding being compared, which the Practice
\ binds otherwise, as binding OLD-INDEX of its OLD-TABLE, naming both.
: _PEN-CHANGED  ( old-table old-index -- )
    _PEN-STATUS @ IF 2DROP EXIT THEN
    _PEN-C-TABLE @ _PEN-C-INDEX @ _PEN-AT-ORIGIN
    S" the Practice binds '" _PEN-REFUSE
    _PEN-C-INDEX @ _PEN-C-TABLE @ _PEN-TRIAL @ PBND-NAME$ _PEN-WHY+
    S" ' to " _PEN-WHY+ _PEN-OLD-BINDINGS @ _PEN-BOUND-WHAT+
    S" , not " _PEN-WHY+ _PEN-C-TABLE @ _PEN-C-INDEX @ _PEN-TRIAL @ _PEN-BOUND-WHAT+
    S" ; a new name binds a new thing" _PEN-WHY+ ;

\ Whether string field FIELD of the description's binding equals string
\ field OLD-FIELD of the Practice's.
: _PEN-SAME-STR?  ( field old-field -- flag )
    _PEN-OLD-BINDINGS @ PBND-STR ROT _PEN-TRIAL @ PBND-STR STR-STR= ;

\ Keeps resource OLD-INDEX of the Practice's record's locator for the
\ description's resource being compared.
: _PEN-KEEP  ( old-index -- )
    _PEN-C-INDEX @ _PEN-PENDING@ >R
    _PEN-OLD-BINDINGS @ R@ _PEN-P-LOCATOR + PBND-QLOC! IF
        R> DROP PENROLL-S-LOST _PEN-FAIL EXIT
    THEN
    -1 R> _PEN-P-KEPT + ! ;

\ Compares the description's binding being compared with the Practice's
\ binding of its name.
: _PEN-COMPARE-ONE  ( -- )
    _PEN-C-INDEX @ _PEN-C-TABLE @ _PEN-TRIAL @ PBND-NAME$
    _PEN-OLD-BINDINGS @ PBND-FIND                     ( old-table old-index )
    DUP 0< IF 2DROP EXIT THEN
    OVER _PEN-C-TABLE @ <> IF _PEN-CHANGED EXIT THEN
    2DUP SWAP _PEN-OLD-BINDINGS @ PBND-ENTRY _PEN-C-OLD !
    _PEN-C-INDEX @ _PEN-C-TABLE @ _PEN-TRIAL @ PBND-ENTRY _PEN-C-NEW !
    _PEN-C-TABLE @ PBND-PLACES = IF
        _PEN-C-NEW @ PBND-P.VOLUME _PEN-C-OLD @ PBND-P.VOLUME _PEN-SAME-STR?
        _PEN-C-NEW @ PBND-P.FOLDER _PEN-C-OLD @ PBND-P.FOLDER _PEN-SAME-STR? AND
        IF 2DROP ELSE _PEN-CHANGED THEN EXIT
    THEN
    _PEN-C-NEW @ PBND-R.OWNER _PEN-C-OLD @ PBND-R.OWNER _PEN-SAME-STR? 0= IF
        _PEN-CHANGED EXIT
    THEN
    NIP _PEN-KEEP ;

\ Compares every binding of the description with the Practice's.
: _PEN-COMPARE  ( -- status )
    _PEN-LOAD-BINDINGS ?DUP IF EXIT THEN
    _PEN-OLD-BINDINGS @ 0<> _PEN-TRIAL @ 0<> AND IF
        PBND-PLACES _PEN-C-TABLE !
        PBND-PLACES _PEN-TRIAL @ PBND-COUNT 0 ?DO I _PEN-C-INDEX ! _PEN-COMPARE-ONE LOOP
        PBND-RESOURCES _PEN-C-TABLE !
        PBND-RESOURCES _PEN-TRIAL @ PBND-COUNT 0 ?DO I _PEN-C-INDEX ! _PEN-COMPARE-ONE LOOP
    THEN
    _PEN-OLD-CLOSE _PEN-STATUS @ ;

\ Whether a resource binding needs its owner: one the update does not
\ keep.
: _PEN-UNREALIZED?  ( -- flag )
    _PEN-PENDING# 0 ?DO
        I _PEN-PENDING@ _PEN-P-KEPT + @ 0= IF -1 UNLOOP EXIT THEN
    LOOP
    0 ;

\ Brings the loaded head _PEN-OLD's Practice to the description: compares
\ the bindings, takes the places and realizes the new resources, then
\ writes nothing when the head pins what the description makes, and
\ otherwise the head's next revision.  A read-only Practice takes and
\ realizes nothing.
: _PEN-UPDATE  ( -- status )
    _PEN-COMPARE ?DUP IF EXIT THEN
    _PEN-OLD PHEAD-READONLY? IF
        _PEN-UNREALIZED? IF PENROLL-S-READONLY EXIT THEN
    ELSE
        _PEN-TAKE-PLACES ?DUP IF EXIT THEN
        _PEN-OLD PHEAD.ID _PEN-REALIZE ?DUP IF EXIT THEN
    THEN
    _PEN-FINAL ?DUP IF EXIT THEN
    _PEN-PINNED? IF PENROLL-S-CURRENT EXIT THEN
    _PEN-WRITE-UPDATE ;

\ Writes the Practice DESC describes into SET's home when that home is
\ there and holds no head slot.
: PRACTICE-ENROLL  ( desc-a desc-u set -- status )
    0 _PEN-DONE !
    _PEN-HOME! 0= IF 2DROP PENROLL-S-NO-HOME EXIT THEN
    _PEN-HOME @ PHEADVFS-HELD? IF 2DROP PENROLL-S-HELD EXIT THEN
    2DUP _PEN-DIGEST
    _PEN-BEGIN _PEN-CHECK ?DUP IF _PEN-END EXIT THEN
    _PEN-WRITE-NEW _PEN-FREE-RECORDS _PEN-END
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
    _PEN-BEGIN _PEN-CHECK ?DUP IF _PEN-END EXIT THEN
    _PEN-UPDATE _PEN-FREE-RECORDS _PEN-END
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
        PENROLL-S-LOST OF S" no slot holds the binding record the Practice's head pins" ENDOF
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
