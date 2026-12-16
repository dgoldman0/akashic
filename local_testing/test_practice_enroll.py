#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Enrollment: a Practice written from its description.

runtime/practice-enroll.f runs in the native simulator over a RAM
filesystem.  The suite reads the development Practice's description, the
TOML the image tool hands an enrollment boot, into its policy and manifest;
checks that the reader refuses each table, key and value it does not know,
each row the records' own checks refuse, a preset number left out and a
zero where it would mean no bound, and names it in what it says; and checks
the writes: PRACTICE-ENROLL writes the records' first slots and then a head
of a new identity into a blank home only, whose current root is the
description's digest and whose grant and manifest roots pin the records;
the entry and offered lenses become the manifest's lenses, in order; the
binding tables become the binding record, with the Practice's default
readers and writers and a binding's own, and a refusal of one names its
row and key, a volume the machine's composition has not reported among
them; PRACTICE-ENROLL writes the binding record when the description binds
anything and the head pins it; PRACTICE-REENROLL writes nothing while the
head pins the description and its records, and a new revision of the same
identity for another description or for records the head does not pin
under the same one, enrolls a blank home and refuses a damaged one; and
PENROLL-REPORT says each outcome in one line.

Bound resources are realized by a test owner, org.test.owner, whose
realize word the suite's component org.test.realizer registers
(runtime/practice-realize.f).  The suite checks that enrollment takes each
bound place first, making a writable folder that is not there and refusing a
read-only one; that it then asks the owner to realize each resource under
the head's identity, in the home of the component's stores, with the place
and path its seed imports, and keeps the locator it answers; that an
owner's refusal or an answer of another owner's locator is refused, naming
the binding, before any record is written; that PENROLL-READ, which writes
nothing, refuses a description that binds a resource; and that an update
keeps the locator of a binding the Practice holds, so its seed runs once,
realizes a new one, drops one the description dropped, and refuses a name
whose owner, kind or folder changed, naming both of its definitions.

Scripts run on the suite's test code ids, org.test.script and
org.test.versioned, whose step word the prelude registers
(runtime/practice-script.f).  The suite checks that scripts, their
triggers and the operation rows that name them read into the policy, the
version each code id registered among them, whatever the order of the
rows; that the reader refuses each key, budget, name, code, trigger and
holder it does not take, a description with scripts that lacks their
runner or does not lend it the view of their policy among them, and names
it; and that enrollment and the update say
which scripts a write made new, changed or dropped, comparing by name with
the policy the head pinned, and nothing for a label or an unchanged script.
"""

from __future__ import annotations

import hashlib

import pytest

from akashic_path import AKASHIC_ROOT
from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS
from toolchain.image.forth import _forth_byte_buffer

# PENROLL-S-*.
OK, CURRENT, REFUSED, HELD, DAMAGED, NO_HOME, READONLY, ENTROPY, IO, NOMEM = range(10)

DEVELOPMENT = (
    AKASHIC_ROOT / "toolchain" / "image" / "development-practice.toml"
).read_text(encoding="utf-8")

PRELUDE = RAM_VFS + _forth_byte_buffer("DEV", DEVELOPMENT) + "\n" + r"""
VARIABLE RP  VARIABLE RM  VARIABLE RB
CREATE HS-RAW PHEADVFS-SIZE 7 + ALLOT  HS-RAW 7 + -8 AND CONSTANT HS
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
CREATE HD2-RAW PHEAD-SIZE 7 + ALLOT  HD2-RAW 7 + -8 AND CONSTANT HD2
CREATE PS-RAW PRECVFS-SIZE 7 + ALLOT  PS-RAW 7 + -8 AND CONSTANT PS
CREATE SUM 32 ALLOT
CREATE PF-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT  PF-RAW 7 + -8 AND CONSTANT PF
\ The read-only place the bindings below name is there; the writable ones
\ are made by enrollment.
S" site" TV @ VFS-MKDIR DROP
\ The test owner, org.test.owner, which the component org.test.realizer
\ runs.  Its realize word names each resource from the Practice's identity
\ and the binding's name, notes the place and path its seed imports, the
\ URL its seed names, whether the binding takes the roles corpus and feed,
\ and how often it was asked, and answers by T-RZ-MODE: 0 its locator, 1 a
\ refusal, 2 a locator of another owner.
VARIABLE T-RZ-CALLS  VARIABLE T-RZ-MODE  VARIABLE T-RZ-CORPUS  VARIABLE T-RZ-FEED
CREATE T-RZ-PLACE 64 ALLOT  VARIABLE T-RZ-PLACE-U
CREATE T-RZ-PATH 64 ALLOT  VARIABLE T-RZ-PATH-U
CREATE T-RZ-URL 64 ALLOT  VARIABLE T-RZ-URL-U
CREATE T-NAME 64 ALLOT
CREATE T-RZ-REF-RAW RREF-SIZE 7 + ALLOT  T-RZ-REF-RAW 7 + -8 AND CONSTANT T-RZ-REF
CREATE T-RZ-ID 32 ALLOT
CREATE T-LOC-RAW QLOC-SIZE 7 + ALLOT  T-LOC-RAW 7 + -8 AND CONSTANT T-LOC
CREATE T-LOC2-RAW QLOC-SIZE 7 + ALLOT  T-LOC2-RAW 7 + -8 AND CONSTANT T-LOC2
: T-RZ-COMPONENT$  ( -- a u ) S" org.test.realizer" ;
: T-RZ-WHY$  ( -- a u ) S" the test owner says no" ;
: T-RZ-OTHER$  ( -- a u ) S" org.test.other" ;
\ The identity the test owner gives a resource: SHA3-256 of the Practice's
\ identity and the binding's name, at T-RZ-ID.
: T-RZ-NAME  ( id name-a name-u -- )
    ROT SHA3-256-BEGIN RID-SIZE SHA3-256-ADD SHA3-256-ADD T-RZ-ID SHA3-256-END ;
: T-REALIZE  ( request -- status )
    1 T-RZ-CALLS +!
    DUP PRQ.IMPORT @ ?DUP IF PLACE-NAME ELSE 0 0 THEN DUP T-RZ-PLACE-U ! T-RZ-PLACE SWAP MOVE
    DUP PRQ-PATH$ DUP T-RZ-PATH-U ! T-RZ-PATH SWAP MOVE
    DUP PRQ-URL$ DUP T-RZ-URL-U ! T-RZ-URL SWAP MOVE
    S" corpus" 2 PICK PRQ-ROLE? T-RZ-CORPUS !  S" feed" 2 PICK PRQ-ROLE? T-RZ-FEED !
    T-RZ-MODE @ 1 = IF T-RZ-WHY$ ROT PRQ-WHY! PREALIZE-S-REFUSED EXIT THEN
    T-RZ-REF RREF-INIT
    DUP PRQ.ID @ OVER PRQ-NAME$ T-RZ-NAME T-RZ-ID T-RZ-REF RREF.ID RID-COPY
    T-RZ-MODE @ 2 = IF T-RZ-OTHER$ ELSE DUP PRQ-OWNER$ THEN
    T-RZ-REF 3 PICK PRQ.LOCATOR QLOC-IDENTITY! NIP ;
T-RZ-COMPONENT$ ' T-REALIZE PREALIZE-REGISTER
\ Resource INDEX of RB: its owner, mode, and whether its identity is what
\ the test owner gives the binding NAME under the head HD.  The name is
\ copied first, since SHA3-256-ADD refuses an interpret-mode string.
: T-RESOURCE  ( index name-a name-u -- )
    >R T-NAME R@ MOVE HD PHEAD.ID T-NAME R> T-RZ-NAME
    RB @ T-LOC PBND-QLOC! .
    T-LOC QLOC-OWNER$ TYPE SPACE T-LOC QLOC.MODE @ .
    T-LOC QLOC.REF RREF.ID T-RZ-ID RID= . CR ;
\ Reads a description: its status and, refused, what it says.
: T-READ  ( a u -- )
    PENROLL-READ DUP . DUP PENROLL-S-REFUSED = IF PENROLL-WHY$ TYPE THEN CR
    DROP PBND-FREE PMAN-FREE PPOL-FREE ;
\ The records a description reads into, in RP, RM and RB.
: T-FREE  ( -- )
    RP @ PPOL-FREE 0 RP ! RM @ PMAN-FREE 0 RM ! RB @ PBND-FREE 0 RB ! ;
: T-TAKE  ( a u -- status ) T-FREE PENROLL-READ >R RB ! RM ! RP ! R> ;
: T-COUNTS  ( -- )
    10 0 DO I RP @ PPOL-COUNT . LOOP 2 0 DO I RM @ PMAN-COUNT . LOOP CR ;
\ The numbers of the preset SELECTOR names in RP, as its profile holds them.
: T-NUMBERS  ( selector -- )
    RP @ PPOL-PRESET-FIND RP @ PF PPOL-PRESET>PROFILE
    PF AAP.HISTORY-ITEMS @ . PF AAP.HISTORY-BYTES @ . PF AAP.TIME-BUDGET-MS @ .
    PF AAP.MEMORY-BUDGET @ . PF AAP.TOKEN-BUDGET @ . PF AAP.TOOL-BUDGET @ .
    PF AAP.DISCLOSURE-BUDGET @ . CR ;
\ A set whose home is the RAM filesystem's root, as a Desktop's is.
: T-HOMESET-NEW  ( -- set )
    S" tv" PLACES-VOLUME THROW
    >R S" tv-home" S" /" PLACE-WRITABLE R> PLACES-DECLARE THROW
    PLSET-NEW THROW >R PLACE-WRITABLE SWAP R@ PLSET-GRANT THROW
    R@ PLSET-HOME! R> ;
