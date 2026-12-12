\ =====================================================================
\  practice-policy.f - What may act in a Practice
\ =====================================================================
\  A Practice's policy record holds its rules for what may act: the
\  operations the Agent's presets may reach, each with its reach, the
\  presets, the component the Practice names as its agent principal, the
\  services lent across components, the one component that may publish
\  each resource owner, the components that may hand scheduled work
\  over, the component whose handler runs each scheduled action, and the
\  scopes that narrow operations to the Practice's bindings.  The head pins the record's
\  exact bytes by their SHA3-256 digest (PHEAD.GRANT-ROOT), so one head
\  names one policy; runtime/vfs-practice-policy.f keeps it.
\
\  Every operation states its reach.  One that reaches whatever its owner
\  allows says so (PPOL-REACH-ANY); any other is narrowed by terms in the
\  Scopes table: each says that every resource an operand names lies
\  within one of the bindings the term names (runtime/practice-binding.f),
\  and may name the operand keys that carry a bound resource's exact
\  state.  A term is the Scopes rows of one operation that share an
\  operand key, one row for each binding.
\
\  The record is pointer-free: a header of cells, eight tables of
\  fixed-size entries in a fixed order, and a string area that entries
\  name by offset and length.  It holds no runtime pointer, execution
\  token, instance, live grant or user choice: the schedule permissions
\  and the sandbox's module grants record what the user allowed within
\  these rules.
\
\  A builder (PPB) collects a description, borrowing its strings, and
\  PPB-BUILD encodes it into one allocated record and checks it.
\  PPOL-VALID? checks a record's bytes whole.  Accessors read a valid
\  record in place.  Every table grows with what it holds, so memory
\  bounds a policy, not a count.  The limits that stay are those of the
\  interfaces a policy feeds: an operation id fits a facet entry
\  (CFENTRY-OP-ID-MAX), and a preset fits an access profile
\  (interop/access-profile.f).
\ =====================================================================

PROVIDED akashic-runtime-ppol

REQUIRE ../interop/access-profile.f
REQUIRE ../interop/capability-facet.f
REQUIRE ../utils/record-table.f
REQUIRE ../utils/memory-span.f
REQUIRE ../utils/string.f
REQUIRE ../utils/fs/place-name.f
REQUIRE ../text/utf8.f
REQUIRE ../math/sha3.f

0 CONSTANT PPOL-S-OK
1 CONSTANT PPOL-S-INVALID
2 CONSTANT PPOL-S-NOMEM

0x31304C4F50504B41 CONSTANT PPOL-MAGIC      \ "AKPPOL01"
2 CONSTANT PPOL-FORMAT

\ An operation's reach: narrowed by its terms in the Scopes table, or
\ whatever its owner allows.
0 CONSTANT PPOL-REACH-SCOPED
1 CONSTANT PPOL-REACH-ANY

\ The two shapes an operation takes: an observation, which the Agent may
\ make on its own and whose result it may disclose, and a change, which
\ a person reviews before it commits.
CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR CFENTRY-F-AUTO-OBSERVE OR
CFENTRY-F-DISCLOSE-RESULT OR CONSTANT PPOL-OBSERVE-FLAGS
CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR CFENTRY-F-REVIEW-COMMIT OR
CFENTRY-F-DISCLOSE-RESULT OR CONSTANT PPOL-REVIEW-FLAGS

\ Destructive and external effects stay out of every policy until a
\ decision opens them.  A change navigates, mutates or persists.
CAP-E-OBSERVE CAP-E-NAVIGATE OR CAP-E-MUTATE OR CAP-E-PERSIST OR
    CONSTANT PPOL-EFFECTS-ALLOWED
CAP-E-NAVIGATE CAP-E-MUTATE OR CAP-E-PERSIST OR
    CONSTANT PPOL-EFFECTS-CHANGE

\ A result bound of no bound of its own: the run's disclosure budget and
\ memory bound the result.  A smaller bound leaves room for a fallback.
0x7FFFFFFFFFFFFFFF CONSTANT PPOL-RESULT-ANY
4 CONSTANT PPOL-RESULT-MIN

\ =====================================================================
\  Layout
\ =====================================================================

\ The tables, in the order the record holds them.
0 CONSTANT PPOL-OPERATIONS
1 CONSTANT PPOL-PRESETS
2 CONSTANT PPOL-MEMBERS
3 CONSTANT PPOL-LENDS
4 CONSTANT PPOL-PUBLISHERS
5 CONSTANT PPOL-SOURCES
6 CONSTANT PPOL-HANDLERS
7 CONSTANT PPOL-SCOPES
8 CONSTANT _PPOL-TABLES

\ Header: magic, format, the record's size in bytes, each table's count,
\ the string area's size, and the agent principal (a string).
 0 CONSTANT _PPH-MAGIC
 8 CONSTANT _PPH-FORMAT
16 CONSTANT _PPH-SIZE
24 CONSTANT _PPH-COUNTS
_PPH-COUNTS _PPOL-TABLES 8 * + CONSTANT _PPH-STRINGS
_PPH-STRINGS 8 + CONSTANT _PPH-PRINCIPAL
_PPH-PRINCIPAL 16 + CONSTANT PPOL-HEADER-SIZE

\ A string is two cells: its offset into the string area and its length.
\ In a builder's entries the same two cells hold its address and length.

\ Operation: component, operation id, effects, facet flags, result bound,
\ reach.
 0 CONSTANT _PPO-COMPONENT
16 CONSTANT _PPO-ID
32 CONSTANT _PPO-EFFECTS
40 CONSTANT _PPO-FLAGS
48 CONSTANT _PPO-MAX-RESULT
56 CONSTANT _PPO-REACH
64 CONSTANT _PPO-SIZE

\ Preset: the Agent's selector for it, then an access profile's fields.
  0 CONSTANT _PPP-SELECTOR
  8 CONSTANT _PPP-ID
 24 CONSTANT _PPP-LABEL
 40 CONSTANT _PPP-FLAGS
 48 CONSTANT _PPP-EFFECTS
 56 CONSTANT _PPP-DISPOSITION
 64 CONSTANT _PPP-HISTORY-ITEMS
 72 CONSTANT _PPP-HISTORY-BYTES
 80 CONSTANT _PPP-TIME-BUDGET-MS
 88 CONSTANT _PPP-MEMORY-BUDGET
 96 CONSTANT _PPP-TOKEN-BUDGET
