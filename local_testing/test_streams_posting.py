#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Streams posts a person's exact version, and lists the drafts for Bluesky.

The posting part of tui/applets/streams/streams.f.  A Streams instance runs
headless as a live instance whose endpoint lends it what Desk's Practice
lends it: its home, a folder of a RAM volume where its sources' store opens
and the Bluesky destination posts through the store's outbox; the
Practice's bindings, whose drafts role names a Library collection and whose
destination role names the Bluesky destination; and the Bluesky account
service, signed in as alice.test but lending no session, so no post leaves
the machine.  The intents Streams posts are taken as
Desk's router would take them, for the suite to answer as Library and Pad
would.

The suite checks that streams.destination.send takes only the person's own
approved request for Streams' destination, with the version's text at its
digest, where the Practice binds the destination, and answers the post's
delivery as an identity locator naming the post's key; that its
preview names the account and the exact text and sends nothing; that
delivery.read answers how a post goes, and of a post with a mention, that
it waits while its handles are looked up and why it failed when a lookup
failed, within the bound it declares; that New post asks Library's status,
then for a new draft in the drafts collection written for the destination,
then Pad to edit it with the destination's profile, and says which binding
a Practice lacks; that the drafts view
reads the collection a page at a time, lists the drafts written for the
destination of which no post was delivered, draws them as cards and opens
one in Pad; and that a post whose outcome is not known goes to Library to
be recorded on its document, again after a while when Library does not
take it, and again when the post is followed.

The destination is a later root, which Streams loads the first time a
person sends a post or reads a delivery.  Most checks run on a machine
whose boot loads it, as a composition that names it does, so Streams finds
its entries at once.  The checks of the first use run on a machine whose
system volume carries it as an image's does (native_forth.py's
carry_later): the first send, or a read before any send, loads it through
KDOS's module loader and a second send loads nothing; Desk's review asks
for it, and the tick after its notice is painted loads it; a load that
fails refuses the send with a notice, and the next send loads it; and a
system that does not carry it says so and shows no review.
"""

from __future__ import annotations

import hashlib

from native_forth import SOURCE_ROOT, SYSTEM_VOLUME_MODULE, NativeForth
from toolchain.image.closure import dependency_closure


PRELUDE = r"""
\ ---- A RAM volume whose /records/own is Streams' home ----
VARIABLE VA
: T-VOLUME  ( -- )
    16777216 A-XMEM ARENA-NEW IF -1 THROW THEN
    VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN VA !
    S" records" VA @ VFS-MKDIR THROW
    S" /records" VA @ VFS-CD? THROW  S" own" VA @ VFS-MKDIR THROW
    S" /" VA @ VFS-CD? THROW ;
T-VOLUME
VARIABLE PVA  VARIABLE D-REC  VARIABLE T-SET  VARIABLE T-PLACE
: T-PLACES  ( -- )
    S" va" PLACES-VOLUME THROW PVA !  VA @ PVA @ PVOL-ATTACH THROW
    S" records" S" /records" PLACE-WRITABLE PVA @ PLACES-DECLARE THROW
        D-REC ! ;
T-PLACES
: T-HOME  ( access -- )
    PLSET-NEW THROW T-SET !
    DUP D-REC @ T-SET @ PLSET-GRANT THROW T-PLACE !
    S" own" T-PLACE @ T-SET @ PLSET-GRANT-IN THROW
    T-SET @ PLSET-HOME! ;
PLACE-WRITABLE T-HOME
\ The wall clock posts are stamped with.
1765700000000 EPOCH!

\ ---- The Practice's bindings: a Library collection for its drafts, and
\ ---- the Bluesky destination ----
CREATE BB-RAW PBB-SIZE 7 + ALLOT  BB-RAW 7 + -8 AND CONSTANT BB
CREATE COL-REF RREF-SIZE ALLOT  COL-REF RREF-INIT  COL-REF RREF.ID 32 67 FILL
CREATE COL-LOC QLOC-SIZE ALLOT
S" org.akashic.library" COL-REF COL-LOC QLOC-IDENTITY! THROW
CREATE BSKY-REF RREF-SIZE ALLOT  BSKY-REF RREF-INIT
SPDEST-DESTINATION-ID BSKY-REF RREF.ID RID-COPY
CREATE BSKY-LOC QLOC-SIZE ALLOT
S" org.akashic.streams" BSKY-REF BSKY-LOC QLOC-IDENTITY! THROW
\ Views of four Practices: VW binds both, VW0 neither, VW-DEST the
\ destination alone and VW-DRAFTS the drafts alone.
: T-VIEW-NEW  ( -- view )
    HERE 7 + -8 AND HERE - ALLOT HERE PBVIEW-SIZE ALLOT DUP PBVIEW-INIT ;
T-VIEW-NEW CONSTANT VW  T-VIEW-NEW CONSTANT VW0
T-VIEW-NEW CONSTANT VW-DEST  T-VIEW-NEW CONSTANT VW-DRAFTS
VARIABLE T-AT
\ A record of the drafts, when DRAFTS?, and the destination, when DEST?,
\ which VIEW reads.
: T-BINDINGS  ( drafts? dest? view -- )
    >R BB PBB-INIT  0 T-AT !
    SWAP IF
        S" drafts" S" Drafts" PBND-RESOURCES BB PBB-BINDING+ THROW DROP
        S" org.akashic.library" COL-LOC T-AT @ BB PBB-RESOURCE!
        PBND-RESOURCES T-AT @ S" drafts" BB PBB-ROLE+ THROW  1 T-AT +!
    THEN
    IF
        S" bluesky" S" Bluesky" PBND-RESOURCES BB PBB-BINDING+ THROW DROP
        S" org.akashic.streams" BSKY-LOC T-AT @ BB PBB-RESOURCE!
        PBND-RESOURCES T-AT @ S" destination" BB PBB-ROLE+ THROW
    THEN
    BB PBB-BUILD THROW DROP 0 R> PBVIEW-SET  BB PBB-FREE ;
-1 -1 VW T-BINDINGS  0 -1 VW-DEST T-BINDINGS  -1 0 VW-DRAFTS T-BINDINGS
\ The bindings Desk lends.
VARIABLE T-VIEW  VW T-VIEW !