T-HOMESET-NEW CONSTANT T-HOMESET
: T-NAMES  ( n -- a u )
    CASE
        0 OF S" /practice-head-a.bin" ENDOF
        1 OF S" /practice-head-b.bin" ENDOF
        2 OF S" /practice-policy-a.bin" ENDOF
        3 OF S" /practice-policy-b.bin" ENDOF
        4 OF S" /practice-manifest-a.bin" ENDOF
        5 OF S" /practice-manifest-b.bin" ENDOF
        6 OF S" /practice-bindings-a.bin" ENDOF
        >R S" /practice-bindings-b.bin" R>
    ENDCASE ;
: T-CLEAN  ( -- ) 8 0 DO I T-NAMES T-RM LOOP ;
\ Which of the eight slots are there, as 0 or -1 each.
: T-SLOTS  ( -- ) 8 0 DO I T-NAMES T-THERE? . LOOP CR ;
\ A record slot's generation, or 0 when it is not there.
: T-GEN  ( a u -- n )
    2DUP T-THERE? 0= IF 2DROP 0 EXIT THEN
    VFS-FF-READ TV @ VFS-OPEN? THROW
    TBUF 32 2 PICK VFS-READ-EXACT THROW VFS-CLOSE TBUF 16 + @ ;
\ The head the home holds, in HD: the head store's status.
: T-HEAD  ( -- status )
    T-HOMESET PLSET-HOME HS PHEADVFS-INIT DROP HD HS PHEADVFS-LOAD ;
: T-SUM  ( a u -- ) SHA3-256-BEGIN SHA3-256-ADD SUM SHA3-256-END ;
\ Whether the head's roots pin the records the home holds: the policy,
\ the manifest and the binding record each load under the head's pin, or
\ the binding root names none.
: T-PINNED  ( -- )
    T-HOMESET PLSET-HOME PS PPOLVFS-INIT DROP
    HD PHEAD.GRANT-ROOT PS PRECVFS-LOAD . PS PRECVFS-CLOSE
    T-HOMESET PLSET-HOME PS PMANVFS-INIT DROP
    HD PHEAD.MANIFEST-ROOT PS PRECVFS-LOAD . PS PRECVFS-CLOSE
    T-HOMESET PLSET-HOME PS PBNDVFS-INIT DROP
    HD PHEAD.BINDING-ROOT PS PRECVFS-LOAD . PS PRECVFS-CLOSE CR ;
\ Each bound place of RB: its name, volume, folder, access and flags.
: T-PLACES  ( -- )
    PBND-PLACES RB @ PBND-COUNT 0 ?DO
        I PBND-PLACES RB @ PBND-NAME$ TYPE SPACE
        I PBND-PLACES RB @ PBND-ENTRY DUP PBND-P.VOLUME RB @ PBND-STR TYPE SPACE
        DUP PBND-P.FOLDER RB @ PBND-STR TYPE SPACE
        DUP PBND-P.ACCESS @ . PBND-P.FLAGS @ . CR
    LOOP ;
\ How many entries each table of RB holds.
: T-BCOUNTS  ( -- ) 4 0 DO I RB @ PBND-COUNT . LOOP ;
\ The access RB gives the component A U on each bound place.
: T-ACCESS  ( a u -- )
    PBND-PLACES RB @ PBND-COUNT 0 ?DO 2DUP I RB @ PBND-ACCESS . LOOP 2DROP CR ;
\ Each lens of RM: its component and how the Practice uses it.
: T-LENSES  ( -- )
    PMAN-LENSES RM @ PMAN-COUNT 0 ?DO
        I PMAN-LENSES RM @ PMAN-COMPONENT$ TYPE SPACE
        I PMAN-LENSES RM @ PMAN-ENTRY PMAN-E.FLAGS @ . CR
    LOOP ;
\ Overwrites a slot with bytes no store accepts.
: T-SPOIL  ( a u -- ) S" spoilt" TBUF SWAP MOVE 6 TLEN ! T-PUT-AT ;
\ A description the reader refuses, kept where SHA3-256 reads it.
: T-BAD$  ( -- a u ) S" [practise]" ;
\ The scripts' code: a step that answers nothing, registered as a
\ script's module registers its step, under two code ids.
: T-STEP  ( input -- output status ) DROP 0 0 ;
: T-CODE$  ( -- a u ) S" org.test.script" ;
: T-VERSIONED$  ( -- a u ) S" org.test.versioned" ;
T-CODE$ 1 ' T-STEP PSCRIPT-REGISTER
T-VERSIONED$ 1 ' T-STEP PSCRIPT-REGISTER
\ Each script of RP: name, version, flags; each trigger: script,
\ operation, binding and kind; each member: kind, holder, operation.
: T-SCRIPTS  ( -- )
    PPOL-SCRIPTS RP @ PPOL-COUNT 0 ?DO
        I PPOL-SCRIPTS RP @ PPOL-ENTRY DUP PPOL-SCRIPT.NAME RP @ PPOL-STR TYPE SPACE
        DUP PPOL-SCRIPT.VERSION @ . PPOL-SCRIPT.FLAGS @ .
    LOOP CR ;
: T-TRIGGERS  ( -- )
    PPOL-TRIGGERS RP @ PPOL-COUNT 0 ?DO
        I PPOL-TRIGGERS RP @ PPOL-ENTRY DUP PPOL-TRIGGER.SCRIPT @ .
        DUP PPOL-TRIGGER.OPERATION @ . DUP PPOL-TRIGGER.BINDING RP @ PPOL-STR TYPE SPACE
        PPOL-TRIGGER.KIND RP @ PPOL-STR TYPE SPACE
    LOOP CR ;
: T-MEMBERS  ( -- )
    PPOL-MEMBERS RP @ PPOL-COUNT 0 ?DO
        I PPOL-MEMBERS RP @ PPOL-ENTRY DUP PPOL-MEMBER.KIND @ .
        DUP PPOL-MEMBER.HOLDER @ . PPOL-MEMBER.OPERATION @ .
    LOOP CR ;