104 CONSTANT _PPP-TOOL-BUDGET
112 CONSTANT _PPP-DISCLOSURE-BUDGET
120 CONSTANT _PPP-SIZE

\ Member: the preset a selector names includes an operation, by index.
 0 CONSTANT _PPM-SELECTOR
 8 CONSTANT _PPM-OPERATION
16 CONSTANT _PPM-SIZE

\ Lend: a service lent to a component.
 0 CONSTANT _PPL-SERVICE
16 CONSTANT _PPL-COMPONENT
32 CONSTANT _PPL-SIZE

\ Publisher: the one component that may publish a resource owner.
 0 CONSTANT _PPU-OWNER
16 CONSTANT _PPU-COMPONENT
32 CONSTANT _PPU-SIZE

\ Source: a component that may hand scheduled work to the broker.
 0 CONSTANT _PPS-COMPONENT
16 CONSTANT _PPS-SIZE

\ Handler: the component whose handler runs a scheduled action, which
\ the scheduled-action catalog numbers (interop/scheduled-action.f).
 0 CONSTANT _PPD-ACTION
 8 CONSTANT _PPD-COMPONENT
24 CONSTANT _PPD-SIZE

\ Scope: one row of a term: the operation's index, the operand key, a
\ binding's name, and the keys of the operands that carry a bound
\ resource's domain revision and digest, each none or a string.
 0 CONSTANT _PPC-OPERATION
 8 CONSTANT _PPC-KEY
24 CONSTANT _PPC-BINDING
40 CONSTANT _PPC-REVISION
56 CONSTANT _PPC-DIGEST
72 CONSTANT _PPC-SIZE

CREATE _PPOL-ENTRY-SIZES
    _PPO-SIZE , _PPP-SIZE , _PPM-SIZE , _PPL-SIZE , _PPU-SIZE ,
    _PPS-SIZE , _PPD-SIZE , _PPC-SIZE ,
\ Each table's string fields, by offset, or -1 where it has fewer.
CREATE _PPOL-STRING-1
    _PPO-COMPONENT , _PPP-ID , -1 , _PPL-SERVICE , _PPU-OWNER ,
    _PPS-COMPONENT , _PPD-COMPONENT , _PPC-KEY ,
CREATE _PPOL-STRING-2
    _PPO-ID , _PPP-LABEL , -1 , _PPL-COMPONENT , _PPU-COMPONENT ,
    -1 , -1 , _PPC-BINDING ,
CREATE _PPOL-STRING-3  -1 , -1 , -1 , -1 , -1 , -1 , -1 , _PPC-REVISION ,
CREATE _PPOL-STRING-4  -1 , -1 , -1 , -1 , -1 , -1 , -1 , _PPC-DIGEST ,
CREATE _PPOL-STRINGS
    _PPOL-STRING-1 , _PPOL-STRING-2 , _PPOL-STRING-3 , _PPOL-STRING-4 ,
4 CONSTANT _PPOL-STRING-FIELDS

: _PPOL-ENTRY-SIZE  ( table -- u ) 8 * _PPOL-ENTRY-SIZES + @ ;
\ String field N, 0 to 3, of TABLE's entries, by offset, or -1.
: _PPOL-FIELD  ( table n -- offset|-1 ) 8 * _PPOL-STRINGS + @ SWAP 8 * + @ ;
: _PPOL-FIELD-1  ( table -- offset|-1 ) 0 _PPOL-FIELD ;
: _PPOL-FIELD-2  ( table -- offset|-1 ) 1 _PPOL-FIELD ;
\ Whether string field N of TABLE may name no string: a scope's revision
\ and digest keys.
: _PPOL-OPTIONAL?  ( table n -- flag ) 2 >= SWAP PPOL-SCOPES = AND ;

: _PPOL-STR!  ( a u field -- ) TUCK 8 + ! ! ;

\ =====================================================================
\  Reading a record
\ =====================================================================

: PPOL-SIZE@  ( record -- u ) _PPH-SIZE + @ ;
: PPOL-COUNT  ( table record -- n ) _PPH-COUNTS + SWAP 8 * + @ ;

\ Where TABLE's entries start.
: PPOL-TABLE  ( table record -- address )
    DUP PPOL-HEADER-SIZE + SWAP ROT 0 ?DO
        I OVER PPOL-COUNT I _PPOL-ENTRY-SIZE * ROT + SWAP
    LOOP
    DROP ;

\ Entry INDEX of TABLE.
: PPOL-ENTRY  ( index table record -- entry )
    OVER >R PPOL-TABLE SWAP R> _PPOL-ENTRY-SIZE * + ;

: PPOL-STRINGS  ( record -- address )
    DUP PPOL-SIZE@ OVER + SWAP _PPH-STRINGS + @ - ;

\ The string FIELD names, in RECORD's string area.
: PPOL-STR  ( field record -- a u )
    PPOL-STRINGS OVER @ + SWAP 8 + @ ;

\ Operations.
: PPOL-OP.COMPONENT   ( operation -- field ) _PPO-COMPONENT + ;
: PPOL-OP.ID          ( operation -- field ) _PPO-ID + ;
: PPOL-OP.EFFECTS     ( operation -- a ) _PPO-EFFECTS + ;
: PPOL-OP.FLAGS       ( operation -- a ) _PPO-FLAGS + ;
: PPOL-OP.MAX-RESULT  ( operation -- a ) _PPO-MAX-RESULT + ;
: PPOL-OP.REACH       ( operation -- a ) _PPO-REACH + ;

\ Scopes.
: PPOL-SCOPE.OPERATION  ( scope -- a ) _PPC-OPERATION + ;
: PPOL-SCOPE.KEY        ( scope -- field ) _PPC-KEY + ;
: PPOL-SCOPE.BINDING    ( scope -- field ) _PPC-BINDING + ;
: PPOL-SCOPE.REVISION   ( scope -- field ) _PPC-REVISION + ;
: PPOL-SCOPE.DIGEST     ( scope -- field ) _PPC-DIGEST + ;

\ Presets.
: PPOL-PRESET.SELECTOR  ( preset -- a ) _PPP-SELECTOR + ;
: PPOL-PRESET.ID        ( preset -- field ) _PPP-ID + ;
: PPOL-PRESET.LABEL     ( preset -- field ) _PPP-LABEL + ;

