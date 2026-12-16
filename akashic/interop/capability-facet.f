\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  capability-facet.f - Exact attenuated operation selections
\ =====================================================================
\  A capability facet is a value description of which operation on which
\  activation-local target may be named.  It carries no handler pointer,
\  grant, or invocation authority.  Authority remains a separate owner-side
\  decision and every selected operation is bound to target generation and
\  an exact declared effect set.
\
\  An entry may also carry a scope (ABI 4): terms, each saying that every
\  resource the operand at its key names lies within one of the term's
\  resolved bindings, a place by its name or a resource by its identity,
\  and naming the operand keys that carry a bound resource's exact state.
\  The terms lie in a span of the facet's scope area, after its entries,
\  so the facet stays one pointer-free allocation a run copies whole.  A
\  compiler writes spans with a scope writer (CFSW-*), and one matcher
\  serves every caller: CFENTRY-SCOPE-ALLOWS? checks a request's
\  operands against an entry's scope, CFENTRY-SCOPE-FILL writes the
\  operands a scope determines, and CFENTRY-SCOPE-SCHEMA gives the schema
\  a call's arguments are read with once those are left to the fill.
\  CFACET-STATE-ADVANCE moves a run's frozen view of a bound resource to
\  the exact state its own committed change produced.
\  docs/interop/capability-facet.md is the format.
\ =====================================================================

PROVIDED akashic-interop-facet

REQUIRE capability.f
REQUIRE resource.f
REQUIRE qualified-locator.f
REQUIRE ../runtime/identity.f
REQUIRE ../runtime/resource-ref.f
REQUIRE ../text/utf8.f

0 CONSTANT CFACET-S-OK
1 CONSTANT CFACET-S-INVALID
2 CONSTANT CFACET-S-FULL
3 CONSTANT CFACET-S-DUPLICATE

1  CONSTANT CFENTRY-F-VISIBLE
2  CONSTANT CFENTRY-F-INVOKE
4  CONSTANT CFENTRY-F-AUTO-OBSERVE
8  CONSTANT CFENTRY-F-REVIEW-COMMIT
16 CONSTANT CFENTRY-F-DISCLOSE-RESULT
\ A change that commits within a permission the person approved, so a
\ call needs no review of its own.  It marks an entry that commits after
\ review, and its effects change something and are neither destructive
\ nor external.  Desk's compile of a Practice script's run, under the
\ script's standing permission, alone sets it.
32 CONSTANT CFENTRY-F-APPROVED
CFENTRY-F-VISIBLE CFENTRY-F-INVOKE OR CFENTRY-F-AUTO-OBSERVE OR
CFENTRY-F-REVIEW-COMMIT OR CFENTRY-F-DISCLOSE-RESULT OR
CFENTRY-F-APPROVED OR CONSTANT CFENTRY-FLAGS-MASK

64 CONSTANT CFENTRY-OP-ID-MAX

\ One entry is pointer-free and activation-local: target numeric handles are
\ never persisted as durable Practice identity.  Its scope is a span of the
\ facet's scope area, by offset and length, or 0 0 for none.
  0 CONSTANT _CFE-TARGET-ID
  8 CONSTANT _CFE-TARGET-GEN
 16 CONSTANT _CFE-EFFECTS
 24 CONSTANT _CFE-FLAGS
 32 CONSTANT _CFE-MAX-RESULT
 40 CONSTANT _CFE-OP-U
 48 CONSTANT _CFE-OP
112 CONSTANT _CFE-SCOPE-AT
120 CONSTANT _CFE-SCOPE-U
128 CONSTANT CFENTRY-SIZE

: CFENTRY.TARGET-ID   ( entry -- a ) _CFE-TARGET-ID + ;
: CFENTRY.TARGET-GEN  ( entry -- a ) _CFE-TARGET-GEN + ;
: CFENTRY.EFFECTS     ( entry -- a ) _CFE-EFFECTS + ;
: CFENTRY.FLAGS       ( entry -- a ) _CFE-FLAGS + ;
: CFENTRY.MAX-RESULT  ( entry -- a ) _CFE-MAX-RESULT + ;
: CFENTRY.OP-U        ( entry -- a ) _CFE-OP-U + ;
: CFENTRY.OP          ( entry -- a ) _CFE-OP + ;
: CFENTRY.SCOPE-AT    ( entry -- a ) _CFE-SCOPE-AT + ;
: CFENTRY.SCOPE-U     ( entry -- a ) _CFE-SCOPE-U + ;

: CFENTRY-OP@  ( entry -- addr len )
    DUP CFENTRY.OP SWAP CFENTRY.OP-U @ ;

VARIABLE _CFEV-ENTRY

: CFENTRY-VALID?  ( entry -- flag )
    DUP 0= IF DROP 0 EXIT THEN _CFEV-ENTRY !
    _CFEV-ENTRY @ CFENTRY.TARGET-ID @ 0> 0= IF 0 EXIT THEN
    _CFEV-ENTRY @ CFENTRY.TARGET-GEN @ 0> 0= IF 0 EXIT THEN
    _CFEV-ENTRY @ CFENTRY.EFFECTS @ DUP 0< IF DROP 0 EXIT THEN
    CAP-E-OBSERVE CAP-E-NAVIGATE OR CAP-E-MUTATE OR CAP-E-PERSIST OR
        CAP-E-DESTRUCTIVE OR CAP-E-EXTERNAL OR INVERT AND IF 0 EXIT THEN
    _CFEV-ENTRY @ CFENTRY.FLAGS @ DUP 0< IF DROP 0 EXIT THEN
    CFENTRY-FLAGS-MASK INVERT AND IF 0 EXIT THEN
    _CFEV-ENTRY @ CFENTRY.MAX-RESULT @ 0< IF 0 EXIT THEN
    _CFEV-ENTRY @ CFENTRY.OP-U @ DUP 0> SWAP CFENTRY-OP-ID-MAX <= AND
        0= IF 0 EXIT THEN
    _CFEV-ENTRY @ CFENTRY-OP@ UTF8-VALID? ;

1413695043 CONSTANT CFACET-MAGIC       \ "CFCT"
4          CONSTANT CFACET-ABI-VERSION

  0 CONSTANT _CFT-MAGIC
  8 CONSTANT _CFT-ABI
 16 CONSTANT _CFT-SIZE
 24 CONSTANT _CFT-ID                 \ RID-SIZE bytes
 56 CONSTANT _CFT-PRACTICE-ID        \ RID-SIZE bytes
 88 CONSTANT _CFT-EPOCH
 96 CONSTANT _CFT-CONTEXT-ID
104 CONSTANT _CFT-CONTEXT-GEN
112 CONSTANT _CFT-REVISION
120 CONSTANT _CFT-COUNT
128 CONSTANT _CFT-FLAGS
136 CONSTANT _CFT-SCOPE-U            \ the scope area's bytes
144 CONSTANT _CFT-ENTRIES
_CFT-ENTRIES CONSTANT CFACET-HEADER-SIZE

: CFACET.MAGIC    ( facet -- a ) _CFT-MAGIC + ;
: CFACET.ABI      ( facet -- a ) _CFT-ABI + ;
: CFACET.SIZE     ( facet -- a ) _CFT-SIZE + ;
: CFACET.ID       ( facet -- id ) _CFT-ID + ;
: CFACET.PRACTICE-ID ( facet -- id ) _CFT-PRACTICE-ID + ;
: CFACET.EPOCH    ( facet -- a ) _CFT-EPOCH + ;
: CFACET.CONTEXT-ID ( facet -- a ) _CFT-CONTEXT-ID + ;
: CFACET.CONTEXT-GEN ( facet -- a ) _CFT-CONTEXT-GEN + ;
: CFACET.REVISION ( facet -- a ) _CFT-REVISION + ;
: CFACET.COUNT    ( facet -- a ) _CFT-COUNT + ;
: CFACET.FLAGS    ( facet -- a ) _CFT-FLAGS + ;
: CFACET.SCOPE-U  ( facet -- a ) _CFT-SCOPE-U + ;
: CFACET.ENTRIES  ( facet -- a ) _CFT-ENTRIES + ;

\ A facet holds the entries its compiler adds, so it is made with room for
\ exactly those and the scope area their scopes take: its size follows its
\ capacity and its scopes, and memory bounds it.
: CFACET-SCOPED-BYTES  ( capacity scope-u -- u )
    SWAP CFENTRY-SIZE * + CFACET-HEADER-SIZE + ;