\ What the last write did to the scripts, or - for nothing.
: T-FATES  ( -- ) PENROLL-SCRIPTS$ DUP IF TYPE ELSE 2DROP ." -" THEN CR ;
"""

SUITE = NativeForth(("runtime/practice-enroll.f",),
                    prelude=tuple(PRELUDE.strip().splitlines()))


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 4_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


_SNIPPETS = iter(range(1_000_000))


def read(forth, text: str) -> str:
    """What PENROLL-READ answers for TEXT: its status, and, refused, what it
    says."""

    name = f"SNIP{next(_SNIPPETS)}"
    program = _forth_byte_buffer(name, text).splitlines()
    program.append(f"{name} {name}-u T-READ")
    return lines_of(forth, program)[-1]


def with_practice(body: str) -> str:
    return '[practice]\nagent = "org.akashic.agent"\n' + body


PRESET = """
[[practice.preset]]
selector = "practice-read"
id = "desk.read"
label = "Read"
flags = ["chat-history", "context-observe"]
effects = ["observe"]
disposition = "read-only"
history-items = 4
history-bytes = 1024
time-ms = 60000
memory = "any"
tokens = 2048
tools = 2
disclosure = 4096
"""

OPERATION = """
[[practice.operation]]
component = "org.akashic.pad"
operation = "pad.document.text"
effects = ["observe"]
result = "any"
presets = ["practice-read"]
scope = "any"
"""


def test_the_development_description_reads_into_its_records(forth):
    rows = lines_of(forth, [
        "DEV DEV-u T-TAKE . T-COUNTS",
        "RP @ PPOL-PRINCIPAL$ TYPE CR",
        "AAP-PRESET-PRACTICE-READ RP @ PPOL-PRESET-FIND PPOL-PRESET.LABEL RP @ PPOL-STR TYPE CR",
        "S\" org.akashic.agent\" RM @ PMAN-RESIDENT? . . "
        "S\" org.akashic.daybook\" RM @ PMAN-RESIDENT? . . CR",
        "RP @ DUP PPOL-SIZE@ PPOL-VALID? . RM @ DUP PMAN-SIZE@ PMAN-VALID? . CR",
        "AAP-PRESET-CHAT-ONLY T-NUMBERS AAP-PRESET-PRACTICE-ASSIST T-NUMBERS T-FREE",
    ])
    # Operations, presets, members, lends, publishers, sources, handlers,
    # scopes, scripts and triggers; then residents and lenses.
    assert rows[0].split() == [
        "0", "26", "4", "60", "3", "1", "1", "1", "0", "0", "0", "2", "0"]
    assert rows[1] == "org.akashic.agent"
    assert rows[2] == "Practice read only"
    assert rows[3].split() == ["-1", "15", "-1", "1"]
    assert rows[4].split() == ["-1", "-1"]
    # Every number written out; "any" holds no bound of the preset's own.
    assert rows[5].split() == ["12", "4096", "600000", "0", "0", "0", "8192"]
    assert rows[6].split() == ["12", "4096", "600000", "0", "0", "8", "49152"]


def test_a_small_description_and_its_escapes(forth):
    text = with_practice(
        PRESET.replace('label = "Read"', 'label = "Read \\"this\\" \\u00e9"') + OPERATION
    )
    rows = lines_of(forth, [
        *_forth_byte_buffer("ESC", text).splitlines(),
        "ESC ESC-u T-TAKE . T-COUNTS",
        "AAP-PRESET-PRACTICE-READ RP @ PPOL-PRESET-FIND PPOL-PRESET.LABEL RP @ PPOL-STR TYPE CR",
        "AAP-PRESET-PRACTICE-READ T-NUMBERS T-FREE",
    ])
    assert rows[0].split() == ["0", "1", "1", "1"] + ["0"] * 9
    assert rows[1] == 'Read "this" \xc3\xa9'
    assert rows[2].split() == ["4", "1024", "60000", "0", "2048", "2", "4096"]


@pytest.mark.parametrize(
    ("text", "said"),
    [
        ('agent = "x"\n', "the description.agent: a key outside the [practice] tables"),
        ("[practise]\n", "the description: not a table of a Practice's description 'practise'"),
        ("[[practice]]\n", "the description: a table, written with single brackets 'practice'"),
        ("[practice.preset]\n", "the description: an array of tables, written with double "
                                "brackets 'practice.preset'"),
        ("[practice]\n[practice]\n", "the description: a table given twice 'practice'"),
        ("[practice] x\n", "the description: text after a header"),
        ("[practice\n", "the description: a header that does not end"),
        ('[practice]\nagnet = "x"\n', "practice.agnet: not a key of this table"),
        ("[practice]\nagent = 1\n", "practice.agent: a string is needed"),
        ('[practice]\nagent = ""\n', "practice.agent: the string is empty"),
        ('[practice]\nagent = "a"\nagent = "b"\n', "practice.agent: set twice"),
        ('[practice]\noffer = ["org.akashic.streams"]\n',
         "practice.offer: not a key of this table"),
        ("[[practice.entry]]\n", "practice.entry[0].component: missing"),
        ('[[practice.entry]]\napplet = "pad"\n', "practice.entry[0].applet: not a key of this table"),
        ("[[practice.offer]]\n", "practice.offer[0].component: missing"),
        ("[[practice.offer]]\ncomponent = 2\n", "practice.offer[0].component: a string is needed"),
        ("[practice.offer]\n", "the description: an array of tables, written with double "
                               "brackets 'practice.offer'"),
        ('[[practice.resident]]\ncomponent = "c"\nroles = ["notice", "shout"]\n',
         "practice.resident[0].roles: not a role 'shout'"),
        ('[[practice.resident]]\ncomponent = "c"\nroles = ["notice", "notice"]\n',
         "practice.resident[0].roles: named twice 'notice'"),
        (PRESET.replace('"read-only"', '"maybe"'),
         "practice.preset[0].disposition: not a disposition 'maybe'"),
        (PRESET.replace('"practice-read"', '"practice-write"'),
         "practice.preset[0].selector: not one of the Agent's presets 'practice-write'"),
        (PRESET.replace('"context-observe"', '"context"'),
         "practice.preset[0].flags: not a preset flag 'context'"),
        (PRESET.replace("tools = 2", "tools = -2"),
         "practice.preset[0].tools: not a whole number in decimal digits"),
        (PRESET.replace("tools = 2", "tools = 0x2"),
         "practice.preset[0].tools: not a whole number in decimal digits"),
        (PRESET.replace("tools = 2", "tools = 99999999999999999999"),
         "practice.preset[0].tools: too large a number"),
        (PRESET.replace("tools = 2", 'tools = "2"'),
         "practice.preset[0].tools: a whole number is needed"),
        (PRESET.replace('disclosure = 4096\n', ""), "practice.preset[0].disclosure: missing"),
        # Each of a preset's numbers is written out.
        (PRESET.replace("time-ms = 60000\n", ""), "practice.preset[0].time-ms: missing"),
        (PRESET.replace('memory = "any"\n', ""), "practice.preset[0].memory: missing"),
        (PRESET.replace("tools = 2\n", ""), "practice.preset[0].tools: missing"),
        # A budget whose zero would mean no bound says so with "any".
        (PRESET.replace("time-ms = 60000", "time-ms = 0"),
         "practice.preset[0].time-ms: 0 is not a budget: a positive whole number, or any for "
         "no bound"),
        (PRESET.replace('memory = "any"', "memory = 0"),
         "practice.preset[0].memory: 0 is not a budget: a positive whole number, or any for "
         "no bound"),
        (PRESET.replace("tokens = 2048", 'tokens = "none"'),
         "practice.preset[0].tokens: not a budget: a positive whole number, or any for no "
         "bound 'none'"),
        (PRESET.replace("tokens = 2048", 'tokens = ""'),
         "practice.preset[0].tokens: the string is empty"),
        (PRESET.replace("tokens = 2048", "tokens = -1"),
         "practice.preset[0].tokens: not a whole number in decimal digits"),
        (OPERATION.replace('["observe"]', '["observe", "destroy"]'),
         "practice.operation[0].effects: not an effect 'destroy'"),
        (OPERATION.replace('result = "any"', 'result = "all"'),
         "practice.operation[0].result: not a bound: a whole number, any or locator 'all'"),
        ('[practice.dispatch]\nsources = ["d"]\n[[practice.dispatch.handler]]\n'
         'action = "agent.run"\ncomponent = "a"\n',
         "practice.dispatch.handler[0].action: not an action of the scheduled-action "
         "catalog 'agent.run'"),
    ],
)
def test_the_reader_names_what_it_refuses(forth, text, said):
    assert read(forth, text) == f"{REFUSED} {said}"


@pytest.mark.parametrize(
    ("text", "said"),
    [
        # An observation in a preset that does not observe.
        (PRESET + OPERATION.replace('"practice-read"', '"practice-read", "chat-only"')
         + PRESET.replace('"practice-read"', '"chat-only"').replace('"desk.read"', '"desk.chat"')
         .replace('["chat-history", "context-observe"]', '["chat-history"]')
         .replace('["observe"]', "[]").replace("tools = 2", "tools = 0"),
         "practice.operation[0].presets: the operation does not fit the preset 'chat-only'"),
        # A destructive effect, which no policy may hold.
        (PRESET + OPERATION.replace('["observe"]', '["destructive"]'),
         "practice.operation[0]: the policy's checks refuse it"),
        # The same operation twice for one preset.
        (PRESET + OPERATION + OPERATION,
         "practice.operation[1].presets: the preset holds this operation in another row "
         "'practice-read'"),
        # A preset with history items but no chat history.
        (PRESET.replace('["chat-history", "context-observe"]', '["context-observe"]'),
         "practice.preset[0]: the policy's checks refuse it"),
        ('[[practice.lend]]\nservice = "s"\ncomponent = "c"\n'
         '[[practice.lend]]\nservice = "s"\ncomponent = "c"\n',
         "practice.lend[1]: the policy's checks refuse it"),
        ('[[practice.publisher]]\nowner = "o"\ncomponent = "c"\n'
         '[[practice.publisher]]\nowner = "o"\ncomponent = "d"\n',
         "practice.publisher[1]: the policy's checks refuse it"),
        ('[practice.dispatch]\nsources = ["d", "d"]\n',
         "practice.dispatch.sources: the policy's checks refuse it"),
        ('[[practice.resident]]\ncomponent = "a"\nroles = ["prompt"]\n'
         '[[practice.resident]]\ncomponent = "b"\nroles = ["prompt"]\n',
         "practice.resident[1]: the manifest's checks refuse it"),
        ('[[practice.resident]]\ncomponent = "a"\nroles = []\n'
         '[[practice.resident]]\ncomponent = "a"\nroles = []\n',
         "practice.resident[1]: the manifest's checks refuse it"),
        # A lens named twice, as two entries or as an entry and an offer.
        ('[[practice.entry]]\ncomponent = "a"\n[[practice.offer]]\ncomponent = "b"\n'
         '[[practice.entry]]\ncomponent = "a"\n',
         "practice.entry[1]: the manifest's checks refuse it"),
        ('[[practice.entry]]\ncomponent = "a"\n[[practice.offer]]\ncomponent = "a"\n',
         "practice.offer[0]: the manifest's checks refuse it"),
    ],
)
def test_the_records_checks_name_the_row_they_refuse(forth, text, said):
    assert read(forth, text) == f"{REFUSED} {said}"


def test_entry_and_offered_lenses_become_the_manifests_lenses(forth):
    """Each entry and offer row is a lens of the manifest, in the order the
    description gives them: an entry opens when the Practice activates and
    is offered on Desk's launcher too; an offer is only offered."""

    text = (
        '[[practice.entry]]\ncomponent = "org.akashic.pad"\n'
        '[[practice.offer]]\ncomponent = "org.akashic.streams"\n'
        '[[practice.entry]]\ncomponent = "org.akashic.agent"\n'
    )
    rows = lines_of(forth, [
        *_forth_byte_buffer("LENS", text).splitlines(),
        "LENS LENS-u T-TAKE . T-COUNTS",
        "T-LENSES",
        "PMAN-LENS-F-ENTRY . PMAN-LENS-F-OFFER . CR T-FREE",
    ])
    assert rows[0].split() == ["0"] * 12 + ["3"]
    assert rows[1:4] == ["org.akashic.pad 3", "org.akashic.streams 2", "org.akashic.agent 3"]
    assert rows[4].split() == ["1", "2"]


def test_enrollment_writes_a_blank_home_only(forth):
    digest = hashlib.sha3_256(DEVELOPMENT.encode()).digest()
    rows = lines_of(forth, [
        "T-CLEAN DEV DEV-u T-HOMESET PRACTICE-ENROLL DUP . PENROLL-REPORT T-SLOTS",
        # Both head slots hold the head; the records their first slots, in
        # the first generation.
        "S\" /practice-policy-a.bin\" T-GEN . S\" /practice-manifest-a.bin\" T-GEN . CR",
        "T-HEAD . HD PHEAD-VALID? . HD PHEAD.REVISION @ . HD PHEAD.ID RID-PRESENT? . "
        "HD PHEAD.BINDING-ROOT RID-ZERO? . HD PHEAD.PREVIOUS-ROOT RID-ZERO? . CR",
        "DEV DEV-u T-SUM SUM HD PHEAD.CURRENT-ROOT RID= . CR",
        "T-PINNED",
        # A home that holds a head is left as it is, and so is a damaged one.
        "HD HD2 PHEAD-COPY DEV DEV-u T-HOMESET PRACTICE-ENROLL DUP . PENROLL-REPORT",
        "T-HEAD . HD PHEAD.ID HD2 PHEAD.ID RID= . CR",
        "S\" /practice-head-a.bin\" T-RM DEV DEV-u T-HOMESET PRACTICE-ENROLL . CR",
        # A refused description writes nothing.
        "T-CLEAN T-BAD$ T-HOMESET PRACTICE-ENROLL DUP . PENROLL-REPORT T-SLOTS",
        # Each enrollment draws an identity of its own.
        "T-CLEAN DEV DEV-u T-HOMESET PRACTICE-ENROLL . T-HEAD . "
        "HD PHEAD.ID HD2 PHEAD.ID RID= . CR",
        "0 DEV DEV-u ROT PRACTICE-ENROLL DUP . PENROLL-REPORT",
    ])
    assert rows[0] == f"{OK} PRACTICE ENROLLED"
    # The development description binds nothing, so no binding slot.
    assert rows[1].split() == ["-1", "-1", "-1", "0", "-1", "0", "0", "0"]
    assert rows[2].split() == ["1", "1"]
    assert rows[3].split() == ["0", "-1", "1", "-1", "-1", "-1"]
    assert rows[4].split() == ["-1"], digest.hex()
    assert rows[5].split() == ["0", "0", "2"]
    assert rows[6] == f"{HELD} PRACTICE REFUSED the home holds a Practice already"
    assert rows[7].split() == ["0", "-1"]
    assert rows[8].split() == [str(HELD)]
    assert rows[9] == (f"{REFUSED} PRACTICE REFUSED the description: not a table of a "
                       "Practice's description 'practise'")
    assert rows[10].split() == ["0"] * 8
    assert rows[11].split() == ["0", "0", "0"]
    assert rows[12] == (f"{NO_HOME} PRACTICE REFUSED the place set has no home, or its "
                        "home is not there")