\ Lends, publishers, sources and handlers.
: PPOL-LEND.SERVICE         ( lend -- field ) _PPL-SERVICE + ;
: PPOL-LEND.COMPONENT       ( lend -- field ) _PPL-COMPONENT + ;
: PPOL-PUB.OWNER      ( publisher -- field ) _PPU-OWNER + ;
: PPOL-PUB.COMPONENT  ( publisher -- field ) _PPU-COMPONENT + ;
: PPOL-SOURCE.COMPONENT     ( source -- field ) _PPS-COMPONENT + ;
: PPOL-HANDLER.ACTION       ( handler -- a ) _PPD-ACTION + ;
: PPOL-HANDLER.COMPONENT    ( handler -- field ) _PPD-COMPONENT + ;

\ The component the Practice names as its agent principal, or 0 0.
: PPOL-PRINCIPAL$  ( record -- a u )
    DUP _PPH-PRINCIPAL + 8 + @ 0= IF DROP 0 0 EXIT THEN
    DUP _PPH-PRINCIPAL + SWAP PPOL-STR ;

VARIABLE _PPF-SELECTOR

\ The preset whose selector is SELECTOR, or 0.
: PPOL-PRESET-FIND  ( selector record -- preset | 0 )
    SWAP _PPF-SELECTOR !
    PPOL-PRESETS OVER PPOL-COUNT 0 ?DO
        I PPOL-PRESETS 2 PICK PPOL-ENTRY
        DUP PPOL-PRESET.SELECTOR @ _PPF-SELECTOR @ = IF
            NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 0 ;

VARIABLE _PPI-OPERATION

\ Whether the preset SELECTOR names includes operation OPERATION-INDEX.
: PPOL-INCLUDES?  ( selector operation-index record -- flag )
    SWAP _PPI-OPERATION ! SWAP _PPF-SELECTOR !
    PPOL-MEMBERS OVER PPOL-COUNT 0 ?DO
        I PPOL-MEMBERS 2 PICK PPOL-ENTRY
        DUP _PPM-SELECTOR + @ _PPF-SELECTOR @ =
        SWAP _PPM-OPERATION + @ _PPI-OPERATION @ = AND IF
            DROP -1 UNLOOP EXIT
        THEN
    LOOP
    DROP 0 ;

\ Fills PROFILE, an access profile, with PRESET's fields.  The profile
\ borrows the preset's id and label from RECORD, which must outlive it.
: PPOL-PRESET>PROFILE  ( preset record profile -- )
    DUP AAP-INIT >R
    OVER PPOL-PRESET.SELECTOR @ R@ AAP.PRESET !
    OVER PPOL-PRESET.ID OVER PPOL-STR R@ AAP.ID-U ! R@ AAP.ID-A !
    OVER PPOL-PRESET.LABEL SWAP PPOL-STR R@ AAP.LABEL-U ! R@ AAP.LABEL-A !
    DUP _PPP-FLAGS + @ R@ AAP.FLAGS !
    DUP _PPP-EFFECTS + @ R@ AAP.EFFECTS !
    DUP _PPP-DISPOSITION + @ R@ AAP.DISPOSITION !
    DUP _PPP-HISTORY-ITEMS + @ R@ AAP.HISTORY-ITEMS !
    DUP _PPP-HISTORY-BYTES + @ R@ AAP.HISTORY-BYTES !
    DUP _PPP-TIME-BUDGET-MS + @ R@ AAP.TIME-BUDGET-MS !
    DUP _PPP-MEMORY-BUDGET + @ R@ AAP.MEMORY-BUDGET !
    DUP _PPP-TOKEN-BUDGET + @ R@ AAP.TOKEN-BUDGET !
    DUP _PPP-TOOL-BUDGET + @ R@ AAP.TOOL-BUDGET !
    _PPP-DISCLOSURE-BUDGET + @ R> AAP.DISCLOSURE-BUDGET ! ;

\ Fills PROFILE with the preset SELECTOR names in RECORD, borrowing its
\ id and label from RECORD; AAP-S-INVALID when RECORD has no such preset.
\ An agent's runtime takes it, with PPOL-PROFILE?, as its access policy.
: PPOL-PROFILE!  ( selector profile record -- status )
    ROT OVER PPOL-PRESET-FIND ?DUP 0= IF 2DROP AAP-S-INVALID EXIT THEN
    SWAP ROT PPOL-PRESET>PROFILE AAP-S-OK ;

CREATE _PPQ-PROFILE-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT
: _PPQ-PROFILE  ( -- profile ) _PPQ-PROFILE-RAW 7 + -8 AND ;

\ Whether PROFILE is RECORD's preset under PROFILE's selector, field for
\ field, its id and label RECORD's own.
: PPOL-PROFILE?  ( profile record -- flag )
    OVER 0= IF 2DROP 0 EXIT THEN
    OVER AAP.PRESET @ _PPQ-PROFILE ROT PPOL-PROFILE! IF DROP 0 EXIT THEN
    AGENT-ACCESS-PROFILE-SIZE _PPQ-PROFILE AGENT-ACCESS-PROFILE-SIZE
        COMPARE 0= ;

\ The SHA3-256 digest of RECORD's bytes, which a head pins, at DST.
: PPOL-DIGEST  ( record dst -- )
    >R SHA3-256-BEGIN DUP PPOL-SIZE@ SHA3-256-ADD R> SHA3-256-END ;

: PPOL-FREE  ( record -- ) ?DUP IF FREE THEN ;

\ =====================================================================
\  Checking a record
\ =====================================================================

VARIABLE _PPV-RECORD
VARIABLE _PPV-STRINGS-U      \ the string area's size
VARIABLE _PPV-AT-TABLE
VARIABLE _PPV-AT-INDEX

\ Where the last PPOL-VALID? that answered false found the record wrong:
\ the table and the index of the entry it refused, PPOL-PRINCIPAL-AT -1
\ for the principal, or -1 -1 for the header and the sizes.  A builder's
\ caller names the part of its description that entry came from.
_PPOL-TABLES CONSTANT PPOL-PRINCIPAL-AT
: PPOL-REFUSED  ( -- table index ) _PPV-AT-TABLE @ _PPV-AT-INDEX @ ;
: _PPV-AT!  ( table index -- ) _PPV-AT-INDEX ! _PPV-AT-TABLE ! ;
CREATE _PPV-PROFILE-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT
: _PPV-PROFILE  ( -- profile ) _PPV-PROFILE-RAW 7 + -8 AND ;