\ ---- The account: alice.test, signed in, lending no session ----
CREATE ACCT ATAS-SIZE ALLOT
VARIABLE T-SIGNED  -1 T-SIGNED !
VARIABLE T-LENDS  0 T-LENDS !
: T-OPEN-XT  ( context -- ) DROP ;
: T-LEND  ( exchange context -- status )
    2DROP 1 T-LENDS +! ATACCT-S-SIGNED-OUT ;
: T-RETURN  ( exchange context -- status ) 2DROP ATACCT-S-OK ;
: T-HANDLE  ( context -- a u )
    DROP T-SIGNED @ IF S" alice.test" ELSE 0 0 THEN ;
: T-DID  ( context -- a u )
    DROP T-SIGNED @ IF S" did:plc:abcdefghijklmnopqrstuvwx" ELSE 0 0 THEN ;
' T-OPEN-XT 0 ACCT ATAS-INIT
' T-LEND ' T-RETURN ' T-HANDLE ' T-DID ACCT ATAS-LENDER!

\ ---- Streams, a live instance whose endpoint lends it Desk's services ----
_STREAMS-COMP-SETUP
STREAMS-COMP-DESC CINST-NEW THROW CONSTANT SI
CREATE SEP IENDPOINT-SIZE ALLOT  SEP IENDPOINT-INIT
: T-SERVICE  ( id-a id-u caller context -- service | 0 )
    2DROP
    2DUP S" org.akashic.practice.bindings" STR-STR= IF 2DROP T-VIEW @ EXIT THEN
    2DUP S" org.akashic.fs.places" STR-STR= IF 2DROP T-SET @ EXIT THEN
    2DUP ATAS-ID$ STR-STR= IF 2DROP ACCT EXIT THEN
    2DROP 0 ;
\ The last intent Streams posted, and how many it posted.
CREATE T-ID 40 ALLOT  VARIABLE T-ID-U  VARIABLE T-REQ  VARIABLE T-ASKED
0 T-REQ !  0 T-ASKED !
: T-INTENT  ( id-a id-u request context -- status )
    DROP T-REQ ! 40 MIN DUP T-ID-U ! T-ID SWAP CMOVE
    1 T-ASKED +! CBUS-S-OK ;
' T-SERVICE SEP IEND.SERVICE-XT !  ' T-INTENT SEP IEND.INTENT-XT !
SEP SI CINST.ENDPOINT !
: T-ID$  ( -- a u ) T-ID T-ID-U @ ;
: ARGS  ( -- value ) T-REQ @ CBR.ARGS ;
: RES  ( -- value ) T-REQ @ CBR.RESULT ;
\ The intent Streams posted last is answered with STATUS, as its owner
\ answers: its callback runs.
: T-ANSWER  ( status -- )
    T-REQ @ CBR.STATUS ! T-REQ @ DUP CBR.COMPLETE-XT @ EXECUTE ;
: TICK  ( -- ) SI _STM-ACTIVATE _STM-POSTS-TICK ;
: TOAST$  ( -- a u ) _ASHELL-TOAST-MSG 2@ ;
\ What was asked last, and how many requests so far.
: ASKED.  ( -- ) T-ID$ TYPE SPACE T-ASKED @ . CR ;

\ Streams as it opens on an 80-by-24 screen: its home's folder, the
\ sources' store there and the destination on its outbox.
80 24 SCR-NEW SCR-USE
: T-UP  ( -- )
    SI _STM-ACTIVATE
    0 0 24 80 RGN-NEW _STM-PANEL-INIT
    _STM-HOME-BIND _STM-FEEDS-OPEN _STM-POSTS-OPEN
    _STM-DEST 0<> . CR ;

\ ---- Reading values ----
CREATE T-REF RREF-SIZE ALLOT
CREATE T-LOC QLOC-SIZE ALLOT
CREATE T-LOC2 QLOC-SIZE ALLOT
CREATE T-DIG 32 ALLOT
CREATE T-HEX 64 ALLOT
: SLOT  ( map key-a key-u index -- map child ) 3 PICK CV-MAP-SLOT! THROW ;
\ The string under KEY, or - when there is none.
: S.  ( key-a key-u map -- )
    CV-MAP-FIND ?DUP IF
        DUP CV-TYPE@ CV-T-STRING = IF
            DUP CV-DATA@ SWAP CV-LEN@ TYPE
        ELSE
            DROP ." ~"
        THEN
    ELSE ." -" THEN SPACE ;
: N.  ( key-a key-u map -- )
    CV-MAP-FIND ?DUP IF CV-DATA@ . ELSE ." - " THEN ;
\ The length of the string under KEY.
: LEN.  ( key-a key-u map -- )
    CV-MAP-FIND ?DUP IF CV-LEN@ . ELSE ." - " THEN ;
\ A resource reference: the first byte of its id.
: R.  ( key-a key-u map -- )
    CV-MAP-FIND ?DUP IF
        T-REF IRES-RREF@ IF ." bad " ELSE T-REF RREF.ID C@ . THEN
    ELSE ." - " THEN ;
\ A locator into T-LOC2: its owner and the first byte of its id.
: L.  ( key-a key-u map -- )
    CV-MAP-FIND ?DUP IF
        T-LOC2 QLOC-VALUE@ IF ." bad " EXIT THEN
        T-LOC2 QLOC-OWNER$ TYPE SPACE T-LOC2 QLOC.REF RREF.ID C@ .
    ELSE ." - " THEN ;
\ Whether T-LOC2 locates Streams' destination.
: DEST?  ( -- flag ) T-LOC2 QLOC.REF RREF.ID SPDEST-DESTINATION-ID RID= ;