def test_reenrollment_brings_a_practice_to_its_description(forth):
    other = DEVELOPMENT.replace('label = "Practice assist"', 'label = "Practice help"')
    rows = lines_of(forth, [
        *_forth_byte_buffer("OTHER", other).splitlines(),
        # A blank home is enrolled.
        "T-CLEAN DEV DEV-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "T-HEAD . HD HD2 PHEAD-COPY CR",
        # The same description writes nothing.
        "DEV DEV-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "S\" /practice-head-a.bin\" T-GEN . S\" /practice-head-b.bin\" T-GEN . "
        "S\" /practice-policy-b.bin\" T-GEN . CR",
        # Another writes the records' other slots and the head's next
        # revision, of the same identity.
        "OTHER OTHER-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "T-HEAD . HD PHEAD.REVISION @ . HD PHEAD.ID HD2 PHEAD.ID RID= . "
        "HD PHEAD.PREVIOUS-ROOT HD2 PHEAD.CURRENT-ROOT RID= . "
        "HD PHEAD.GRANT-ROOT HD2 PHEAD.GRANT-ROOT RID= . "
        "HD PHEAD.MANIFEST-ROOT HD2 PHEAD.MANIFEST-ROOT RID= . CR",
        "OTHER OTHER-u T-SUM SUM HD PHEAD.CURRENT-ROOT RID= . "
        "S\" /practice-policy-a.bin\" T-GEN . S\" /practice-policy-b.bin\" T-GEN . CR",
        "T-PINNED",
        # A damaged head is refused and left as it is.
        "S\" /practice-head-a.bin\" T-SPOIL S\" /practice-head-b.bin\" T-SPOIL "
        "DEV DEV-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "S\" /practice-policy-a.bin\" T-GEN . S\" /practice-policy-b.bin\" T-GEN . CR",
    ])
    assert rows[0] == f"{OK} PRACTICE ENROLLED"
    assert rows[1].split() == ["0"]
    assert rows[2] == f"{CURRENT} PRACTICE CURRENT"
    assert rows[3].split()[2] == "0"
    assert rows[4] == f"{OK} PRACTICE UPDATED"
    assert rows[5].split() == ["0", "2", "-1", "-1", "0", "-1"]
    assert rows[6].split() == ["-1", "1", "2"]
    assert rows[7].split() == ["0", "0", "2"]
    assert rows[8] == (f"{DAMAGED} PRACTICE REFUSED the home's Practice head is damaged; "
                       "Desk starts it in recovery")
    assert rows[9].split() == ["1", "2"]


def test_reenrollment_rewrites_records_the_head_does_not_pin(forth):
    """A head whose current root is the description's digest but whose
    grant and manifest roots pin other records, as a kept volume's head is
    after the records' format changed under an unchanged description, gets
    the description's records and the head's next revision."""

    other = DEVELOPMENT.replace('label = "Practice assist"', 'label = "Practice help"')
    rows = lines_of(forth, [
        *_forth_byte_buffer("OTHER2", other).splitlines(),
        "T-CLEAN OTHER2 OTHER2-u T-HOMESET PRACTICE-ENROLL . CR",
        # The head's next revision names the development description but
        # still pins OTHER2's records.
        "T-HEAD . HD HD2 PHEAD-COPY DEV DEV-u T-SUM SUM HD PHEAD.CURRENT-ROOT RID-COPY "
        "1 HD PHEAD.REVISION +! HD HS PHEADVFS-SAVE . CR",
        "DEV DEV-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "T-HEAD . HD PHEAD.REVISION @ . HD PHEAD.ID HD2 PHEAD.ID RID= . "
        "SUM HD PHEAD.CURRENT-ROOT RID= . SUM HD PHEAD.PREVIOUS-ROOT RID= . "
        "HD PHEAD.GRANT-ROOT HD2 PHEAD.GRANT-ROOT RID= . "
        "HD PHEAD.MANIFEST-ROOT HD2 PHEAD.MANIFEST-ROOT RID= . CR",
        "S\" /practice-policy-a.bin\" T-GEN . S\" /practice-policy-b.bin\" T-GEN . CR",
        "T-PINNED",
        # Now the head pins them, and the same description writes nothing.
        "DEV DEV-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
    ])
    assert rows[0].split() == [str(OK)]
    assert rows[1].split() == ["0", "0"]
    assert rows[2] == f"{OK} PRACTICE UPDATED"
    # Revision 3 of the same identity; the description's digest current and
    # previous; new grant root; the manifest is the same record as before.
    assert rows[3].split() == ["0", "3", "-1", "-1", "-1", "0", "-1"]
    assert rows[4].split() == ["1", "2"]
    assert rows[5].split() == ["0", "0", "2"]
    assert rows[6] == f"{CURRENT} PRACTICE CURRENT"



# Two bound places on the suite's RAM volume, tv: docs takes the Practice's
# default readers and writers and is the documents place; site names its
# own, the web server alone reading it.
BINDINGS = """
[practice.places]
readers = ["org.test.viewer"]
writers = ["org.test.editor"]

[[practice.binding]]
name = "docs"
label = "Documents"
volume = "tv"
folder = "/docs"
access = "writable"
roles = ["documents"]

[[practice.binding]]
name = "site"
label = "Site"
volume = "tv"
folder = "/site"
access = "read-only"
readers = ["org.test.web"]
roles = ["site", "published"]
"""

PLACE = """
[[practice.binding]]
name = "docs"
label = "Documents"
volume = "tv"
folder = "/docs"
access = "writable"
"""


def test_bindings_read_into_the_binding_record(forth):
    rows = lines_of(forth, [
        *_forth_byte_buffer("BND", BINDINGS).splitlines(),
        "BND BND-u T-TAKE . RB @ 0<> . T-BCOUNTS CR",
        "T-PLACES",
        "0 PBND-PLACES RB @ PBND-LABEL$ TYPE CR",
        'S" org.test.editor" T-ACCESS S" org.test.viewer" T-ACCESS S" org.test.web" T-ACCESS',
        'S" published" 0 RB @ PBND-ROLE-NEXT . . . PBND-ROLE-DOCUMENTS$ 0 RB @ PBND-ROLE-NEXT . . . CR',
        # A description with no binding table binds nothing: no record.
        "DEV DEV-u T-TAKE . RB @ . T-FREE CR",
    ])
    # Places, grants (the two defaults and the site's own), resources, roles.
    assert rows[0].split() == ["0", "-1", "2", "3", "0", "3"]
    assert rows[1:3] == ["docs tv /docs 1 0", "site tv /site 0 1"]
    assert rows[3] == "Documents"
    # The editor writes docs, the viewer reads it, the web server neither;
    # only the web server reads site.
    assert rows[4].split() == ["1", "-1"]
    assert rows[5].split() == ["0", "-1"]
    assert rows[6].split() == ["-1", "0"]
    assert rows[7].split() == ["3", "1", "0", "1", "0", "0"]
    assert rows[8].split() == ["0", "0"]