: _PPV-COUNT  ( table -- n ) _PPV-RECORD @ PPOL-COUNT ;
: _PPV-NTH  ( index table -- entry ) _PPV-RECORD @ PPOL-ENTRY ;
: _PPV-STR  ( field -- a u ) _PPV-RECORD @ PPOL-STR ;

\ Whether FIELD names a string that lies in the string area, holds at
\ least one byte and is UTF-8 text.
: _PPV-STR-VALID?  ( field -- flag )
    DUP @ OVER 8 + @                         ( field offset length )
    OVER 0< OVER 1 < OR IF DROP 2DROP 0 EXIT THEN
    _PPV-STRINGS-U @ SWAP - > IF DROP 0 EXIT THEN
    _PPV-STR UTF8-VALID? ;

: _PPV-SAME-STR?  ( field-a field-b -- flag )
    >R _PPV-STR R> _PPV-STR STR-STR= ;

\ The sizes add up: the header, each table at its count, and the string
\ area fill the record exactly, with no count that could wrap.
VARIABLE _PPV-TOTAL

: _PPV-SIZES?  ( size -- flag )
    PPOL-HEADER-SIZE _PPV-TOTAL !
    _PPOL-TABLES 0 DO
        I _PPV-COUNT DUP 0< IF DROP DROP 0 UNLOOP EXIT THEN
        OVER I _PPOL-ENTRY-SIZE / OVER < IF DROP DROP 0 UNLOOP EXIT THEN
        I _PPOL-ENTRY-SIZE * _PPV-TOTAL +!
        DUP _PPV-TOTAL @ < IF DROP 0 UNLOOP EXIT THEN
    LOOP
    _PPV-RECORD @ _PPH-STRINGS + @ DUP 0< IF 2DROP 0 EXIT THEN
    2DUP < IF 2DROP 0 EXIT THEN
    DUP _PPV-STRINGS-U !
    _PPV-TOTAL +!
    _PPV-TOTAL @ = ;

VARIABLE _PPV-ENTRY

VARIABLE _PPV-T

\ Whether FIELD names no string: offset and length 0.
: _PPV-NONE?  ( field -- flag ) DUP @ 0= SWAP 8 + @ 0= AND ;

\ Whether string field N of _PPV-ENTRY, an entry of table _PPV-T, is a
\ valid string, or none where the field may be none.
: _PPV-FIELD-VALID?  ( n -- flag )
    _PPV-T @ OVER _PPOL-FIELD DUP 0< IF 2DROP -1 EXIT THEN
    _PPV-ENTRY @ +                                ( n field )
    _PPV-T @ ROT _PPOL-OPTIONAL? OVER _PPV-NONE? AND IF DROP -1 EXIT THEN
    _PPV-STR-VALID? ;

\ Every string field of every entry is a valid string.
: _PPV-STRINGS-VALID?  ( -- flag )
    _PPOL-TABLES 0 DO
        I _PPV-T !
        I _PPV-COUNT 0 ?DO
            I _PPV-T @ _PPV-NTH _PPV-ENTRY !
            _PPOL-STRING-FIELDS 0 DO
                I _PPV-FIELD-VALID? 0= IF
                    _PPV-T @ J _PPV-AT! 0 UNLOOP UNLOOP UNLOOP EXIT
                THEN
            LOOP
        LOOP
    LOOP
    -1 ;

\ An operation as the Agent's facets take it: effects it may have, an id
\ that fits a facet entry, and one of the two shapes, an observation that
\ only observes or a reviewed change that navigates, mutates or persists.
: _PPV-OPERATION?  ( operation -- flag )
    _PPV-ENTRY !
    _PPV-ENTRY @ PPOL-OP.ID 8 + @ CFENTRY-OP-ID-MAX > IF 0 EXIT THEN
    _PPV-ENTRY @ PPOL-OP.EFFECTS @ DUP 1 < IF DROP 0 EXIT THEN
    PPOL-EFFECTS-ALLOWED INVERT AND IF 0 EXIT THEN
    _PPV-ENTRY @ PPOL-OP.FLAGS @ PPOL-OBSERVE-FLAGS = IF
        _PPV-ENTRY @ PPOL-OP.EFFECTS @ CAP-E-OBSERVE <> IF 0 EXIT THEN
    ELSE
        _PPV-ENTRY @ PPOL-OP.FLAGS @ PPOL-REVIEW-FLAGS <> IF 0 EXIT THEN
        _PPV-ENTRY @ PPOL-OP.EFFECTS @ PPOL-EFFECTS-CHANGE AND
            0= IF 0 EXIT THEN
    THEN
    _PPV-ENTRY @ PPOL-OP.REACH @ DUP PPOL-REACH-SCOPED <> SWAP PPOL-REACH-ANY <> AND
        IF 0 EXIT THEN
    _PPV-ENTRY @ PPOL-OP.MAX-RESULT @ PPOL-RESULT-MIN < 0= ;

VARIABLE _PPV-OTHER

: _PPV-OPERATIONS?  ( -- flag )
    PPOL-OPERATIONS _PPV-COUNT 0 ?DO
        PPOL-OPERATIONS I _PPV-AT!
        I PPOL-OPERATIONS _PPV-NTH _PPV-OPERATION? 0= IF
            0 UNLOOP EXIT
        THEN
        I PPOL-OPERATIONS _PPV-NTH _PPV-ENTRY !
        I 0 ?DO
            I PPOL-OPERATIONS _PPV-NTH _PPV-OTHER !
            _PPV-ENTRY @ PPOL-OP.COMPONENT _PPV-OTHER @ PPOL-OP.COMPONENT
                _PPV-SAME-STR?
            _PPV-ENTRY @ PPOL-OP.ID _PPV-OTHER @ PPOL-OP.ID
                _PPV-SAME-STR? AND IF
                0 UNLOOP UNLOOP EXIT
            THEN
        LOOP
    LOOP
    -1 ;

