\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  run-authority.f - The service that gives an agent its run authority
\ =====================================================================
\  A host keeps one authority service for the agent its Practice names as
\  principal (runtime/practice-policy.f's PPOL-PRINCIPAL$).  The service
\  fills an access profile for a preset the Practice's policy holds, says
\  whether a profile is still one of them, and compiles one run's frozen
\  authority under a profile: a child Context the run owns, a Mandate and
\  a facet sized to the operations the preset reaches.  The agent wraps
\  them in its own run record; the host never builds it.
\
\  The record is a value the host owns.  Its words run the host's
\  callbacks with the host's data:
\    preset   ( selector profile data -- status )      AAP-S-*
\    valid    ( profile data -- flag )
\    compile  ( run-id profile data -- child mandate facet status )
\  COMPILE answers AUTHSVC-S-* statuses.  On success the caller owns the
\  child Context and the facet, which it frees once it has copied it; the
\  Mandate stays the host's until its next compile.  On failure all three
\  are 0.
\
\  The service also hands the agent two things only the host knows
\  (AUTHSVC-HOST!): the instance its tool requests go out as, one the
\  host registered, so a capability that looks its caller up finds it;
\  and the instance focus is on, which an operation binds first.
\    focused  ( data -- instance|0 )
\ =====================================================================

PROVIDED akashic-interop-runauth

REQUIRE access-profile.f

0x31485455414B41 CONSTANT AUTHSVC-MAGIC       \ "AKAUTH1"

0 CONSTANT AUTHSVC-S-OK
1 CONSTANT AUTHSVC-S-INVALID
2 CONSTANT AUTHSVC-S-NOMEM
3 CONSTANT AUTHSVC-S-DENIED      \ no Practice, policy or preset to compile

 0 CONSTANT _AUS-MAGIC
 8 CONSTANT _AUS-PRESET-XT  ( holds: xt( selector profile data -- status ) )
16 CONSTANT _AUS-VALID-XT  ( holds: xt( profile data -- flag ) )
24 CONSTANT _AUS-COMPILE-XT  ( holds: xt( run-id profile data -- child mandate facet status ) )
32 CONSTANT _AUS-DATA
40 CONSTANT _AUS-CALLER
48 CONSTANT _AUS-FOCUSED-XT  ( holds: xt( data -- instance ) )
56 CONSTANT AUTHSVC-SIZE

: AUTHSVC-INIT  ( preset-xt valid-xt compile-xt data service -- )
    >R
    0 R@ _AUS-CALLER + ! 0 R@ _AUS-FOCUSED-XT + !
    R@ _AUS-DATA + !
    R@ _AUS-COMPILE-XT + !
    R@ _AUS-VALID-XT + !
    R@ _AUS-PRESET-XT + !
    AUTHSVC-MAGIC R> _AUS-MAGIC + ! ;

: AUTHSVC-VALID?  ( service -- flag )
    DUP 0= IF DROP 0 EXIT THEN
    DUP _AUS-MAGIC + @ AUTHSVC-MAGIC =
    OVER _AUS-PRESET-XT + @ 0<> AND
    OVER _AUS-VALID-XT + @ 0<> AND
    SWAP _AUS-COMPILE-XT + @ 0<> AND ;

\ Fills PROFILE with the preset SELECTOR names in the Practice's policy.
: AUTHSVC-PRESET  ( selector profile service -- status )
    DUP AUTHSVC-VALID? 0= IF DROP 2DROP AAP-S-UNAVAILABLE EXIT THEN
    DUP _AUS-DATA + @ SWAP _AUS-PRESET-XT + @ EXECUTE ;

\ Whether PROFILE is still one of the policy's presets, field for field.
: AUTHSVC-PROFILE?  ( profile service -- flag )
    DUP AUTHSVC-VALID? 0= IF 2DROP 0 EXIT THEN
    DUP _AUS-DATA + @ SWAP _AUS-VALID-XT + @ EXECUTE ;

\ Compiles one run's frozen authority under PROFILE.
: AUTHSVC-COMPILE  ( run-id profile service -- child mandate facet status )
    DUP AUTHSVC-VALID? 0= IF DROP 2DROP 0 0 0 AUTHSVC-S-DENIED EXIT THEN
    DUP _AUS-DATA + @ SWAP _AUS-COMPILE-XT + @ EXECUTE ;

\ The host's instance an agent's tool requests go out as, and its word
\ that names the instance focus is on ( data -- instance|0 ).
: AUTHSVC-HOST!  ( caller focused-xt service -- )
    TUCK _AUS-FOCUSED-XT + ! _AUS-CALLER + ! ;

\ The instance an agent's tool requests go out as, or 0.
: AUTHSVC-CALLER  ( service -- instance|0 )
    DUP AUTHSVC-VALID? 0= IF DROP 0 EXIT THEN _AUS-CALLER + @ ;

\ The instance focus is on, which an operation binds first, or 0.
: AUTHSVC-FOCUSED  ( service -- instance|0 )
    DUP AUTHSVC-VALID? 0= IF DROP 0 EXIT THEN
    DUP _AUS-FOCUSED-XT + @ ?DUP 0= IF DROP 0 EXIT THEN
    SWAP _AUS-DATA + @ SWAP EXECUTE ;