@pytest.mark.parametrize(
    ("text", "said"),
    [
        (PLACE.replace('"docs"', '"Docs"'),
         "practice.binding[0].name: not a binding's name: lowercase letters, digits, '-', "
         "'.' and '_' 'Docs'"),
        (PLACE.replace('"tv"', '"nowhere"'),
         "practice.binding[0].volume: not one of the image's volumes 'nowhere'"),
        (PLACE.replace('"/docs"', '"docs"'),
         "practice.binding[0].folder: not a folder: a path from the volume's root, such as "
         "/documents 'docs'"),
        (PLACE.replace('"/docs"', '"/a/../docs"'),
         "practice.binding[0].folder: not a folder: a path from the volume's root, such as "
         "/documents '/a/../docs'"),
        (PLACE.replace('folder = "/docs"\n', ""), "practice.binding[0].folder: missing"),
        (PLACE.replace('access = "writable"\n', ""), "practice.binding[0].access: missing"),
        (PLACE.replace('"writable"', '"rw"'),
         "practice.binding[0].access: not an access: read-only or writable 'rw'"),
        (PLACE.replace('name = "docs"\n', ""), "practice.binding[0].name: missing"),
        (PLACE.replace('label = "Documents"\n', ""), "practice.binding[0].label: missing"),
        ('[[practice.binding]]\nname = "d"\nlabel = "D"\n',
         "practice.binding[0]: a place's volume, folder and access, or an owner and its "
         "component, are needed"),
        (PLACE + 'owner = "org.akashic.library"\n',
         "practice.binding[0]: a binding is a place or a resource, not both"),
        ('[[practice.binding]]\nname = "corpus"\nlabel = "Corpus"\n'
         'owner = "org.akashic.library"\ncomponent = "org.akashic.library.applet"\n',
         "practice.binding[0].component: no realize word of this component is in the image "
         "'org.akashic.library.applet'"),
        ('[[practice.binding]]\nname = "corpus"\nlabel = "Corpus"\n'
         'owner = "' + "o" * 65 + '"\ncomponent = "org.test.realizer"\n',
         "practice.binding[0].owner: not an owner's id: UTF-8 text of at most 64 bytes '"
         + "o" * 65 + "'"),
        ('[[practice.binding]]\nname = "corpus"\nlabel = "Corpus"\n'
         'owner = "org.test.owner"\ncomponent = "org.test.realizer"\nimport = "sources"\n',
         "practice.binding[0].import: not a locator in a place: vfs://<binding>/<path> "
         "'sources'"),
        (PLACE + 'import = "vfs://docs/a.txt"\n',
         "practice.binding[0].import: a bound resource's seed imports, a place does not"),
        (PLACE + 'url = "https://example.test/feed.xml"\n',
         "practice.binding[0].url: a bound resource's seed names a URL, a place does not"),
        ('[[practice.binding]]\nname = "corpus"\nlabel = "Corpus"\nowner = "o"\n',
         "practice.binding[0].component: missing"),
        ('[[practice.binding]]\nname = "corpus"\nlabel = "Corpus"\nowner = "o"\n'
         'component = "c"\nreaders = ["r"]\n',
         "practice.binding[0]: readers and writers are a bound place's"),
        (PLACE + 'roles = ["Big"]\n',
         "practice.binding[0].roles: not a role's name: lowercase letters, digits, '-', '.' "
         "and '_' 'Big'"),
        (PLACE + 'roles = "documents"\n', "practice.binding[0].roles: an array is needed"),
        (PLACE + "readers = [1]\n", "practice.binding[0].readers: a string is needed"),
        (PLACE + 'colour = "red"\n', "practice.binding[0].colour: not a key of this table"),
        ("[[practice.places]]\n",
         "the description: a table, written with single brackets 'practice.places'"),
        ("[practice.places]\nwriters = []\n[practice.places]\n",
         "the description: a table given twice 'practice.places'"),
        ("[practice.places]\nowners = []\n", "practice.places.owners: not a key of this table"),
        ("[practice.binding]\n",
         "the description: an array of tables, written with double brackets "
         "'practice.binding'"),
    ],
)
def test_the_reader_names_the_binding_it_refuses(forth, text, said):
    assert read(forth, text) == f"{REFUSED} {said}"


@pytest.mark.parametrize(
    ("text", "said"),
    [
        # Two bindings of one name.
        (PLACE + PLACE.replace('"/docs"', '"/other"'),
         "practice.binding[1]: the binding record's checks refuse it"),
        # A component among both the default readers and writers.
        ('[practice.places]\nreaders = ["e"]\nwriters = ["e"]\n',
         "practice.places.writers: the binding record's checks refuse it"),
        # A writer of a read-only place.
        (PLACE.replace('"writable"', '"read-only"') + 'writers = ["e"]\n',
         "practice.binding[0].writers: the binding record's checks refuse it"),
        # A role twice, and two documents places.
        (PLACE + 'roles = ["a", "a"]\n',
         "practice.binding[0].roles: the binding record's checks refuse it"),
        (PLACE + 'roles = ["documents"]\n'
         + PLACE.replace('"docs"', '"other"') + 'roles = ["documents"]\n',
         "practice.binding[1].roles: the binding record's checks refuse it"),
    ],
)
def test_the_binding_records_checks_name_the_row_they_refuse(forth, text, said):
    assert read(forth, text) == f"{REFUSED} {said}"


def test_enrollment_writes_the_binding_record_the_head_pins(forth):
    relabelled = BINDINGS.replace('label = "Site"', 'label = "Website"')
    rows = lines_of(forth, [
        *_forth_byte_buffer("BND2", BINDINGS).splitlines(),
        *_forth_byte_buffer("BND3", relabelled).splitlines(),
        "T-CLEAN BND2 BND2-u T-HOMESET PRACTICE-ENROLL DUP . PENROLL-REPORT T-SLOTS",
        "T-HEAD . HD PHEAD.BINDING-ROOT RID-ZERO? . CR",
        "T-PINNED",
        # The same description again writes nothing.
        "BND2 BND2-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        # A binding's label changed: the binding record's other slot and the
        # head's next revision, which pins it.
        "BND3 BND3-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "T-HEAD . HD PHEAD.REVISION @ . S\" /practice-bindings-a.bin\" T-GEN . "
        "S\" /practice-bindings-b.bin\" T-GEN . CR",
        "T-PINNED",
        # A description that binds nothing leaves the binding root zero.
        "DEV DEV-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "T-HEAD . HD PHEAD.BINDING-ROOT RID-ZERO? . CR",
        "T-PINNED",
    ])
    assert rows[0] == f"{OK} PRACTICE ENROLLED"
    assert rows[1].split() == ["-1", "-1", "-1", "0", "-1", "0", "-1", "0"]
    assert rows[2].split() == ["0", "0"]
    assert rows[3].split() == ["0", "0", "0"]
    assert rows[4] == f"{CURRENT} PRACTICE CURRENT"
    assert rows[5] == f"{OK} PRACTICE UPDATED"
    assert rows[6].split() == ["0", "2", "1", "2"]
    assert rows[7].split() == ["0", "0", "0"]
    assert rows[8] == f"{OK} PRACTICE UPDATED"
    assert rows[9].split() == ["0", "-1"]
    assert rows[10].split() == ["0", "0", "2"]


def test_a_lens_opens_on_a_binding_of_the_practice(forth):
    # An entry lens and an offered one may each name a binding; a third
    # names none.
    text = PLACE + '[[practice.entry]]\ncomponent = "org.akashic.pad"\nbinding = "docs"\n' \
        '[[practice.offer]]\ncomponent = "org.akashic.fexplorer"\nbinding = "docs"\n' \
        '[[practice.offer]]\ncomponent = "org.akashic.streams"\n'
    rows = lines_of(forth, [
        *_forth_byte_buffer("LB", text).splitlines(),
        "LB LB-u T-TAKE . T-LENSES",
        "0 RM @ PMAN-LENS-BINDING$ TYPE SPACE 1 RM @ PMAN-LENS-BINDING$ TYPE SPACE "
        "2 RM @ PMAN-LENS-BINDING$ . . CR T-FREE",
    ])
    assert rows[0] == "0 org.akashic.pad 3"
    assert rows[1:] == ["org.akashic.fexplorer 2", "org.akashic.streams 2", "docs docs 0 0"]


@pytest.mark.parametrize(
    ("text", "said"),
    [
        # A binding the Practice does not bind, with bindings and without.
        (PLACE + '[[practice.entry]]\ncomponent = "org.akashic.pad"\nbinding = "work"\n',
         "practice.entry[0].binding: not a binding of this Practice 'work'"),
        ('[[practice.entry]]\ncomponent = "org.akashic.pad"\nbinding = "docs"\n',
         "practice.entry[0].binding: not a binding of this Practice 'docs'"),
        # An offered lens's binding is checked as an entry lens's is.
        (PLACE + '[[practice.offer]]\ncomponent = "org.akashic.pad"\nbinding = "work"\n',
         "practice.offer[0].binding: not a binding of this Practice 'work'"),
        # A name the manifest's checks refuse.
        ('[[practice.entry]]\ncomponent = "org.akashic.pad"\nbinding = "Not a name"\n',
         "practice.entry[0]: the manifest's checks refuse it"),
    ],
)
def test_the_reader_names_a_lens_binding_it_refuses(forth, text, said):
    assert read(forth, text) == f"{REFUSED} {said}"


# A place the Practice binds, whose folder enrollment makes, and a resource
# of the test owner whose seed imports a file of that place.
REALIZED = """
[[practice.binding]]
name = "src"
label = "Sources"
volume = "tv"
folder = "/src-t"
access = "writable"

[[practice.binding]]
name = "corpus"
label = "Corpus"
owner = "org.test.owner"
component = "org.test.realizer"
roles = ["corpus"]
import = "vfs://src/notes.txt"
"""

# A second resource, added by an update.
EXTRA = """
[[practice.binding]]
name = "extra"
label = "Extra"
owner = "org.test.owner"
component = "org.test.realizer"
"""


def test_a_resource_is_realized_when_the_practice_is_enrolled(forth):
    rows = lines_of(forth, [
        *_forth_byte_buffer("RZ", REALIZED).splitlines(),
        'S" /src-t" T-RM 0 T-RZ-CALLS ! 0 T-RZ-MODE !',
        "T-CLEAN RZ RZ-u T-HOMESET PRACTICE-ENROLL DUP . PENROLL-REPORT T-SLOTS",
        # The owner was asked once, with the place its seed imports from and
        # the path in it; the place's folder was made first.  The binding
        # takes the role corpus and no other.
        'T-RZ-CALLS @ . T-RZ-PLACE T-RZ-PLACE-U @ TYPE SPACE T-RZ-PATH T-RZ-PATH-U @ TYPE '
        'SPACE S" /src-t" T-THERE? . T-RZ-CORPUS @ . T-RZ-FEED @ . CR',
        # The record keeps the locator the owner answered, which the head pins.
        "T-HEAD . T-PINNED",
        "T-HOMESET PLSET-HOME PS PBNDVFS-INIT DROP HD PHEAD.BINDING-ROOT PS PRECVFS-LOAD . "
        "PS PRECVFS-RECORD RB ! T-BCOUNTS CR",
        '0 S" corpus" T-RESOURCE',
        'S" corpus" 0 RB @ PBND-ROLE-NEXT . . . 0 RB ! PS PRECVFS-CLOSE CR',
    ])
    assert rows[0] == f"{OK} PRACTICE ENROLLED"
    assert rows[1].split() == ["-1", "-1", "-1", "0", "-1", "0", "-1", "0"]
    assert rows[2].split() == ["1", "src", "/notes.txt", "-1", "-1", "0"]
    assert rows[3].split() == ["0", "0", "0", "0"]
    assert rows[4].split() == ["0", "1", "0", "1", "1"]
    # The owner's locator: an identity locator of org.test.owner, mode 1,
    # whose resource the owner named from the head's identity.
    assert rows[5].split() == ["0", "org.test.owner", "1", "-1"]
    assert rows[6].split() == ["1", "0", "2"]