\ Presets: each a valid access profile under a selector of its own, with
\ an id of its own.
: _PPV-PRESETS?  ( -- flag )
    PPOL-PRESETS _PPV-COUNT 0 ?DO
        PPOL-PRESETS I _PPV-AT!
        I PPOL-PRESETS _PPV-NTH _PPV-ENTRY !
        _PPV-ENTRY @ PPOL-PRESET.SELECTOR @ 1 < IF 0 UNLOOP EXIT THEN
        _PPV-ENTRY @ _PPV-RECORD @ _PPV-PROFILE PPOL-PRESET>PROFILE
        _PPV-PROFILE AAP-VALID? 0= IF 0 UNLOOP EXIT THEN
        I 0 ?DO
            I PPOL-PRESETS _PPV-NTH _PPV-OTHER !
            _PPV-ENTRY @ PPOL-PRESET.SELECTOR @
                _PPV-OTHER @ PPOL-PRESET.SELECTOR @ =
            _PPV-ENTRY @ PPOL-PRESET.ID _PPV-OTHER @ PPOL-PRESET.ID
                _PPV-SAME-STR? OR IF
                0 UNLOOP UNLOOP EXIT
            THEN
        LOOP
    LOOP
    -1 ;

VARIABLE _PPV-PRESET
VARIABLE _PPV-OPERATION

\ Members: each names a preset and an operation that are there, once, and
\ the operation fits the preset: its effects are among the preset's, an
\ observation needs a preset that observes, and a change one that has
\ changes reviewed.
: _PPV-MEMBER?  ( member -- flag )
    _PPV-ENTRY !
    _PPV-ENTRY @ _PPM-SELECTOR + @ _PPV-RECORD @ PPOL-PRESET-FIND
    DUP 0= IF EXIT THEN _PPV-PRESET !
    _PPV-ENTRY @ _PPM-OPERATION + @
    DUP 0< OVER PPOL-OPERATIONS _PPV-COUNT < 0= OR IF DROP 0 EXIT THEN
    PPOL-OPERATIONS _PPV-NTH _PPV-OPERATION !
    _PPV-OPERATION @ PPOL-OP.EFFECTS @
    _PPV-PRESET @ _PPP-EFFECTS + @ INVERT AND IF 0 EXIT THEN
    _PPV-OPERATION @ PPOL-OP.FLAGS @ PPOL-OBSERVE-FLAGS = IF
        _PPV-PRESET @ _PPP-FLAGS + @ AAP-F-CONTEXT-OBSERVE AND 0<>
    ELSE
        _PPV-PRESET @ _PPP-FLAGS + @ AAP-F-REVIEW-CHANGES AND 0<>
    THEN ;

: _PPV-MEMBERS?  ( -- flag )
    PPOL-MEMBERS _PPV-COUNT 0 ?DO
        PPOL-MEMBERS I _PPV-AT!
        I PPOL-MEMBERS _PPV-NTH _PPV-MEMBER? 0= IF 0 UNLOOP EXIT THEN
        I PPOL-MEMBERS _PPV-NTH _PPV-ENTRY !
        I 0 ?DO
            I PPOL-MEMBERS _PPV-NTH _PPV-OTHER !
            _PPV-ENTRY @ _PPM-SELECTOR + @ _PPV-OTHER @ _PPM-SELECTOR + @ =
            _PPV-ENTRY @ _PPM-OPERATION + @
                _PPV-OTHER @ _PPM-OPERATION + @ = AND IF
                0 UNLOOP UNLOOP EXIT
            THEN
        LOOP
    LOOP
    -1 ;

VARIABLE _PPV-TABLE
VARIABLE _PPV-BOTH

\ Whether the strings at OFFSET in _PPV-ENTRY and _PPV-OTHER are the same.
: _PPV-SAME-FIELD?  ( offset -- flag )
    DUP _PPV-ENTRY @ + SWAP _PPV-OTHER @ + _PPV-SAME-STR? ;

\ No two entries of _PPV-TABLE share their first string, or with BOTH,
\ their first and their second.
: _PPV-UNIQUE?  ( both -- flag )
    _PPV-BOTH !
    _PPV-TABLE @ _PPV-COUNT 0 ?DO
        _PPV-TABLE @ I _PPV-AT!
        I _PPV-TABLE @ _PPV-NTH _PPV-ENTRY !
        I 0 ?DO
            I _PPV-TABLE @ _PPV-NTH _PPV-OTHER !
            _PPV-TABLE @ _PPOL-FIELD-1 _PPV-SAME-FIELD?
            _PPV-BOTH @ IF
                _PPV-TABLE @ _PPOL-FIELD-2 _PPV-SAME-FIELD? AND
            THEN
            IF 0 UNLOOP UNLOOP EXIT THEN
        LOOP
    LOOP
    -1 ;

\ Handlers: one for each action, each action a positive number.
: _PPV-HANDLERS?  ( -- flag )
    PPOL-HANDLERS _PPV-COUNT 0 ?DO
        PPOL-HANDLERS I _PPV-AT!
        I PPOL-HANDLERS _PPV-NTH _PPV-ENTRY !
        _PPV-ENTRY @ _PPD-ACTION + @ 1 < IF 0 UNLOOP EXIT THEN
        I 0 ?DO
            I PPOL-HANDLERS _PPV-NTH _PPD-ACTION + @
            _PPV-ENTRY @ _PPD-ACTION + @ = IF 0 UNLOOP UNLOOP EXIT THEN
        LOOP
    LOOP
    -1 ;

VARIABLE _PPV-HELD

\ A scope row: an operation that is there and is narrowed by scope, an
\ operand key, a binding's name by the place-name rule; and the same
\ revision and digest keys as every other row of its term, which shares
\ its operation and key.  No row twice.
: _PPV-SCOPE?  ( -- flag )
    _PPV-ENTRY @ PPOL-SCOPE.OPERATION @
    DUP 0< OVER PPOL-OPERATIONS _PPV-COUNT < 0= OR IF DROP 0 EXIT THEN
    PPOL-OPERATIONS _PPV-NTH PPOL-OP.REACH @ PPOL-REACH-SCOPED <> IF 0 EXIT THEN
    _PPV-ENTRY @ PPOL-SCOPE.BINDING _PPV-STR PLACE-NAME-VALID? ;