\ ---- The send's request, as Pad's Post asks for it ----
CREATE DOC-REF RREF-SIZE ALLOT  DOC-REF RREF-INIT  DOC-REF RREF.ID 32 68 FILL
CREATE DEST-REF RREF-SIZE ALLOT
VARIABLE T-WHO  VARIABLE T-FLAGS  VARIABLE T-DOWNER-A  VARIABLE T-DOWNER-U
VARIABLE SA  VARIABLE SU  VARIABLE SREV  VARIABLE T-BADDIG
: OURS  ( -- ) S" org.akashic.streams" T-DOWNER-U ! T-DOWNER-A ! ;
: THEIRS  ( -- ) S" org.akashic.other" T-DOWNER-U ! T-DOWNER-A ! ;
: POST$  ( -- a u ) S" Hello #world from https://example.test/a" ;
: POST-M$  ( -- a u ) S" Thanks @bob.example.com for this" ;
\ The person's approved request to post A U, version REVISION of the
\ draft, to the destination T-DOWNER names, at the text's own digest
\ unless T-BADDIG is set.
: SEND-REQ  ( a u revision -- request )
    SREV ! SU ! SA !
    CBR-NEW THROW >R
    T-WHO @ R@ CBR.PRINCIPAL !  T-FLAGS @ R@ CBR.FLAGS !
    5 R@ CBR.ARGS CV-MAP! THROW
    R@ CBR.ARGS
    S" destination" 0 SLOT >R
        DEST-REF RREF-INIT SPDEST-DESTINATION-ID DEST-REF RREF.ID RID-COPY
        T-DOWNER-A @ T-DOWNER-U @ DEST-REF T-LOC QLOC-IDENTITY! THROW
        T-LOC R> QLOC-VALUE! THROW
    S" resource" 1 SLOT DOC-REF SWAP IRES-RREF! THROW
    S" domain_revision" 2 SLOT SREV @ SWAP CV-INT!
    S" content_digest" 3 SLOT >R
        SA @ SU @ T-DIG SHA3-256-HASH
        T-BADDIG @ IF 1 T-DIG +! THEN
        T-DIG T-HEX SHA3-256->HEX DROP
        T-HEX 64 R> CV-STRING! THROW
    S" content" 4 SLOT SA @ SU @ ROT CV-STRING! THROW
    DROP R> ;
: SEND  ( a u revision -- request status )
    SEND-REQ DUP SI _STM-CAP-SEND-H ;
\ The delivery a send answered, into T-LOC2: its status, its owner, and
\ whether it names the post's key, which the destination took.
: DELIVERY.  ( request -- )
    S" delivery" ROT CBR.RESULT L.
    T-LOC2 QLOC.REF RREF.ID _STM-DEST-KEY RID= . CR ;
\ How the post T-LOC2 names goes, as delivery.read answers.
: FOLLOW.  ( -- )
    CBR-NEW THROW >R
    T-LOC2 R@ CBR.ARGS QLOC-VALUE! THROW
    R@ SI _STM-CAP-DELIVERY-H . S" state" R@ CBR.RESULT S. CR
    R> CBR-FREE ;
\ All delivery.read says of it: its state, the reason it failed before the
\ outbox, and the handle that did not resolve.
: FOLLOW-ALL.  ( -- )
    CBR-NEW THROW >R
    T-LOC2 R@ CBR.ARGS QLOC-VALUE! THROW
    R@ SI _STM-CAP-DELIVERY-H . S" state" R@ CBR.RESULT S.
    S" reason" R@ CBR.RESULT S. S" unresolved" R@ CBR.RESULT S. CR
    R> CBR-FREE ;
\ The answer's length in compact JSON, as a delegated run measures it.
CREATE T-JSON 1024 ALLOT
: FOLLOW-BYTES.  ( -- )
    CBR-NEW THROW >R
    T-LOC2 R@ CBR.ARGS QLOC-VALUE! THROW
    R@ SI _STM-CAP-DELIVERY-H .
    R@ CBR.RESULT T-JSON 1024 IVJSON-ENCODE . . CR
    R> CBR-FREE ;

\ ---- Library's answers ----
CREATE NEW-REF RREF-SIZE ALLOT  NEW-REF RREF-INIT  NEW-REF RREF.ID 32 78 FILL
CREATE SEAL 32 ALLOT  SEAL 32 5 FILL
: STATUS-ANSWER  ( generation -- )
    >R 2 RES CV-MAP! THROW RES
    S" ready" 0 SLOT -1 SWAP CV-BOOL!
    S" logical_generation" 1 SLOT R> SWAP CV-INT! DROP
    CBUS-S-OK T-ANSWER ;
: CREATED-ANSWER  ( -- )
    1 RES CV-MAP! THROW RES
    S" resource" 0 SLOT NEW-REF SWAP IRES-RREF! THROW DROP
    CBUS-S-OK T-ANSWER ;
: DESCRIBED-ANSWER  ( -- )
    3 RES CV-MAP! THROW RES
    S" collection_domain_revision" 0 SLOT 3 SWAP CV-INT!
    S" request_digest" 1 SLOT >R
        SEAL T-HEX SHA3-256->HEX DROP T-HEX 64 R> CV-STRING! THROW
    S" title" 2 SLOT >R S" Posts" R> CV-STRING! THROW DROP
    CBUS-S-OK T-ANSWER ;
\ A row of a facts page: document ID-byte RW-ID, titled RW-T, written for
\ the destination when RW-DEST, with one delivery of outcome RW-O when
\ RW-OU is not zero.
VARIABLE PG-LIST  VARIABLE RW-ID  VARIABLE RW-TA  VARIABLE RW-TU
VARIABLE RW-DEST  VARIABLE RW-OA  VARIABLE RW-OU
CREATE ROW-REF RREF-SIZE ALLOT
: ROW!  ( index -- )
    PG-LIST @ CV-LIST-NTH >R
    5 R@ CV-MAP! THROW R@
    S" resource" 0 SLOT >R
        ROW-REF RREF-INIT ROW-REF RREF.ID 32 RW-ID @ FILL
        ROW-REF R> IRES-RREF! THROW
    S" domain_revision" 1 SLOT 2 SWAP CV-INT!
    S" title" 2 SLOT >R RW-TA @ RW-TU @ R> CV-STRING! THROW
    S" destination" 3 SLOT
        RW-DEST @ IF >R SPDEST-PROFILE$ R> CV-STRING! THROW ELSE CV-NULL! THEN
    S" deliveries" 4 SLOT
        RW-OU @ IF
            1 OVER CV-LIST! THROW
            0 SWAP CV-LIST-NTH >R 1 R@ CV-MAP! THROW R@
            S" outcome" 0 SLOT >R RW-OA @ RW-OU @ R> CV-STRING! THROW
            DROP R> DROP
        ELSE
            0 SWAP CV-LIST! THROW
        THEN
    DROP R> DROP ;