# A resource whose seed names a URL, as a feed's does.
URL_SEED = """
[[practice.binding]]
name = "news"
label = "News"
owner = "org.test.owner"
component = "org.test.realizer"
url = "https://example.test/news.xml"
"""


def test_a_seeds_url_reaches_the_owner(forth):
    rows = lines_of(forth, [
        *_forth_byte_buffer("RZU", URL_SEED).splitlines(),
        "0 T-RZ-CALLS ! 0 T-RZ-MODE ! T-CLEAN RZU RZU-u T-HOMESET PRACTICE-ENROLL DUP . PENROLL-REPORT",
        "T-RZ-CALLS @ . T-RZ-URL T-RZ-URL-U @ TYPE SPACE T-RZ-PATH-U @ . T-RZ-PLACE-U @ . "
        "T-RZ-CORPUS @ . CR",
    ])
    assert rows[0] == f"{OK} PRACTICE ENROLLED"
    # A binding that names no role takes none.
    assert rows[1].split() == ["1", "https://example.test/news.xml", "0", "0", "0"]


def test_a_read_realizes_nothing(forth):
    """PENROLL-READ writes nothing, so it refuses a description that binds
    a resource, and asks no owner."""

    rows = lines_of(forth, [
        *_forth_byte_buffer("RZR", REALIZED).splitlines(),
        "0 T-RZ-CALLS ! RZR RZR-u T-READ T-RZ-CALLS @ . CR",
    ])
    assert rows[0] == (
        f"{REFUSED} practice.binding[1]: a bound resource is realized only when the "
        "Practice is enrolled 'corpus'"
    )
    assert rows[1] == "0"


@pytest.mark.parametrize(
    ("mode", "text", "said"),
    [
        (1, REALIZED, "practice.binding[1]: its owner refuses to realize it 'corpus': "
                      "the test owner says no"),
        (2, REALIZED, "practice.binding[1]: its owner's answer is not a locator of the "
                      "binding's owner 'corpus'"),
        (0, REALIZED.replace('"vfs://src/notes.txt"', '"vfs://nowhere/notes.txt"'),
         "practice.binding[1].import: not a place this Practice binds 'nowhere'"),
        (0, REALIZED.replace('"vfs://src/notes.txt"', '"vfs://corpus/notes.txt"'),
         "practice.binding[1].import: not a place this Practice binds 'corpus'"),
        (0, '[[practice.binding]]\nname = "lib"\nlabel = "Library"\nvolume = "tv"\n'
            'folder = "/lib-t"\naccess = "read-only"\n',
         "practice.binding[0]: its read-only folder is not on its volume 'lib'"),
    ],
)
def test_enrollment_refuses_what_it_cannot_realize(forth, mode, text, said):
    """A refusal comes before any record or head is written."""

    rows = lines_of(forth, [
        *_forth_byte_buffer("RZB", text).splitlines(),
        f"T-CLEAN {mode} T-RZ-MODE ! RZB RZB-u T-HOMESET PRACTICE-ENROLL DUP . PENROLL-REPORT "
        "T-SLOTS 0 T-RZ-MODE !",
    ])
    assert rows[0] == f"{REFUSED} PRACTICE REFUSED {said}"
    assert rows[1].split() == ["0"] * 8


def test_an_update_keeps_what_the_practice_binds(forth):
    owner_changed = REALIZED.replace('owner = "org.test.owner"', 'owner = "org.test.other"')
    folder_changed = REALIZED.replace('"/src-t"', '"/src-u"')
    kind_changed = REALIZED.replace(
        'name = "src"', 'name = "corpus2"').replace(
        'name = "corpus"\n', 'name = "src"\n').replace(
        '"vfs://src/notes.txt"', '"vfs://corpus2/notes.txt"')
    rows = lines_of(forth, [
        *_forth_byte_buffer("RU0", REALIZED).splitlines(),
        *_forth_byte_buffer("RU1", REALIZED + EXTRA).splitlines(),
        *_forth_byte_buffer("RU2", owner_changed).splitlines(),
        *_forth_byte_buffer("RU3", folder_changed).splitlines(),
        *_forth_byte_buffer("RU4", kind_changed).splitlines(),
        "0 T-RZ-CALLS ! 0 T-RZ-MODE !",
        "T-CLEAN RU0 RU0-u T-HOMESET PRACTICE-ENROLL . T-HEAD . T-RZ-CALLS @ . CR",
        # The same description: nothing written and no owner asked.
        "RU0 RU0-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT T-RZ-CALLS @ . CR",
        # A new resource: realized alone; the corpus keeps its locator.
        "T-HOMESET PLSET-HOME PS PBNDVFS-INIT DROP HD PHEAD.BINDING-ROOT PS PRECVFS-LOAD DROP "
        "0 PS PRECVFS-RECORD T-LOC2 PBND-QLOC! . PS PRECVFS-CLOSE CR",
        "RU1 RU1-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT T-RZ-CALLS @ . CR",
        "T-HEAD . HD PHEAD.REVISION @ . T-PINNED",
        "T-HOMESET PLSET-HOME PS PBNDVFS-INIT DROP HD PHEAD.BINDING-ROOT PS PRECVFS-LOAD . "
        "PS PRECVFS-RECORD RB ! T-BCOUNTS CR",
        "0 RB @ T-LOC PBND-QLOC! . T-LOC T-LOC2 QLOC= . CR",
        '1 S" extra" T-RESOURCE 0 RB ! PS PRECVFS-CLOSE',
        # The description drops it again: the record no longer holds it.
        "RU0 RU0-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT T-RZ-CALLS @ . CR",
        "T-HEAD . T-HOMESET PLSET-HOME PS PBNDVFS-INIT DROP HD PHEAD.BINDING-ROOT PS PRECVFS-LOAD . "
        "PS PRECVFS-RECORD RB ! T-BCOUNTS 0 RB ! PS PRECVFS-CLOSE CR",
        # Changed owner, folder or kind under one name: refused, nothing asked.
        "RU2 RU2-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "RU3 RU3-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "RU4 RU4-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT T-RZ-CALLS @ . CR",
    ])
    assert rows[0].split() == [str(OK), "0", "1"]
    assert rows[1:3] == [f"{CURRENT} PRACTICE CURRENT", "1"]
    assert rows[3] == "0"
    assert rows[4:6] == [f"{OK} PRACTICE UPDATED", "2"]
    # Revision 2, pinning what it holds: the source place, the two
    # resources, and the corpus's role.
    assert rows[6].split() == ["0", "2", "0", "0", "0"]
    assert rows[7].split() == ["0", "1", "0", "2", "1"]
    # The corpus kept the locator its owner answered at enrollment; the
    # extra resource is the test owner's.
    assert rows[8].split() == ["0", "-1"]
    assert rows[9].split() == ["0", "org.test.owner", "1", "-1"]
    assert rows[10:12] == [f"{OK} PRACTICE UPDATED", "2"]
    assert rows[12].split() == ["0", "0", "1", "0", "1", "1"]
    assert rows[13] == (
        f"{REFUSED} PRACTICE REFUSED practice.binding[1]: the Practice binds 'corpus' to "
        "the owner org.test.owner, not the owner org.test.other; a new name binds a new thing"
    )
    assert rows[14] == (
        f"{REFUSED} PRACTICE REFUSED practice.binding[0]: the Practice binds 'src' to "
        "tv:/src-t, not tv:/src-u; a new name binds a new thing"
    )
    assert rows[15:] == [
        f"{REFUSED} PRACTICE REFUSED practice.binding[1]: the Practice binds 'src' to "
        "tv:/src-t, not the owner org.test.owner; a new name binds a new thing",
        "2",
    ]


# Two bound places and two operations narrowed to them: Pad's open, whose
# input is one resource, by its value to either place; and a test reader,
# by its collection to work with the keys of that collection's exact state,
# and by its item to site.
SCOPED = """
[[practice.preset]]
selector = "practice-assist"
id = "desk.assist"
label = "Assist"
flags = ["chat-history", "context-observe", "review-changes"]
effects = ["observe", "navigate"]
disposition = "commit"
history-items = 4
history-bytes = 1024
time-ms = 60000
memory = "any"
tokens = 2048
tools = 2
disclosure = 4096

[[practice.binding]]
name = "work"
label = "Work"
volume = "tv"
folder = "/docs"
access = "writable"

[[practice.binding]]
name = "site"
label = "Site"
volume = "tv"
folder = "/site"
access = "read-only"

[[practice.operation]]
component = "org.akashic.pad"
operation = "pad.document.open"
effects = ["navigate"]
result = "locator"
presets = ["practice-assist"]

[[practice.operation.scope]]
key = "value"
bindings = ["work", "site"]

[[practice.operation]]
component = "org.test.reader"
operation = "test.read"
effects = ["observe"]
result = "any"
presets = ["practice-assist"]

[[practice.operation.scope]]
key = "collection"
bindings = ["work"]
revision = "collection_domain_revision"
digest = "request_digest"

[[practice.operation.scope]]
key = "item"
bindings = ["site"]
"""


