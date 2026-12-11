#!/usr/bin/env python3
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
the entry and offered lenses become the manifest's lenses, in order;
PRACTICE-REENROLL writes nothing while the head pins the description and its
records, and a new revision of the same identity for another description or
for records the head does not pin under the same one, enrolls a blank home
and refuses a damaged one; and PENROLL-REPORT says each outcome in one line.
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
VARIABLE RP  VARIABLE RM
CREATE HS-RAW PHEADVFS-SIZE 7 + ALLOT  HS-RAW 7 + -8 AND CONSTANT HS
CREATE HD-RAW PHEAD-SIZE 7 + ALLOT  HD-RAW 7 + -8 AND CONSTANT HD
CREATE HD2-RAW PHEAD-SIZE 7 + ALLOT  HD2-RAW 7 + -8 AND CONSTANT HD2
CREATE PS-RAW PRECVFS-SIZE 7 + ALLOT  PS-RAW 7 + -8 AND CONSTANT PS
CREATE SUM 32 ALLOT
CREATE PF-RAW AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT  PF-RAW 7 + -8 AND CONSTANT PF
\ Reads a description: its status and, refused, what it says.
: T-READ  ( a u -- )
    PENROLL-READ DUP . DUP PENROLL-S-REFUSED = IF PENROLL-WHY$ TYPE THEN CR
    DROP PMAN-FREE PPOL-FREE ;
\ The records a description reads into, in RP and RM.
: T-FREE  ( -- ) RP @ PPOL-FREE 0 RP ! RM @ PMAN-FREE 0 RM ! ;
: T-TAKE  ( a u -- status ) T-FREE PENROLL-READ >R RM ! RP ! R> ;
: T-COUNTS  ( -- )
    7 0 DO I RP @ PPOL-COUNT . LOOP 2 0 DO I RM @ PMAN-COUNT . LOOP CR ;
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
        >R S" /practice-manifest-b.bin" R>
    ENDCASE ;
: T-CLEAN  ( -- ) 6 0 DO I T-NAMES T-RM LOOP ;
\ Which of the six slots are there, as 0 or -1 each.
: T-SLOTS  ( -- ) 6 0 DO I T-NAMES T-THERE? . LOOP CR ;
\ A record slot's generation, or 0 when it is not there.
: T-GEN  ( a u -- n )
    2DUP T-THERE? 0= IF 2DROP 0 EXIT THEN
    VFS-FF-READ TV @ VFS-OPEN? THROW
    TBUF 32 2 PICK VFS-READ-EXACT THROW VFS-CLOSE TBUF 16 + @ ;
\ The head the home holds, in HD: the head store's status.
: T-HEAD  ( -- status )
    T-HOMESET PLSET-HOME HS PHEADVFS-INIT DROP HD HS PHEADVFS-LOAD ;
: T-SUM  ( a u -- ) SHA3-256-BEGIN SHA3-256-ADD SUM SHA3-256-END ;
\ Whether the head's roots pin the records the home holds: the policy and
\ the manifest each load under the head's pin.
: T-PINNED  ( -- )
    T-HOMESET PLSET-HOME PS PPOLVFS-INIT DROP
    HD PHEAD.GRANT-ROOT PS PRECVFS-LOAD . PS PRECVFS-CLOSE
    T-HOMESET PLSET-HOME PS PMANVFS-INIT DROP
    HD PHEAD.MANIFEST-ROOT PS PRECVFS-LOAD . PS PRECVFS-CLOSE CR ;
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
    # Operations, presets, members, lends, publishers, sources, handlers;
    # then residents and lenses.
    assert rows[0].split() == ["0", "26", "4", "60", "2", "1", "1", "1", "2", "0"]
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
    assert rows[0].split() == ["0", "1", "1", "1", "0", "0", "0", "0", "0", "0"]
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
        (OPERATION.replace('"any"', '"all"'),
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
        # The same operation twice.
        (PRESET + OPERATION + OPERATION,
         "practice.operation[1]: the policy's checks refuse it"),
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
    assert rows[0].split() == ["0"] * 9 + ["3"]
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
    assert rows[1].split() == ["-1", "-1", "-1", "0", "-1", "0"]
    assert rows[2].split() == ["1", "1"]
    assert rows[3].split() == ["0", "-1", "1", "-1", "-1", "-1"]
    assert rows[4].split() == ["-1"], digest.hex()
    assert rows[5].split() == ["0", "0"]
    assert rows[6] == f"{HELD} PRACTICE REFUSED the home holds a Practice already"
    assert rows[7].split() == ["0", "-1"]
    assert rows[8].split() == [str(HELD)]
    assert rows[9] == (f"{REFUSED} PRACTICE REFUSED the description: not a table of a "
                       "Practice's description 'practise'")
    assert rows[10].split() == ["0"] * 6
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
    assert rows[7].split() == ["0", "0"]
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
    assert rows[5].split() == ["0", "0"]
    assert rows[6] == f"{CURRENT} PRACTICE CURRENT"