: ROW  ( id title-a title-u dest? outcome-a outcome-u index -- )
    >R RW-OU ! RW-OA ! RW-DEST ! RW-TU ! RW-TA ! RW-ID ! R> ROW! ;
\ The first page: a draft for Bluesky, notes for no destination, a draft
\ posted, and a draft whose post may have arrived; more follows.
: PAGE-1  ( -- )
    2 RES CV-MAP! THROW RES
    S" documents" 0 SLOT 4 OVER CV-LIST! THROW PG-LIST !
    65 S" First draft" -1 0 0 0 ROW
    66 S" Notes" 0 0 0 1 ROW
    67 S" Posted draft" -1 S" delivered" 2 ROW
    68 S" Lost draft" -1 S" uncertain" 3 ROW
    S" next" 1 SLOT >R S" c1" R> CV-STRING! THROW DROP
    CBUS-S-OK T-ANSWER ;
: PAGE-2  ( -- )
    2 RES CV-MAP! THROW RES
    S" documents" 0 SLOT 1 OVER CV-LIST! THROW PG-LIST !
    69 S" Second draft" -1 0 0 0 ROW
    S" next" 1 SLOT CV-NULL! DROP
    CBUS-S-OK T-ANSWER ;
\ The screen's rows, each closed by a bar.
: SCREEN.  ( -- )
    SCR-H 0 DO
        SCR-W 0 DO
            J I SCR-GET DUP CELL-ATTRS@ CELL-A-CONT AND IF
                DROP
            ELSE
                CELL-CP@ DUP 32 < OVER 126 > OR IF DROP [CHAR] ? THEN EMIT
            THEN
        LOOP ." |" CR
    LOOP ;
: DRAW  ( -- ) SI _STM-ACTIVATE _STM-PANEL WDG-DRAW ;

\ ---- A post's lookups failing ----
\ "@" and the longest handle, 253 bytes in four labels.
CREATE T-LONG 254 ALLOT
: T-LONG!  ( -- )
    [CHAR] @ T-LONG C!
    T-LONG 1+ 63 [CHAR] a FILL  [CHAR] . T-LONG 64 + C!
    T-LONG 65 + 63 [CHAR] b FILL  [CHAR] . T-LONG 128 + C!
    T-LONG 129 + 63 [CHAR] c FILL  [CHAR] . T-LONG 192 + C!
    T-LONG 193 + 61 [CHAR] d FILL ;
T-LONG!

\ ---- Driving the outbox's attempt to an outcome not known ----
CREATE T-ATT STREAMS-OPATT-SIZE ALLOT
CREATE T-COMP STREAMS-SPOOL-COMPLETION-SIZE ALLOT
CREATE T-AID RID-SIZE ALLOT
CREATE T-KEY RID-SIZE ALLOT
: T-SPOOL  ( -- spool work ) _STM-FEEDS FEEDSRC-STORE@ DROP DROP ;
\ The attempt T-AID names starts, and whether it arrived is not known.
: T-UNCERTAIN  ( -- )
    T-AID 1 _STM-NOW-MS 1000 + T-ATT T-SPOOL STREAMS-SPOOL-ACTIVATE .
    T-COMP STREAMS-SPOOL-COMPLETION-INIT DROP
    STREAMS-OPATT-STATE-INDETERMINATE T-COMP SPOOLCOMP.STATE !
    STREAMS-OPATT-EFFECT-UNCERTAIN T-COMP SPOOLCOMP.EFFECT !
    STREAMS-OPATT-REASON-TIMEOUT T-COMP SPOOLCOMP.REASON !
    _STM-NOW-MS 2000 + T-COMP SPOOLCOMP.FINISHED-MS !
    T-AID T-ATT SOPATT.RECORD-REVISION @ T-COMP T-ATT T-SPOOL
        STREAMS-SPOOL-TERMINALIZE . CR ;
\ The delivery Streams asks Library to record.
: RECORD.  ( -- )
    ASKED.
    S" resource" ARGS R.  S" domain_revision" ARGS N.
    S" content_digest" ARGS S. CR
    S" attempt" ARGS S. CR
    S" outcome" ARGS S.  S" destination" ARGS S.
    S" uri" ARGS LEN. S" cid" ARGS LEN. CR ;
"""

# The waiting post the last send took fails before the outbox, for WHY,
# naming "@" and its handle, A U: as a lookup that failed leaves it.  It
# reads the destination's own state, so it compiles once the destination
# has loaded.
PENDING_FAIL = r"""
: T-FAIL  ( a u why -- )
    _STM-DEST-KEY _STM-DEST _SPD-RT _SPD-PENDING-FIND >R
    R@ _SPP-WHY + !
    DUP R@ _SPP-UNRESOLVED-U + ! R@ _SPP-UNRESOLVED + SWAP MOVE
    _SPP-FAILED R> _SPP-STATE + ! ;
"""

# Streams with its destination loaded at boot.
SUITE = NativeForth(
    ("tui/applets/streams/streams.f", "tui/applets/streams/post-destination.f"),
    system_modules=("networking.f",),
    prelude=tuple((PRELUDE + PENDING_FAIL).strip().splitlines()),
)

# Module sources of a system whose medium fails, and of one that holds no
# module.  T-SOURCE serves the system volume's modules, as SYSVOL-SOURCE
# does, except that while T-BREAK is set it fails to read
# atproto/resolve-handle.f, which the destination needs, as a medium that
# fails partway through a load; T-NONE finds nothing.
FIRST_USE_PRELUDE = r"""
VARIABLE T-BREAK  0 T-BREAK !
VARIABLE T-NAMED  0 T-NAMED !
CREATE T-SOURCE /MODULE-SOURCE ALLOT
: T-RESOLVE  ( c-addr u file source -- ior )
    DROP >R
    2DUP DUP 16 < IF 2DROP 0 ELSE + 16 - 16 S" resolve-handle.f" COMPARE 0= THEN
    T-NAMED !
    R> SYSVOL-SOURCE DUP MS.RESOLVE @ EXECUTE ;
: T-READ  ( addr file source -- ior )
    DROP T-BREAK @ T-NAMED @ AND IF 2DROP -77 EXIT THEN
    SYSVOL-SOURCE DUP MS.READ @ EXECUTE ;