def test_an_operation_is_narrowed_to_the_bindings_its_terms_name(forth):
    rows = lines_of(forth, [
        *_forth_byte_buffer("SCP", SCOPED).splitlines(),
        "SCP SCP-u T-TAKE . T-COUNTS",
        "0 PPOL-OPERATIONS RP @ PPOL-ENTRY PPOL-OP.REACH @ . "
        "1 PPOL-OPERATIONS RP @ PPOL-ENTRY PPOL-OP.REACH @ . PPOL-REACH-ANY . CR",
        *[f"{i} PPOL-SCOPES RP @ PPOL-ENTRY DUP PPOL-SCOPE.OPERATION @ . "
          "DUP PPOL-SCOPE.KEY RP @ PPOL-STR TYPE SPACE "
          "DUP PPOL-SCOPE.BINDING RP @ PPOL-STR TYPE SPACE "
          "DUP PPOL-SCOPE.REVISION RP @ PPOL-STR DUP . TYPE SPACE "
          "PPOL-SCOPE.DIGEST RP @ PPOL-STR DUP . TYPE CR" for i in range(4)],
        "T-FREE",
    ])
    # Operations 2, a preset that includes both, scopes 4; the binding
    # record holds the places.
    assert rows[0].split() == ["0", "2", "1", "2", "0", "0", "0", "0", "4", "0", "0", "0", "0"]
    assert rows[1].split() == ["0", "0", "1"]
    assert rows[2].split() == ["0", "value", "work", "0", "0"]
    assert rows[3].split() == ["0", "value", "site", "0", "0"]
    assert rows[4].split() == ["1", "collection", "work", "26", "collection_domain_revision",
                               "14", "request_digest"]
    assert rows[5].split() == ["1", "item", "site", "0", "0"]


def test_a_rows_result_bound_is_optional_and_only_narrows(forth):
    """A row may leave its result out, which narrows nothing, as "any" does;
    a number, or locator, narrows the bound the operation's owner states."""

    texts = {
        "BARE": PRESET + OPERATION.replace('result = "any"\n', ""),
        "NUMBERED": PRESET + OPERATION.replace('result = "any"', "result = 32"),
        "LOCATOR": PRESET + OPERATION.replace('result = "any"', 'result = "locator"'),
    }
    program = []
    for name, text in texts.items():
        program += _forth_byte_buffer(name, text).splitlines()
        program.append(f"{name} {name}-u T-TAKE . "
                       "0 PPOL-OPERATIONS RP @ PPOL-ENTRY PPOL-OP.MAX-RESULT @ . T-FREE CR")
    program.append("PPOL-RESULT-ANY . IRES-VFS-URI-MAX . CR")
    rows = lines_of(forth, program)
    any_bound, locator = rows[3].split()
    assert rows[:3] == [f"0 {any_bound}", "0 32", f"0 {locator}"]


@pytest.mark.parametrize(
    ("text", "said"),
    [
        (OPERATION.replace('scope = "any"\n', ""),
         "practice.operation[0].scope: missing: any, or terms in "
         "[[practice.operation.scope]] tables after the row"),
        (OPERATION.replace('scope = "any"', 'scope = "some"'),
         "practice.operation[0].scope: not a reach: any, or terms in "
         "[[practice.operation.scope]] tables 'some'"),
        ('[[practice.operation.scope]]\nkey = "k"\nbindings = ["work"]\n',
         "practice.operation.scope[0]: a term belongs to the [[practice.operation]] row "
         "before it"),
        (OPERATION + '[[practice.operation.scope]]\nkey = "k"\nbindings = ["work"]\n',
         "practice.operation.scope[0]: an operation whose scope is any has no terms"),
        (SCOPED.replace('bindings = ["work", "site"]', "bindings = []"),
         "practice.operation.scope[0].bindings: a term names at least one binding"),
        (SCOPED.replace('bindings = ["work", "site"]', 'bindings = ["work", "nowhere"]'),
         "practice.operation.scope[0].bindings: not a binding of this Practice 'nowhere'"),
        (SCOPED.replace('bindings = ["work", "site"]', 'bindings = ["Work"]'),
         "practice.operation.scope[0].bindings: not a binding's name: lowercase letters, "
         "digits, '-', '.' and '_' 'Work'"),
        (SCOPED.replace('key = "value"\n', ""), "practice.operation.scope[0].key: missing"),
        (SCOPED.replace('key = "value"', 'key = "value"\nkind = "x"'),
         "practice.operation.scope[0].kind: not a key of this table"),
        # A binding named twice in one term, and two rows of one term whose
        # exact-state keys differ.
        (SCOPED.replace('bindings = ["work", "site"]', 'bindings = ["work", "work"]'),
         "practice.operation.scope[0]: the policy's checks refuse it"),
        (SCOPED.replace('key = "item"', 'key = "collection"\nrevision = "other"'),
         "practice.operation.scope[2]: the policy's checks refuse it"),
    ],
)
def test_the_reader_names_the_term_it_refuses(forth, text, said):
    assert read(forth, text) == f"{REFUSED} {said}"


# The script runner as a resident, a source of scheduled work and the
# handler of practice.script.run, lent the view of the policy's scripts,
# which a Practice with scripts names.
RUNNER = """
[[practice.resident]]
component = "org.akashic.practice.scripts"
roles = ["notice"]

[practice.dispatch]
sources = ["org.akashic.practice.scripts"]

[[practice.dispatch.handler]]
action = "practice.script.run"
component = "org.akashic.practice.scripts"

[[practice.lend]]
service = "org.akashic.practice.scripts-view"
component = "org.akashic.practice.scripts"
"""

# Two scripts over two places of the suite's RAM volume.  File follows the
# inbox's feed for added and removed members and creates notes; Tidy
# creates notes and reads them through the row Practice read holds too.
# The operation rows come before the scripts they name.
SCRIPTS = with_practice(RUNNER + """
[[practice.binding]]
name = "inbox"
label = "Inbox"
volume = "tv"
folder = "/inbox"
access = "writable"

[[practice.binding]]
name = "notes"
label = "Notes"
volume = "tv"
folder = "/notes"
access = "writable"
""" + PRESET + """
[[practice.operation]]
component = "org.test.owner"
operation = "test.inbox.changes"
effects = ["observe"]
result = "any"
scripts = ["file"]

[[practice.operation.scope]]
key = "place"
bindings = ["inbox"]

[[practice.operation]]
component = "org.test.owner"
operation = "test.note.create"
effects = ["mutate", "persist"]
result = "any"
scripts = ["file", "tidy"]

[[practice.operation.scope]]
key = "place"
bindings = ["notes"]

[[practice.operation]]
component = "org.test.owner"
operation = "test.note.read"
effects = ["observe"]
result = "any"
presets = ["practice-read"]
scripts = ["tidy"]
scope = "any"

[[practice.script]]
name = "file"
label = "File new captures"
engine = "native"
code = "org.test.script"
steps = 4
calls = 3
changes = 1
time-ms = 60000
disclosure = 65536
backlog = 16

[[practice.script.trigger]]
feed = "test.inbox.changes"
component = "org.test.owner"
binding = "inbox"
kinds = ["added", "removed"]

[[practice.script]]
name = "tidy"
label = "Tidy the notes"
engine = "native"
code = "org.test.script"
steps = 2
calls = 1
changes = 1
time-ms = 1000
disclosure = 4096
backlog = 4
run-now = true
""")

TRIGGER = """
[[practice.script.trigger]]
feed = "test.inbox.changes"
component = "org.test.owner"
binding = "inbox"
kinds = ["added", "removed"]
"""


def test_scripts_read_into_the_policy(forth):
    """Each script takes the version its code id registered; each
    operation row's scripts hold it, after the presets that include it;
    each trigger is a row of the policy for each of its kinds."""

    rows = lines_of(forth, [
        *_forth_byte_buffer("SCR", SCRIPTS).splitlines(),
        "SCR SCR-u T-TAKE . T-COUNTS",
        "T-SCRIPTS T-TRIGGERS T-MEMBERS",
        "S\" org.akashic.practice.scripts\" RM @ PMAN-RESIDENT? . . CR",
        "PPOL-HOLDER-PRESET . PPOL-HOLDER-SCRIPT . AAP-PRESET-PRACTICE-READ . CR T-FREE",
    ])
    # 3 operations, 1 preset, 5 members, 1 lend, 1 source, 1 handler, 2
    # scope rows, 2 scripts and 2 trigger rows; 1 resident.
    assert rows[0].split() == ["0", "3", "1", "5", "1", "0", "1", "1", "2", "2", "2", "1", "0"]
    assert rows[1].split() == ["file", "1", "0", "tidy", "1", "1"]
    assert rows[2].split() == ["0", "0", "inbox", "added", "0", "0", "inbox", "removed"]
    assert rows[4].split()[0] == "-1"
    preset, script, read = (int(n) for n in rows[5].split())
    assert [int(n) for n in rows[3].split()] == [
        preset, read, 2, script, 0, 0, script, 0, 1, script, 1, 1, script, 1, 2]


