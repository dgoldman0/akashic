\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  tool-gateway.f - Agent calls over the generic capability request bus
\ =====================================================================
\  This is the only agent-specific translation layer.  Component
\  discovery, policy, request execution, and results remain the generic
\  runtime/interop contracts; providers never receive applet pointers.
\
\  The gateway keeps the catalog of tools a model is shown and one call
\  (interop/delegated-call.f), the shared path through which each tool
\  call is made.  It finds a called tool, preferring the focused
\  instance, and names the call's invocation by the runtime's run, the
\  gateway's revision and the tool's instance, or by the provider's call
\  id.
\
\  A scoped run's tools are reduced by their scopes (capability-facet.f):
\  a tool whose facet entry fills an operand is shown without it, its
\  description naming the bindings it lies within (ATOOLG-CAP-SCHEMA,
\  ATOOLG-CAP-DESC), and a call gets those operands filled before its
\  arguments are sealed and checked.
\
\  A tool whose capability carries CAP-F-LINEAGE is shown without its
\  lineage, and its description says how the run fills it: from the
\  citations its content makes of the run's sources (citations.f), the
\  ledger the runtime lends with ATOOLG-CITATIONS!.  A call whose content
\  cites anything the run did not read is refused before it is sealed.
\ =====================================================================

PROVIDED akashic-agent-tool-gateway

REQUIRE ../../../runtime/registry.f
REQUIRE ../../../interop/capability.f
REQUIRE ../../../interop/codecs/json-value.f
REQUIRE ../../../interop/delegated-call.f
REQUIRE ../../../interop/exact-version.f
REQUIRE ../../../concurrency/guard.f
REQUIRE citations.f

\ The gateway begins with its call, DCALL-SIZE bytes.
  0 CONSTANT _ATG-CALL
DCALL-SIZE CONSTANT _ATG-REGISTRY
_ATG-REGISTRY 8 + CONSTANT _ATG-FOCUSED
_ATG-FOCUSED 8 + CONSTANT _ATG-CATALOG-N
_ATG-CATALOG-N 8 + CONSTANT _ATG-REGISTRY-N
_ATG-REGISTRY-N 8 + CONSTANT _ATG-CATALOG       \ the catalog's entries, or 0
_ATG-CATALOG 8 + CONSTANT _ATG-CATALOG-CAP      \ how many the table has room for
_ATG-CATALOG-CAP 8 + CONSTANT _ATG-INVOCATION   \ the next call's id
_ATG-INVOCATION RID-SIZE + CONSTANT _ATG-CITATIONS \ the run's sources, lent, or 0
\ A call's arguments with its lineage filled, while the call is made.
_ATG-CITATIONS 8 + CONSTANT _ATG-ARGS
_ATG-ARGS CV-SIZE + CONSTANT AGENT-TOOL-GATEWAY-SIZE

\ The catalog and the module scratch used to change it share the guard of
\ the gateway's call, DCALL-GUARD, which completion takes from inside the
\ bus, so no word may hold it while entering the bus.

: ATOOLG.CALL      ( gateway -- call ) _ATG-CALL + ;
: ATOOLG.REGISTRY  ( gateway -- a ) _ATG-REGISTRY + ;
: ATOOLG.FOCUSED   ( gateway -- a ) _ATG-FOCUSED + ;
: ATOOLG.CATALOG-N ( gateway -- a ) _ATG-CATALOG-N + ;
: ATOOLG.REGISTRY-N ( gateway -- a ) _ATG-REGISTRY-N + ;
: ATOOLG.CATALOG   ( gateway -- a ) _ATG-CATALOG + ;

\ Lends the gateway the ledger of the run's sources (citations.f), which
\ fills a CAP-F-LINEAGE tool's lineage; 0 for none, which leaves any
\ citation naming nothing read.  The runtime lends its own before each
\ call it makes.
: ATOOLG-CITATIONS!  ( ledger gateway -- ) _ATG-CITATIONS + ! ;

\ The run bound to the gateway's call, or 0.
: _ATOOLG-RUN  ( gateway -- run | 0 ) ATOOLG.CALL DCALL.MANDATE-RUN @ ;

: ATOOLG-SCOPED?  ( gateway -- flag )
    _ATOOLG-RUN 0<> ;

\ A catalog entry: the capability; for a tool its scope reduces, the
\ schema it is shown with, which the gateway owns, or 0; and the
\ description that names its bindings, which the gateway owns, or 0 0.
 0 CONSTANT _ATGE-CAP
 8 CONSTANT _ATGE-SCHEMA
16 CONSTANT _ATGE-DESC-A
24 CONSTANT _ATGE-DESC-U
32 CONSTANT _ATGE-SIZE

: ATOOLG-TOOL-N  ( gateway -- count ) ATOOLG.CATALOG-N @ ;

: _ATOOLG-ENTRY  ( index gateway -- entry ) ATOOLG.CATALOG @ SWAP _ATGE-SIZE * + ;

