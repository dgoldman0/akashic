\ SPDX-FileCopyrightText: 2026 Daniel Goldman
\ SPDX-License-Identifier: Apache-2.0
\ =====================================================================
\  intent-locator.f - The selector a request's locator gives
\ =====================================================================
\  An applet that posts an intent, such as resource.open, names what it
\  asks about in the request's arguments: a VFS locator, a qualified
\  locator, or a resource reference.  CINT-LOCATOR-SELECTOR fills an
\  intent selector's owner and kind from that locator, so the router
\  (intent.f) takes only the handlers that can serve the thing named: a
\  handler that declares an owner, kind or media type is left out when
\  the selector names another, and none is ever chosen by priority.
\
\    vfs://<place>/<path>   kind CINT-KIND-FILE$, "file"
\    a qualified locator    owner, its owner
\    a resource reference   kind, the component of the live instance that
\                           projects it, when the caller's resolver finds one
\
\  A qualified locator names its owner and nothing of its kind, so the
\  owner's handler takes it and checks what its identity names.  A map
\  that is no locator itself, such as a send's arguments, names what it
\  is addressed to under destination, a qualified locator, whose owner the
\  selector names in the same way.  Anything else leaves both empty, as
\  does a reference nothing projects.  A
\  handler of files then serves a file, a handler that declares the owner
\  and kind of what it opens, such as a collection, never receives a file
\  or another owner's resource, and a request that names neither leaves
\  the router to decide among every handler as before.
\
\  The resolver is the caller's view of what is live, XT
\  ( reference data -- instance | 0 ): Desk's resource registry, for one.
\  The owner a selector names lies in this module's copy of the locator,
\  and the kind in the instance's descriptor or a constant, so the
\  selector holds until the next call.
\
\  Public API:
\    CINT-LOCATOR-SELECTOR  ( value resolve-xt data selector -- )
\ =====================================================================

PROVIDED akashic-interop-intent-locator

REQUIRE intent.f
REQUIRE resource.f
REQUIRE qualified-locator.f
REQUIRE value.f
REQUIRE ../runtime/registry.f

VARIABLE _CILS-XT  ( holds: xt( reference data -- instance ) )
VARIABLE _CILS-DATA
VARIABLE _CILS-S
CREATE _CILS-REF-RAW RREF-SIZE 7 + ALLOT
_CILS-REF-RAW 7 + -8 AND CONSTANT _CILS-REF
CREATE _CILS-LOC-RAW QLOC-SIZE 7 + ALLOT
_CILS-LOC-RAW 7 + -8 AND CONSTANT _CILS-LOC

\ The kind of the live instance the resolver finds projecting REFERENCE:
\ its component's id; none when it finds nothing.
: _CILS-KIND!  ( reference -- )
    _CILS-DATA @ _CILS-XT @ ?DUP 0= IF 2DROP EXIT THEN EXECUTE
    ?DUP 0= IF EXIT THEN
    CINST-DESC ?DUP 0= IF EXIT THEN
    DUP COMP.ID-A @ _CILS-S @ CINTS.KIND-A !
    COMP.ID-U @ _CILS-S @ CINTS.KIND-U ! ;

\ A resource value: a VFS locator, or a resource reference.
: _CILS-RESOURCE  ( value -- )
    DUP CV-DATA@ OVER CV-LEN@ IRES-VFS-PARSE IF
        2DROP 2DROP DROP
        CINT-KIND-FILE$ _CILS-S @ CINTS.KIND-U ! _CILS-S @ CINTS.KIND-A ! EXIT
    THEN
    2DROP 2DROP
    _CILS-REF IRES-RREF@ IRES-S-OK <> IF EXIT THEN
    _CILS-REF _CILS-KIND! ;

\ A qualified locator: its owner.  A map that is none names what it is
\ addressed to under destination.
: _CILS-LOCATOR  ( value -- )
    DUP _CILS-LOC QLOC-VALUE@ QLOC-S-OK <> IF
        S" destination" ROT CV-MAP-FIND ?DUP 0= IF EXIT THEN
        DUP CV-TYPE@ CV-T-MAP <> IF DROP EXIT THEN
        _CILS-LOC QLOC-VALUE@ QLOC-S-OK <> IF EXIT THEN
    ELSE
        DROP
    THEN
    _CILS-LOC QLOC-OWNER$ _CILS-S @ CINTS.OWNER-U ! _CILS-S @ CINTS.OWNER-A ! ;

\ CINT-LOCATOR-SELECTOR ( value resolve-xt data selector -- )
\   Names in SELECTOR's owner and kind what VALUE, a request's
\   arguments, locates; RESOLVE-XT ( reference data -- instance | 0 ),
\   or 0, says what is live.  SELECTOR's owner and kind are emptied first.
: CINT-LOCATOR-SELECTOR  ( value resolve-xt data selector -- )
    _CILS-S ! _CILS-DATA ! _CILS-XT !
    0 _CILS-S @ CINTS.OWNER-A ! 0 _CILS-S @ CINTS.OWNER-U !
    0 _CILS-S @ CINTS.KIND-A ! 0 _CILS-S @ CINTS.KIND-U !
    DUP 0= IF DROP EXIT THEN
    DUP CV-TYPE@ CASE
        CV-T-RESOURCE OF _CILS-RESOURCE ENDOF
        CV-T-MAP OF _CILS-LOCATOR ENDOF
        >R DROP R>
    ENDCASE ;
