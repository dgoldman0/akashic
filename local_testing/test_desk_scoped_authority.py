#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Journey C of the Desk ecosystem contract, headless: scope, revoke, removal.

A linked Desk runs three times in one boot over a Practice whose policy
narrows the Agent's operations to what it binds.  The Practice binds work
and away, writable folders of the boot volume, which enrollment made;
Daybook's document as the calendar, which Daybook's realize word realizes
at enrollment, the image's sample daybook.md in the home of Daybook's
stores (the image holds Daybook's realize module); and the documents place
every development image binds (documents_binding).  Its preset practice-read
reaches four operations of a test component, an entry lens:
test.scope.find, narrowed by its value to work; test.scope.read, narrowed
by its calendar to the calendar, with the keys of the calendar's exact
state; test.scope.note, whose scope is any; and test.scope.away, narrowed
to away.  The policy lets the test component publish Daybook's owner, so
the driver publishes it in Desk's owner directory with a describe word that
answers the document's exact state, as Library's will answer a
collection's.

Before the first run the boot puts a file where away's folder was, as a
change made from outside the machine, so that binding cannot be used.  The
first run compiles a run's authority as the Agent asks for one, through
Desk's authority service, and checks that the facet holds find, read and
note and leaves away out, which Desk says in a notice; that find allows a
locator in work and refuses one in the documents place or one that climbs
out of work; that note has no scope; and that read's scope fills the
calendar and its exact state from the describe word, so the filled
arguments are allowed, and refuses another revision.  The boot then puts
away's folder back and updates the Practice in the guest
(PRACTICE-REENROLL, with Daybook's realize module loaded, as an enrollment
boot loads it) with the read operation revoked.  The second run finds the
calendar binding still in the record, and a facet without read, now with
away.  A second update removes the calendar binding, and the third run
finds the record without it, while Daybook's document, its domain data,
keeps every byte through both updates.  Each run's teardown returns the
stack depth, heap and extended memory it found, but for the pages the boot
volume's cache keeps, which last the mount.  Machine trust is composed
first, as a boot composition composes it, since KDOS keeps the global root
set for the boot.

The Practice also binds a Library collection, corpus, and a Streams feed
source, news, whose seed is its URL, which Library's and Streams' realize
words realize at enrollment (the linked form's enrollment boot reads no
seed file, so the collection starts empty).  Its manifest names Library's
resident, which holds Library's store and publishes Library's owner while
no Library lens is open.  Three more operations of the tools reach them:
test.scope.corpus, narrowed by its collection to corpus with the keys of
the collection's exact state, as Library's collection-scoped reads take
it; test.scope.sources, narrowed by its list of sources to news, as
Streams' source and event queries take it; and test.scope.event, narrowed
by an event's source to news, as Streams' event read takes it.  The first
run checks that the record keeps both bindings under their owners; that
Streams' store holds the source with the binding's label and URL; that
corpus's term is filled with the collection and its exact state, which
Library's describe word answers through the resident's publication, and
refuses another revision; that the sources' list is filled with the bound
source and a list naming another source is refused; and that an event's
reference is allowed under the bound source and refused under another.
Library's resident answers Library's operations: practice-read also
reaches library.status, and with no Library lens open the first run's
facet binds it to the resident's instance, which Desk registered, and the
bus dispatches a request there to Library's handler, which answers that
the store is ready.  Library's lens, opened then as the launcher opens it,
works through the runtime the resident lends, with the store the resident
loaded, and publishes nothing of its own.  The catalog policy and the entry lens
arrangement are Desk's Practice screens (contract Gates 13D and 13E).
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402
from toolchain.image.build import documents_binding  # noqa: E402
from toolchain.image.forth import _forth_byte_buffer  # noqa: E402

PROFILE = "desk-scoped-authority"
COLS, ROWS = 100, 32
# The three runs took 477,641,539 steps and 36 s alone (2026-12-12).
MAX_STEPS = 2_000_000_000
TIMEOUT = 300.0

HEAD = """
[[practice.preset]]
selector = "practice-read"
id = "test.practice-read"
label = "Practice read only"
flags = ["chat-history", "context-observe"]
effects = ["observe"]
disposition = "read-only"
history-items = 12
history-bytes = 4096
time-ms = 600000
memory = "any"
tokens = "any"
tools = 4
disclosure = 32768

[[practice.publisher]]
owner = "org.akashic.daybook"
component = "test.desk.scope.tools"

[[practice.binding]]
name = "work"
label = "Work"
volume = "boot"
folder = "/work"
access = "writable"

[[practice.binding]]
name = "away"
label = "Away"
volume = "boot"
folder = "/away"
access = "writable"
"""

CALENDAR = """
[[practice.binding]]
name = "calendar"
label = "Calendar"
owner = "org.akashic.daybook"
component = "org.akashic.daybook"
"""

# Library's resident holds the store and publishes the owner; the
# collection and the feed source each Practice binds.
OWNERS = """
[[practice.resident]]
component = "org.akashic.library.applet"
roles = []

[[practice.lend]]
service = "org.akashic.runtime.resource-owners"
component = "org.akashic.library.applet"

[[practice.publisher]]
owner = "org.akashic.library"
component = "org.akashic.library.applet"

[[practice.binding]]
name = "corpus"
label = "Sample subject"
owner = "org.akashic.library"
component = "org.akashic.library.applet"
roles = ["corpus"]

[[practice.binding]]
name = "news"
label = "News"
owner = "org.akashic.streams"
component = "org.akashic.streams"
roles = ["feed"]
url = "https://example.test/news.xml"
"""

ENTRY = """
[[practice.entry]]
component = "test.desk.scope.tools"
"""


def operation(name: str, scope: str) -> str:
    return f"""
[[practice.operation]]
component = "test.desk.scope.tools"
operation = "test.scope.{name}"
effects = ["observe"]
result = "any"
presets = ["practice-read"]
{scope}"""


FIND = operation("find", '\n[[practice.operation.scope]]\nkey = "value"\nbindings = ["work"]\n')
READ = operation("read", '\n[[practice.operation.scope]]\nkey = "calendar"\n'
                         'bindings = ["calendar"]\nrevision = "revision"\ndigest = "digest"\n')
NOTE = operation("note", 'scope = "any"\n')
AWAY = operation("away", '\n[[practice.operation.scope]]\nkey = "value"\nbindings = ["away"]\n')
CORPUS = operation("corpus", '\n[[practice.operation.scope]]\nkey = "collection"\n'
                             'bindings = ["corpus"]\nrevision = "collection_domain_revision"\n'
                             'digest = "request_digest"\n')
SOURCES = operation("sources", '\n[[practice.operation.scope]]\nkey = "sources"\nbindings = ["news"]\n')
EVENT = operation("event", '\n[[practice.operation.scope]]\nkey = "source"\nbindings = ["news"]\n')
# Library's own status, which Library's resident answers.
LIBRARY_STATUS = """
[[practice.operation]]
component = "org.akashic.library.applet"
operation = "library.status"
effects = ["observe"]
result = "any"
presets = ["practice-read"]
scope = "any"
"""

# The Practice the image enrolls; the build adds the documents binding.
PRACTICE = (HEAD + CALENDAR + OWNERS + ENTRY + FIND + READ + NOTE + AWAY
            + CORPUS + SOURCES + EVENT + LIBRARY_STATUS).encode()
# Its updates, whole descriptions as an update reads them: read revoked,
# then the calendar's binding removed.
REVOKED = (HEAD + CALENDAR + OWNERS + ENTRY + FIND + NOTE + AWAY + CORPUS + SOURCES + EVENT
           + LIBRARY_STATUS + documents_binding(False).decode())
REMOVED = (HEAD + OWNERS + ENTRY + FIND + NOTE + AWAY + CORPUS + SOURCES + EVENT
           + LIBRARY_STATUS + documents_binding(False).decode())

AUTOEXEC = r'''\ autoexec.f - Journey C, headless: scope, revoke, removal
ENTER-USERLAND
REQUIRE tui/applets/desk/desk.f
REQUIRE tui/applets/daybook/document-name.f
REQUIRE runtime/practice-enroll.f
REQUIRE tui/applets/daybook/realize.f
REQUIRE tui/applets/library/library.f
REQUIRE tui/applets/library/realize.f
REQUIRE tui/applets/streams/realize.f
." JC-REQUIRE" CR

VARIABLE _jc-fails
VARIABLE _jc-checks
\ Count a check; report its number when FLAG is false.
: _jc-check  ( flag n -- )
    1 _jc-checks +!
    SWAP IF DROP EXIT THEN
    1 _jc-fails +! ." DESK SCOPE ASSERT " . CR ;

\ Extended memory free: the unclaimed tail and every block on the free list.
VARIABLE _jc-xfree
VARIABLE _jc-xwalk
: _jc-xmem-available  ( -- u )
    0 _jc-xfree ! 0 _jc-xwalk ! XMEM-FL @
    BEGIN DUP _jc-xwalk @ 4096 < AND WHILE
        DUP @ _jc-xfree +! 8 + @
        1 _jc-xwalk +!
    REPEAT
    0= 99 _jc-check
    XMEM-FREE _jc-xfree @ + ;

\ The bytes the boot volume's cache holds, which grows a page at a time as
\ lookups meet new entries and keeps its pages for the mount; and what one
\ such page costs of extended memory, block header included.
: _jc-cache-bytes  ( -- u ) PLACES-DEFAULT PLSET-HOME PLACE-VFS V.CACHE-BYTES @ ;
: _jc-page-cost  ( -- u )
    _jc-xmem-available 4096 ALLOCATE THROW _jc-xmem-available ROT SWAP - SWAP FREE ;

\ The tools component, test.desk.scope.tools, an entry lens: find and away
\ take a resource, read a map of a calendar and its revision and digest,
\ and note a string; corpus a map of a collection, its domain revision and
\ its request digest, as Library's collection-scoped reads take them;
\ sources a map whose sources are null or a list of resources, as Streams'
\ source and event queries take it; and event a map of an event and its
\ source, as Streams' event read takes it.
CREATE _jc-res CS-SIZE ALLOT  CREATE _jc-int CS-SIZE ALLOT  CREATE _jc-str CS-SIZE ALLOT
CREATE _jc-map CS-SIZE ALLOT  CREATE _jc-fields 3 CS-FIELD-SIZE * ALLOT
CREATE _jc-corpus CS-SIZE ALLOT  CREATE _jc-corpus-fields 3 CS-FIELD-SIZE * ALLOT
CREATE _jc-list CS-SIZE ALLOT
CREATE _jc-sources CS-SIZE ALLOT  CREATE _jc-sources-fields CS-FIELD-SIZE ALLOT
CREATE _jc-event CS-SIZE ALLOT  CREATE _jc-event-fields 2 CS-FIELD-SIZE * ALLOT
: _jc-field-in!  ( key-a key-u schema index fields -- )
    SWAP CS-FIELD-SIZE * + >R R@ CSF.SCHEMA ! R@ CSF.KEY-U ! R@ CSF.KEY-A !
    CSF-F-REQUIRED R> CSF.FLAGS ! ;
: _jc-field!  ( key-a key-u schema index -- ) _jc-fields _jc-field-in! ;
: _jc-map!  ( fields n schema -- )
    >R R@ CS-INIT CV-T-MAP R@ CS-ALLOW! R@ CS.FIELD-N ! R> CS.FIELDS ! ;
: _jc-schemas  ( -- )
    _jc-res CS-INIT CV-T-RESOURCE _jc-res CS-ALLOW! IRES-VFS-URI-MAX _jc-res CS-MAX-LEN!
    _jc-int CS-INIT CV-T-INT _jc-int CS-ALLOW!
    _jc-str CS-INIT CV-T-STRING _jc-str CS-ALLOW! 256 _jc-str CS-MAX-LEN!
    S" calendar" _jc-res 0 _jc-field!  S" revision" _jc-int 1 _jc-field!
    S" digest" _jc-str 2 _jc-field!
    _jc-fields 3 _jc-map _jc-map!
    S" collection" _jc-res 0 _jc-corpus-fields _jc-field-in!
    S" collection_domain_revision" _jc-int 1 _jc-corpus-fields _jc-field-in!
    S" request_digest" _jc-str 2 _jc-corpus-fields _jc-field-in!
    _jc-corpus-fields 3 _jc-corpus _jc-map!
    _jc-list CS-INIT CV-T-NULL CS-TYPE-BIT CV-T-LIST CS-TYPE-BIT OR _jc-list CS-ALLOW-MASK!
    _jc-res _jc-list CS.ITEM !
    S" sources" _jc-list 0 _jc-sources-fields _jc-field-in!
    _jc-sources-fields 1 _jc-sources _jc-map!
    S" resource" _jc-res 0 _jc-event-fields _jc-field-in!
    S" source" _jc-res 1 _jc-event-fields _jc-field-in!
    _jc-event-fields 2 _jc-event _jc-map! ;
_jc-schemas
CREATE _jc-caps CAP-DESC 7 * ALLOT
: _jc-cap  ( i -- cap ) CAP-DESC * _jc-caps + ;
: _jc-handler  ( request instance -- status ) 2DROP CBUS-S-OK ;
\ Each states no bound of its own on its result, as a text's owner does.
: _jc-cap!  ( id-a id-u schema i -- )
    _jc-cap DUP CAP-DESC-INIT >R R@ CAP.IN-SCHEMA ! R@ CAP.ID-U ! R@ CAP.ID-A !
    CAP-K-RESOURCE R@ CAP.KIND ! CAP-E-OBSERVE R@ CAP.EFFECTS !
    CAP-RESULT-ANY R@ CAP.MAX-RESULT !
    ['] _jc-handler R> CAP.HANDLER-XT ! ;
CREATE _jc-comp COMP-DESC ALLOT  CREATE _jc-app APP-DESC ALLOT
: _jc-init  ( instance -- ) DROP ;
: _jc-tools  ( -- )
    S" test.scope.find" _jc-res 0 _jc-cap!  S" test.scope.read" _jc-map 1 _jc-cap!
    S" test.scope.note" _jc-str 2 _jc-cap!  S" test.scope.away" _jc-res 3 _jc-cap!
    S" test.scope.corpus" _jc-corpus 4 _jc-cap!  S" test.scope.sources" _jc-sources 5 _jc-cap!
    S" test.scope.event" _jc-event 6 _jc-cap!
    _jc-comp COMP-DESC-INIT
    S" test.desk.scope.tools" _jc-comp COMP.ID-U ! _jc-comp COMP.ID-A !
    0 _jc-cap _jc-comp COMP.CAPS-A ! 7 _jc-comp COMP.CAPS-N !
    _jc-app APP-DESC-INIT _jc-comp _jc-app APP.COMP-DESC !
    ['] _jc-init _jc-app APP.INIT-XT !
    S" <uidl><region><label id=tools text=T/></region></uidl>"
        _jc-app APP.UIDL-U ! _jc-app APP.UIDL-A ! ;
_jc-tools
_jc-app ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
\ Library, a built-in whose resident the Practice's manifest names; no
\ Library lens opens.
CREATE _jc-library APP-DESC ALLOT
_jc-library LIBRARY-APPLET-ENTRY
_jc-library ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
\ The tools' live instance.
: _jc-inst  ( -- instance )
    S" test.desk.scope.tools" _DESK-REGISTRY @ CREG-TYPE-FIND
    _DESK-REGISTRY @ CREG-INST-BY-DESC ;

\ The stand-in for Daybook's owner, which the Practice lets the tools
\ publish: an attach word that attaches nothing, and a describe word that
\ answers a resource's exact state as revision 3 with a digest of bytes 90.
CREATE _jc-root 64 ALLOT
CREATE _jc-digest 32 ALLOT  _jc-digest 32 90 FILL
: _jc-attach  ( locator root context rreg binding result -- status )
    2DROP 2DROP 2DROP RACQ-S-UNAVAILABLE ;
: _jc-describe  ( locator root result -- status )
    NIP >R DUP QLOC-OWNER$ ROT QLOC.REF 3 _jc-digest QLOC-DK-SEMANTIC-STATE
    S" p" R> QLOC-EXACT! ;
: _jc-owner$  ( -- a u ) S" org.akashic.daybook" ;
: _jc-publish  ( -- )
    _jc-owner$ _jc-root ['] _jc-attach _jc-inst _DESK-OWNERS ROWN-PUBLISH 0= 70 _jc-check
    _jc-owner$ ['] _jc-describe _jc-inst _DESK-OWNERS ROWN-DESCRIBER! 0= 71 _jc-check ;

\ A run's authority, compiled under the preset practice-read as the
\ Agent's run asks Desk's authority service for it.
CREATE _jc-profile-raw AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT
: _jc-profile  ( -- profile ) _jc-profile-raw 7 + -8 AND ;
VARIABLE _jc-child  VARIABLE _jc-mandate  VARIABLE _jc-facet
: _jc-compile  ( -- status )
    _jc-profile AAP-INIT
    AAP-PRESET-PRACTICE-READ _jc-profile _DESK-AUTH-SVC AUTHSVC-PRESET ?DUP IF EXIT THEN
    1 _jc-profile _DESK-AUTH-SVC AUTHSVC-COMPILE >R _jc-facet ! _jc-mandate ! _jc-child ! R> ;
: _jc-release  ( -- )
    _jc-facet @ ?DUP IF FREE THEN 0 _jc-facet !
    _jc-child @ ?DUP IF CTX-FREE THEN 0 _jc-child ! ;
\ The facet's entry for operation OP of the tools' instance, or 0.
: _jc-entry  ( op-a op-u -- entry | 0 )
    >R >R _jc-inst DUP CINST.ID @ SWAP CINST.GENERATION @ R> R> _jc-facet @ CFACET-FIND ;
\ The labels of the bindings an entry's scope lies within, run together.
CREATE _jc-labels 64 ALLOT  VARIABLE _jc-labels-u
: _jc-label+  ( a u -- )
    DUP >R _jc-labels _jc-labels-u @ + SWAP MOVE R> _jc-labels-u +! ;
: _jc-labels$  ( op-a op-u -- a u )
    0 _jc-labels-u ! _jc-entry >R ['] _jc-label+ R> _jc-facet @ CFENTRY-SCOPE-LABELS
    _jc-labels _jc-labels-u @ ;

\ Arguments the matcher reads.
CREATE _jc-args-raw CV-SIZE 7 + ALLOT
: _jc-args  ( -- value ) _jc-args-raw 7 + -8 AND ;
_jc-args CV-INIT
\ Whether find's scope allows the operand A U.
: _jc-find?  ( a u -- flag )
    _jc-args CV-FREE _jc-args CV-RESOURCE! THROW
    _jc-args _jc-res S" test.scope.find" _jc-entry _jc-facet @ CFENTRY-SCOPE-ALLOWS? ;
\ Fills read's arguments from an empty map: the status.
: _jc-read-fill  ( -- status )
    _jc-args CV-FREE 0 _jc-args CV-MAP! THROW
    _jc-args _jc-map S" test.scope.read" _jc-entry _jc-facet @ CFENTRY-SCOPE-FILL ;
: _jc-read?  ( -- flag )
    _jc-args _jc-map S" test.scope.read" _jc-entry _jc-facet @ CFENTRY-SCOPE-ALLOWS? ;
: _jc-revision  ( -- value | 0 ) S" revision" _jc-args CV-MAP-FIND ;

\ Daybook's document, in the home of its stores: its size, with its
\ SHA3-256 at _jc-sum, or -1 when it cannot be read.
CREATE _jc-sum 32 ALLOT  CREATE _jc-sum0 32 ALLOT  VARIABLE _jc-doc-u0
VARIABLE _jc-set  VARIABLE _jc-fd  VARIABLE _jc-buf
: _jc-document  ( -- u )
    _jc-owner$ _DESK-PRACTICE-ACTIVATION PACT-STORE-PLACES DUP _jc-set ! 0= IF -1 EXIT THEN
    SDOC-PATH$ VFS-FF-READ _jc-set @ PLSET-HOME PLACE-OPEN IF
        DROP _jc-set @ PLSET-FREE -1 EXIT
    THEN
    _jc-fd ! _jc-fd @ VFS-SIZE DUP 1 MAX ALLOCATE THROW _jc-buf !
    _jc-buf @ OVER _jc-fd @ VFS-READ-EXACT THROW _jc-fd @ VFS-CLOSE
    SHA3-256-BEGIN _jc-buf @ OVER SHA3-256-ADD _jc-sum SHA3-256-END
    _jc-buf @ FREE _jc-set @ PLSET-FREE ;
\ Whether the document is the one the first run found, every byte.
: _jc-document-kept?  ( -- flag )
    _jc-document _jc-doc-u0 @ = _jc-sum 32 _jc-sum0 32 STR-STR= AND ;
\ Whether the binding record holds the binding NAME.
: _jc-bound?  ( name-a name-u -- flag )
    DESK-PRACTICE-BINDINGS ?DUP 0= IF 2DROP 0 EXIT THEN PBND-FIND NIP 0< 0= ;

VARIABLE _jc-rev

\ The resource binding NAME's locator, as the record keeps it, in _jc-loc:
\ 0, or -1 when the record has no such binding.
CREATE _jc-loc-raw QLOC-SIZE 7 + ALLOT
: _jc-loc  ( -- locator ) _jc-loc-raw 7 + -8 AND ;
CREATE _jc-ref-raw RREF-SIZE 7 + ALLOT
: _jc-ref  ( -- ref ) _jc-ref-raw 7 + -8 AND ;
: _jc-locator  ( name-a name-u -- status )
    DESK-PRACTICE-BINDINGS ?DUP 0= IF 2DROP -1 EXIT THEN
    DUP >R PBND-FIND DUP 0< IF 2DROP R> DROP -1 EXIT THEN
    NIP R> _jc-loc PBND-QLOC! ;

\ Whether Streams' store, in the home of Streams' stores, holds the one
\ source the news binding names, with the binding's label and URL.
CREATE _jc-fs-raw FEEDSRC-SIZE 7 + ALLOT
: _jc-fs  ( -- owner ) _jc-fs-raw 7 + -8 AND ;
CREATE _jc-folder VFS-PATH-MAX ALLOT
: _jc-source?  ( -- flag )
    S" news" _jc-locator IF 0 EXIT THEN
    S" org.akashic.streams" _DESK-PRACTICE-ACTIVATION PACT-STORE-PLACES DUP _jc-set !
    0= IF 0 EXIT THEN
    _jc-set @ PLSET-HOME _jc-folder VFS-PATH-MAX PFOLDER-BIND IF
        2DROP _jc-set @ PLSET-FREE 0 EXIT
    THEN
    _jc-folder SWAP ROT _jc-fs FEEDSRC-INIT 0 _jc-fs FEEDSRC-OPEN 0= IF
        _jc-fs FEEDSRC-COUNT@ 1 =
        0 _jc-fs FEEDSRC-SOURCE DUP FSRC-LABEL$ S" News" STR-STR=
        OVER FSRC-URL$ S" https://example.test/news.xml" STR-STR= AND
        SWAP FSRC-ID _jc-loc QLOC.REF RREF.ID RID= AND AND
    ELSE
        0
    THEN
    _jc-fs FEEDSRC-CLOSE DROP _jc-set @ PLSET-FREE ;

\ corpus's collection and its exact state, filled into an empty map.
: _jc-corpus-fill  ( -- status )
    _jc-args CV-FREE 0 _jc-args CV-MAP! THROW
    _jc-args _jc-corpus S" test.scope.corpus" _jc-entry _jc-facet @ CFENTRY-SCOPE-FILL ;
: _jc-corpus?  ( -- flag )
    _jc-args _jc-corpus S" test.scope.corpus" _jc-entry _jc-facet @ CFENTRY-SCOPE-ALLOWS? ;
\ sources's list, filled over a null one.
: _jc-sources-fill  ( -- status )
    _jc-args CV-FREE 1 _jc-args CV-MAP! THROW
    S" sources" 0 _jc-args CV-MAP-SLOT! THROW CV-NULL!
    _jc-args _jc-sources S" test.scope.sources" _jc-entry _jc-facet @ CFENTRY-SCOPE-FILL ;
: _jc-sources?  ( -- flag )
    _jc-args _jc-sources S" test.scope.sources" _jc-entry _jc-facet @ CFENTRY-SCOPE-ALLOWS? ;
\ An event's reference: an event's resource, and its source's, the
\ connector resource of the source news binds.
: _jc-event-args  ( -- )
    _jc-args CV-FREE 2 _jc-args CV-MAP! THROW
    _jc-ref RREF-INIT _jc-ref RREF.ID 32 5 FILL 1 _jc-ref RREF.REVISION !
    _jc-ref S" resource" 0 _jc-args CV-MAP-SLOT! THROW IRES-RREF! THROW
    S" news" _jc-locator DROP _jc-ref RREF-INIT
    _jc-loc QLOC.REF RREF.ID _jc-ref RREF.ID RID-COPY
    _jc-ref S" source" 1 _jc-args CV-MAP-SLOT! THROW IRES-RREF! THROW ;
: _jc-event?  ( -- flag )
    _jc-args _jc-event S" test.scope.event" _jc-entry _jc-facet @ CFENTRY-SCOPE-ALLOWS? ;

\ The bound owners' resources, in the first run.  The record keeps the
\ collection and the source under their owners, and Streams' store holds
\ the source.  Library's resident publishes Library's owner, whose
\ describe word gives corpus's term the collection's exact state, so the
\ row compiles and its fill is allowed; another revision is not.  The
\ sources' list is filled with the bound source, and a list naming
\ another is refused.  An event's reference is allowed under the bound
\ source and refused under another.
: _jc-owners  ( -- )
    S" corpus" _jc-locator 0= 80 _jc-check
    _jc-loc QLOC-OWNER$ S" org.akashic.library" STR-STR= 81 _jc-check
    S" news" _jc-locator 0= 82 _jc-check
    _jc-loc QLOC-OWNER$ S" org.akashic.streams" STR-STR= 83 _jc-check
    _jc-source? 84 _jc-check
    S" test.scope.corpus" _jc-entry 0<> 85 _jc-check
    S" test.scope.corpus" _jc-entry IF
        S" test.scope.corpus" _jc-labels$ S" Sample subject" STR-STR= 86 _jc-check
        _jc-corpus-fill 0= 87 _jc-check
        _jc-corpus? 88 _jc-check
        S" collection_domain_revision" _jc-args CV-MAP-FIND DUP _jc-rev ! 0<> 89 _jc-check
        S" request_digest" _jc-args CV-MAP-FIND ?DUP IF CV-LEN@ 64 = ELSE 0 THEN 90 _jc-check
        _jc-rev @ IF
            _jc-rev @ CV-DATA@ 1 = 91 _jc-check
            2 _jc-rev @ CV-INT! _jc-corpus? 0= 92 _jc-check
        THEN
    THEN
    S" test.scope.sources" _jc-entry 0<> 93 _jc-check
    S" test.scope.sources" _jc-entry IF
        _jc-sources-fill 0= 94 _jc-check
        _jc-sources? 95 _jc-check
        S" sources" _jc-args CV-MAP-FIND DUP CV-LEN@ 1 = 96 _jc-check
        0 SWAP CV-LIST-NTH _jc-ref IRES-RREF@ 0= 97 _jc-check
        S" news" _jc-locator DROP
        _jc-ref RREF.ID _jc-loc QLOC.REF RREF.ID RID= 98 _jc-check
        _jc-ref RREF.ID 32 9 FILL
        _jc-ref 0 S" sources" _jc-args CV-MAP-FIND CV-LIST-NTH IRES-RREF! THROW
        _jc-sources? 0= 75 _jc-check
    THEN
    S" test.scope.event" _jc-entry 0<> 76 _jc-check
    S" test.scope.event" _jc-entry IF
        _jc-event-args _jc-event? 77 _jc-check
        _jc-ref RREF.ID 32 9 FILL
        _jc-ref S" source" _jc-args CV-MAP-FIND IRES-RREF! THROW
        _jc-event? 0= 78 _jc-check
    THEN
    _jc-args CV-FREE ;

\ Library's resident answers Library's operations with no Library lens
\ open: the run's library.status is bound to the resident's instance,
\ which Desk registered, and the bus dispatches a request there to
\ Library's handler, which answers through the resident's runtime that
\ the store is ready.
VARIABLE _jc-req
: _jc-resident-inst  ( -- instance ) 0 _DESK-RESIDENT _DRS-INSTANCE + @ ;
: _jc-answers  ( -- )
    S" org.akashic.library.applet" _DESK-REGISTRY @ CREG-TYPE-FIND
        _DESK-LENS-BY-DESC 0= 68 _jc-check
    _jc-resident-inst DUP CINST.ID @ SWAP CINST.GENERATION @
        S" library.status" _jc-facet @ CFACET-FIND 0<> 69 _jc-check
    _jc-resident-inst DUP CINST.ID @ SWAP CINST.GENERATION @
        _DESK-REGISTRY @ CREG-INST-FIND _jc-resident-inst = 70 _jc-check
    CBR-NEW THROW _jc-req !
    CPRINC-SYSTEM _jc-req @ CBR.PRINCIPAL !
    _jc-resident-inst _jc-req @ CBR-TARGET!
    LIBRARY-CAP-STATUS _jc-req @ CBR.CAP !
    _jc-req @ _DESK-BUS @ CBUS-DISPATCH 0= 71 _jc-check
    S" ready" _jc-req @ CBR.RESULT CV-MAP-FIND ?DUP IF CV-DATA@ 0<> ELSE 0 THEN 72 _jc-check
    _jc-req @ CBR-FREE ;

\ Library's lens, opened as the launcher opens it, works through the
\ runtime the resident lends, with the store the resident loaded, and
\ publishes nothing of its own: the owner stays the resident's.  Desk's
\ teardown closes the lens before the resident.
: _jc-lens  ( -- )
    _jc-library DESK-TRY-LAUNCH DUP IF ." JC LENS IOR " DUP . CR THEN NIP 0= 63 _jc-check
    S" org.akashic.library.applet" _DESK-REGISTRY @ CREG-TYPE-FIND
    _DESK-LENS-BY-DESC DUP 0<> 64 _jc-check
    ?DUP IF
        DUP _LAPP-ACTIVATE
        _LAPP-OWNER-LENT @ 65 _jc-check
        _LAPP-READY? 66 _jc-check
        CINST.ID @ S" org.akashic.library" _DESK-OWNERS ROWN-FIND
        ?DUP IF _ROWN-E-ID + @ <> ELSE DROP 0 THEN 67 _jc-check
    THEN ;

\ The first run: the scoped compile.  Away's folder is a file, so its row
\ is left out, and Desk says which binding cost which operation.
: _jc-cases1  ( -- )
    DESK-RECOVERY? 0= 1 _jc-check
    DESK-PRACTICE PHEAD.REVISION @ 1 = 2 _jc-check
    S" calendar" _jc-bound? 3 _jc-check
    _jc-inst 0<> 4 _jc-check
    _jc-publish
    _jc-compile 0= 5 _jc-check
    _jc-facet @ CFACET-VALID? 6 _jc-check
    _jc-facet @ CFACET.COUNT @ 7 = 7 _jc-check
    S" test.scope.find" _jc-entry 0<> 8 _jc-check
    S" test.scope.read" _jc-entry 0<> 9 _jc-check
    S" test.scope.note" _jc-entry 0<> 10 _jc-check
    S" test.scope.away" _jc-entry 0= 11 _jc-check
    _ASHELL-TOAST-MSG 2@
    S" Binding away cannot be used, so a run compiles without test.scope.away."
    STR-STR= 12 _jc-check
    \ find holds work's locators and nothing else.
    S" test.scope.find" _jc-entry IF
        S" test.scope.find" _jc-labels$ S" Work" STR-STR= 13 _jc-check
        S" vfs://work/notes/a.txt" _jc-find? 14 _jc-check
        S" vfs://files/a.txt" _jc-find? 0= 15 _jc-check
        S" vfs://work/../a.txt" _jc-find? 0= 16 _jc-check
    THEN
    \ note reaches what its owner allows.
    S" test.scope.note" _jc-entry ?DUP IF
        _jc-facet @ CFENTRY-SCOPE NIP 0= 17 _jc-check
    THEN
    \ read's calendar is filled, with its exact state from the describe
    \ word; the filled arguments are allowed, another revision is not.
    S" test.scope.read" _jc-entry IF
        S" test.scope.read" _jc-labels$ S" Calendar" STR-STR= 18 _jc-check
        _jc-read-fill 0= 19 _jc-check
        _jc-read? 20 _jc-check
        _jc-revision DUP _jc-rev ! 0<> 21 _jc-check
        _jc-rev @ IF
            _jc-rev @ CV-DATA@ 3 = 22 _jc-check
            4 _jc-rev @ CV-INT! _jc-read? 0= 23 _jc-check
        THEN
    THEN
    _jc-args CV-FREE
    _jc-owners
    _jc-answers
    _jc-lens
    _jc-release
    \ Daybook's document, its domain data, which the updates must keep.
    _jc-document DUP _jc-doc-u0 ! 0> 24 _jc-check
    _jc-sum _jc-sum0 32 MOVE ;

\ The second run, after the update that revoked read: the binding stays,
\ read is gone from the facet, and away, whose folder is back, compiles.
: _jc-cases2  ( -- )
    DESK-RECOVERY? 0= 30 _jc-check
    DESK-PRACTICE PHEAD.REVISION @ 2 = 31 _jc-check
    S" calendar" _jc-bound? 32 _jc-check
    _jc-publish
    _jc-compile 0= 33 _jc-check
    _jc-facet @ CFACET.COUNT @ 7 = 34 _jc-check
    S" test.scope.read" _jc-entry 0= 35 _jc-check
    S" test.scope.find" _jc-entry 0<> 36 _jc-check
    S" test.scope.note" _jc-entry 0<> 37 _jc-check
    S" test.scope.away" _jc-entry 0<> 38 _jc-check
    _jc-release
    _jc-document-kept? 39 _jc-check ;

\ The third run, after the update that removed the calendar's binding: the
\ record holds it no more, and Daybook's document is as it was.
: _jc-cases3  ( -- )
    DESK-RECOVERY? 0= 50 _jc-check
    DESK-PRACTICE PHEAD.REVISION @ 3 = 51 _jc-check
    S" calendar" _jc-bound? 0= 52 _jc-check
    S" work" _jc-bound? 53 _jc-check
    _jc-compile 0= 54 _jc-check
    _jc-facet @ CFACET.COUNT @ 7 = 55 _jc-check
    _jc-release
    _jc-document-kept? 56 _jc-check ;

VARIABLE _jc-desk
VARIABLE _jc-run
: _jc-driver  ( -- )
    _jc-desk @ DESK-INIT-CB
    _jc-run @ CASE
        1 OF _jc-cases1 ENDOF
        2 OF _jc-cases2 ENDOF
        3 OF _jc-cases3 ENDOF
    ENDCASE ;
: _jc-desk-init  ( desk-instance -- )
    _jc-desk !
    ['] _jc-driver CATCH ?DUP IF
        1 _jc-fails +! ." DESK SCOPE DRIVER THROW " . CR
    THEN
    ASHELL-QUIT ;

_DESK-FILL-DESC
' _jc-desk-init DESK-DESC APP.INIT-XT !

\ A declaration lasts the boot, so the boot declares work and away as
\ Desk's activation does, labelled as their bindings label them, before
\ the baseline: each run finds them, and is measured on what it takes and
\ gives back itself.
: _jc-declare  ( name-a name-u folder-a folder-u access label-a label-u -- )
    2>R S" boot" PLACES-VOLUME ABORT" DESK SCOPE FAIL volume"
    PLACES-DECLARE ABORT" DESK SCOPE FAIL declare"
    2R> ROT PLACE-LABEL! ABORT" DESK SCOPE FAIL label" ;
: _jc-places  ( -- )
    S" work" S" /work" PLACE-WRITABLE S" Work" _jc-declare
    S" away" S" /away" PLACE-WRITABLE S" Away" _jc-declare ;
_jc-places

\ Away's folder, which enrollment made and the build carried onto the boot
\ volume, becomes a file, as a change made from outside the machine: the
\ activation cannot make a folder there, so the binding cannot be used.
: _jc-home  ( -- place ) PLACES-DEFAULT PLSET-HOME ;
: _jc-unmake  ( -- )
    S" /away" _jc-home PLACE-RM ABORT" DESK SCOPE FAIL away's folder was not carried"
    S" /away" _jc-home PLACE-CREATE NIP ABORT" DESK SCOPE FAIL away's file" ;
_jc-unmake

\ The machine's trust, composed before the baseline as a boot composition
\ composes it: the global root set read from the origin, then the freeze.
: _jc-machine-trust  ( -- )
    PLACES-DEFAULT DUP 0= ABORT" DESK SCOPE FAIL no places"
    PLSET-ORIGIN DUP 0= ABORT" DESK SCOPE FAIL no origin"
    WEB-ROOTS-REGISTER MTRUST-S-OK <> ABORT" DESK SCOPE FAIL root set"
    MTRUST-FREEZE MTRUST-S-OK <> ABORT" DESK SCOPE FAIL machine trust" ;
_jc-machine-trust

\ Runs Desk as run N, and checks that its teardown gave back the stack
\ depth, heap and extended memory it found, but for the cache's new pages.
VARIABLE _jc-depth  VARIABLE _jc-heap  VARIABLE _jc-xmem  VARIABLE _jc-cache
VARIABLE _jc-page
_jc-page-cost _jc-page !
: _jc-shell-run  ( -- ) DESK-DESC ASHELL-RUN ;
: _jc-desk-run  ( n -- )
    DUP _jc-run !
    DEPTH _jc-depth ! HEAP-FREE-BYTES _jc-heap !
    _jc-cache-bytes _jc-cache ! _jc-xmem-available _jc-xmem !
    ['] _jc-shell-run CATCH ?DUP IF
        1 _jc-fails +! ." DESK SCOPE SHELL THROW " . CR
    THEN
    DEPTH _jc-depth @ = OVER 100 * 1+ _jc-check
    HEAP-FREE-BYTES DUP _jc-heap @ <> IF
        ." DESK SCOPE HEAP " DUP . ." expected " _jc-heap @ . CR
    THEN
    _jc-heap @ = OVER 100 * 2 + _jc-check
    _jc-cache-bytes _jc-cache @ - 4096 / _jc-page @ * _jc-xmem @ SWAP - _jc-xmem !
    _jc-xmem-available DUP _jc-xmem @ <> IF
        ." DESK SCOPE XMEM " DUP . ." expected " _jc-xmem @ . CR
    THEN
    _jc-xmem @ = SWAP 100 * 3 + _jc-check ;

\ An update of the Practice in the guest, from description A U.
: _jc-update  ( a u n -- )
    >R PLACES-DEFAULT PRACTICE-REENROLL DUP PENROLL-S-OK = R> _jc-check
    DUP PENROLL-S-OK <> IF PENROLL-REPORT ELSE DROP THEN ;
'''

UPDATES = r'''
1 _jc-desk-run
\ The first update revokes read.  An update holds every place the Practice
\ binds and refuses one whose volume cannot hold its folder, so away's
\ folder is put back first.
: _jc-remake  ( -- )
    S" /away" _jc-home PLACE-RM 0= 59 _jc-check
    S" /away" _jc-home PLACE-MKDIR 0= 60 _jc-check ;
_jc-remake
_jc-revoked _jc-revoked-u 61 _jc-update
2 _jc-desk-run
\ The second removes the calendar's binding.
_jc-removed _jc-removed-u 62 _jc-update
3 _jc-desk-run

_jc-fails @ 0= IF
    ." DESK SCOPE PASS " _jc-checks @ .
ELSE
    ." DESK SCOPE FAIL " _jc-fails @ .
THEN CR
'''


def test_journey_c_scope_revoke_and_removal(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    autoexec = (AUTOEXEC + _forth_byte_buffer("_jc-revoked", REVOKED) + "\n"
                + _forth_byte_buffer("_jc-removed", REMOVED) + "\n" + UPDATES)
    monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
    monkeypatch.setitem(harness.PROFILES, PROFILE, harness.Profile(
        # The Practice's guest reader, which updates the Practice between
        # runs, and Daybook's realize module, which the reader finds for
        # the calendar's binding as an enrollment boot does.
        roots=("tui/applets/desk/desk.f", "tui/applets/daybook/realize.f",
               "runtime/practice-enroll.f", "tui/applets/library/library.f",
               "tui/applets/library/realize.f", "tui/applets/streams/realize.f"),
        # Library's lens loads its UIDL as it opens.
        resources=("tui/applets/library/library.uidl",),
        autoexec=autoexec,
        practice=PRACTICE,
        ready_markers=("DESK SCOPE PASS",),
        stable_markers=("DESK SCOPE PASS",),
        failure_markers=(
            "DESK SCOPE FAIL",
            "DESK SCOPE ASSERT",
            "DESK SCOPE DRIVER THROW",
            "DESK SCOPE SHELL THROW",
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=16384,
    ))
    image = harness.build_image(PROFILE, tmp_path / "desk-scoped-authority.img")
    assert harness.smoke(
        PROFILE,
        image,
        cols=COLS,
        rows=ROWS,
        max_steps=MAX_STEPS,
        timeout=TIMEOUT,
    )