: T-DIR@  ( source -- token ) DROP SYSVOL-SOURCE DUP MS.DIR@ @ EXECUTE ;
: T-DIR!  ( token source -- ) DROP SYSVOL-SOURCE DUP MS.DIR! @ EXECUTE ;
' T-RESOLVE T-SOURCE MS.RESOLVE !  ' T-READ T-SOURCE MS.READ !
' T-DIR@ T-SOURCE MS.DIR@ !  ' T-DIR! T-SOURCE MS.DIR! !
SYSVOL-SOURCE MS.CONTEXT @ T-SOURCE MS.CONTEXT !
CREATE T-NONE /MODULE-SOURCE ALLOT
: T-NONE-RESOLVE  ( c-addr u file source -- ior ) 2DROP 2DROP MS-E-NOT-FOUND ;
: T-NONE-READ  ( addr file source -- ior ) 2DROP DROP MS-E-NOT-FOUND ;
: T-NONE-DIR@  ( source -- token ) DROP 0 ;
: T-NONE-DIR!  ( token source -- ) 2DROP ;
' T-NONE-RESOLVE T-NONE MS.RESOLVE !  ' T-NONE-READ T-NONE MS.READ !
' T-NONE-DIR@ T-NONE MS.DIR@ !  ' T-NONE-DIR! T-NONE MS.DIR! !
\ Whether the destination has loaded and this instance's is open, and the
\ modules loaded so far.
: LOADED.  ( -- ) SPDEST-ENTRIES @ 0<> . _STM-DEST 0<> . _MOD-COUNT . CR ;
"""

# Streams whose system volume carries its destination, as an image's does.
FIRST_USE = NativeForth(
    ("tui/applets/streams/streams.f",),
    system_modules=("networking.f",),
    prelude=tuple((PRELUDE + FIRST_USE_PRELUDE).strip().splitlines()),
    carry_later=True,
)
# The modules the first use loads: the destination and what it needs that
# the boot does not load.
FIRST_USE_BOOT = ("tui/applets/streams/streams.f", SYSTEM_VOLUME_MODULE)
FIRST_USE_LOADS = len(
    set(dependency_closure(
        SOURCE_ROOT, FIRST_USE_BOOT + ("tui/applets/streams/post-destination.f",)))
    - set(dependency_closure(SOURCE_ROOT, FIRST_USE_BOOT))
)


def run(lines: list[str], suite: NativeForth = SUITE) -> list[str]:
    output = suite.run(lines, 4_000_000_000).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.rstrip() for line in output.replace("\r", "").split("\n")
            if line.strip()]


def digest_hex(text: str) -> str:
    return hashlib.sha3_256(text.encode()).hexdigest()


POST = "Hello #world from https://example.test/a"
CBUS_OK, CBUS_INVALID, CBUS_NOT_FOUND, CBUS_DENIED = 0, 1, 2, 5
CBUS_NEEDS_APPROVAL, CBUS_FAILED = 6, 10
PROFILE = "org.akashic.streams/bluesky.post"


def test_posting_is_declared_as_the_persons_external_act():
    """Send leaves the machine and persists, with a preview for Desk's
    review; reading a delivery observes, within its stated bound; and
    Streams' owner declares the two as resource.send and delivery.read."""
    rows = run([
        ": CAP.  ( cap -- )",
        "    DUP CAP.ID-A @ OVER CAP.ID-U @ TYPE SPACE",
        "    DUP CAP.EFFECTS @ CAP-E-EXTERNAL CAP-E-PERSIST OR = .",
        "    DUP CAP.EFFECTS @ CAP-E-OBSERVE = .",
        "    DUP CAP.PREVIEW-XT @ 0<> .",
        "    CAP.MAX-RESULT @ DUP CAP-RESULT-ANY = IF DROP .\" any\" ELSE . THEN CR ;",
        "STREAMS-CAP-DESTINATION-SEND CAP.",
        "STREAMS-CAP-DELIVERY-READ CAP.",
        ": INTENT.  ( index -- )",
        "    STREAMS-INTENT DUP CINTD.ID-A @ OVER CINTD.ID-U @ TYPE SPACE",
        "    DUP CINTD.OWNER-A @ OVER CINTD.OWNER-U @ TYPE SPACE",
        "    CINTD.CAP @ . CR ;",
        "STREAMS-INTENT-COUNT . CR 0 INTENT. 1 INTENT.",
        "STREAMS-CAP-DESTINATION-SEND . STREAMS-CAP-DELIVERY-READ . CR",
    ])
    send, read = rows[-1].split()
    assert rows[:-1] == [
        "streams.destination.send -1 0 -1 any",
        "streams.delivery.read 0 -1 0 571",
        "2",
        f"resource.send org.akashic.streams {send}",
        f"delivery.read org.akashic.streams {read}",
    ]


def test_send_takes_the_persons_approved_version_and_answers_its_delivery():
    rows = run([
        "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS !",
        # Another principal, and the person's request not yet approved.
        "CPRINC-AGENT T-WHO ! POST$ 1 SEND . CBR-FREE",
        "CPRINC-USER T-WHO ! 0 T-FLAGS ! POST$ 1 SEND . CBR-FREE CR",
        # Another owner's destination, and text that is not the version's.
        "CBR-F-APPROVED T-FLAGS ! THEIRS POST$ 1 SEND . CBR-FREE",
        "OURS -1 T-BADDIG ! POST$ 1 SEND . CBR-FREE 0 T-BADDIG ! CR",
        # A Practice that does not bind the destination posts nowhere.
        "VW-DRAFTS T-VIEW ! POST$ 1 SEND . CBR-FREE",
        "POST$ 1 SEND-REQ DUP SI _STM-CAP-SEND-PREVIEW . CBR-FREE VW T-VIEW ! CR",
        # The version goes to the outbox: its delivery names the attempt.
        "POST$ 1 SEND . DUP DELIVERY. CBR-FREE",
        "FOLLOW.",
        # The same version again answers the same attempt.
        "POST$ 1 SEND . DUP DELIVERY. CBR-FREE",
        # Nothing was asked of anyone, and no session was lent.
        "T-ASKED @ . T-LENDS @ . CR",
    ])
    assert rows == [
        "-1",
        f"{CBUS_DENIED} {CBUS_NEEDS_APPROVAL}",
        f"{CBUS_NOT_FOUND} {CBUS_INVALID}",
        f"{CBUS_DENIED} {CBUS_DENIED}",
        f"{CBUS_OK} org.akashic.streams " + rows[4].split()[2] + " -1",
        f"{CBUS_OK} queued",
        f"{CBUS_OK} org.akashic.streams " + rows[6].split()[2] + " -1",
        "0 0",
    ]