: CFACET-BYTES  ( capacity -- u ) 0 CFACET-SCOPED-BYTES ;
: CFACET-SIZE@  ( facet -- u ) CFACET.SIZE @ ;
: CFACET-CAPACITY  ( facet -- n )
    DUP CFACET.SIZE @ CFACET-HEADER-SIZE - SWAP CFACET.SCOPE-U @ -
    CFENTRY-SIZE / ;
\ Where the scope area starts: after the room for every entry.
: CFACET-SCOPE  ( facet -- a )
    DUP CFACET-CAPACITY CFENTRY-SIZE * SWAP CFACET.ENTRIES + ;

\ Makes FACET, CFACET-SCOPED-BYTES of CAPACITY and SCOPE-U bytes, an empty
\ facet whose scope area holds SCOPE-U bytes, zero until its compiler
\ writes them.
: CFACET-SCOPED-INIT  ( capacity scope-u facet -- )
    >R TUCK CFACET-SCOPED-BYTES                  ( scope-u bytes )
    R@ OVER 0 FILL
    CFACET-MAGIC R@ CFACET.MAGIC !
    CFACET-ABI-VERSION R@ CFACET.ABI !
    R@ CFACET.SIZE ! R> CFACET.SCOPE-U ! ;

\ Makes FACET, CFACET-BYTES of CAPACITY bytes, an empty facet without
\ scopes.
: CFACET-INIT  ( capacity facet -- ) 0 SWAP CFACET-SCOPED-INIT ;

: CFACET-NTH  ( index facet -- entry | 0 )
    >R DUP 0< OVER R@ CFACET.COUNT @ >= OR IF
        DROP R> DROP 0 EXIT
    THEN
    CFENTRY-SIZE * R> CFACET.ENTRIES + ;

\ =====================================================================
\  Scope spans
\ =====================================================================
\  A span is cells and padded bytes: the count of its terms, then each
\  term: its key's, revision key's and digest key's lengths and the count
\  of its values, the three strings, each padded to a cell, and the
\  values.  A value is its kind, a place or a resource; its label's and
\  name's lengths; for a resource its domain revision and digest kind,
\  its identity and its digest, which a place leaves zero; then its name
\  (a place's, or a resource's owner) and its label, each padded.

1 CONSTANT CFSCOPE-K-PLACE
2 CONSTANT CFSCOPE-K-RESOURCE

 0 CONSTANT _CFS-T-KEY-U
 8 CONSTANT _CFS-T-REV-U
16 CONSTANT _CFS-T-DIG-U
24 CONSTANT _CFS-T-N
32 CONSTANT _CFS-T-HEAD

 0 CONSTANT _CFS-V-KIND
 8 CONSTANT _CFS-V-LABEL-U
16 CONSTANT _CFS-V-NAME-U
24 CONSTANT _CFS-V-REVISION
32 CONSTANT _CFS-V-DIGEST-KIND
40 CONSTANT _CFS-V-RID
72 CONSTANT _CFS-V-DIGEST
104 CONSTANT _CFS-V-HEAD

\ The longest string a span holds: a key, a name or a label.
65535 CONSTANT CFSCOPE-STRING-MAX