: ATOOLG-TOOL-NTH  ( index gateway -- cap | 0 )
    >R DUP 0< OVER R@ ATOOLG.CATALOG-N @ >= OR IF
        DROP R> DROP 0 EXIT
    THEN
    R> _ATOOLG-ENTRY _ATGE-CAP + @ ;

\ The catalog entry of capability CAP, or 0.
: _ATOOLG-CAP-ENTRY  ( cap gateway -- entry | 0 )
    DUP ATOOLG.CATALOG-N @ 0 ?DO
        I OVER _ATOOLG-ENTRY DUP _ATGE-CAP + @ 3 PICK = IF NIP NIP UNLOOP EXIT THEN
        DROP
    LOOP
    2DROP 0 ;

\ The schema a tool's calls are shown and read with: the one its scope
\ reduces, or the capability's own input schema.
: ATOOLG-CAP-SCHEMA  ( cap gateway -- schema )
    OVER SWAP _ATOOLG-CAP-ENTRY ?DUP IF
        _ATGE-SCHEMA + @ ?DUP IF NIP EXIT THEN
    THEN
    CAP.IN-SCHEMA @ ;

\ What a tool is described as: the description that names the bindings
\ its scope lies within, or the capability's own description or title.
: ATOOLG-CAP-DESC  ( cap gateway -- a u )
    OVER SWAP _ATOOLG-CAP-ENTRY ?DUP IF
        DUP _ATGE-DESC-U + @ IF NIP DUP _ATGE-DESC-A + @ SWAP _ATGE-DESC-U + @ EXIT THEN
        DROP
    THEN
    DUP CAP.DESC-U @ IF DUP CAP.DESC-A @ SWAP CAP.DESC-U @ EXIT THEN
    DUP CAP.TITLE-A @ SWAP CAP.TITLE-U @ ;

\ Frees what the catalog's entries own, and empties it.
: _ATOOLG-CATALOG-CLEAR  ( gateway -- )
    DUP ATOOLG.CATALOG-N @ 0 ?DO
        I OVER _ATOOLG-ENTRY
        DUP _ATGE-SCHEMA + @ ?DUP IF FREE THEN
        _ATGE-DESC-A + @ ?DUP IF FREE THEN
    LOOP
    0 SWAP ATOOLG.CATALOG-N ! ;

: _ATOOLG-EXPOSED?  ( cap -- flag )
    DUP CAP-DESC-VALID? 0= IF DROP 0 EXIT THEN
    DUP CAP.HANDLER-XT @ 0= IF DROP 0 EXIT THEN
    \ A null input schema is the established no-arguments `{}` projection.
    \ When a typed input exists it must share the same bounded JSON graph.
    DUP CAP.IN-SCHEMA @ ?DUP IF
        IVJSON-SCHEMA-COMPATIBLE? 0= IF DROP 0 EXIT THEN
    THEN
    DUP CAP.OUT-SCHEMA @ DUP 0= IF 2DROP 0 EXIT THEN
    IVJSON-SCHEMA-COMPATIBLE? 0= IF DROP 0 EXIT THEN
    CAP.KIND @ DUP CAP-K-COMMAND = SWAP CAP-K-RESOURCE = OR ;

VARIABLE _ATGH-CAP
VARIABLE _ATGH-G

: _ATOOLG-CATALOG-HAS?  ( cap gateway -- flag )
    _ATGH-G ! _ATGH-CAP !
    _ATGH-G @ ATOOLG.CATALOG-N @ 0 ?DO
        I _ATGH-G @ ATOOLG-TOOL-NTH CAP-ID
        _ATGH-CAP @ CAP-ID STR-STR= IF -1 UNLOOP EXIT THEN
    LOOP
    0 ;

\ Reducing a scoped tool: it is shown with the schema its scope's fill
\ leaves to the model (CFENTRY-SCOPE-SCHEMA), and its description adds the
\ labels of the bindings the scope lies within.

VARIABLE _ATGQ-ENTRY
VARIABLE _ATGQ-RUN
VARIABLE _ATGQ-N

VARIABLE _ATGQ-DA
VARIABLE _ATGQ-DU
VARIABLE _ATGQ-CAP
VARIABLE _ATGQ-E

: _ATGQ-DESC+  ( a u -- ) _ATGQ-DA @ _ATGQ-DU @ + SWAP DUP _ATGQ-DU +! MOVE ;
: _ATGQ-LABEL-BYTES  ( a u -- ) NIP 2 + _ATGQ-DU +! ;
: _ATGQ-LABEL+  ( a u -- )
    _ATGQ-DU @ _ATGQ-N @ <> IF S" , " _ATGQ-DESC+ THEN _ATGQ-DESC+ ;

: _ATGQ-RES-LEAD$  ( -- a u ) S"  Allowed resources: " ;
VARIABLE _ATGQ-RES-N
: _ATGQ-RES-BYTES  ( la lu ua uu -- )
    _ATGQ-RES-N @ 0= IF _ATGQ-RES-LEAD$ NIP 1+ _ATGQ-DU +! ELSE 2 _ATGQ-DU +! THEN
    1 _ATGQ-RES-N +!
    NIP _ATGQ-DU +!
    NIP DUP IF 3 + _ATGQ-DU +! ELSE DROP THEN ;