: _PPV-SAME-TERM?  ( -- flag )
    _PPV-ENTRY @ PPOL-SCOPE.OPERATION @ _PPV-OTHER @ PPOL-SCOPE.OPERATION @ =
    _PPV-ENTRY @ PPOL-SCOPE.KEY _PPV-OTHER @ PPOL-SCOPE.KEY _PPV-SAME-STR? AND ;

: _PPV-SCOPES?  ( -- flag )
    PPOL-SCOPES _PPV-COUNT 0 ?DO
        PPOL-SCOPES I _PPV-AT!
        I PPOL-SCOPES _PPV-NTH _PPV-ENTRY !
        _PPV-SCOPE? 0= IF 0 UNLOOP EXIT THEN
        I 0 ?DO
            I PPOL-SCOPES _PPV-NTH _PPV-OTHER !
            _PPV-SAME-TERM? IF
                _PPV-ENTRY @ PPOL-SCOPE.BINDING _PPV-OTHER @ PPOL-SCOPE.BINDING
                    _PPV-SAME-STR? IF 0 UNLOOP UNLOOP EXIT THEN
                _PPV-ENTRY @ PPOL-SCOPE.REVISION _PPV-OTHER @ PPOL-SCOPE.REVISION
                    _PPV-SAME-STR?
                _PPV-ENTRY @ PPOL-SCOPE.DIGEST _PPV-OTHER @ PPOL-SCOPE.DIGEST
                    _PPV-SAME-STR? AND 0= IF 0 UNLOOP UNLOOP EXIT THEN
            THEN
        LOOP
    LOOP
    -1 ;

\ Every operation states its reach: one narrowed by scope has a term.
: _PPV-REACH?  ( -- flag )
    PPOL-OPERATIONS _PPV-COUNT 0 ?DO
        PPOL-OPERATIONS I _PPV-AT!
        I PPOL-OPERATIONS _PPV-NTH PPOL-OP.REACH @ PPOL-REACH-SCOPED = IF
            0 _PPV-HELD !
            PPOL-SCOPES _PPV-COUNT 0 ?DO
                I PPOL-SCOPES _PPV-NTH PPOL-SCOPE.OPERATION @ J = IF
                    -1 _PPV-HELD ! LEAVE
                THEN
            LOOP
            _PPV-HELD @ 0= IF 0 UNLOOP EXIT THEN
        THEN
    LOOP
    -1 ;

\ The principal: none, as 0 0, or a valid string.
: _PPV-PRINCIPAL?  ( -- flag )
    PPOL-PRINCIPAL-AT -1 _PPV-AT!
    _PPV-RECORD @ _PPH-PRINCIPAL +
    DUP @ 0= OVER 8 + @ 0= AND IF DROP -1 EXIT THEN
    _PPV-STR-VALID? ;

\ Whether RECORD's SIZE bytes are a policy record: its header and sizes,
\ every string, every operation and preset, the members, no entry twice
\ where one is meant (one lend of a service to a component, one publisher
\ for an owner, one entry for a source, one handler for an action), the
\ scopes, and every operation's reach stated.
: PPOL-VALID?  ( record size -- flag )
    -1 -1 _PPV-AT!
    OVER 0= IF 2DROP 0 EXIT THEN
    DUP PPOL-HEADER-SIZE < IF 2DROP 0 EXIT THEN
    2DUP MSPAN-NONWRAPPING? 0= IF 2DROP 0 EXIT THEN
    OVER _PPV-RECORD !
    OVER _PPH-MAGIC + @ PPOL-MAGIC <> IF 2DROP 0 EXIT THEN
    OVER _PPH-FORMAT + @ PPOL-FORMAT <> IF 2DROP 0 EXIT THEN
    OVER PPOL-SIZE@ OVER <> IF 2DROP 0 EXIT THEN
    NIP _PPV-SIZES? 0= IF 0 EXIT THEN
    _PPV-STRINGS-VALID? 0= IF 0 EXIT THEN
    _PPV-PRINCIPAL? 0= IF 0 EXIT THEN
    _PPV-OPERATIONS? 0= IF 0 EXIT THEN
    _PPV-PRESETS? 0= IF 0 EXIT THEN
    _PPV-MEMBERS? 0= IF 0 EXIT THEN
    PPOL-LENDS _PPV-TABLE ! -1 _PPV-UNIQUE? 0= IF 0 EXIT THEN
    PPOL-PUBLISHERS _PPV-TABLE ! 0 _PPV-UNIQUE? 0= IF 0 EXIT THEN
    PPOL-SOURCES _PPV-TABLE ! 0 _PPV-UNIQUE? 0= IF 0 EXIT THEN
    _PPV-HANDLERS? 0= IF 0 EXIT THEN
    _PPV-SCOPES? 0= IF 0 EXIT THEN
    _PPV-REACH? DUP IF -1 -1 _PPV-AT! THEN ;

\ =====================================================================
\  Building a record
\ =====================================================================

\ The builder: one growing table per record table, whose entries borrow
\ their strings, the principal, and the first refusal, which PPB-BUILD
\ answers with.
_PPOL-TABLES RTAB-SIZE * CONSTANT _PPB-PRINCIPAL
_PPB-PRINCIPAL 16 + CONSTANT _PPB-STATUS
_PPB-STATUS 8 + CONSTANT PPB-SIZE

: _PPB-TABLE  ( table builder -- rtab ) SWAP RTAB-SIZE * + ;

: PPB-INIT  ( builder -- ) PPB-SIZE 0 FILL ;

: PPB-FREE  ( builder -- )
    _PPOL-TABLES 0 DO
        I OVER _PPB-TABLE I _PPOL-ENTRY-SIZE RTAB-FREE
    LOOP
    PPB-SIZE 0 FILL ;

: _PPB-REFUSE  ( status builder -- status )
    _PPB-STATUS + DUP @ IF DROP ELSE OVER SWAP ! THEN ;

VARIABLE _PPBA-B
VARIABLE _PPBA-T
VARIABLE _PPBA-E

\ A new entry at the end of table _PPBA-T of builder _PPBA-B, or 0.
: _PPB-APPEND  ( -- entry | 0 )
    _PPBA-T @ _PPBA-B @ _PPB-TABLE _PPBA-T @ _PPOL-ENTRY-SIZE
        RTAB-RESERVE IF
        PPOL-S-NOMEM _PPBA-B @ _PPB-REFUSE DROP 0 EXIT
    THEN
    _PPBA-T @ _PPBA-B @ _PPB-TABLE RTAB-COUNT@
    _PPBA-T @ _PPBA-B @ _PPB-TABLE _PPBA-T @ _PPOL-ENTRY-SIZE RTAB-INSERT ;