def test_the_preview_names_the_account_and_the_exact_text():
    rows = run([
        "T-UP OURS CPRINC-USER T-WHO ! 0 T-FLAGS !",
        "POST$ 1 SEND-REQ DUP SI _STM-CAP-SEND-PREVIEW .",
        "S\" action\" 2 PICK CBR.RESULT S. CR",
        "S\" content\" 2 PICK CBR.RESULT S. CR CBR-FREE",
        # The preview queued nothing.
        "T-SPOOL 2DROP _STM-DEST-IDLE? . CR",
        "POST$ 1 SEND . CBR-FREE CR",
        # Signed out, there is no account to post as.
        "0 T-SIGNED ! POST$ 1 SEND-REQ DUP SI _STM-CAP-SEND-PREVIEW . CBR-FREE CR",
    ])
    assert rows == [
        "-1",
        f"{CBUS_OK} Post to Bluesky as @alice.test",
        POST,
        "-1",
        f"{CBUS_NEEDS_APPROVAL}",
        f"{CBUS_DENIED}",
    ]


def test_new_post_makes_a_draft_in_the_collection_and_opens_it_in_pad():
    rows = run([
        "T-UP",
        "_STM-NEW-POST TICK ASKED.",
        "ARGS CV-TYPE@ CV-T-NULL = . T-REQ @ CBR.PRINCIPAL @ CPRINC-USER = . CR",
        "7 STATUS-ANSWER TICK ASKED.",
        "S\" expected_logical_generation\" ARGS N. S\" title\" ARGS S.",
        "S\" media_type\" ARGS S. S\" content\" ARGS CV-MAP-FIND CV-LEN@ .",
        "S\" collection\" ARGS R. S\" destination\" ARGS S.",
        "T-REQ @ CBR.INVOCATION-ID RID-ZERO? 0= . CR",
        "CREATED-ANSWER TICK ASKED.",
        "S\" resource\" ARGS L. CR",
        ": PROFILE.  S\" profile\" ARGS CV-MAP-FIND >R",
        "    S\" label\" R@ S. S\" graphemes\" R@ N. S\" bytes\" R@ N.",
        "    S\" destination\" R> L. DEST? . CR ;",
        "PROFILE.",
        "CBUS-S-OK T-ANSWER TICK TICK T-ASKED @ . CR",
    ])
    assert rows == [
        "-1",
        "library.status 1",
        "-1 -1",
        "library.document.create 2",
        f"7 Bluesky post text/plain 0 67 {PROFILE} -1",
        "resource.edit 3",
        "org.akashic.library 78",
        "Bluesky 300 3000 org.akashic.streams " + rows[7].split()[4] + " -1",
        "3",
    ]


def test_new_post_needs_both_bindings_and_says_when_library_fails():
    rows = run([
        "T-UP VW0 T-VIEW !",
        "_STM-NEW-POST TICK T-ASKED @ . TOAST$ TYPE CR",
        "VW-DEST T-VIEW ! _STM-NEW-POST TICK T-ASKED @ . TOAST$ TYPE CR",
        "VW T-VIEW ! _STM-NEW-POST TICK ASKED.",
        "CBUS-S-FAILED T-ANSWER TICK TICK T-ASKED @ . TOAST$ TYPE CR",
    ])
    assert rows == [
        "-1",
        "0 New post needs a destination in this Practice",
        "0 New post needs a drafts collection in this Practice",
        "library.status 1",
        "1 A new post could not start; Library did not answer",
    ]


def test_the_drafts_view_lists_the_drafts_not_yet_posted():
    rows = run([
        "T-UP",
        "_STM-OPEN-DRAFTS TICK ASKED.",
        "S\" collection\" ARGS R. CR",
        "DESCRIBED-ANSWER TICK ASKED.",
        "S\" collection\" ARGS R. S\" collection_domain_revision\" ARGS N.",
        "S\" request_digest\" ARGS S. S\" after\" ARGS CV-MAP-FIND CV-TYPE@ CV-T-NULL = .",
        "S\" limit\" ARGS N. CR",
        "PAGE-1 TICK ASKED.",
        "S\" after\" ARGS S. _STM-DRAFTS-STATE @ . CR",
        "PAGE-2 TICK _STM-DRAFTS-STATE @ . _STM-DRAFT-N . T-ASKED @ . CR",
        ": T-ROWS  _STM-DRAFT-N 0 DO",
        "    I _STM-DRAFT-NTH DUP _SDR-RID + C@ . DUP _SDR-TITLE-A + @",
        "    OVER _SDR-TITLE-U + @ TYPE SPACE _SDR-UNCERTAIN + @ . CR LOOP ;",
        "T-ROWS",
        "DRAW .\" SCREEN\" CR SCREEN.",
        # Opening the second row opens that draft in Pad.
        "1 _STM-DRAFT-OPEN TICK ASKED.",
        "S\" resource\" ARGS L. CR",
    ])
    screen_at = rows.index("SCREEN")
    head, screen, tail = rows[:screen_at], rows[screen_at + 1:screen_at + 25], \
        rows[screen_at + 25:]
    assert head == [
        "-1",
        "library.collection.describe 1",
        "67",
        "library.document.facts 2",
        "67 3 " + "05" * 32 + " -1 32",
        "library.document.facts 3",
        "c1 1",
        "2 3 3",
        "65 First draft 0",
        "68 Lost draft -1",
        "69 Second draft 0",
    ]
    text = "\n".join(screen)
    assert "Enter open in Pad" in text
    for shown in ("First draft", "Lost draft", "Second draft",
                  "not posted", "sent; whether it arrived is not known"):
        assert shown in text, text
    for hidden in ("Notes", "Posted draft"):
        assert hidden not in text, text
    assert tail == [
        "resource.edit 4",
        "org.akashic.library 68",
    ]