: _ATGQ-RES+  ( la lu ua uu -- )
    _ATGQ-RES-N @ 0= IF _ATGQ-RES-LEAD$ _ATGQ-DESC+ ELSE S" , " _ATGQ-DESC+ THEN
    1 _ATGQ-RES-N +!
    2SWAP DUP IF
        _ATGQ-DESC+ S"  (" _ATGQ-DESC+ _ATGQ-DESC+ S" )" _ATGQ-DESC+
    ELSE
        2DROP _ATGQ-DESC+
    THEN ;

\ The description of capability _ATGQ-CAP under entry _ATGQ-ENTRY's
\ scope, a heap string the caller frees, or 0 0.
: _ATGQ-DESC-NEW  ( -- a u )
    _ATGQ-CAP @ DUP CAP.DESC-U @ IF DUP CAP.DESC-A @ SWAP CAP.DESC-U @ ELSE
        DUP CAP.TITLE-A @ SWAP CAP.TITLE-U @ THEN      ( a u )
    DUP _ATGQ-DU ! CFENTRY-WITHIN$ NIP 1+ _ATGQ-DU +!
    ['] _ATGQ-LABEL-BYTES _ATGQ-ENTRY @ _ATGQ-RUN @ MRUN.FACET CFENTRY-SCOPE-LABELS
    0 _ATGQ-RES-N !
    ['] _ATGQ-RES-BYTES _ATGQ-CAP @ CAP.IN-SCHEMA @
        _ATGQ-ENTRY @ _ATGQ-RUN @ MRUN.FACET CFENTRY-SCOPE-UNFILLED-RESOURCES
    _ATGQ-DU @ ALLOCATE IF DROP 2DROP 0 0 EXIT THEN _ATGQ-DA ! 0 _ATGQ-DU !
    _ATGQ-DESC+ CFENTRY-WITHIN$ _ATGQ-DESC+ _ATGQ-DU @ _ATGQ-N !
    ['] _ATGQ-LABEL+ _ATGQ-ENTRY @ _ATGQ-RUN @ MRUN.FACET CFENTRY-SCOPE-LABELS
    S" ." _ATGQ-DESC+
    0 _ATGQ-RES-N !
    ['] _ATGQ-RES+ _ATGQ-CAP @ CAP.IN-SCHEMA @
        _ATGQ-ENTRY @ _ATGQ-RUN @ MRUN.FACET CFENTRY-SCOPE-UNFILLED-RESOURCES
    _ATGQ-RES-N @ IF S" ." _ATGQ-DESC+ THEN
    _ATGQ-DA @ _ATGQ-DU @ ;

\ Reduces catalog entry _ATGQ-E by the scope of _ATGQ-ENTRY, the gateway
\ run's facet entry for its capability, when the run scopes it.
: _ATOOLG-SCOPE-REDUCE  ( -- )
    _ATGQ-RUN @ 0= _ATGQ-ENTRY @ 0= OR IF EXIT THEN
    _ATGQ-ENTRY @ _ATGQ-RUN @ MRUN.FACET CFENTRY-SCOPE NIP 0= IF EXIT THEN
    _ATGQ-CAP @ CAP.IN-SCHEMA @ _ATGQ-ENTRY @ _ATGQ-RUN @ MRUN.FACET
        CFENTRY-SCOPE-SCHEMA _ATGQ-E @ _ATGE-SCHEMA + !
    _ATGQ-DESC-NEW _ATGQ-E @ _ATGE-DESC-U + ! _ATGQ-E @ _ATGE-DESC-A + ! ;

\ What a CAP-F-LINEAGE tool's description adds: how the run fills its
\ lineage.
: ATOOLG-LINEAGE-NOTE$  ( -- a u )
    S" Its lineage is no input: the run fills it with the exact sources the content cites as [N] or [N, p. LABEL], and a citation of anything this run did not read refuses the call." ;

: _ATGL-LINEAGE?  ( field -- flag )
    DUP CSF.KEY-A @ SWAP CSF.KEY-U @ XVER-LINEAGE$ STR-STR= ;

VARIABLE _ATGL-A
VARIABLE _ATGL-U
VARIABLE _ATGL-NEW

\ Catalog entry _ATGQ-E's description: the one it shows so far, then the
\ lineage note.
: _ATOOLG-LINEAGE-DESC  ( -- )
    _ATGQ-E @ _ATGE-DESC-U + @ IF
        _ATGQ-E @ _ATGE-DESC-A + @ _ATGQ-E @ _ATGE-DESC-U + @
    ELSE
        _ATGQ-CAP @ DUP CAP.DESC-U @ IF DUP CAP.DESC-A @ SWAP CAP.DESC-U @ ELSE
            DUP CAP.TITLE-A @ SWAP CAP.TITLE-U @ THEN
    THEN _ATGL-U ! _ATGL-A !
    _ATGL-U @ 1+ ATOOLG-LINEAGE-NOTE$ NIP + ALLOCATE IF DROP EXIT THEN _ATGL-NEW !
    _ATGL-A @ _ATGL-NEW @ _ATGL-U @ MOVE
    BL _ATGL-NEW @ _ATGL-U @ + C!
    ATOOLG-LINEAGE-NOTE$ _ATGL-NEW @ _ATGL-U @ + 1+ SWAP MOVE
    _ATGQ-E @ _ATGE-DESC-A + @ ?DUP IF FREE THEN
    _ATGL-NEW @ _ATGQ-E @ _ATGE-DESC-A + !
    _ATGL-U @ 1+ ATOOLG-LINEAGE-NOTE$ NIP + _ATGQ-E @ _ATGE-DESC-U + ! ;

\ Shows catalog entry _ATGQ-E's capability, when it carries
\ CAP-F-LINEAGE, without its lineage operand, and says how the run fills
\ it.
: _ATOOLG-LINEAGE-REDUCE  ( -- )
    _ATGQ-CAP @ CAP.FLAGS @ CAP-F-LINEAGE AND 0= IF EXIT THEN
    _ATGQ-E @ _ATGE-SCHEMA + @ ?DUP 0= IF _ATGQ-CAP @ CAP.IN-SCHEMA @ THEN
    DUP 0= IF DROP EXIT THEN
    DUP CS.TYPE-MASK @ CV-T-MAP CS-TYPE-BIT AND 0= IF DROP EXIT THEN
    ['] _ATGL-LINEAGE? CS-WITHOUT ?DUP IF
        _ATGQ-E @ _ATGE-SCHEMA + @ ?DUP IF FREE THEN
        _ATGQ-E @ _ATGE-SCHEMA + !
    THEN
    _ATOOLG-LINEAGE-DESC ;

\ Fills catalog entry ENTRY for capability CAP, reduced by the scope of
\ FACET-ENTRY, the gateway run's facet entry for it, or 0 without a run,
\ and for a CAP-F-LINEAGE tool by the lineage the run fills.
: _ATOOLG-CATALOG-ENTRY!  ( cap facet-entry entry gateway -- )
    _ATOOLG-RUN _ATGQ-RUN ! _ATGQ-E ! _ATGQ-ENTRY ! _ATGQ-CAP !
    _ATGQ-E @ _ATGE-SIZE 0 FILL  _ATGQ-CAP @ _ATGQ-E @ _ATGE-CAP + !
    _ATOOLG-SCOPE-REDUCE
    _ATOOLG-LINEAGE-REDUCE ;

VARIABLE _ATGA-CAP
VARIABLE _ATGA-INST
VARIABLE _ATGA-G
VARIABLE _ATGA-ENTRY          \ the run's facet entry for the capability

VARIABLE _ATGS-INST
VARIABLE _ATGS-CAP
VARIABLE _ATGS-G
VARIABLE _ATGS-RUN
VARIABLE _ATGS-FLAGS
VARIABLE _ATGS-ENTRY          \ the facet entry the last check found, or 0

: _ATOOLG-REQUIRED?  ( instance cap required-flags gateway -- flag )
    _ATGS-G ! _ATGS-FLAGS ! _ATGS-CAP ! _ATGS-INST !
    0 _ATGS-ENTRY !
    _ATGS-G @ _ATOOLG-RUN ?DUP IF
        _ATGS-RUN !
        _ATGS-INST @ CINST.ID @ _ATGS-INST @ CINST.GENERATION @
        _ATGS-CAP @ _ATGS-FLAGS @ _ATGS-RUN @ MRUN-OP? DUP _ATGS-ENTRY ! DUP IF
            _ATGS-FLAGS @ CFENTRY-F-DISCLOSE-RESULT AND IF
                CFENTRY.MAX-RESULT @ DCALL-FALLBACK-BYTES >=
            ELSE
                DROP -1
            THEN
        THEN
    ELSE
        -1
    THEN ;

VARIABLE _ATGG-G
VARIABLE _ATGG-CAP
VARIABLE _ATGG-NEW

\ Room in the catalog for one more capability: the table doubles, 16
\ entries at least, so only memory bounds the catalog.  0, or 1 when
\ memory cannot grow it, which leaves it as it was.
: _ATOOLG-CATALOG-ROOM  ( gateway -- status )
    _ATGG-G !
    _ATGG-G @ ATOOLG.CATALOG-N @ _ATGG-G @ _ATG-CATALOG-CAP + @ < IF 0 EXIT THEN
    _ATGG-G @ _ATG-CATALOG-CAP + @ 2* 16 MAX _ATGG-CAP !
    _ATGG-CAP @ _ATGE-SIZE * ALLOCATE IF DROP 1 EXIT THEN _ATGG-NEW !
    _ATGG-G @ ATOOLG.CATALOG @ ?DUP IF
        DUP _ATGG-NEW @ _ATGG-G @ ATOOLG.CATALOG-N @ _ATGE-SIZE * CMOVE FREE
    THEN
    _ATGG-NEW @ _ATGG-G @ ATOOLG.CATALOG !
    _ATGG-CAP @ _ATGG-G @ _ATG-CATALOG-CAP + ! 0 ;

: _ATOOLG-CATALOG+  ( instance cap gateway -- status )
    _ATGA-G ! _ATGA-CAP ! _ATGA-INST !
    _ATGA-CAP @ _ATOOLG-EXPOSED? 0= IF 0 EXIT THEN
    _ATGA-INST @ _ATGA-CAP @
        CFENTRY-F-VISIBLE CFENTRY-F-DISCLOSE-RESULT OR
        _ATGA-G @ _ATOOLG-REQUIRED? 0= IF
        0 EXIT
    THEN
    _ATGS-ENTRY @ _ATGA-ENTRY !
    _ATGA-CAP @ _ATGA-G @ _ATOOLG-CATALOG-HAS? IF 0 EXIT THEN
    _ATGA-G @ _ATOOLG-CATALOG-ROOM IF 1 EXIT THEN
    _ATGA-CAP @ _ATGA-ENTRY @
    _ATGA-G @ ATOOLG.CATALOG-N @ _ATGA-G @ _ATOOLG-ENTRY _ATGA-G @
    _ATOOLG-CATALOG-ENTRY!
    1 _ATGA-G @ ATOOLG.CATALOG-N +!
    0 ;

VARIABLE _ATGI-INST
VARIABLE _ATGI-G
VARIABLE _ATGI-DESC

: _ATOOLG-INSTANCE+  ( instance gateway -- status )
    _ATGI-G ! _ATGI-INST !
    _ATGI-INST @ 0= IF 0 EXIT THEN
    _ATGI-INST @ CINST-DESC _ATGI-DESC !
    _ATGI-DESC @ COMP.CAPS-N @ 0 ?DO
        _ATGI-INST @ I _ATGI-DESC @ COMP-CAP-NTH
            _ATGI-G @ _ATOOLG-CATALOG+
        ?DUP IF UNLOOP EXIT THEN
    LOOP
    0 ;

VARIABLE _ATGRF-G
VARIABLE _ATGRF-INST
VARIABLE _ATGRF-FOCUSED
VARIABLE _ATGLF-G
VARIABLE _ATGLF-INST

\ FOCUS is only an ambient preference, never an owning reference.  Validate
\ its pointer by equality against the live registry before any dereference;
\ applet close removes the registry entry before freeing the CINST.
: _ATOOLG-LIVE-FOCUSED  ( gateway -- instance | 0 )
    DUP _ATGLF-G ! ATOOLG.FOCUSED @ DUP 0= IF EXIT THEN
    _ATGLF-INST !
    _ATGLF-G @ ATOOLG.REGISTRY @ CREG.INST-N @ 0 ?DO
        I _ATGLF-G @ ATOOLG.REGISTRY @ CREG-INST-NTH
        _ATGLF-INST @ = IF _ATGLF-INST @ UNLOOP EXIT THEN
    LOOP
    0 _ATGLF-G @ ATOOLG.FOCUSED ! 0 ;

: ATOOLG-REFRESH  ( gateway -- status )
    DUP 0= IF DROP 1 EXIT THEN
    DUP _ATGRF-G !
    _ATOOLG-CATALOG-CLEAR
    _ATGRF-G @ _ATOOLG-LIVE-FOCUSED DUP _ATGRF-FOCUSED !
    _ATGRF-G @ _ATOOLG-INSTANCE+
    ?DUP IF EXIT THEN
    _ATGRF-G @ ATOOLG.REGISTRY @ CREG.INST-N @ 0 ?DO
        I _ATGRF-G @ ATOOLG.REGISTRY @ CREG-INST-NTH DUP _ATGRF-INST !
        _ATGRF-FOCUSED @ <> IF
            _ATGRF-INST @ _ATGRF-G @ _ATOOLG-INSTANCE+ ?DUP IF
                UNLOOP EXIT
            THEN
        THEN
    LOOP
    _ATGRF-G @ ATOOLG.REGISTRY @ CREG.INST-N @
    _ATGRF-G @ ATOOLG.REGISTRY-N !
    1 _ATGRF-G @ ATOOLG.CALL DCALL.REVISION +!
    0 ;

VARIABLE _ATGFO-INST
VARIABLE _ATGFO-G

: ATOOLG-FOCUSED!  ( instance gateway -- status )
    _ATGFO-G ! _ATGFO-INST !
    _ATGFO-G @ ATOOLG-SCOPED? IF 0 EXIT THEN
    _ATGFO-INST @ _ATGFO-G @ ATOOLG.FOCUSED @ =
    _ATGFO-G @ ATOOLG.REGISTRY @ CREG.INST-N @
    _ATGFO-G @ ATOOLG.REGISTRY-N @ = AND IF 0 EXIT THEN
    _ATGFO-INST @ _ATGFO-G @ ATOOLG.FOCUSED !
    _ATGFO-G @ ATOOLG-REFRESH ;

VARIABLE _ATGM-G

: ATOOLG-MANDATE!  ( mandate-run gateway -- status )
    DUP 0= IF 2DROP CBUS-S-INVALID EXIT THEN
    DUP _ATGM-G ! ATOOLG.CALL DCALL-MANDATE! ?DUP IF EXIT THEN
    _ATGM-G @ ATOOLG-REFRESH ;

: ATOOLG-MANDATE-CLEAR  ( gateway -- status )
    DUP 0= IF DROP CBUS-S-INVALID EXIT THEN
    DUP ATOOLG.CALL DCALL-MANDATE-CLEAR ?DUP IF NIP EXIT THEN
    ATOOLG-REFRESH ;

VARIABLE _ATGN-REG
VARIABLE _ATGN-BUS
VARIABLE _ATGN-CALLER

: ATOOLG-NEW  ( registry bus caller -- gateway ior )
    _ATGN-CALLER ! _ATGN-BUS ! _ATGN-REG !
    AGENT-TOOL-GATEWAY-SIZE ALLOCATE
    DUP IF EXIT THEN
    DROP DUP AGENT-TOOL-GATEWAY-SIZE 0 FILL
    _ATGN-BUS @ _ATGN-CALLER @ 2 PICK ATOOLG.CALL DCALL-INIT
    _ATGN-REG @ OVER ATOOLG.REGISTRY !
    DUP ATOOLG-REFRESH ?DUP IF
        >R DUP _ATOOLG-CATALOG-CLEAR DUP ATOOLG.CATALOG @ ?DUP IF FREE THEN
        FREE 0 R> EXIT
    THEN
    0 ;

VARIABLE _ATGF-A
VARIABLE _ATGF-U
VARIABLE _ATGF-G
VARIABLE _ATGF-INST
VARIABLE _ATGF-CAP

: _ATOOLG-FIND-ON  ( id-a id-u instance -- cap | 0 )
    DUP 0= IF DROP 2DROP 0 EXIT THEN
    CINST-DESC COMP-CAP-FIND ;

: ATOOLG-FIND  ( id-a id-u gateway -- instance cap | 0 0 )
    _ATGF-G ! _ATGF-U ! _ATGF-A !
    _ATGF-G @ _ATOOLG-LIVE-FOCUSED ?DUP IF
        DUP _ATGF-INST !
        _ATGF-A @ _ATGF-U @ ROT _ATOOLG-FIND-ON
        DUP IF
            DUP _ATOOLG-EXPOSED? IF
                _ATGF-INST @ OVER
                    CFENTRY-F-INVOKE CFENTRY-F-DISCLOSE-RESULT OR
                    _ATGF-G @ _ATOOLG-REQUIRED? IF
                    _ATGF-INST @ SWAP EXIT
                THEN
            THEN
        THEN DROP
    THEN
    _ATGF-G @ ATOOLG.REGISTRY @ CREG.INST-N @ 0 ?DO
        I _ATGF-G @ ATOOLG.REGISTRY @ CREG-INST-NTH
        DUP _ATGF-INST !
        _ATGF-A @ _ATGF-U @ ROT _ATOOLG-FIND-ON
        DUP IF
            DUP _ATOOLG-EXPOSED? IF
                _ATGF-INST @ OVER
                    CFENTRY-F-INVOKE CFENTRY-F-DISCLOSE-RESULT OR
                    _ATGF-G @ _ATOOLG-REQUIRED? IF
                    _ATGF-INST @ SWAP UNLOOP EXIT
                THEN
            THEN
        THEN DROP
    LOOP
    0 0 ;

\ Public gateway mutations defined above are wrapped here so their complete
\ bodies cannot race a completion callback.  Their internal calls remain
\ safe because the guard is recursive.
' ATOOLG-REFRESH CONSTANT _atoolg-refresh-xt
' ATOOLG-FOCUSED! CONSTANT _atoolg-focused-store-xt
' ATOOLG-MANDATE! CONSTANT _atoolg-mandate-store-xt
' ATOOLG-MANDATE-CLEAR CONSTANT _atoolg-mandate-clear-xt
' ATOOLG-FIND CONSTANT _atoolg-find-xt
' ATOOLG-NEW CONSTANT _atoolg-new-xt

: ATOOLG-REFRESH  ( gateway -- status )
    _atoolg-refresh-xt DCALL-GUARD WITH-GUARD ;

: ATOOLG-FOCUSED!  ( instance gateway -- status )
    _atoolg-focused-store-xt DCALL-GUARD WITH-GUARD ;

: ATOOLG-MANDATE!  ( mandate-run gateway -- status )
    _atoolg-mandate-store-xt DCALL-GUARD WITH-GUARD ;

: ATOOLG-MANDATE-CLEAR  ( gateway -- status )
    _atoolg-mandate-clear-xt DCALL-GUARD WITH-GUARD ;

: ATOOLG-FIND  ( id-a id-u gateway -- instance cap | 0 0 )
    _atoolg-find-xt DCALL-GUARD WITH-GUARD ;

: ATOOLG-NEW  ( registry bus caller -- gateway ior )
    \ CBR/gateway heap ownership is core-0-only under KDOS.  Reject worker
    \ construction before ALLOCATE and serialize the module constructor frame.
    COREID IF 2DROP DROP 0 CBUS-S-INVALID EXIT THEN
    _atoolg-new-xt DCALL-GUARD WITH-GUARD ;

VARIABLE _ATGT-G
VARIABLE _ATGT-ARGS
VARIABLE _ATGT-RUN
VARIABLE _ATGT-CALL-A
VARIABLE _ATGT-CALL-U
VARIABLE _ATGT-INST
VARIABLE _ATGT-CAP

\ Names the gateway's next call, of capability _ATGT-CAP on instance
\ _ATGT-INST in the runtime's run _ATGT-RUN, at _ATG-INVOCATION: by the
\ run, the gateway's revision and the instance's id and generation; or,
\ when the provider names the call, by the digest of the run, the
\ provider's call id and the tool's id.  The provider's identity is
\ folded in before the request is published, so no core can dispatch a
\ provisional invocation and consume the wrong automatic grant.
: _ATOOLG-INVOCATION!  ( -- )
    _ATGT-G @ _ATG-INVOCATION + DUP RID-CLEAR
    _ATGT-RUN @ OVER !
    _ATGT-G @ ATOOLG.CALL DCALL.REVISION @ OVER 8 + !
    _ATGT-INST @ CINST.ID @ OVER 16 + !
    _ATGT-INST @ CINST.GENERATION @ OVER 24 + !
    _ATGT-CALL-U @ IF
        SHA3-256-BEGIN
        DUP 8 SHA3-256-ADD
        _ATGT-CALL-A @ _ATGT-CALL-U @ SHA3-256-ADD
        _ATGT-CAP @ CAP-ID SHA3-256-ADD
        DUP SHA3-256-END
    THEN
    DROP ;

: _ATOOLG-TARGET-ERROR  ( status -- 0 0 0 0 0 0 status )
    >R 0 0 0 0 0 0 R> ;

\ A CAP-F-LINEAGE call's arguments, with its lineage filled
\ (exact-version.f): the gateway's own copy of them, less any lineage
\ they carry, plus the exact versions their content cites of the run's
\ sources, when it cites any.  It is the call's until the call is made,
\ and goes then.
VARIABLE _ATGF-SRC        \ the call's arguments
VARIABLE _ATGF-DST        \ the gateway's copy
VARIABLE _ATGF-N
VARIABLE _ATGF-J
CREATE _ATGF-LIST-RAW CV-SIZE 7 + ALLOT
: _ATGF-LIST  ( -- value ) _ATGF-LIST-RAW 7 + -8 AND ;
_ATGF-LIST CV-INIT

\ The text the call's content operand holds, or 0 0.
: _ATGF-CONTENT  ( -- a u )
    XVER-CONTENT$ _ATGF-SRC @ CV-MAP-FIND ?DUP 0= IF 0 0 EXIT THEN
    DUP CV-TYPE@ CV-T-STRING <> IF DROP 0 0 EXIT THEN
    DUP CV-DATA@ SWAP CV-LEN@ ;

: _ATGF-KEY$  ( entry -- a u ) CV-MAP-KEY DUP CV-DATA@ SWAP CV-LEN@ ;

: _ATGF-FAIL  ( -- status )
    _ATGF-DST @ CV-FREE _ATGF-LIST CV-FREE CBUS-S-NOMEM ;

\ Fills the arguments _ATGT-ARGS names, for the call _ATGT-G makes, and
\ points _ATGT-ARGS at the filled copy: 0, or CBUS-S-INVALID when the
\ content cites anything the run did not read, which the ledger's
\ refusal says, or CBUS-S-NOMEM.
: _ATOOLG-LINEAGE-ARGS  ( -- status )
    _ATGT-ARGS @ _ATGF-SRC !
    _ATGT-G @ _ATG-ARGS + DUP _ATGF-DST ! DUP CV-FREE CV-INIT
    _ATGF-SRC @ 0= IF CBUS-S-INVALID EXIT THEN
    _ATGF-SRC @ CV-TYPE@ CV-T-MAP <> IF 0 EXIT THEN
    _ATGF-LIST CV-FREE _ATGF-LIST CV-INIT
    _ATGF-CONTENT _ATGF-LIST _ATGT-G @ _ATG-CITATIONS + @ ACITE-LINEAGE
    ?DUP IF ACITE-S-UNREAD = IF CBUS-S-INVALID ELSE CBUS-S-NOMEM THEN EXIT THEN
    0 _ATGF-N !
    _ATGF-SRC @ CV-LEN@ 0 ?DO
        I _ATGF-SRC @ CV-MAP-NTH _ATGF-KEY$ XVER-LINEAGE$ STR-STR= 0= IF
            1 _ATGF-N +!
        THEN
    LOOP
    _ATGF-LIST CV-LEN@ IF 1 _ATGF-N +! THEN
    _ATGF-N @ _ATGF-DST @ CV-MAP! IF _ATGF-FAIL EXIT THEN
    0 _ATGF-J !
    _ATGF-SRC @ CV-LEN@ 0 ?DO
        I _ATGF-SRC @ CV-MAP-NTH DUP _ATGF-KEY$
        2DUP XVER-LINEAGE$ STR-STR= IF
            2DROP DROP
        ELSE
            _ATGF-J @ _ATGF-DST @ CV-MAP-SLOT! IF 2DROP _ATGF-FAIL UNLOOP EXIT THEN
            SWAP CV-MAP-VALUE SWAP CV-COPY IF _ATGF-FAIL UNLOOP EXIT THEN
            1 _ATGF-J +!
        THEN
    LOOP
    _ATGF-LIST CV-LEN@ IF
        XVER-LINEAGE$ _ATGF-J @ _ATGF-DST @ CV-MAP-SLOT! IF DROP _ATGF-FAIL EXIT THEN
        \ The list moves into its slot whole.
        _ATGF-LIST SWAP CV-SIZE MOVE _ATGF-LIST CV-INIT
    THEN
    _ATGF-LIST CV-FREE
    _ATGF-DST @ _ATGT-ARGS ! 0 ;

\ The tool a call names and the call's invocation, as DCALL-CALL takes
\ them, found under the gateway's guard; or a status.
: _ATOOLG-TARGET
  ( id-a id-u args run-id call-a call-u gateway -- instance cap args run-id id call status )
    _ATGT-G ! _ATGT-CALL-U ! _ATGT-CALL-A ! _ATGT-RUN ! _ATGT-ARGS !
    _ATGT-CALL-U @ 0<
    _ATGT-CALL-U @ 0> _ATGT-CALL-A @ 0= AND OR IF
        2DROP CBUS-S-INVALID _ATOOLG-TARGET-ERROR EXIT
    THEN
    _ATGT-G @ ATOOLG-FIND _ATGT-CAP ! _ATGT-INST !
    _ATGT-CAP @ 0= IF
        CBUS-S-NO-HANDLER _ATOOLG-TARGET-ERROR EXIT
    THEN
    _ATOOLG-INVOCATION!
    _ATGT-CAP @ CAP.FLAGS @ CAP-F-LINEAGE AND IF
        _ATOOLG-LINEAGE-ARGS ?DUP IF _ATOOLG-TARGET-ERROR EXIT THEN
    THEN
    _ATGT-INST @ _ATGT-CAP @ _ATGT-ARGS @ _ATGT-RUN @
    _ATGT-G @ _ATG-INVOCATION + _ATGT-G @ ATOOLG.CALL CBUS-S-OK ;

' _ATOOLG-TARGET CONSTANT _atoolg-target-xt

\ Frees the arguments the gateway filled for its last call: the call has
\ copied them.
: _ATOOLG-ARGS-FREE  ( gateway -- ) _ATG-ARGS + CV-FREE ;

\ Calls tool ID with ARGS for the runtime's run RUN-ID, naming the call by
\ the provider's call id CALL when CALL-U is not 0, through the gateway's
\ call (DCALL-CALL), which builds and seals the request under the guard
\ and publishes it only after releasing it.  A CBUS- or MRUN- status.
: ATOOLG-CALL-WITH-ID
  ( id-a id-u args run-id call-a call-u gateway -- status )
    \ Request construction owns KDOS heap storage and therefore remains on
    \ the owner core just like ATOOLG-NEW.  Reject before the guarded find.
    COREID IF 2DROP 2DROP 2DROP DROP CBUS-S-INVALID EXIT THEN
    DUP >R
    _atoolg-target-xt DCALL-GUARD WITH-GUARD ?DUP IF
        >R 2DROP 2DROP 2DROP R> R> _ATOOLG-ARGS-FREE EXIT
    THEN
    DCALL-CALL R> _ATOOLG-ARGS-FREE ;

: ATOOLG-CALL  ( id-a id-u args run-id gateway -- status )
    >R 0 0 R> ATOOLG-CALL-WITH-ID ;

\ Frees the gateway's call, then its catalog and itself.  FREE may release
\ the last retained MRUN, but the guard itself is module-owned, so
\ WITH-GUARD never dereferences the freed gateway.
: ATOOLG-FREE  ( gateway -- )
    DUP 0= IF DROP EXIT THEN
    DUP ATOOLG.CALL DCALL-FREE
    DUP _ATOOLG-ARGS-FREE
    DUP _ATOOLG-CATALOG-CLEAR
    DUP ATOOLG.CATALOG @ ?DUP IF FREE THEN
    FREE ;

' ATOOLG-FREE CONSTANT _atoolg-free-xt

: ATOOLG-FREE  ( gateway -- )
    _atoolg-free-xt DCALL-GUARD WITH-GUARD ;