\ Adds an operation; INDEX names it to PPB-INCLUDE.
: PPB-OPERATION+
  ( component-a component-u id-a id-u effects flags max-result builder -- index status )
    _PPBA-B ! PPOL-OPERATIONS _PPBA-T !
    _PPB-APPEND DUP 0= IF
        DROP 2DROP 2DROP 2DROP DROP -1 PPOL-S-NOMEM EXIT
    THEN
    _PPBA-E !
    PPOL-REACH-SCOPED _PPBA-E @ PPOL-OP.REACH !
    _PPBA-E @ PPOL-OP.MAX-RESULT !
    _PPBA-E @ PPOL-OP.FLAGS !
    _PPBA-E @ PPOL-OP.EFFECTS !
    _PPBA-E @ PPOL-OP.ID _PPOL-STR!
    _PPBA-E @ PPOL-OP.COMPONENT _PPOL-STR!
    PPOL-OPERATIONS _PPBA-B @ _PPB-TABLE RTAB-COUNT@ 1- PPOL-S-OK ;

VARIABLE _PPBA-P

\ Adds the preset PROFILE describes, an access profile whose id and label
\ the builder borrows, under SELECTOR, the Agent's number for it.
: PPB-PRESET+  ( selector profile builder -- status )
    _PPBA-B ! _PPBA-P ! PPOL-PRESETS _PPBA-T !
    _PPB-APPEND DUP 0= IF 2DROP PPOL-S-NOMEM EXIT THEN
    _PPBA-E !
    _PPBA-E @ PPOL-PRESET.SELECTOR !
    _PPBA-P @ AAP-ID$ _PPBA-E @ PPOL-PRESET.ID _PPOL-STR!
    _PPBA-P @ AAP-LABEL$ _PPBA-E @ PPOL-PRESET.LABEL _PPOL-STR!
    _PPBA-P @ AAP.FLAGS @ _PPBA-E @ _PPP-FLAGS + !
    _PPBA-P @ AAP.EFFECTS @ _PPBA-E @ _PPP-EFFECTS + !
    _PPBA-P @ AAP.DISPOSITION @ _PPBA-E @ _PPP-DISPOSITION + !
    _PPBA-P @ AAP.HISTORY-ITEMS @ _PPBA-E @ _PPP-HISTORY-ITEMS + !
    _PPBA-P @ AAP.HISTORY-BYTES @ _PPBA-E @ _PPP-HISTORY-BYTES + !
    _PPBA-P @ AAP.TIME-BUDGET-MS @ _PPBA-E @ _PPP-TIME-BUDGET-MS + !
    _PPBA-P @ AAP.MEMORY-BUDGET @ _PPBA-E @ _PPP-MEMORY-BUDGET + !
    _PPBA-P @ AAP.TOKEN-BUDGET @ _PPBA-E @ _PPP-TOKEN-BUDGET + !
    _PPBA-P @ AAP.TOOL-BUDGET @ _PPBA-E @ _PPP-TOOL-BUDGET + !
    _PPBA-P @ AAP.DISCLOSURE-BUDGET @
        _PPBA-E @ _PPP-DISCLOSURE-BUDGET + !
    PPOL-S-OK ;

\ Operation OPERATION-INDEX reaches whatever its owner allows.  An
\ operation the builder adds is narrowed by scope until this says so.
: PPB-REACH-ANY  ( operation-index builder -- )
    PPOL-OPERATIONS SWAP _PPB-TABLE PPOL-OPERATIONS _PPOL-ENTRY-SIZE RTAB-NTH
    PPOL-REACH-ANY SWAP PPOL-OP.REACH ! ;

\ Adds a row of a term of operation OPERATION-INDEX: every resource the
\ operand at KEY names lies within one of its bindings, among them the
\ one BINDING names.  INDEX names it to PPB-SCOPE-STATE!.  The builder
\ borrows the strings.
: PPB-SCOPE+  ( operation-index key-a key-u binding-a binding-u builder -- index status )
    _PPBA-B ! PPOL-SCOPES _PPBA-T !
    _PPB-APPEND DUP 0= IF DROP 2DROP 2DROP DROP -1 PPOL-S-NOMEM EXIT THEN
    _PPBA-E !
    _PPBA-E @ PPOL-SCOPE.BINDING _PPOL-STR!
    _PPBA-E @ PPOL-SCOPE.KEY _PPOL-STR!
    _PPBA-E @ PPOL-SCOPE.OPERATION !
    PPOL-SCOPES _PPBA-B @ _PPB-TABLE RTAB-COUNT@ 1- PPOL-S-OK ;

\ Names the operand keys that carry a bound resource's domain revision
\ and digest for scope row INDEX, each 0 0 for none.  The builder borrows
\ the strings.
: PPB-SCOPE-STATE!  ( revision-a revision-u digest-a digest-u index builder -- )
    PPOL-SCOPES SWAP _PPB-TABLE PPOL-SCOPES _PPOL-ENTRY-SIZE RTAB-NTH >R
    R@ PPOL-SCOPE.DIGEST _PPOL-STR! R> PPOL-SCOPE.REVISION _PPOL-STR! ;

\ The preset SELECTOR names includes operation OPERATION-INDEX.
: PPB-INCLUDE  ( selector operation-index builder -- status )
    _PPBA-B ! PPOL-MEMBERS _PPBA-T !
    _PPB-APPEND DUP 0= IF DROP 2DROP PPOL-S-NOMEM EXIT THEN
    _PPBA-E !
    _PPBA-E @ _PPM-OPERATION + !
    _PPBA-E @ _PPM-SELECTOR + !
    PPOL-S-OK ;

\ Names the agent principal, the component the authority service is lent
\ to; the builder borrows the string.
: PPB-PRINCIPAL!  ( component-a component-u builder -- )
    _PPB-PRINCIPAL + _PPOL-STR! ;