def test_the_drafts_view_says_what_stands_in_its_way():
    rows = run([
        "T-UP VW0 T-VIEW !",
        "_STM-OPEN-DRAFTS TICK _STM-DRAFTS-STATE @ . T-ASKED @ . CR",
        "DRAW .\" SCREEN-A\" CR SCREEN.",
        "VW-DEST T-VIEW ! _STM-OPEN-DRAFTS TICK _STM-DRAFTS-STATE @ . T-ASKED @ . CR",
        "DRAW .\" SCREEN-B\" CR SCREEN.",
        "VW T-VIEW ! _STM-OPEN-DRAFTS TICK ASKED.",
        "CBUS-S-FAILED T-ANSWER TICK _STM-DRAFTS-STATE @ . T-ASKED @ . CR",
        "DRAW .\" SCREEN-C\" CR SCREEN.",
    ])
    a, b, c = (rows.index(f"SCREEN-{name}") for name in "ABC")
    assert rows[:2] == ["-1", "5 0"]
    assert "This Practice binds no destination." in "\n".join(rows[a:a + 25])
    assert rows[b - 1] == "4 0"
    assert "This Practice binds no drafts collection." in "\n".join(rows[b:b + 25])
    assert rows[c - 2:c] == ["library.collection.describe 1", "3 1"]
    assert "Library did not answer. R asks again." in "\n".join(rows[c:c + 25])


def test_a_post_whose_outcome_is_not_known_is_recorded_on_its_document():
    digest = digest_hex(POST)
    rows = run([
        "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS !",
        "POST$ 4 SEND . CBR-FREE _STM-DEST SPDEST-ATTEMPT T-AID RID-COPY",
        "_STM-DEST-KEY T-KEY RID-COPY CR",
        "T-AID T-HEX SHA3-256->HEX DROP T-HEX 64 TYPE CR",
        "T-UNCERTAIN",
        # The destination tells Streams, which asks Library to record it.
        "T-AID _STM-DEST SPDEST-RECORD . CR",
        "TICK RECORD.",
        # Library does not take it: Streams asks again after a while.
        "CBUS-S-FAILED T-ANSWER TICK TICK T-ASKED @ . CR",
        "EPOCH@ 30001 + EPOCH! TICK ASKED.",
        "CBUS-S-OK T-ANSWER TICK TICK T-ASKED @ . CR",
        # Following the post by its key answers its state and records it
        # again.
        "S\" org.akashic.streams\" T-REF RREF-INIT T-KEY T-REF RREF.ID RID-COPY",
        "T-REF T-LOC2 QLOC-IDENTITY! . FOLLOW.",
        "TICK ASKED. CBUS-S-OK T-ANSWER TICK T-ASKED @ . CR",
    ])
    attempt = rows[2]
    assert len(attempt) == 64
    assert rows == [
        "-1",
        "0",
        attempt,
        "0 0",
        "0",
        "library.document.record-delivery 1",
        f"68 4 {digest}",
        attempt,
        # Whether it arrived is not known: no record names it.
        f"uncertain {PROFILE} 0 0",
        "1",
        "library.document.record-delivery 2",
        "2",
        "0 0 uncertain",
        "library.document.record-delivery 3",
        "3",
    ]


def test_delivery_read_says_a_post_waits_for_its_mentions_and_why_it_failed():
    """A post with a mention waits in Streams while its handles are looked
    up, and delivery.read, by the post's key, says so; one whose lookup
    failed is failed, with why and the handle that did not resolve, and
    sent again it is looked up afresh.  The longest answer, naming the
    longest handle, is the bound delivery.read declares.  The lookups
    themselves run in test_at_bidirectional_vertical.py."""
    rows = run([
        "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS !",
        "POST-M$ 5 SEND . DUP DELIVERY. CBR-FREE",
        "FOLLOW-ALL.",
        "S\" @bob.example.com\" SPDEST-WHY-UNKNOWN T-FAIL FOLLOW-ALL.",
        "S\" @bob.example.com\" SPDEST-WHY-NO-ANSWER T-FAIL FOLLOW-ALL.",
        "0 0 SPDEST-WHY-STORE T-FAIL FOLLOW-ALL.",
        "T-LONG 254 SPDEST-WHY-UNKNOWN T-FAIL FOLLOW-BYTES.",
        "STREAMS-CAP-DELIVERY-READ CAP.MAX-RESULT @ . CR",
        "POST-M$ 5 SEND . CBR-FREE FOLLOW-ALL.",
        # Nothing reached the outbox, and no session was lent.
        "T-SPOOL 2DROP _STM-DEST-IDLE? . T-LENDS @ . CR",
    ])
    assert rows == [
        "-1",
        f"{CBUS_OK} org.akashic.streams " + rows[1].split()[2] + " -1",
        f"{CBUS_OK} looking up mentions - -",
        f"{CBUS_OK} failed @bob.example.com names no account @bob.example.com",
        f"{CBUS_OK} failed no answer for @bob.example.com @bob.example.com",
        f"{CBUS_OK} failed Streams could not keep it -",
        f"{CBUS_OK} 0 571",
        "571",
        f"{CBUS_OK} {CBUS_OK} looking up mentions - -",
        "-1 0",
    ]


# ---- The destination's first use --------------------------------------------

CBUS_FAILED_TOAST = "Bluesky posting could not be loaded"


def _loaded(row: str) -> tuple[int, int, int]:
    """LOADED.'s row: whether the destination loaded, whether this
    instance's is open, and the count of modules loaded."""
    loaded, open_, modules = (int(field) for field in row.split())
    return loaded, open_, modules


def test_the_first_send_loads_the_destination_and_a_second_loads_nothing():
    rows = run([
        "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS ! LOADED.",
        "POST$ 1 SEND . DUP DELIVERY. CBR-FREE LOADED.",
        "FOLLOW.",
        # The next version is a post of its own, and loads nothing.
        "POST$ 2 SEND . DUP DELIVERY. CBR-FREE LOADED.",
    ], FIRST_USE)
    assert rows[0] == "0"
    before, first, second = _loaded(rows[1]), _loaded(rows[3]), _loaded(rows[6])
    assert before[:2] == (0, 0)
    assert rows[2] == f"{CBUS_OK} org.akashic.streams " + rows[2].split()[2] + " -1"
    assert first[:2] == (-1, -1)
    assert first[2] - before[2] == FIRST_USE_LOADS
    assert rows[4] == f"{CBUS_OK} queued"
    assert rows[5] == f"{CBUS_OK} org.akashic.streams " + rows[5].split()[2] + " -1"
    assert second == first