: _CFS-PAD  ( u -- u' ) 7 + -8 AND ;

\ A term's strings and values.
: _CFS-T-KEY$  ( term -- a u ) DUP _CFS-T-HEAD + SWAP _CFS-T-KEY-U + @ ;
: _CFS-T-REV$  ( term -- a u )
    DUP _CFS-T-KEY$ _CFS-PAD + SWAP _CFS-T-REV-U + @ ;
: _CFS-T-DIG$  ( term -- a u )
    DUP _CFS-T-REV$ _CFS-PAD + SWAP _CFS-T-DIG-U + @ ;
: _CFS-T-VALUES  ( term -- value ) _CFS-T-DIG$ _CFS-PAD + ;
: _CFS-T-N@  ( term -- n ) _CFS-T-N + @ ;

\ A value's fields.
: _CFS-V-KIND@  ( value -- kind ) _CFS-V-KIND + @ ;
: _CFS-V-NAME$  ( value -- a u ) DUP _CFS-V-HEAD + SWAP _CFS-V-NAME-U + @ ;
: _CFS-V-LABEL$  ( value -- a u )
    DUP _CFS-V-NAME$ _CFS-PAD + SWAP _CFS-V-LABEL-U + @ ;
: _CFS-V-NEXT  ( value -- value' ) _CFS-V-LABEL$ _CFS-PAD + ;
: _CFS-V-REVISION@  ( value -- n ) _CFS-V-REVISION + @ ;
: _CFS-RID  ( value -- rid ) _CFS-V-RID + ;
: _CFS-DIGEST  ( value -- digest ) _CFS-V-DIGEST + ;

\ The term after TERM.
: _CFS-T-NEXT  ( term -- term' )
    DUP _CFS-T-VALUES SWAP _CFS-T-N@ 0 ?DO _CFS-V-NEXT LOOP ;

\ Checking a span: a cursor walks it and never reads past its end.
VARIABLE _CFSV-AT
VARIABLE _CFSV-END

\ Whether U more bytes lie in the span at the cursor.
: _CFSV-ROOM?  ( u -- flag ) _CFSV-AT @ + _CFSV-END @ > 0= ;

\ Whether a string of U bytes at the cursor fits and is UTF-8 text, at
\ least MIN bytes long; the cursor then passes it, padded.
: _CFSV-STR?  ( u min -- flag )
    OVER > IF DROP 0 EXIT THEN
    DUP CFSCOPE-STRING-MAX > IF DROP 0 EXIT THEN
    DUP _CFS-PAD _CFSV-ROOM? 0= IF DROP 0 EXIT THEN
    _CFSV-AT @ OVER UTF8-VALID? 0= IF DROP 0 EXIT THEN
    _CFS-PAD _CFSV-AT +! -1 ;

: _CFSV-VALUE?  ( -- flag )
    _CFS-V-HEAD _CFSV-ROOM? 0= IF 0 EXIT THEN
    _CFSV-AT @ >R
    R@ _CFS-V-KIND@ DUP CFSCOPE-K-PLACE <> SWAP CFSCOPE-K-RESOURCE <> AND IF
        R> DROP 0 EXIT
    THEN
    _CFS-V-HEAD _CFSV-AT +!
    R@ _CFS-V-NAME-U + @ 1 _CFSV-STR? 0= IF R> DROP 0 EXIT THEN
    R> _CFS-V-LABEL-U + @ 0 _CFSV-STR? ;

: _CFSV-TERM?  ( -- flag )
    _CFS-T-HEAD _CFSV-ROOM? 0= IF 0 EXIT THEN
    _CFSV-AT @ >R
    R@ _CFS-T-N@ 1 < IF R> DROP 0 EXIT THEN
    _CFS-T-HEAD _CFSV-AT +!
    R@ _CFS-T-KEY-U + @ 1 _CFSV-STR? 0= IF R> DROP 0 EXIT THEN
    R@ _CFS-T-REV-U + @ 0 _CFSV-STR? 0= IF R> DROP 0 EXIT THEN
    R@ _CFS-T-DIG-U + @ 0 _CFSV-STR? 0= IF R> DROP 0 EXIT THEN
    R> _CFS-T-N@ 0 ?DO _CFSV-VALUE? 0= IF 0 UNLOOP EXIT THEN LOOP
    -1 ;

\ Whether the U bytes at A are a span: at least one term, each whole, and
\ nothing after the last.
: CFSCOPE-SPAN-VALID?  ( a u -- flag )
    OVER + _CFSV-END ! _CFSV-AT !
    8 _CFSV-ROOM? 0= IF 0 EXIT THEN
    _CFSV-AT @ @ DUP 1 < IF DROP 0 EXIT THEN
    8 _CFSV-AT +!
    0 ?DO _CFSV-TERM? 0= IF 0 UNLOOP EXIT THEN LOOP
    _CFSV-AT @ _CFSV-END @ = ;

\ The span of ENTRY's scope in FACET: its first term and its count, or
\ 0 0 for an entry without a scope.
: CFENTRY-SCOPE  ( entry facet -- term n )
    OVER CFENTRY.SCOPE-U @ 0= IF 2DROP 0 0 EXIT THEN
    CFACET-SCOPE SWAP CFENTRY.SCOPE-AT @ + DUP 8 + SWAP @ ;

VARIABLE _CFV-FACET
VARIABLE _CFV-ENTRY

\ Whether entry ENTRY's scope span lies in the facet's scope area, on a
\ cell, and is a span; or is none.
: _CFV-SCOPE?  ( entry -- flag )
    DUP _CFV-ENTRY ! CFENTRY.SCOPE-U @ DUP 0= IF
        DROP _CFV-ENTRY @ CFENTRY.SCOPE-AT @ 0= EXIT
    THEN
    DUP 0< IF DROP 0 EXIT THEN
    _CFV-ENTRY @ CFENTRY.SCOPE-AT @ DUP 0< OVER 7 AND OR IF 2DROP 0 EXIT THEN
    2DUP + _CFV-FACET @ CFACET.SCOPE-U @ > IF 2DROP 0 EXIT THEN
    _CFV-FACET @ CFACET-SCOPE + SWAP CFSCOPE-SPAN-VALID? ;

: CFACET-VALID?  ( facet -- flag )
    DUP 0= IF DROP 0 EXIT THEN _CFV-FACET !
    _CFV-FACET @ CFACET.MAGIC @ CFACET-MAGIC <> IF 0 EXIT THEN
    _CFV-FACET @ CFACET.ABI @ CFACET-ABI-VERSION <> IF 0 EXIT THEN
    _CFV-FACET @ CFACET.SCOPE-U @ DUP 0< SWAP 7 AND OR IF 0 EXIT THEN
    _CFV-FACET @ CFACET.SIZE @ CFACET-HEADER-SIZE -
        _CFV-FACET @ CFACET.SCOPE-U @ - DUP 0< IF DROP 0 EXIT THEN
    CFENTRY-SIZE MOD IF 0 EXIT THEN
    _CFV-FACET @ CFACET.ID RID-PRESENT? 0= IF 0 EXIT THEN
    _CFV-FACET @ CFACET.PRACTICE-ID RID-PRESENT? 0= IF 0 EXIT THEN
    _CFV-FACET @ CFACET.EPOCH @ 0> 0= IF 0 EXIT THEN
    _CFV-FACET @ CFACET.CONTEXT-ID @ 0> 0= IF 0 EXIT THEN
    _CFV-FACET @ CFACET.CONTEXT-GEN @ 0> 0= IF 0 EXIT THEN
    _CFV-FACET @ CFACET.REVISION @ 0> 0= IF 0 EXIT THEN
    _CFV-FACET @ CFACET.COUNT @ DUP 0< IF DROP 0 EXIT THEN
    _CFV-FACET @ CFACET-CAPACITY > IF 0 EXIT THEN
    _CFV-FACET @ CFACET.FLAGS @ IF 0 EXIT THEN
    _CFV-FACET @ CFACET.COUNT @ 0 ?DO
        I _CFV-FACET @ CFACET-NTH DUP CFENTRY-VALID? 0= IF
            DROP 0 UNLOOP EXIT
        THEN
        _CFV-SCOPE? 0= IF 0 UNLOOP EXIT THEN
    LOOP
    -1 ;

VARIABLE _CFF-ID
VARIABLE _CFF-GEN
VARIABLE _CFF-A
VARIABLE _CFF-U
VARIABLE _CFF-FACET
VARIABLE _CFF-ENTRY

: CFACET-FIND  ( target-id target-generation op-a op-u facet -- entry | 0 )
    _CFF-FACET ! _CFF-U ! _CFF-A ! _CFF-GEN ! _CFF-ID !
    _CFF-FACET @ CFACET-VALID? 0= IF 0 EXIT THEN
    _CFF-FACET @ CFACET.COUNT @ 0 ?DO
        I _CFF-FACET @ CFACET-NTH DUP _CFF-ENTRY ! DROP
        _CFF-ENTRY @ CFENTRY.TARGET-ID @ _CFF-ID @ =
        _CFF-ENTRY @ CFENTRY.TARGET-GEN @ _CFF-GEN @ = AND
        _CFF-ENTRY @ CFENTRY-OP@
            _CFF-A @ _CFF-U @ STR-STR= AND IF
            _CFF-ENTRY @ UNLOOP EXIT
        THEN
    LOOP
    0 ;

VARIABLE _CFA-ID
VARIABLE _CFA-GEN
VARIABLE _CFA-EFFECTS
VARIABLE _CFA-FLAGS
VARIABLE _CFA-MAX-RESULT
VARIABLE _CFA-A
VARIABLE _CFA-U
VARIABLE _CFA-FACET
VARIABLE _CFA-ENTRY

: CFACET-ADD
  ( target-id target-generation effects flags max-result op-a op-u facet -- status )
    _CFA-FACET ! _CFA-U ! _CFA-A ! _CFA-MAX-RESULT !
    _CFA-FLAGS ! _CFA-EFFECTS !
    _CFA-GEN ! _CFA-ID !
    _CFA-FACET @ CFACET-VALID? 0= IF CFACET-S-INVALID EXIT THEN
    _CFA-ID @ 0> 0= _CFA-GEN @ 0> 0= OR IF CFACET-S-INVALID EXIT THEN
    _CFA-U @ DUP 0> SWAP CFENTRY-OP-ID-MAX <= AND 0= IF
        CFACET-S-INVALID EXIT
    THEN
    _CFA-A @ _CFA-U @ UTF8-VALID? 0= IF CFACET-S-INVALID EXIT THEN
    _CFA-EFFECTS @ DUP 0< IF DROP CFACET-S-INVALID EXIT THEN
    CAP-E-OBSERVE CAP-E-NAVIGATE OR CAP-E-MUTATE OR CAP-E-PERSIST OR
    CAP-E-DESTRUCTIVE OR CAP-E-EXTERNAL OR INVERT AND IF
        CFACET-S-INVALID EXIT
    THEN
    _CFA-FLAGS @ DUP 0< IF DROP CFACET-S-INVALID EXIT THEN
    CFENTRY-FLAGS-MASK INVERT AND IF CFACET-S-INVALID EXIT THEN
    _CFA-MAX-RESULT @ 0< IF CFACET-S-INVALID EXIT THEN
    _CFA-FLAGS @ CFENTRY-F-AUTO-OBSERVE AND IF
        _CFA-EFFECTS @ CAP-E-OBSERVE <> IF CFACET-S-INVALID EXIT THEN
        _CFA-FLAGS @ CFENTRY-F-REVIEW-COMMIT AND IF
            CFACET-S-INVALID EXIT
        THEN
    THEN
    _CFA-FLAGS @ CFENTRY-F-APPROVED AND IF
        _CFA-FLAGS @ CFENTRY-F-REVIEW-COMMIT AND 0= IF CFACET-S-INVALID EXIT THEN
        _CFA-EFFECTS @ CAP-E-NAVIGATE CAP-E-MUTATE OR CAP-E-PERSIST OR AND 0= IF
            CFACET-S-INVALID EXIT
        THEN
        _CFA-EFFECTS @ CAP-E-DESTRUCTIVE CAP-E-EXTERNAL OR AND IF
            CFACET-S-INVALID EXIT
        THEN
    THEN
    _CFA-ID @ _CFA-GEN @ _CFA-A @ _CFA-U @ _CFA-FACET @ CFACET-FIND
        IF CFACET-S-DUPLICATE EXIT THEN
    _CFA-FACET @ CFACET.COUNT @ _CFA-FACET @ CFACET-CAPACITY >= IF
        CFACET-S-FULL EXIT
    THEN
    _CFA-FACET @ CFACET.COUNT @ CFENTRY-SIZE *
        _CFA-FACET @ CFACET.ENTRIES + DUP _CFA-ENTRY !
    CFENTRY-SIZE 0 FILL
    _CFA-ID @ _CFA-ENTRY @ CFENTRY.TARGET-ID !
    _CFA-GEN @ _CFA-ENTRY @ CFENTRY.TARGET-GEN !
    _CFA-EFFECTS @ _CFA-ENTRY @ CFENTRY.EFFECTS !
    _CFA-FLAGS @ _CFA-ENTRY @ CFENTRY.FLAGS !
    _CFA-MAX-RESULT @ _CFA-ENTRY @ CFENTRY.MAX-RESULT !
    _CFA-U @ _CFA-ENTRY @ CFENTRY.OP-U !
    _CFA-A @ _CFA-ENTRY @ CFENTRY.OP _CFA-U @ MOVE
    1 _CFA-FACET @ CFACET.COUNT +!
    CFACET-S-OK ;

VARIABLE _CFC-ID
VARIABLE _CFC-GEN
VARIABLE _CFC-CAP
VARIABLE _CFC-FACET

: CFACET-CAP-FIND  ( target-id target-generation cap facet -- entry | 0 )
    _CFC-FACET ! _CFC-CAP ! _CFC-GEN ! _CFC-ID !
    _CFC-ID @ _CFC-GEN @ _CFC-CAP @ CAP-ID _CFC-FACET @ CFACET-FIND
    DUP IF
        DUP CFENTRY.EFFECTS @ _CFC-CAP @ CAP.EFFECTS @ <> IF DROP 0 THEN
    THEN ;

VARIABLE _CFEA-EFFECTS
VARIABLE _CFEA-FLAGS
VARIABLE _CFEA-ENTRY

: CFENTRY-ALLOWS?  ( effects required-flags entry -- flag )
    _CFEA-ENTRY ! _CFEA-FLAGS ! _CFEA-EFFECTS !
    _CFEA-ENTRY @ CFENTRY-VALID? 0= IF 0 EXIT THEN
    _CFEA-EFFECTS @ _CFEA-ENTRY @ CFENTRY.EFFECTS @ AND
        _CFEA-EFFECTS @ =
    _CFEA-FLAGS @ _CFEA-ENTRY @ CFENTRY.FLAGS @ AND
        _CFEA-FLAGS @ = AND ;

\ The words a scoped operation's description adds before the labels of
\ the bindings its scope lies within, which a person or a model reads:
\ "DESCRIPTION Within the Practice's bindings: Drafts, Published."
: CFENTRY-WITHIN$  ( -- a u ) S"  Within the Practice's bindings: " ;

\ Each distinct label of the bindings ENTRY's scope in FACET lies
\ within, in order: XT ( label-a label-u -- ) takes each.
VARIABLE _CFL-XT  ( holds: xt( label-a label-u -- ) )
VARIABLE _CFL-FIRST
VARIABLE _CFL-N
VARIABLE _CFL-V

\ Whether a value of the scope before value _CFL-V holds its label.
: _CFL-SEEN?  ( -- flag )
    _CFL-FIRST @ _CFL-N @ 0 ?DO
        DUP _CFS-T-VALUES OVER _CFS-T-N@ 0 ?DO
            DUP _CFL-V @ = IF 2DROP 0 UNLOOP UNLOOP EXIT THEN
            DUP _CFS-V-LABEL$ _CFL-V @ _CFS-V-LABEL$ STR-STR= IF
                2DROP -1 UNLOOP UNLOOP EXIT
            THEN
            _CFS-V-NEXT
        LOOP
        DROP _CFS-T-NEXT
    LOOP
    DROP 0 ;

: CFENTRY-SCOPE-LABELS  ( xt entry facet -- )
    CFENTRY-SCOPE DUP 0= IF 2DROP DROP EXIT THEN
    _CFL-N ! DUP _CFL-FIRST ! SWAP _CFL-XT !
    _CFL-N @ 0 ?DO
        DUP _CFS-T-VALUES OVER _CFS-T-N@ 0 ?DO
            DUP _CFL-V ! _CFL-SEEN? 0= IF
                _CFL-V @ _CFS-V-LABEL$ DUP IF _CFL-XT @ EXECUTE ELSE 2DROP THEN
            THEN
            _CFS-V-NEXT
        LOOP
        DROP _CFS-T-NEXT
    LOOP
    DROP ;

\ =====================================================================
\  Writing scopes
\ =====================================================================
\  A compiler writes each entry's span with a writer, which grows as it
\  writes, then makes the facet with room for the writer's bytes
\  (CFACET-SCOPED-INIT), copies them into its scope area and gives each
\  entry it adds its span (CFENTRY.SCOPE-AT, CFENTRY.SCOPE-U).  A term
\  that ends with no value is dropped by its writer's caller, and a span
\  likewise.  Offsets, not addresses, name what the writer holds, since
\  its buffer moves as it grows.

 0 CONSTANT _CFSW-BUF
 8 CONSTANT _CFSW-USED
16 CONSTANT _CFSW-CAP
24 CONSTANT _CFSW-STATUS
32 CONSTANT _CFSW-SPAN
40 CONSTANT _CFSW-TERM
48 CONSTANT CFSW-SIZE

: CFSW-INIT  ( writer -- ) CFSW-SIZE 0 FILL ;
: CFSW-FREE  ( writer -- ) DUP _CFSW-BUF + @ ?DUP IF FREE THEN CFSW-INIT ;
\ CFACET-S-OK, or CFACET-S-FULL once memory refused the writer room.
: CFSW-STATUS  ( writer -- status ) _CFSW-STATUS + @ ;
\ The bytes written.
: CFSW-BYTES  ( writer -- a u ) DUP _CFSW-BUF + @ SWAP _CFSW-USED + @ ;

VARIABLE _CFSW-W

: _CFSW@  ( offset -- a ) _CFSW-W @ _CFSW-BUF + @ + ;

\ U more bytes at the end of the writer, zero, and their offset; or -1
\ when memory refused them.
: _CFSW-ROOM  ( u -- offset | -1 )
    _CFSW-W @ _CFSW-STATUS + @ IF DROP -1 EXIT THEN
    _CFSW-W @ _CFSW-USED + @ OVER + _CFSW-W @ _CFSW-CAP + @ > IF
        _CFSW-W @ _CFSW-USED + @ OVER + _CFSW-W @ _CFSW-CAP + @ 2* MAX 256 MAX
        DUP ALLOCATE IF
            2DROP DROP CFACET-S-FULL _CFSW-W @ _CFSW-STATUS + ! -1 EXIT
        THEN                                         ( u cap new )
        _CFSW-W @ _CFSW-BUF + @ ?DUP IF
            OVER _CFSW-W @ _CFSW-USED + @ MOVE _CFSW-W @ _CFSW-BUF + @ FREE
        THEN
        _CFSW-W @ _CFSW-BUF + ! _CFSW-W @ _CFSW-CAP + !
    THEN
    _CFSW-W @ _CFSW-USED + @ TUCK _CFSW@ OVER 0 FILL
    _CFSW-W @ _CFSW-USED + +! ;

\ Writes the string A U, padded to a cell.
: _CFSW-STR  ( a u -- )
    DUP _CFS-PAD _CFSW-ROOM DUP 0< IF DROP 2DROP EXIT THEN
    _CFSW@ SWAP MOVE ;

\ Starts a span.
: CFSW-SPAN-BEGIN  ( writer -- )
    DUP _CFSW-W ! _CFSW-USED + @ _CFSW-W @ _CFSW-SPAN + !
    8 _CFSW-ROOM DROP ;

VARIABLE _CFSW-T              \ the offset of the term or value written

\ Starts a term of the span: every resource the operand at KEY names lies
\ within one of the values that follow; REVISION and DIGEST are the keys
\ of the operands that carry a bound resource's exact state, each 0 0
\ for none.
: CFSW-TERM-BEGIN  ( key-a key-u rev-a rev-u dig-a dig-u writer -- )
    _CFSW-W !
    _CFS-T-HEAD _CFSW-ROOM DUP 0< IF DROP 2DROP 2DROP 2DROP EXIT THEN
    DUP _CFSW-W @ _CFSW-TERM + ! _CFSW-T !
    DUP _CFSW-T @ _CFSW@ _CFS-T-DIG-U + ! 2>R
    DUP _CFSW-T @ _CFSW@ _CFS-T-REV-U + ! 2>R
    DUP _CFSW-T @ _CFSW@ _CFS-T-KEY-U + !
    _CFSW-STR 2R> _CFSW-STR 2R> _CFSW-STR
    1 _CFSW-W @ _CFSW-SPAN + @ _CFSW@ +! ;

\ A value of the term: its head, then NAME and LABEL; its head's offset
\ in _CFSW-T, or -1.
: _CFSW-VALUE  ( kind name-a name-u label-a label-u -- )
    _CFS-V-HEAD _CFSW-ROOM DUP _CFSW-T ! 0< IF 2DROP 2DROP DROP EXIT THEN
    DUP _CFSW-T @ _CFSW@ _CFS-V-LABEL-U + ! 2>R
    DUP _CFSW-T @ _CFSW@ _CFS-V-NAME-U + !
    ROT _CFSW-T @ _CFSW@ _CFS-V-KIND + !
    _CFSW-STR 2R> _CFSW-STR
    1 _CFSW-W @ _CFSW-TERM + @ _CFSW@ _CFS-T-N + +! ;

\ Adds to the term the place NAME names, which a person reads as LABEL.
: CFSW-PLACE+  ( name-a name-u label-a label-u writer -- )
    _CFSW-W ! >R >R CFSCOPE-K-PLACE ROT ROT R> R> _CFSW-VALUE ;

VARIABLE _CFSW-L

\ Adds to the term the resource LOCATOR names, a valid qualified locator,
\ which a person reads as LABEL: its owner, identity and, for an exact
\ locator, its domain revision and digest.
: CFSW-RESOURCE+  ( locator label-a label-u writer -- )
    _CFSW-W ! ROT DUP _CFSW-L ! QLOC-OWNER$ 2SWAP
    2>R 2>R CFSCOPE-K-RESOURCE 2R> 2R> _CFSW-VALUE
    _CFSW-T @ 0< IF EXIT THEN
    _CFSW-T @ _CFSW@ >R
    _CFSW-L @ QLOC.REF RREF.ID R@ _CFS-RID RID-COPY
    _CFSW-L @ QLOC.MODE @ QLOC-M-EXACT-DOMAIN = IF
        _CFSW-L @ QLOC.DOMAIN-REVISION @ R@ _CFS-V-REVISION + !
        _CFSW-L @ QLOC.DIGEST-KIND @ R@ _CFS-V-DIGEST-KIND + !
        _CFSW-L @ QLOC.STATE-DIGEST R@ _CFS-DIGEST SHA3-256-LEN MOVE
    THEN
    R> DROP ;

\ How many values the term being written holds.
: CFSW-TERM-N  ( writer -- n ) DUP _CFSW-W ! _CFSW-TERM + @ _CFSW@ _CFS-T-N + @ ;

\ Drops the term being written, which holds no value.
: CFSW-TERM-DROP  ( writer -- )
    DUP _CFSW-W ! DUP _CFSW-TERM + @ SWAP _CFSW-USED + !
    -1 _CFSW-W @ _CFSW-SPAN + @ _CFSW@ +! ;

\ Ends the span: its offset among the writer's bytes and its length.
: CFSW-SPAN-END  ( writer -- at u )
    DUP _CFSW-SPAN + @ SWAP _CFSW-USED + @ OVER - ;

\ Drops the span being written.
: CFSW-SPAN-DROP  ( writer -- ) DUP _CFSW-SPAN + @ SWAP _CFSW-USED + ! ;

\ =====================================================================
\  The matcher
\ =====================================================================
\  One definition for every caller: the Agent's gateway fills what a
\  scope determines and shows the rest, a run's grant is refused for an
\  operand outside its scope, and anything else that checks a request
\  checks it here.  An operand is a field of the request's arguments, a
\  map; an input that is not a map is one operand, under the key value,
\  as the tools' JSON projection names it.  A place matches a locator
\  vfs://<name>/<path> whose path climbs no folder; a resource matches its
\  identity, given as a resource reference or a qualified locator, whose
\  owner must then be the resource's.

: CFSCOPE-VALUE-KEY$  ( -- a u ) S" value" ;

\ The field schema SCHEMA, a map's, gives KEY; for an input that is not a
\ map, SCHEMA itself under the key value; else 0.
: _CFM-FIELD  ( key-a key-u schema -- schema' | 0 )
    DUP 0= IF NIP NIP EXIT THEN
    DUP CS.TYPE-MASK @ CV-T-MAP CS-TYPE-BIT AND 0= IF
        >R CFSCOPE-VALUE-KEY$ STR-STR= IF R> ELSE R> DROP 0 THEN EXIT
    THEN
    DUP CS.FIELD-N @ 0 ?DO
        DUP CS.FIELDS @ I CS-FIELD-SIZE * +            ( ka ku schema field )
        DUP CSF.KEY-A @ OVER CSF.KEY-U @ 5 PICK 5 PICK STR-STR= IF
            CSF.SCHEMA @ NIP NIP NIP UNLOOP EXIT
        THEN
        DROP
    LOOP
    DROP 2DROP 0 ;

\ The operand ARGS holds under KEY: a map's field, or ARGS itself for an
\ input that is not a map under the key value; else 0.
: _CFM-OPERAND  ( key-a key-u args -- value | 0 )
    DUP 0= IF NIP NIP EXIT THEN
    DUP CV-TYPE@ CV-T-MAP = IF CV-MAP-FIND EXIT THEN
    >R CFSCOPE-VALUE-KEY$ STR-STR= IF R> ELSE R> DROP 0 THEN ;

VARIABLE _CFM-TERM
CREATE _CFM-REF-RAW RREF-SIZE 7 + ALLOT
: _CFM-REF  ( -- ref ) _CFM-REF-RAW 7 + -8 AND ;
CREATE _CFM-LOC-RAW QLOC-SIZE 7 + ALLOT
: _CFM-LOC  ( -- locator ) _CFM-LOC-RAW 7 + -8 AND ;

\ Whether PATH climbs no folder: no name of it is "..".
: _CFM-PATH-DOWN?  ( path-a path-u -- flag )
    BEGIN DUP 0> WHILE
        OVER C@ [CHAR] / = IF 1 /STRING ELSE
            2DUP 47 STR-INDEX DUP 0< IF DROP DUP THEN   ( a u n )
            >R OVER R@ S" .." STR-STR= IF R> DROP 2DROP 0 EXIT THEN
            R> /STRING
        THEN
    REPEAT
    2DROP -1 ;

VARIABLE _CFM-KIND
VARIABLE _CFM-RID

\ The value of term _CFM-TERM of KIND whose name is NAME, or 0.
: _CFM-NAMED  ( name-a name-u kind -- value | 0 )
    _CFM-KIND ! _CFM-TERM @ _CFS-T-VALUES
    _CFM-TERM @ _CFS-T-N@ 0 ?DO
        DUP _CFS-V-KIND@ _CFM-KIND @ = IF
            DUP _CFS-V-NAME$ 4 PICK 4 PICK STR-STR= IF
                NIP NIP UNLOOP EXIT
            THEN
        THEN
        _CFS-V-NEXT
    LOOP
    DROP 2DROP 0 ;

\ The resource value of term _CFM-TERM whose identity is RID, and whose
\ owner is OWNER unless OWNER is empty; or 0.
: _CFM-RESOURCE  ( owner-a owner-u rid -- value | 0 )
    _CFM-RID ! _CFM-TERM @ _CFS-T-VALUES
    _CFM-TERM @ _CFS-T-N@ 0 ?DO
        DUP _CFS-V-KIND@ CFSCOPE-K-RESOURCE = IF
            DUP _CFS-RID _CFM-RID @ RID= IF
                OVER 0= IF NIP NIP UNLOOP EXIT THEN
                DUP _CFS-V-NAME$ 4 PICK 4 PICK STR-STR= IF
                    NIP NIP UNLOOP EXIT
                THEN
            THEN
        THEN
        _CFS-V-NEXT
    LOOP
    DROP 2DROP 0 ;

\ The value of term _CFM-TERM that ITEM, one operand or one element of a
\ list operand, names; or 0.
: _CFM-MATCH  ( item -- value | 0 )
    DUP CV-TYPE@ CV-T-MAP = IF
        _CFM-LOC QLOC-VALUE@ IF 0 EXIT THEN
        _CFM-LOC QLOC-OWNER$ _CFM-LOC QLOC.REF RREF.ID _CFM-RESOURCE EXIT
    THEN
    DUP CV-TYPE@ DUP CV-T-RESOURCE <> SWAP CV-T-STRING <> AND IF DROP 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@                         ( text-a text-u )
    2DUP IRES-VFS-PARSE IF
        _CFM-PATH-DOWN? 0= IF 2DROP 2DROP 0 EXIT THEN
        2SWAP 2DROP CFSCOPE-K-PLACE _CFM-NAMED EXIT
    THEN
    2DROP 2DROP
    _CFM-REF IRES-RREF-PARSE IRES-S-OK <> IF 0 EXIT THEN
    0 0 _CFM-REF RREF.ID _CFM-RESOURCE ;

\ The lowercase hexadecimal form of a 32-byte digest, at _CFM-HEX.
CREATE _CFM-HEX 64 ALLOT
: _CFM-NIBBLE  ( n -- c ) 15 AND DUP 10 < IF 48 + ELSE 87 + THEN ;
: _CFM-HEX!  ( digest -- )
    32 0 DO
        DUP I + C@ DUP 4 RSHIFT _CFM-NIBBLE _CFM-HEX I 2* + C!
        _CFM-NIBBLE _CFM-HEX I 2* 1+ + C!
    LOOP
    DROP ;

\ Whether OPERAND, a value of ARGS, carries resource VALUE's digest: its
\ hexadecimal form as text, or its bytes.
: _CFM-DIGEST?  ( operand value -- flag )
    _CFS-DIGEST SWAP
    DUP CV-TYPE@ CV-T-BYTES = IF
        DUP CV-LEN@ 32 <> IF 2DROP 0 EXIT THEN
        CV-DATA@ 32 ROT 32 STR-STR= EXIT
    THEN
    DUP CV-TYPE@ CV-T-STRING <> IF 2DROP 0 EXIT THEN
    SWAP _CFM-HEX! DUP CV-DATA@ SWAP CV-LEN@ _CFM-HEX 64 STR-STR= ;

\ Whether ARGS carries resource VALUE's exact state under term _CFM-TERM's
\ revision and digest keys; true when the term names neither.
: _CFM-STATE?  ( args value -- flag )
    _CFM-TERM @ _CFS-T-REV$ NIP _CFM-TERM @ _CFS-T-DIG$ NIP OR 0= IF 2DROP -1 EXIT THEN
    DUP _CFS-V-KIND@ CFSCOPE-K-RESOURCE <> IF 2DROP 0 EXIT THEN
    DUP _CFS-V-REVISION@ 0> 0= IF 2DROP 0 EXIT THEN
    _CFM-TERM @ _CFS-T-REV$ DUP IF
        3 PICK _CFM-OPERAND DUP 0= IF DROP 2DROP 0 EXIT THEN
        DUP CV-TYPE@ CV-T-INT <> IF DROP 2DROP 0 EXIT THEN
        CV-DATA@ OVER _CFS-V-REVISION@ <> IF 2DROP 0 EXIT THEN
    ELSE
        2DROP
    THEN
    _CFM-TERM @ _CFS-T-DIG$ DUP IF
        3 PICK _CFM-OPERAND DUP 0= IF DROP 2DROP 0 EXIT THEN
        SWAP _CFM-DIGEST? NIP EXIT
    THEN
    2DROP 2DROP -1 ;

\ Whether ARGS lies within term _CFM-TERM: the operand at its key names
\ one of its values, or for a list every element names one, and a list
\ names at least one; with the term's exact state for one resource.
: _CFM-TERM-ALLOWS?  ( args -- flag )
    DUP _CFM-TERM @ _CFS-T-KEY$ ROT _CFM-OPERAND DUP 0= IF 2DROP 0 EXIT THEN
    DUP CV-TYPE@ CV-T-LIST = IF
        NIP DUP CV-LEN@ DUP 0= IF 2DROP 0 EXIT THEN
        0 ?DO
            I OVER CV-LIST-NTH _CFM-MATCH 0= IF DROP 0 UNLOOP EXIT THEN
        LOOP
        DROP -1 EXIT
    THEN
    _CFM-MATCH DUP 0= IF NIP EXIT THEN
    _CFM-STATE? ;

VARIABLE _CFMA-ARGS

\ CFENTRY-SCOPE-ALLOWS? ( args schema entry facet -- flag )
\   Whether the request arguments ARGS lie within ENTRY's scope in FACET:
\   each term's operand names only its resolved bindings, and carries a
\   bound resource's exact state where the term names its keys.  An entry
\   without a scope allows any arguments.  SCHEMA, the capability's input
\   schema, is the one the arguments were checked against.
: CFENTRY-SCOPE-ALLOWS?  ( args schema entry facet -- flag )
    CFENTRY-SCOPE DUP 0= IF 2DROP 2DROP -1 EXIT THEN
    ROT DROP ROT _CFMA-ARGS !                          ( term n )
    0 ?DO
        DUP _CFM-TERM !
        _CFMA-ARGS @ _CFM-TERM-ALLOWS? 0= IF DROP 0 UNLOOP EXIT THEN
        _CFS-T-NEXT
    LOOP
    DROP -1 ;

\ =====================================================================
\  Filling what a scope determines
\ =====================================================================
\  A term whose key takes a list is filled with every bound resource it
\  holds, and one whose single bound resource a resource operand names is
\  filled with it; a place is never filled, since a path in it is the
\  caller's to choose.  Then a term that names the keys of a bound
\  resource's exact state fills them for the resource its operand names.
\  A request's arguments are a map the filling adds keys to, or for an
\  input that is not a map the one value.

\ Whether SCHEMA, a field's, admits a value of TYPE.
: _CFF-ADMITS?  ( type schema -- flag )
    DUP 0= IF 2DROP 0 EXIT THEN CS.TYPE-MASK @ SWAP CS-TYPE-BIT AND 0<> ;

\ Whether every value of TERM is a resource.
: _CFF-ALL-RESOURCES?  ( term -- flag )
    DUP _CFS-T-VALUES SWAP _CFS-T-N@ 0 ?DO
        DUP _CFS-V-KIND@ CFSCOPE-K-RESOURCE <> IF DROP 0 UNLOOP EXIT THEN
        _CFS-V-NEXT
    LOOP
    DROP -1 ;

0 CONSTANT _CFF-NONE
1 CONSTANT _CFF-ONE           \ the term's one resource
2 CONSTANT _CFF-LIST          \ every resource of the term

\ How term TERM fills its key, whose field schema is FIELD.
: _CFF-HOW  ( term field -- how )
    CV-T-LIST OVER _CFF-ADMITS? IF
        DROP _CFF-ALL-RESOURCES? IF _CFF-LIST ELSE _CFF-NONE THEN EXIT
    THEN
    CV-T-RESOURCE SWAP _CFF-ADMITS? 0= IF DROP _CFF-NONE EXIT THEN
    DUP _CFS-T-N@ 1 <> IF DROP _CFF-NONE EXIT THEN
    _CFS-T-VALUES _CFS-V-KIND@ CFSCOPE-K-RESOURCE = IF _CFF-ONE ELSE _CFF-NONE THEN ;

\ Formats resource VALUE's canonical URI ("akashic:resource:<64-hex>?revision=0")
\ or place VALUE's VFS URI prefix ("vfs://<name>/") into _CFU-URI and returns ( a u ).
CREATE _CFU-URI 256 ALLOT
: _CFU-URI!  ( value -- a u )
    _CFS-RID _CFM-HEX!
    S" akashic:resource:" _CFU-URI SWAP MOVE
    _CFM-HEX _CFU-URI 17 + 64 MOVE
    S" ?revision=0" _CFU-URI 81 + SWAP MOVE
    _CFU-URI 92 ;

: _CFU-PLACE-URI!  ( value -- a u )
    _CFS-V-NAME$ 248 MIN >R
    S" vfs://" _CFU-URI SWAP MOVE
    _CFU-URI 6 + R@ MOVE
    [CHAR] / _CFU-URI 6 R@ + + C!
    _CFU-URI R> 7 + ;

\ Each distinct bound resource or place of ENTRY's scope in FACET belonging to
\ a term whose operand SCHEMA does not let the scope fill (for example a
\ resource operand with two or more bound choices, or a place operand whose
\ files are named under vfs://<place>/): XT ( label-a label-u uri-a uri-u -- )
\ takes its label and its canonical URI or VFS prefix.
VARIABLE _CFU-XT  ( holds: xt( label-a label-u uri-a uri-u -- ) )
VARIABLE _CFU-SCHEMA
VARIABLE _CFU-FIRST
VARIABLE _CFU-N
VARIABLE _CFU-V

: _CFU-SEEN?  ( -- flag )
    _CFU-FIRST @ _CFU-N @ 0 ?DO
        DUP DUP _CFS-T-KEY$ _CFU-SCHEMA @ _CFM-FIELD _CFF-HOW _CFF-NONE = IF
            DUP _CFS-T-VALUES OVER _CFS-T-N@ 0 ?DO
                DUP _CFU-V @ = IF 2DROP 0 UNLOOP UNLOOP EXIT THEN
                DUP _CFS-V-KIND@ _CFU-V @ _CFS-V-KIND@ = IF
                    DUP _CFS-V-KIND@ CFSCOPE-K-RESOURCE = IF
                        DUP _CFS-RID _CFU-V @ _CFS-RID RID= IF
                            2DROP -1 UNLOOP UNLOOP EXIT
                        THEN
                    ELSE
                        DUP _CFS-V-KIND@ CFSCOPE-K-PLACE = IF
                            DUP _CFS-V-NAME$ _CFU-V @ _CFS-V-NAME$ STR-STR= IF
                                2DROP -1 UNLOOP UNLOOP EXIT
                            THEN
                        THEN
                    THEN
                THEN
                _CFS-V-NEXT
            LOOP
            DROP
        THEN
        _CFS-T-NEXT
    LOOP
    DROP 0 ;

: CFENTRY-SCOPE-UNFILLED-RESOURCES  ( xt schema entry facet -- )
    CFENTRY-SCOPE DUP 0= IF 2DROP 2DROP EXIT THEN
    _CFU-N ! DUP _CFU-FIRST ! -ROT _CFU-SCHEMA ! _CFU-XT !
    _CFU-N @ 0 ?DO
        DUP DUP _CFS-T-KEY$ _CFU-SCHEMA @ _CFM-FIELD _CFF-HOW _CFF-NONE = IF
            DUP _CFS-T-VALUES OVER _CFS-T-N@ 0 ?DO
                DUP _CFS-V-KIND@ DUP CFSCOPE-K-RESOURCE = SWAP CFSCOPE-K-PLACE = OR IF
                    DUP _CFU-V ! _CFU-SEEN? 0= IF
                        _CFU-V @ _CFS-V-LABEL$
                        _CFU-V @ _CFS-V-KIND@ CFSCOPE-K-RESOURCE = IF
                            _CFU-V @ _CFU-URI!
                        ELSE
                            _CFU-V @ _CFU-PLACE-URI!
                        THEN
                        _CFU-XT @ EXECUTE
                    THEN
                THEN
                _CFS-V-NEXT
            LOOP
            DROP
        THEN
        _CFS-T-NEXT
    LOOP
    DROP ;

VARIABLE _CFFS-A
VARIABLE _CFFS-U
VARIABLE _CFFS-SCHEMA

\ CFENTRY-SCOPE-FILLS? ( key-a key-u schema entry facet -- flag )
\   Whether ENTRY's scope fills the operand KEY of an input whose schema
\   is SCHEMA: a term's key it fills, or the key of a bound resource's
\   revision or digest.  A tool shown to a model leaves such keys out.
: CFENTRY-SCOPE-FILLS?  ( key-a key-u schema entry facet -- flag )
    CFENTRY-SCOPE DUP 0= IF 2DROP DROP 2DROP 0 EXIT THEN
    ROT _CFFS-SCHEMA ! 2SWAP _CFFS-U ! _CFFS-A !
    0 ?DO
        DUP _CFS-T-REV$ _CFFS-A @ _CFFS-U @ STR-STR=
        OVER _CFS-T-REV$ NIP 0<> AND IF DROP -1 UNLOOP EXIT THEN
        DUP _CFS-T-DIG$ _CFFS-A @ _CFFS-U @ STR-STR=
        OVER _CFS-T-DIG$ NIP 0<> AND IF DROP -1 UNLOOP EXIT THEN
        DUP _CFS-T-KEY$ _CFFS-A @ _CFFS-U @ STR-STR= IF
            DUP DUP _CFS-T-KEY$ _CFFS-SCHEMA @ _CFM-FIELD _CFF-HOW
            _CFF-NONE <> IF DROP -1 UNLOOP EXIT THEN
        THEN
        _CFS-T-NEXT
    LOOP
    DROP 0 ;

\ The schema a call's arguments are read with.  A map input loses the
\ fields the scope fills; an input that is not a map, filled whole, takes
\ no arguments.
VARIABLE _CFQ-SCHEMA
VARIABLE _CFQ-ENTRY
VARIABLE _CFQ-FACET

\ Whether field FIELD of the input schema is one the entry's scope fills.
: _CFQ-FILLED?  ( field -- flag )
    DUP CSF.KEY-A @ SWAP CSF.KEY-U @ _CFQ-SCHEMA @ _CFQ-ENTRY @
    _CFQ-FACET @ CFENTRY-SCOPE-FILLS? ;

\ CFENTRY-SCOPE-SCHEMA ( schema entry facet -- schema' | 0 )
\   The schema a call's arguments are read with under ENTRY's scope in
\   FACET, where SCHEMA is its operation's input schema: a new schema the
\   caller frees, without the operands the scope fills, or 0 for SCHEMA
\   itself, when the scope fills none of it or memory refused the copy.
: CFENTRY-SCOPE-SCHEMA  ( schema entry facet -- schema' | 0 )
    _CFQ-FACET ! _CFQ-ENTRY ! _CFQ-SCHEMA !
    _CFQ-SCHEMA @ 0= IF 0 EXIT THEN
    _CFQ-SCHEMA @ CS.TYPE-MASK @ CV-T-MAP CS-TYPE-BIT AND 0= IF
        CFSCOPE-VALUE-KEY$ _CFQ-SCHEMA @ _CFQ-ENTRY @ _CFQ-FACET @
        CFENTRY-SCOPE-FILLS? 0= IF 0 EXIT THEN
        CS-SIZE ALLOCATE IF DROP 0 EXIT THEN
        DUP CS-INIT CV-T-NULL OVER CS-ALLOW! EXIT
    THEN
    \ Its fields less the ones the scope fills (schema.f).
    _CFQ-SCHEMA @ ['] _CFQ-FILLED? CS-WITHOUT ;

VARIABLE _CFF-ARGS
VARIABLE _CFF-SCHEMA
VARIABLE _CFF-STATUS
VARIABLE _CFF-E
CREATE _CFF-TMP-RAW CV-SIZE 7 + ALLOT
: _CFF-TMP  ( -- value ) _CFF-TMP-RAW 7 + -8 AND ;

\ A value of the arguments to write KEY's operand into: the map's field,
\ added when the map lacks it, or the arguments themselves for an input
\ that is not a map under the key value; 0 when there is none, or memory
\ refused it.
: _CFF-SLOT  ( key-a key-u -- value | 0 )
    _CFF-ARGS @ CV-TYPE@ DUP CV-T-MAP <> SWAP CV-T-NULL <> AND IF
        CFSCOPE-VALUE-KEY$ STR-STR= IF _CFF-ARGS @ ELSE 0 THEN EXIT
    THEN
    _CFF-SCHEMA @ ?DUP IF CS.TYPE-MASK @ CV-T-MAP CS-TYPE-BIT AND 0= IF
        CFSCOPE-VALUE-KEY$ STR-STR= IF _CFF-ARGS @ ELSE 0 THEN EXIT
    THEN THEN
    2DUP _CFF-ARGS @ CV-MAP-FIND ?DUP IF NIP NIP EXIT THEN
    _CFF-TMP CV-INIT
    _CFF-ARGS @ CV-TYPE@ CV-T-MAP = IF _CFF-ARGS @ CV-LEN@ ELSE 0 THEN
    DUP 1+ _CFF-TMP CV-MAP! IF DROP 2DROP CV-E-NOMEM _CFF-STATUS ! 0 EXIT THEN
    DUP 0 ?DO                                       ( ka ku n )
        I _CFF-ARGS @ CV-MAP-NTH _CFF-E !
        _CFF-E @ CV-MAP-KEY DUP CV-DATA@ SWAP CV-LEN@ I _CFF-TMP CV-MAP-SLOT! IF
            2DROP 2DROP _CFF-TMP CV-FREE CV-E-NOMEM _CFF-STATUS ! 0 UNLOOP EXIT
        THEN
        _CFF-E @ CV-MAP-VALUE SWAP CV-COPY IF
            DROP 2DROP _CFF-TMP CV-FREE CV-E-NOMEM _CFF-STATUS ! 0 UNLOOP EXIT
        THEN
    LOOP
    _CFF-TMP CV-MAP-SLOT! IF DROP _CFF-TMP CV-FREE CV-E-NOMEM _CFF-STATUS ! 0 EXIT THEN
    _CFF-ARGS @ CV-FREE
    _CFF-TMP _CFF-ARGS @ CV-SIZE MOVE _CFF-TMP CV-INIT ;

\ Writes resource VALUE's identity into DEST as a resource reference.
: _CFF-REF!  ( value dest -- )
    _CFM-REF RREF-INIT SWAP _CFS-RID _CFM-REF RREF.ID RID-COPY
    _CFM-REF SWAP IRES-RREF! IF CV-E-NOMEM _CFF-STATUS ! THEN ;

\ Fills term _CFM-TERM's key as it fills it.
: _CFF-KEY  ( -- )
    _CFM-TERM @ DUP _CFS-T-KEY$ _CFF-SCHEMA @ _CFM-FIELD _CFF-HOW
    DUP _CFF-NONE = IF DROP EXIT THEN
    _CFM-TERM @ _CFS-T-KEY$ _CFF-SLOT ?DUP 0= IF DROP EXIT THEN
    SWAP _CFF-ONE = IF _CFM-TERM @ _CFS-T-VALUES SWAP _CFF-REF! EXIT THEN
    _CFM-TERM @ _CFS-T-N@ OVER CV-LIST! IF DROP CV-E-NOMEM _CFF-STATUS ! EXIT THEN
    _CFM-TERM @ _CFS-T-VALUES
    _CFM-TERM @ _CFS-T-N@ 0 ?DO
        DUP I 3 PICK CV-LIST-NTH _CFF-REF! _CFS-V-NEXT
    LOOP
    2DROP ;

\ Fills the revision and digest keys of term _CFM-TERM for the bound
\ resource its operand names.
: _CFF-STATE  ( -- )
    _CFM-TERM @ _CFS-T-REV$ NIP _CFM-TERM @ _CFS-T-DIG$ NIP OR 0= IF EXIT THEN
    _CFM-TERM @ _CFS-T-KEY$ _CFF-ARGS @ _CFM-OPERAND ?DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-LIST = IF DROP EXIT THEN
    _CFM-MATCH ?DUP 0= IF EXIT THEN
    DUP _CFS-V-KIND@ CFSCOPE-K-RESOURCE <> IF DROP EXIT THEN
    _CFM-TERM @ _CFS-T-REV$ DUP IF
        _CFF-SLOT ?DUP IF OVER _CFS-V-REVISION@ SWAP CV-INT! THEN
    ELSE
        2DROP
    THEN
    _CFM-TERM @ _CFS-T-DIG$ DUP 0= IF 2DROP DROP EXIT THEN
    2DUP _CFF-SCHEMA @ _CFM-FIELD >R _CFF-SLOT ?DUP 0= IF R> 2DROP EXIT THEN
    CV-T-BYTES R> _CFF-ADMITS? IF
        SWAP _CFS-DIGEST 32 ROT CV-BYTES!
    ELSE
        SWAP _CFS-DIGEST _CFM-HEX! _CFM-HEX 64 ROT CV-STRING!
    THEN
    IF CV-E-NOMEM _CFF-STATUS ! THEN ;

\ CFENTRY-SCOPE-FILL ( args schema entry facet -- status )
\   Writes into ARGS, a request's arguments whose input schema is SCHEMA,
\   the operands ENTRY's scope in FACET determines: 0, or CV-E-NOMEM when
\   memory refused them.  The caller then checks the arguments whole, as
\   it checks any.
: CFENTRY-SCOPE-FILL  ( args schema entry facet -- status )
    CFENTRY-SCOPE DUP 0= IF 2DROP 2DROP 0 EXIT THEN
    2SWAP _CFF-SCHEMA ! _CFF-ARGS ! 0 _CFF-STATUS !
    0 ?DO
        DUP _CFM-TERM ! _CFF-KEY _CFF-STATE
        _CFF-STATUS @ IF DROP _CFF-STATUS @ UNLOOP EXIT THEN
        _CFS-T-NEXT
    LOOP
    DROP 0 ;

\ =====================================================================
\  A run's own writes
\ =====================================================================
\  A run's facet freezes the exact state of each resource it binds.  When
\  a change the run itself made commits, the owner's result may give the
\  new exact state of the bound resource the change named, under the
\  revision and digest keys of the facet's terms that carry that
\  resource's state.  CFACET-STATE-ADVANCE moves those terms' view of
\  the resource to it, so the run's next call fills the state its own
\  change produced; a change by anyone else leaves the view as it was,
\  and the owner refuses it as stale.

VARIABLE _CFW-ARGS
VARIABLE _CFW-RESULT
VARIABLE _CFW-FACET
VARIABLE _CFW-N               \ the values moved
VARIABLE _CFW-V               \ the value being moved
VARIABLE _CFW-T               \ and its term
VARIABLE _CFW-REV
CREATE _CFW-RID 32 ALLOT      \ the resource the change named
CREATE _CFW-DIGEST 32 ALLOT

\ The value of a lowercase hexadecimal digit, or -1.
: _CFW-NIBBLE  ( c -- n | -1 )
    DUP [CHAR] 0 [CHAR] 9 1+ WITHIN IF [CHAR] 0 - EXIT THEN
    DUP [CHAR] a [CHAR] f 1+ WITHIN IF [CHAR] a - 10 + EXIT THEN
    DROP -1 ;

\ Whether VALUE gives a 32-byte digest, as 64 lowercase hexadecimal
\ digits or as its bytes, into _CFW-DIGEST.
: _CFW-DIGEST@  ( value -- flag )
    DUP 0= IF EXIT THEN
    DUP CV-TYPE@ CV-T-BYTES = IF
        DUP CV-LEN@ 32 <> IF DROP 0 EXIT THEN
        CV-DATA@ _CFW-DIGEST 32 MOVE -1 EXIT
    THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 EXIT THEN
    DUP CV-LEN@ 64 <> IF DROP 0 EXIT THEN
    CV-DATA@ 32 0 DO
        DUP I 2* + C@ _CFW-NIBBLE DUP 0< IF 2DROP 0 UNLOOP EXIT THEN
        4 LSHIFT
        OVER I 2* 1+ + C@ _CFW-NIBBLE DUP 0< IF 2DROP DROP 0 UNLOOP EXIT THEN
        OR _CFW-DIGEST I + C!
    LOOP
    DROP -1 ;

\ Moves value VALUE of term TERM, an exact state, to the state _CFW-RESULT
\ gives under the term's revision and digest keys, when it gives each key
\ the term names.  A resource bound by its identity alone stays so.
: _CFW-MOVE  ( value term -- )
    _CFW-T ! _CFW-V !
    _CFW-V @ _CFS-V-REVISION@ 1 < IF EXIT THEN
    _CFW-T @ _CFS-T-REV$ DUP IF
        _CFW-RESULT @ _CFM-OPERAND
        DUP 0= IF DROP EXIT THEN
        DUP CV-TYPE@ CV-T-INT <> IF DROP EXIT THEN
        CV-DATA@ DUP 1 < IF DROP EXIT THEN
    ELSE
        2DROP _CFW-V @ _CFS-V-REVISION@
    THEN _CFW-REV !
    _CFW-T @ _CFS-T-DIG$ DUP IF
        _CFW-RESULT @ _CFM-OPERAND _CFW-DIGEST@ 0= IF EXIT THEN
    ELSE
        2DROP _CFW-V @ _CFS-DIGEST _CFW-DIGEST 32 MOVE
    THEN
    _CFW-REV @ _CFW-V @ _CFS-V-REVISION@ =
    _CFW-DIGEST 32 _CFW-V @ _CFS-DIGEST 32 STR-STR= AND IF EXIT THEN
    _CFW-REV @ _CFW-V @ _CFS-V-REVISION + !
    _CFW-DIGEST _CFW-V @ _CFS-DIGEST 32 MOVE
    1 _CFW-N +! ;

\ Moves the value of resource _CFW-RID in each term of FACET that carries
\ a bound resource's exact state.
: _CFW-MOVE-ALL  ( facet -- )
    DUP CFACET.COUNT @ 0 ?DO
        I OVER CFACET-NTH OVER CFENTRY-SCOPE          ( facet term n )
        0 ?DO
            DUP _CFS-T-REV$ NIP OVER _CFS-T-DIG$ NIP OR IF
                DUP _CFM-TERM ! 0 0 _CFW-RID _CFM-RESOURCE ?DUP IF OVER _CFW-MOVE THEN
            THEN
            _CFS-T-NEXT
        LOOP
        DROP
    LOOP
    DROP ;

\ CFACET-STATE-ADVANCE ( args result entry facet -- n )
\   After the change ENTRY of FACET, made with ARGS, committed with
\   RESULT: for each term of ENTRY's scope whose operand in ARGS names one
\   bound resource, the exact state RESULT gives that resource, under the
\   revision and digest keys of each term of FACET that carries its state,
\   becomes that term's view of it, where the view was an exact state and
\   RESULT gives every key the term names.  How many values moved; the
\   facet's revision counts each advance that moved one.
: CFACET-STATE-ADVANCE  ( args result entry facet -- n )
    _CFW-FACET ! >R _CFW-RESULT ! _CFW-ARGS ! 0 _CFW-N !
    _CFW-RESULT @ 0= IF R> DROP 0 EXIT THEN
    _CFW-RESULT @ CV-TYPE@ CV-T-MAP <> IF R> DROP 0 EXIT THEN
    R> _CFW-FACET @ CFENTRY-SCOPE                      ( term n )
    0 ?DO
        DUP _CFM-TERM !
        DUP _CFS-T-KEY$ _CFW-ARGS @ _CFM-OPERAND ?DUP IF
            DUP CV-TYPE@ CV-T-LIST <> IF
                _CFM-MATCH ?DUP IF
                    DUP _CFS-V-KIND@ CFSCOPE-K-RESOURCE = IF
                        _CFS-RID _CFW-RID RID-COPY _CFW-FACET @ _CFW-MOVE-ALL
                    ELSE
                        DROP
                    THEN
                THEN
            ELSE
                DROP
            THEN
        THEN
        _CFS-T-NEXT
    LOOP
    DROP
    _CFW-N @ DUP IF 1 _CFW-FACET @ CFACET.REVISION +! THEN ;