@pytest.mark.parametrize(
    ("text", "said"),
    [
        (SCRIPTS.replace("steps = 4\n", ""), "practice.script[0].steps: missing"),
        (SCRIPTS.replace("backlog = 4\n", ""), "practice.script[1].backlog: missing"),
        (SCRIPTS.replace("steps = 4", "steps = 0"),
         "practice.script[0].steps: 0 is not a budget: a positive whole number"),
        (SCRIPTS.replace("time-ms = 1000", 'time-ms = "any"'),
         "practice.script[1].time-ms: a whole number is needed"),
        (SCRIPTS.replace("run-now = true", 'run-now = "yes"'),
         "practice.script[1].run-now: true or false is needed"),
        (SCRIPTS.replace('engine = "native"', 'engine = "sandbox"', 1),
         "practice.script[0].engine: not an engine: native 'sandbox'"),
        (SCRIPTS.replace('code = "org.test.script"', 'code = "org.test.unknown"', 1),
         "practice.script[0].code: no module of this image registers this script's code "
         "'org.test.unknown'"),
        (SCRIPTS.replace('name = "file"', 'name = "File"'),
         "practice.script[0].name: not a script's name: lowercase letters, digits, '-', '.' "
         "and '_' 'File'"),
        (SCRIPTS.replace('name = "tidy"', 'name = "file"'),
         "practice.script[1].name: the Practice has a script of this name 'file'"),
        (SCRIPTS.replace("backlog = 16", "backlog = 16\nqueue = 3"),
         "practice.script[0].queue: not a key of this table"),
        # Triggers.
        (with_practice('[[practice.script.trigger]]\nfeed = "f"\ncomponent = "c"\n'
                       'binding = "b"\nkinds = ["k"]\n'),
         "practice.script.trigger[0]: a trigger belongs to the [[practice.script]] row "
         "before it"),
        (SCRIPTS.replace('binding = "inbox"', 'binding = "Inbox"'),
         "practice.script.trigger[0].binding: not a binding's name: lowercase letters, "
         "digits, '-', '.' and '_' 'Inbox'"),
        (SCRIPTS.replace('kinds = ["added", "removed"]', "kinds = []"),
         "practice.script.trigger[0].kinds: a trigger names at least one kind of change"),
        (SCRIPTS.replace('kinds = ["added", "removed"]', 'kinds = ["added", "added"]'),
         "practice.script.trigger[0].kinds: named twice 'added'"),
        (SCRIPTS.replace('kinds = ["added", "removed"]', 'kinds = ["Added"]'),
         "practice.script.trigger[0].kinds: not a kind of change: lowercase letters, "
         "digits, '-', '.' and '_' 'Added'"),
        (SCRIPTS.replace('kinds = ["added", "removed"]\n', 'kinds = ["added"]\n' + TRIGGER),
         "practice.script.trigger[1]: its script follows this feed over this binding in "
         "another trigger"),
        (SCRIPTS.replace('feed = "test.inbox.changes"', 'feed = "test.note.read"'),
         "practice.script.trigger[0].feed: its script holds no row of this operation "
         "'test.note.read'"),
        (SCRIPTS.replace('component = "org.test.owner"\nbinding', 'component = "org.test.other"\nbinding'),
         "practice.script.trigger[0].feed: its script holds no row of this operation "
         "'test.inbox.changes'"),
        (SCRIPTS.replace('feed = "test.inbox.changes"', 'feed = "test.note.create"'),
         "practice.script.trigger[0].feed: a feed is an observation, and its script's row "
         "of this operation is not 'test.note.create'"),
        (SCRIPTS.replace('scripts = ["file"]\n\n[[practice.operation.scope]]\nkey = "place"\n'
                         'bindings = ["inbox"]\n', 'scripts = ["file"]\nscope = "any"\n'),
         "practice.script.trigger[0].binding: its feed's row reaches whatever its owner "
         "allows, with no term over this binding 'inbox'"),
        (SCRIPTS.replace('binding = "inbox"', 'binding = "notes"'),
         "practice.script.trigger[0].binding: its feed's row has no term over this binding "
         "'notes'"),
        # The scripts operation rows name.
        (SCRIPTS.replace('scripts = ["file", "tidy"]', 'scripts = ["file", "sweep"]'),
         "practice.operation[1].scripts: not a script of this Practice 'sweep'"),
        (SCRIPTS.replace('scripts = ["file"]', 'scripts = ["File"]'),
         "practice.operation[0].scripts: not a script's name: lowercase letters, digits, "
         "'-', '.' and '_' 'File'"),
        (SCRIPTS.replace('scripts = ["file", "tidy"]', 'scripts = ["file", "file"]'),
         "practice.operation[1].scripts: named twice 'file'"),
        (SCRIPTS.replace('effects = ["mutate", "persist"]', 'effects = ["navigate"]'),
         "practice.operation[1].scripts: a script's operations never navigate, and this "
         "one does 'file'"),
        (SCRIPTS.replace("[[practice.script]]\nname = \"file\"",
                         '[[practice.operation]]\ncomponent = "org.test.owner"\n'
                         'operation = "test.inbox.changes"\neffects = ["observe"]\n'
                         'result = "any"\nscripts = ["file"]\nscope = "any"\n\n'
                         "[[practice.script]]\nname = \"file\"", 1),
         "practice.operation[3].scripts: the script holds this operation in another row 'file'"),
        (OPERATION.replace('presets = ["practice-read"]\n', ""),
         "practice.operation[0]: no holder: name a preset in presets or a script in scripts"),
        (OPERATION.replace('presets = ["practice-read"]', "presets = []\nscripts = []"),
         "practice.operation[0]: no holder: name a preset in presets or a script in scripts"),
        # The runner a Practice's scripts need.
        (SCRIPTS.replace('[[practice.resident]]\ncomponent = "org.akashic.practice.scripts"\n'
                         'roles = ["notice"]\n', ""),
         "practice.script[0]: scripts need their runner as a resident in "
         "[[practice.resident]] 'org.akashic.practice.scripts'"),
        (SCRIPTS.replace('sources = ["org.akashic.practice.scripts"]', 'sources = ["org.test.d"]'),
         "practice.script[0]: scripts need their runner as a source in [practice.dispatch] "
         "sources 'org.akashic.practice.scripts'"),
        (SCRIPTS.replace('action = "practice.script.run"\ncomponent = "org.akashic.practice.scripts"',
                         'action = "practice.script.run"\ncomponent = "org.test.other"'),
         "practice.script[0]: scripts need their runner as the handler of "
         "practice.script.run 'org.akashic.practice.scripts'"),
        (SCRIPTS.replace('[[practice.lend]]\nservice = "org.akashic.practice.scripts-view"\n'
                         'component = "org.akashic.practice.scripts"\n', ""),
         "practice.script[0]: scripts need their runner lent the view of their scripts in "
         "[[practice.lend]] 'org.akashic.practice.scripts-view'"),
        (SCRIPTS.replace('service = "org.akashic.practice.scripts-view"\n'
                         'component = "org.akashic.practice.scripts"',
                         'service = "org.akashic.practice.scripts-view"\n'
                         'component = "org.test.other"'),
         "practice.script[0]: scripts need their runner lent the view of their scripts in "
         "[[practice.lend]] 'org.akashic.practice.scripts-view'"),
    ],
)
def test_the_reader_names_the_script_it_refuses(forth, text, said):
    assert text != SCRIPTS
    assert read(forth, text) == f"{REFUSED} {said}"


def test_writes_say_what_became_of_the_scripts(forth):
    """Enrollment says every script is new; an update compares the
    description's scripts with the policy the head pinned, by name: one
    whose budgets, triggers, code or version changed is changed, a new name
    is new and a name gone is dropped, and a label or nothing changed says
    nothing.  A policy the code cannot read holds no script to compare."""

    label = SCRIPTS.replace("File new captures", "File each capture")
    budget = label.replace("steps = 4", "steps = 5")
    renamed = (budget.replace('name = "tidy"', 'name = "neat"')
               .replace('scripts = ["file", "tidy"]', 'scripts = ["file", "neat"]')
               .replace('scripts = ["tidy"]', 'scripts = ["neat"]'))
    dropped = (renamed.replace('scripts = ["file", "neat"]', 'scripts = ["file"]')
               .replace('presets = ["practice-read"]\nscripts = ["neat"]',
                        'presets = ["practice-read"]')
               .split('[[practice.script]]\nname = "neat"')[0])
    coded = dropped.replace('code = "org.test.script"', 'code = "org.test.versioned"')
    rows = lines_of(forth, [
        *_forth_byte_buffer("W0", SCRIPTS).splitlines(),
        *_forth_byte_buffer("W1", label).splitlines(),
        *_forth_byte_buffer("W2", budget).splitlines(),
        *_forth_byte_buffer("W3", renamed).splitlines(),
        *_forth_byte_buffer("W4", dropped).splitlines(),
        *_forth_byte_buffer("W5", coded).splitlines(),
        "T-CLEAN W0 W0-u T-HOMESET PRACTICE-ENROLL DUP . PENROLL-REPORT T-FATES",
        "W0 W0-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT T-FATES",
        "W1 W1-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT T-FATES",
        "W2 W2-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "W3 W3-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "W4 W4-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "W5 W5-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        # The module of a script registers a new version under the same
        # description, and the update rewrites the policy.
        "T-VERSIONED$ 2 ' T-STEP PSCRIPT-REGISTER",
        "W5 W5-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
        "W5 W5-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT T-FATES",
        "T-HEAD . HD PHEAD.REVISION @ . CR",
        # A refusal says nothing of scripts.
        "T-BAD$ T-HOMESET PRACTICE-REENROLL . T-FATES",
        # With neither slot holding the pinned policy, every script is new.
        "S\" /practice-policy-a.bin\" T-SPOIL S\" /practice-policy-b.bin\" T-SPOIL",
        "W0 W0-u T-HOMESET PRACTICE-REENROLL DUP . PENROLL-REPORT",
    ])
    assert rows[0] == f"{OK} PRACTICE ENROLLED scripts: file new, tidy new"
    assert rows[1] == "file new, tidy new"
    assert rows[2] == f"{CURRENT} PRACTICE CURRENT"
    assert rows[3] == "-"
    assert rows[4] == f"{OK} PRACTICE UPDATED"
    assert rows[5] == "-"
    assert rows[6] == f"{OK} PRACTICE UPDATED scripts: file changed"
    assert rows[7] == f"{OK} PRACTICE UPDATED scripts: neat new, tidy dropped"
    assert rows[8] == f"{OK} PRACTICE UPDATED scripts: neat dropped"
    assert rows[9] == f"{OK} PRACTICE UPDATED scripts: file changed"
    assert rows[10] == f"{OK} PRACTICE UPDATED scripts: file changed"
    assert rows[11] == f"{CURRENT} PRACTICE CURRENT"
    assert rows[12] == "-"
    # Enrolled at revision 1, then six updates.
    assert rows[13].split() == ["0", "7"]
    assert rows[14] == f"{REFUSED} -"
    assert rows[15] == f"{OK} PRACTICE UPDATED scripts: file new, tidy new"