def test_a_delivery_read_before_any_send_loads_the_destination():
    rows = run([
        "T-UP LOADED.",
        # A post this Streams never took: the destination answers that it
        # holds no such post, once it has loaded.
        "S\" org.akashic.streams\" T-REF RREF-INIT T-REF RREF.ID 32 99 FILL",
        "T-REF T-LOC2 QLOC-IDENTITY! . FOLLOW. LOADED.",
    ], FIRST_USE)
    before, after = _loaded(rows[1]), _loaded(rows[3])
    assert rows[0] == "0"
    assert before[:2] == (0, 0)
    assert rows[2] == f"0 {CBUS_NOT_FOUND} -"
    assert after[:2] == (-1, -1)
    assert after[2] - before[2] == FIRST_USE_LOADS


def test_the_review_loads_the_destination_once_its_notice_is_painted():
    """Desk's review asks Streams for its preview before the person can
    send: the preview says that posting is loading, the next tick leaves
    the notice to be painted, and the tick after loads the destination, so
    the send that follows loads nothing."""
    rows = run([
        "T-UP OURS CPRINC-USER T-WHO ! 0 T-FLAGS ! LOADED.",
        "POST$ 1 SEND-REQ DUP SI _STM-CAP-SEND-PREVIEW . CBR-FREE TOAST$ TYPE CR",
        "_STM-DEST-WANT @ . LOADED.",
        "TICK _STM-DEST-WANT @ . LOADED.",
        "TICK _STM-DEST-WANT @ . LOADED.",
        "CBR-F-APPROVED T-FLAGS ! POST$ 1 SEND . CBR-FREE LOADED.",
    ], FIRST_USE)
    assert rows[0] == "0"
    before = _loaded(rows[1])
    assert rows[2] == f"{CBUS_OK} Loading Bluesky posting"
    asked, _, modules = rows[3].partition(" ")
    assert (asked, _loaded(modules)) == ("1", before)
    asked, _, modules = rows[4].partition(" ")
    assert (asked, _loaded(modules)) == ("2", before)
    asked, _, modules = rows[5].partition(" ")
    loaded = _loaded(modules)
    assert asked == "0" and loaded[:2] == (-1, -1)
    assert loaded[2] - before[2] == FIRST_USE_LOADS
    sent, _, modules = rows[6].partition(" ")
    assert (sent, _loaded(modules)) == (f"{CBUS_OK}", loaded)


def test_a_load_that_fails_refuses_the_send_and_the_next_send_loads():
    """The medium fails partway through the destination's load: KDOS's
    loader rolls the load back, the send is refused with a notice, and
    nothing of the destination stays; the next send loads it whole."""
    rows = run([
        "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS ! LOADED.",
        "T-SOURCE MODULE-SOURCE! -1 T-BREAK !",
        "POST$ 1 SEND . CBR-FREE TOAST$ TYPE CR LOADED.",
        "0 T-BREAK !",
        "POST$ 1 SEND . DUP DELIVERY. CBR-FREE LOADED.",
        "FOLLOW.",
    ], FIRST_USE)
    assert rows[0] == "0"
    before = _loaded(rows[1])
    refused = rows[2]
    assert refused.startswith(f"{CBUS_FAILED} "), rows
    assert refused.endswith(CBUS_FAILED_TOAST), rows
    assert _loaded(rows[3]) == before
    assert rows[4] == f"{CBUS_OK} org.akashic.streams " + rows[4].split()[2] + " -1"
    after = _loaded(rows[5])
    assert after[:2] == (-1, -1)
    assert after[2] - before[2] == FIRST_USE_LOADS
    assert rows[6] == f"{CBUS_OK} queued"


def test_a_system_without_the_destination_shows_no_review_and_refuses_the_send():
    rows = run([
        "T-UP OURS CPRINC-USER T-WHO ! 0 T-FLAGS ! T-NONE MODULE-SOURCE!",
        "POST$ 1 SEND-REQ DUP SI _STM-CAP-SEND-PREVIEW . CBR-FREE TOAST$ TYPE CR",
        "CBR-F-APPROVED T-FLAGS ! POST$ 1 SEND . CBR-FREE TOAST$ TYPE CR",
        "_STM-DEST-WANT @ . SPDEST-ENTRIES @ . _STM-DEST . CR",
    ], FIRST_USE)
    assert rows == [
        "0",
        f"{CBUS_FAILED} Bluesky posting is not part of this system",
        f"{CBUS_FAILED} Bluesky posting is not part of this system",
        "0 0 0",
    ]


def test_a_post_left_in_the_outbox_asks_for_the_destination_as_streams_opens():
    """A post the account could not take yet waits in the outbox.  A run
    that has not loaded the destination, here Streams opened again with the
    destination's record of entries set aside as a new run finds it, asks
    for the load as it opens, with the notice, so the post goes out without
    waiting for the person's next send."""
    rows = run([
        "VARIABLE T-SAVED",
        "T-UP OURS CPRINC-USER T-WHO ! CBR-F-APPROVED T-FLAGS ! _STM-POST-WAITING? . CR",
        "POST$ 1 SEND . CBR-FREE _STM-POST-WAITING? . CR",
        "_STM-POSTS-RELEASE . SPDEST-ENTRIES @ T-SAVED ! 0 SPDEST-ENTRIES !",
        "_STM-POSTS-OPEN _STM-DEST . _STM-DEST-WANT @ . TOAST$ TYPE CR",
        "T-SAVED @ SPDEST-ENTRIES ! TICK TICK _STM-DEST 0<> . _STM-DEST-WANT @ . CR",
        "_STM-DEST-IDLE? . _STM-POST-WAITING? . CR",
    ], FIRST_USE)
    assert rows == [
        "0",
        "0",
        f"{CBUS_OK} -1",
        "-1 0 1 Loading Bluesky posting",
        "-1 0",
        "-1 -1",
    ]