\ Two-string entries: a lend, a publisher.
: _PPB-PAIR+  ( a1 u1 a2 u2 table builder -- status )
    _PPBA-B ! _PPBA-T !
    _PPB-APPEND DUP 0= IF DROP 2DROP 2DROP PPOL-S-NOMEM EXIT THEN
    _PPBA-E !
    _PPBA-E @ 16 + _PPOL-STR!
    _PPBA-E @ _PPOL-STR!
    PPOL-S-OK ;

\ Lends the service SERVICE names to the component COMPONENT names.
: PPB-LEND+  ( service-a service-u component-a component-u builder -- status )
    PPOL-LENDS SWAP _PPB-PAIR+ ;

\ Only the component COMPONENT names may publish the resource owner OWNER
\ names.
: PPB-PUBLISHER+  ( owner-a owner-u component-a component-u builder -- status )
    PPOL-PUBLISHERS SWAP _PPB-PAIR+ ;

\ The component COMPONENT names may hand scheduled work to the broker.
: PPB-SOURCE+  ( component-a component-u builder -- status )
    _PPBA-B ! PPOL-SOURCES _PPBA-T !
    _PPB-APPEND DUP 0= IF DROP 2DROP PPOL-S-NOMEM EXIT THEN
    _PPOL-STR! PPOL-S-OK ;

\ The component COMPONENT names runs the scheduled action ACTION.
: PPB-HANDLER+  ( action component-a component-u builder -- status )
    _PPBA-B ! PPOL-HANDLERS _PPBA-T !
    _PPB-APPEND DUP 0= IF DROP 2DROP DROP PPOL-S-NOMEM EXIT THEN
    _PPBA-E !
    _PPBA-E @ PPOL-HANDLER.COMPONENT _PPOL-STR!
    _PPBA-E @ PPOL-HANDLER.ACTION !
    PPOL-S-OK ;

VARIABLE _PPE-B
VARIABLE _PPE-RECORD
VARIABLE _PPE-SIZE
VARIABLE _PPE-STRINGS
VARIABLE _PPE-AT             \ where the next table entry goes
VARIABLE _PPE-TEXT           \ where the next string goes, as an offset

VARIABLE _PPE-TABLE

\ The bytes of the string at OFFSET in a builder's ENTRY; 0 for none.
: _PPE-FIELD-BYTES  ( entry offset -- u )
    DUP 0< IF 2DROP 0 EXIT THEN + 8 + @ ;

\ Builder _PPE-B's entry INDEX of table _PPE-TABLE.
: _PPE-NTH  ( index -- entry )
    _PPE-TABLE @ _PPE-B @ _PPB-TABLE _PPE-TABLE @ _PPOL-ENTRY-SIZE RTAB-NTH ;

\ The bytes the builder's strings take.
: _PPE-STRING-BYTES  ( -- u )
    _PPE-B @ _PPB-PRINCIPAL + 8 + @
    _PPOL-TABLES 0 DO
        I _PPE-TABLE !
        I _PPE-B @ _PPB-TABLE RTAB-COUNT@ 0 ?DO
            _PPOL-STRING-FIELDS 0 DO
                J _PPE-NTH _PPE-TABLE @ I _PPOL-FIELD _PPE-FIELD-BYTES +
            LOOP
        LOOP
    LOOP ;

\ Copies the string FIELD borrows into the string area and makes FIELD
\ name it there; an empty one names none, offset 0.
: _PPE-STRING  ( field -- )
    DUP 8 + @ 0= IF 0 SWAP ! EXIT THEN
    DUP @ OVER 8 + @                         ( field a u )
    _PPE-STRINGS @ _PPE-TEXT @ + SWAP DUP >R MOVE
    _PPE-TEXT @ SWAP !
    R> _PPE-TEXT +! ;

\ Encodes the builder into an allocated record and checks it.  The
\ builder keeps its entries; free it with PPB-FREE.
: PPB-BUILD  ( builder -- record size status )
    DUP _PPE-B !
    _PPB-STATUS + @ ?DUP IF 0 0 ROT EXIT THEN
    PPOL-HEADER-SIZE
    _PPOL-TABLES 0 DO
        I _PPE-B @ _PPB-TABLE RTAB-COUNT@ I _PPOL-ENTRY-SIZE * +
    LOOP
    _PPE-STRING-BYTES + DUP _PPE-SIZE !
    ALLOCATE IF DROP 0 0 PPOL-S-NOMEM EXIT THEN
    DUP _PPE-RECORD !
    _PPE-SIZE @ 0 FILL
    PPOL-MAGIC _PPE-RECORD @ _PPH-MAGIC + !
    PPOL-FORMAT _PPE-RECORD @ _PPH-FORMAT + !
    _PPE-SIZE @ _PPE-RECORD @ _PPH-SIZE + !
    _PPE-STRING-BYTES _PPE-RECORD @ _PPH-STRINGS + !
    _PPE-RECORD @ _PPE-SIZE @ + _PPE-RECORD @ _PPH-STRINGS + @ -
        _PPE-STRINGS !
    0 _PPE-TEXT !
    _PPE-RECORD @ PPOL-HEADER-SIZE + _PPE-AT !
    _PPOL-TABLES 0 DO
        I _PPE-TABLE !
        I _PPE-B @ _PPB-TABLE RTAB-COUNT@
            DUP _PPE-RECORD @ _PPH-COUNTS + I 8 * + !
        0 ?DO
            I _PPE-NTH _PPE-AT @ _PPE-TABLE @ _PPOL-ENTRY-SIZE MOVE
            _PPOL-STRING-FIELDS 0 DO
                _PPE-TABLE @ I _PPOL-FIELD DUP 0< IF
                    DROP
                ELSE
                    _PPE-AT @ + _PPE-STRING
                THEN
            LOOP
            _PPE-TABLE @ _PPOL-ENTRY-SIZE _PPE-AT +!
        LOOP
    LOOP
    _PPE-B @ _PPB-PRINCIPAL + 8 + @ IF
        _PPE-B @ _PPB-PRINCIPAL + _PPE-RECORD @ _PPH-PRINCIPAL + 16 MOVE
        _PPE-RECORD @ _PPH-PRINCIPAL + _PPE-STRING
    THEN
    _PPE-RECORD @ _PPE-SIZE @ PPOL-VALID? 0= IF
        _PPE-RECORD @ FREE 0 0 PPOL-S-INVALID EXIT
    THEN
    _PPE-RECORD @ _PPE-SIZE @ PPOL-S-OK ;
