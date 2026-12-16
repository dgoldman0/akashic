# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Measures, in guest steps with call counts, what Library's change feed adds.

Usage: python3 local_testing/measure_change_feeds.py TREE [feeds]

TREE is an Akashic checkout: this one, or the tree of the commit before
Library's change feed, exported with `git archive` for the comparison.  The
script loads Library on the native machine over the realize suite's RAM
volume (test_library_resident_answers.py's prelude), realizes the
collection "corpus" of two captures, opens Library's resident, and measures:

  create   a capability create of a managed document into the collection;
  capture  a capture imported through the service, then added to the
           collection, as a capture filed into a bound collection is;

each three times for its steps, then three times afresh with the index's
page reads and writes and key comparisons, whose own reads check the whole
index work.  With "feeds" (a tree that has the change feed) it measures too:

  tick-0   Library's feed tick with no request held;
  tick-1   the tick with one request held and nothing committed;
  answer   the tick that answers a held request once a change committed;
  page     a page of the feed answered at once, and library.status beside it.

local_testing/evidence/change-feeds-20261214.md gives the figures.
"""

import sys
from pathlib import Path

tree = Path(sys.argv[1]).resolve()
feeds = len(sys.argv) > 2 and sys.argv[2] == "feeds"
sys.path.insert(0, str(tree / "local_testing"))

from native_forth import NativeForth  # noqa: E402
from test_library_resident_answers import PRELUDE  # noqa: E402

EXTRA = r"""
VARIABLE PR0 VARIABLE PW0 VARIABLE PC0
: IX  ( -- index-work ) T-RT LIBRARY-RUNTIME-REPOSITORY-WORK LIBRARY-REPOSITORY-INDEX-WORK@ ;
: P-BEGIN  ( -- ) IX LIBPA-INDEX-PAGE-READS@ PR0 ! IX LIBPA-INDEX-PAGE-WRITES@ PW0 ! IX LIBPA-INDEX-COMPARISONS@ PC0 ! ;
: P.  ( -- ) ." COUNTS " IX LIBPA-INDEX-PAGE-READS@ PR0 @ - . IX LIBPA-INDEX-PAGE-WRITES@ PW0 @ - . IX LIBPA-INDEX-COMPARISONS@ PC0 @ - . CR ;
\ A capture imported through the service and added to the collection.
CREATE CD-RAW LIBRARY-DOCUMENT-INITIAL-DRAFT-SIZE 7 + ALLOT  CD-RAW 7 + -8 AND CONSTANT CD
CREATE CE-RAW LIB-ENTRY-SIZE 7 + ALLOT  CE-RAW 7 + -8 AND CONSTANT CE
CREATE CC-RAW LIB-CONTENT-SIZE 7 + ALLOT  CC-RAW 7 + -8 AND CONSTANT CC
CREATE CR-RAW LIB-ENTRY-SIZE 7 + ALLOT  CR-RAW 7 + -8 AND CONSTANT CRS
CREATE CQ-RAW LIBRARY-DOCUMENT-CREATE-REQUEST-SIZE 7 + ALLOT  CQ-RAW 7 + -8 AND CONSTANT CQ
CREATE CA-RAW LIBRARY-COLLECTION-ADD-REQUEST-SIZE 7 + ALLOT  CA-RAW 7 + -8 AND CONSTANT CA
CREATE CL-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT  CL-RAW 7 + -8 AND CONSTANT CL
VARIABLE CN
\ A capture's one origin fact: a snapshot of a file, its bytes' size and digest.
CREATE CO-RAW LIB-ORIGIN-SIZE 7 + ALLOT  CO-RAW 7 + -8 AND CONSTANT CO
LIB-METADATA-FACT-HEADER-SIZE LIB-ORIGIN-SIZE + CONSTANT CF-U
CREATE CF-RAW CF-U 7 + ALLOT  CF-RAW 7 + -8 AND CONSTANT CF
: C-ORIGIN  ( content-a content-u -- )
    CO LIB-ORIGIN-INIT  LIB-ORIGIN-VFS-SNAPSHOT CO LIBO.KIND !
    S" /inbox/filed.txt" DUP CO LIBO.VFS LIBV.PATH-U ! CO LIBO.VFS LIBV.PATH SWAP CMOVE
    DUP CO LIBO.VFS LIBV.CONTENT-U !
    CO LIBO.VFS LIBV.CONTENT-DIGEST SHA3-256-HASH
    QLOC-DK-PROJECTION-CONTENT CO LIBO.VFS LIBV.DIGEST-KIND !
    CF CF-U 0 FILL  LIB-METADATA-FACT-ORIGIN CF LIBMF.KIND !
    LIB-ORIGIN-SIZE CF LIBMF.PAYLOAD-U !  CO CF LIBMF.PAYLOAD LIB-ORIGIN-SIZE MOVE ;
: C-IMPORT  ( -- status )
    CD LIBRARY-DOCUMENT-INITIAL-DRAFT-INIT
    1 CN +! CD LSDID.ID 32 CN @ 64 + FILL  CD LSDID.OPERATION-KEY 32 CN @ 96 + FILL
    LIB-KIND-CAPTURE CD LSDID.KIND !  LIB-MEDIA-TEXT-PLAIN CD LSDID.MEDIA !
    T-SVC NIP LIBRARY-SERVICE-NEXT-MUTATION@ CD LSDID.MUTATION-SEQUENCE !
    S" A capture filed" 2DUP CD LSDID.CONTENT-U ! CD LSDID.CONTENT-A ! C-ORIGIN
    S" Filed" DUP CD LSDID.TITLE-U ! CD LSDID.TITLE SWAP CMOVE
    CF CF-U CD LIBRARY-DOCUMENT-INITIAL-DRAFT-FACTS! ?DUP IF EXIT THEN
    CD CE CC LIBRARY-SERVICE-PREPARE-CAPTURE-IMPORT ?DUP IF EXIT THEN
    CQ LIBRARY-DOCUMENT-CREATE-REQUEST-INIT
    CE CQ LSDCR.ENTRY ! CC CQ LSDCR.CONTENT !
    CD LSDID.FACTS-A @ CQ LSDCR.FACTS-A !  CD LSDID.FACTS-U @ CQ LSDCR.FACTS-U !
    T-GEN CQ LSDCR.EXPECTED-LOGICAL ! CRS CQ LSDCR.RESULT !
    CQ T-SVC LIBRARY-SERVICE-IMPORT-CAPTURE ?DUP IF EXIT THEN
    CA LIBRARY-COLLECTION-ADD-REQUEST-INIT
    RQ PRQ.LOCATOR QLOC.REF RREF.ID CA LSCAR.COLLECTION RID-COPY
    CRS LIBE.ID CA LSCAR.MEMBER RID-COPY
    T-GEN CA LSCAR.EXPECTED-LOGICAL ! CL CA LSCAR.RESULT !
    CA T-SVC LIBRARY-SERVICE-ADD-COLLECTION-MEMBER ;
"""

FEED_EXTRA = r"""
VARIABLE RQ2  CBR-NEW THROW RQ2 !
VARIABLE FS
: F-KEY  ( key-a key-u -- value ) FS @ RQ2 @ CBR.ARGS CV-MAP-SLOT! THROW 1 FS +! ;
: F-WAIT  ( after -- status )
    0 RQ2 @ CBR.FLAGS !  RQ2 @ CBR.RESULT CV-FREE
    RQ2 @ CBR.ARGS DUP CV-FREE 4 SWAP CV-MAP! THROW 0 FS !
    S" collection" F-KEY REF1 RREF-INIT
    RQ PRQ.LOCATOR QLOC.REF RREF.ID REF1 RREF.ID RID-COPY REF1 SWAP IRES-RREF! THROW
    S" after" F-KEY CV-INT!  S" limit" F-KEY 32 SWAP CV-INT!  S" wait" F-KEY -1 SWAP CV-BOOL!
    RQ2 @ FI LIBRARY-CAP-COLLECTION-CHANGES CAP.HANDLER-XT @ EXECUTE
    CBUS-S-ACCEPTED RQ2 @ CBR.STATUS ! RQ2 @ CBR-LIFECYCLE-DEFER ;
: F-PAGE  ( after -- status )
    0 RQ2 @ CBR.FLAGS !  RQ2 @ CBR.RESULT CV-FREE
    RQ2 @ CBR.ARGS DUP CV-FREE 4 SWAP CV-MAP! THROW 0 FS !
    S" collection" F-KEY REF1 RREF-INIT
    RQ PRQ.LOCATOR QLOC.REF RREF.ID REF1 RREF.ID RID-COPY REF1 SWAP IRES-RREF! THROW
    S" after" F-KEY CV-INT!  S" limit" F-KEY 32 SWAP CV-INT!  S" wait" F-KEY 0 SWAP CV-BOOL!
    RQ2 @ FI LIBRARY-CAP-COLLECTION-CHANGES CAP.HANDLER-XT @ EXECUTE ;
: F-TICK  ( -- ) T-RT ST @ _LBR.WORK @ LIBRARY-FEEDS-TICK ;
: F-END  ( -- n ) T-COLL DROP COL LIBPAC.CHANGES @ ;
"""

prelude = PRELUDE + EXTRA + (FEED_EXTRA if feeds else "")
suite = NativeForth(("tui/applets/library/realize.f", "tui/applets/library/library.f"),
                    prelude=tuple(prelude.strip().splitlines()),
                    load_steps=12_000_000_000)
machine = suite.shared()
runtime = machine.runtime


def run(lines, label=None):
    result = runtime.evaluate(("\n".join(lines) + "\n").encode(),
                              source_name="program", step_budget=20_000_000_000)
    out = runtime.drain_uart_output().decode("latin-1")
    if label:
        print(f"{label}: steps {result.semantic_steps} | {' '.join(out.split())}")
    return out


run(['S" # Orbits Kepler." S" /seeds/orbits.md" T-WRITE',
     'S" Moons of Jupiter" S" /seeds/moons.txt" T-WRITE',
     'S" corpus" T-REQ S" /seeds" T-SEED T-REALIZE',
     "T-RESIDENT"], "setup")
# Steps are taken without the counters, whose reads check the whole index
# work; each operation is then repeated, fresh, with them, for its counts.
for i in range(3):
    run([f'{10 + i} T-INVOKE : T-MAKE{i}  S" Note {i}" S" Some text." 5 A-DOC A-INTO ; '
         f"T-MAKE{i} LIBRARY-CAP-DOCUMENT-CREATE T-CALL ."], f"create {i}")
for i in range(3):
    run([f'{20 + i} T-INVOKE : T-MAKEC{i}  S" Counted {i}" S" Some text." 5 A-DOC A-INTO ; '
         f"T-MAKEC{i} P-BEGIN LIBRARY-CAP-DOCUMENT-CREATE T-CALL . P."], f"create counted {i}")
for i in range(3):
    run(["C-IMPORT ."], f"capture {i}")
for i in range(3):
    run(["P-BEGIN C-IMPORT . P."], f"capture counted {i}")
if feeds:
    run(["VARIABLE K1 : K-BEGIN LIBRARY-REPOSITORY-CHECKS @ K1 ! ; : K. LIBRARY-REPOSITORY-CHECKS @ K1 @ - . ;"])
    run(["K-BEGIN 0 F-PAGE . K."], "page warm")
    run(["K-BEGIN 0 F-PAGE . K."], "page of all")
    run(["K-BEGIN F-END F-PAGE . K."], "page of none")
    run(["K-BEGIN 0 A-MAP LIBRARY-CAP-STATUS T-CALL . K."], "status, for scale")
    run(["F-TICK"], "tick-0 warm")
    run(["F-TICK"], "tick-0")
    run(["F-END F-WAIT . ST @ _LBR.WORK @ LIBRARY-CAPABILITY-WORK-HELD-N ."], "hold")
    run(["F-TICK"], "tick-1 warm")
    run(["F-TICK"], "tick-1")
    run(["F-TICK ST @ _LBR.WORK @ LIBRARY-CAPABILITY-WORK-HELD-N ."], "tick-1 again")
    run(["C-IMPORT ."], "commit")
    run(["K-BEGIN F-TICK K. ST @ _LBR.WORK @ LIBRARY-CAPABILITY-WORK-HELD-N . RQ2 @ CBR.STATUS @ ."],
        "answer")
