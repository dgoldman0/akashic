#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Library realizes a collection for a Practice that binds one, and
describes a collection's exact state.

tui/applets/library/realize.f runs in the native simulator over a RAM
volume, tv, whose root is the home of Library's stores and holds a folder
of seed files.  The suite checks that the module registers Library's
realize word under its component, org.akashic.library.applet; that a
binding with a seed folder gets a store made in the home, and a collection
titled with the binding's label whose members are captures of the folder's
files, each titled with its file's name, Markdown for a .md file, its origin
the file; that the word answers the collection's identity locator, of the
owner org.akashic.library, drawn from the Practice's identity and the
binding's name; that realizing the binding again finds the collection and
imports nothing more; that a binding without a seed gets an empty
collection, and one whose seed names a file a collection of that one; and
that it refuses another owner's resource, a URL, a label longer than a
collection title and a seed file that is not UTF-8 text.  A PDF in the
seed becomes a capture of its text as Akashic's document reader gives it,
each page's start a line "[page LABEL]": plain text titled with the
file's name, whose receipt names the text import, with the text's digest
as its content's and the PDF's bytes' digest as its origin's.  A PDF that
cannot be read, or needs a password, is refused, each with why.  Library's
describe word then answers the collection's exact state: its domain
revision and its request seal, under Library's collection state contract.
Once the store is open, the realize word's work over it is one call over
Library's repository, which checks the repository's whole structure once.
"""

from __future__ import annotations

import hashlib
import shutil

import pytest

from akashic_path import AKASHIC_ROOT
from native_forth import NativeForth
from test_daybook_automation_store import RAM_VFS
from test_pdf_crypt import encrypt

OK, REFUSED = 0, 1

PRELUDE = RAM_VFS + r"""
S" seeds" TV @ VFS-MKDIR DROP
S" one" TV @ VFS-MKDIR DROP
S" pdfs" TV @ VFS-MKDIR DROP
CREATE RQ-RAW PRQ-SIZE 7 + ALLOT  RQ-RAW 7 + -8 AND CONSTANT RQ
CREATE PID 32 ALLOT  PID 32 7 FILL
VARIABLE T-SET
: T-SET-NEW  ( -- )
    S" tv" PLACES-VOLUME THROW >R S" tv-library" S" /" PLACE-WRITABLE R> PLACES-DECLARE THROW
    PLSET-NEW THROW >R PLACE-WRITABLE SWAP R@ PLSET-GRANT THROW R@ PLSET-HOME! R> T-SET ! ;
T-SET-NEW
\ The binding's name is copied first, since SHA3-256-ADD refuses an
\ interpret-mode string, as enrollment's names never are.
CREATE T-NAME 64 ALLOT
: T-REQ  ( name-a name-u -- )
    RQ PRQ-INIT PID RQ PRQ.ID ! T-SET @ RQ PRQ.STORE !
    DUP >R T-NAME SWAP MOVE T-NAME R> RQ PRQ-NAME!
    S" Sample subject" RQ PRQ-LABEL! S" org.akashic.library" RQ PRQ-OWNER! ;
CREATE T-SEED-BUF 128 ALLOT
: T-SEED  ( a u -- )
    DUP >R T-SEED-BUF SWAP MOVE T-SEED-BUF R> RQ PRQ-PATH! TV-PLACE RQ PRQ.IMPORT ! ;
\ Writes the text A U as the file at P U.
: T-WRITE  ( a u pa pu -- ) 2SWAP DUP TLEN ! TBUF SWAP CMOVE T-PUT-AT ;
: T-REALIZE  ( -- )
    RQ S" org.akashic.library.applet" PREALIZE-FIND EXECUTE DUP .
    PREALIZE-S-REFUSED = IF RQ PRQ-WHY$ TYPE THEN CR ;
: T-LOCATOR  ( -- )
    RQ PRQ.LOCATOR DUP QLOC-VALID? . DUP QLOC-OWNER$ TYPE SPACE DUP QLOC.MODE @ .
    QLOC.REF RREF.ID 32 0 DO DUP I + C@ . LOOP DROP CR ;
\ The whole checks of Library's repository since K-BEGIN.
VARIABLE K0
: K-BEGIN  ( -- ) LIBRARY-REPOSITORY-CHECKS @ K0 ! ;
: K.  ( -- ) LIBRARY-REPOSITORY-CHECKS @ K0 @ - . ;
\ The store as an owner opens it after the realize word.
VARIABLE RT
: T-OPEN  ( -- )
    LIBRARY-RUNTIME-SIZE XMEM-ALLOT? THROW DUP LIBRARY-RUNTIME-SIZE 0 FILL RT !
    T-SET @ PLSET-HOME RT @ LIBRARY-RUNTIME-OPEN . ;
: T-CLOSE  ( -- )
    RT @ LIBRARY-RUNTIME-CLOSE RT @ LIBRARY-RUNTIME-SIZE XMEM-FREE-BLOCK ;
CREATE RD-RAW LIBRARY-COLLECTION-READ-REQUEST-SIZE 7 + ALLOT  RD-RAW 7 + -8 AND CONSTANT RD
CREATE COL-RAW LIBPA-COLLECTION-SIZE 7 + ALLOT  COL-RAW 7 + -8 AND CONSTANT COL
CREATE DQ-RAW LIBRARY-DOCUMENT-READ-REQUEST-SIZE 7 + ALLOT  DQ-RAW 7 + -8 AND CONSTANT DQ
CREATE ENT-RAW LIB-ENTRY-SIZE 7 + ALLOT  ENT-RAW 7 + -8 AND CONSTANT ENT
CREATE DSC-RAW LIBPA-CONTENT-DESCRIPTOR-SIZE 7 + ALLOT  DSC-RAW 7 + -8 AND CONSTANT DSC
CREATE DOC-ID 32 ALLOT
\ The collection the locator names: the read's status, its title, how
\ many members it has and its revision.
: T-COLLECTION  ( -- )
    T-OPEN
    RD LIBRARY-COLLECTION-READ-REQUEST-INIT
    RQ PRQ.LOCATOR QLOC.REF RREF.ID RD LSCRR.RID RID-COPY COL RD LSCRR.RESULT !
    RD RT @ LIBRARY-RUNTIME-SERVICE RT @ LIBRARY-RUNTIME-SERVICE-WORK
        LIBRARY-SERVICE-READ-COLLECTION .
    COL LIBPAC.TITLE COL LIBPAC.TITLE-U @ TYPE SPACE
    COL LIBPAC.MEMBER-N @ . COL LIBPAC.REVISION @ . T-CLOSE CR ;
\ The document whose identity is DOC-ID: the read's status, its kind,
\ media, title and its content's size.
: T-DOCUMENT  ( -- )
    T-OPEN
    DQ LIBRARY-DOCUMENT-READ-REQUEST-INIT DOC-ID DQ LSDQR.RID RID-COPY
    ENT DQ LSDQR.ENTRY ! DSC DQ LSDQR.DESCRIPTOR !
    DQ RT @ LIBRARY-RUNTIME-SERVICE RT @ LIBRARY-RUNTIME-SERVICE-WORK
        LIBRARY-SERVICE-READ-CURRENT .
    ENT LIBE.KIND @ . ENT LIBE.MEDIA @ . ENT LIBE.TITLE ENT LIBE.TITLE-U @ TYPE SPACE
    DSC LIBRARY-SERVICE-CONTENT-SIZE@ . T-CLOSE CR ;
\ The receipt of the document T-DOCUMENT read: its method, then the 32
\ bytes of its initial content's digest and those of its origin's.
: T-RECEIPT  ( -- )
    ENT LIBE.RECEIPT LIBR.METHOD @ .
    ENT LIBE.RECEIPT LIBR.INITIAL-CONTENT-DIGEST 32 0 DO DUP I + C@ . LOOP DROP
    ENT LIBE.RECEIPT LIBR.ORIGIN-STATE-DIGEST 32 0 DO DUP I + C@ . LOOP DROP CR ;
\ The text the document reader gives for the bytes in TBUF, as the realize
\ word reads a PDF: DOC-TEXT-EACH's status and the text's length, the
\ text in PT-OUT.
262144 XBUF PT-OUT  VARIABLE PT-LEN
: PT-ADD  ( a u context -- ior ) DROP PT-OUT PT-LEN @ + SWAP DUP PT-LEN +! CMOVE 0 ;
CREATE PT-SRCS MEDSRC-SIZE 7 + ALLOT  PT-SRCS 7 + -8 AND CONSTANT PT-SRC
: PT-TEXT  ( -- )
    0 PT-LEN ! TBUF TLEN @ PT-SRC MEDSRC-MEMORY
    PT-SRC PDF-DOC-READER _LBZ-MSRC ['] PT-ADD 0 DOC-TEXT-EACH . PT-LEN @ . CR ;
\ Describes the collection the locator names through a root over the
\ store's service, as Library's owner publication carries one: the
\ describe word's status; the answer's validity, mode, domain revision,
\ digest kind and state contract; and whether its digest is the
\ collection's request seal.
VARIABLE ROOT
CREATE DESC-RAW QLOC-SIZE 7 + ALLOT  DESC-RAW 7 + -8 AND CONSTANT DESCRIBED
: T-DESCRIBE  ( -- )
    T-OPEN
    LIBRARY-PROJECTION-ROOT-SIZE ALLOCATE THROW DUP LIBRARY-PROJECTION-ROOT-SIZE 0 FILL ROOT !
    RT @ LIBRARY-RUNTIME-SERVICE ROOT @ LPR.SERVICE !
    RT @ LIBRARY-RUNTIME-SERVICE ROOT @ LPR.WORK LIBRARY-SERVICE-WORK-INIT .
    RQ PRQ.LOCATOR ROOT @ DESCRIBED LIBRARY-DESCRIBE .
    DESCRIBED QLOC-VALID? . DESCRIBED QLOC.MODE @ . DESCRIBED QLOC.DOMAIN-REVISION @ .
    DESCRIBED QLOC.DIGEST-KIND @ . DESCRIBED QLOC-PROJECTION$ TYPE SPACE
    RD LIBRARY-COLLECTION-READ-REQUEST-INIT
    RQ PRQ.LOCATOR QLOC.REF RREF.ID RD LSCRR.RID RID-COPY COL RD LSCRR.RESULT !
    RD RT @ LIBRARY-RUNTIME-SERVICE RT @ LIBRARY-RUNTIME-SERVICE-WORK
        LIBRARY-SERVICE-READ-COLLECTION DROP
    DESCRIBED QLOC.STATE-DIGEST COL LIBPAC.REQUEST-SEAL RID= .
    \ Another owner's locator is not Library's to describe.
    S" org.akashic.streams" RQ PRQ.LOCATOR QLOC.REF RQ PRQ.LOCATOR QLOC-IDENTITY! DROP
    RQ PRQ.LOCATOR ROOT @ DESCRIBED LIBRARY-DESCRIBE 0<> .
    ROOT @ LPR.WORK LIBRARY-SERVICE-WORK-FINI DROP ROOT @ FREE T-CLOSE CR ;
"""

SUITE = NativeForth(("tui/applets/library/realize.f", "tui/applets/library/describe.f"),
                    prelude=tuple(PRELUDE.strip().splitlines()),
                    load_steps=8_000_000_000)


@pytest.fixture(scope="module")
def forth():
    return SUITE.shared()


def lines_of(forth, program: list[str], max_steps: int = 6_000_000_000) -> list[str]:
    output = forth.run(program, max_steps).decode("latin-1")
    assert "??" not in output, output[-3000:]
    return [line.strip() for line in output.replace("\r", "").split("\n") if line.strip()]


def derived(tag: bytes, name: bytes, path: bytes = b"") -> list[int]:
    """An identity Library's realize word draws for binding NAME of the
    Practice whose identity is 32 bytes of 7."""

    return list(hashlib.sha3_256(bytes([7]) * 32 + tag + name + path).digest())


def forth_id(identity: list[int]) -> str:
    return " ".join(f"{byte} DOC-ID {index} + C!" for index, byte in enumerate(identity))


COLLECTION = b"akashic.library.realize.collection-resource.v1"
CAPTURE = b"akashic.library.realize.capture-resource.v1"


def test_the_module_registers_librarys_realize_word(forth):
    assert lines_of(forth, ['S" org.akashic.library.applet" PREALIZE-FIND 0<> . CR']) == ["-1"]


def test_a_seed_folder_becomes_a_collection_of_captures_once(forth):
    rows = lines_of(forth, [
        'S" # Orbits Kepler." S" /seeds/orbits.md" T-WRITE',
        'S" Moons of Jupiter" S" /seeds/moons.txt" T-WRITE',
        'S" corpus" T-REQ S" /seeds" T-SEED T-REALIZE T-LOCATOR T-COLLECTION',
        # Realized again, the binding finds its collection; nothing more is
        # imported.
        'S" corpus" T-REQ S" /seeds" T-SEED T-REALIZE T-COLLECTION',
        forth_id(derived(CAPTURE, b"corpus", b"/seeds/orbits.md")) + " T-DOCUMENT",
        forth_id(derived(CAPTURE, b"corpus", b"/seeds/moons.txt")) + " T-DOCUMENT",
    ])
    assert rows[0] == f"{OK}"
    validity, owner, mode, *identity = rows[1].split()
    assert (validity, owner, mode) == ("-1", "org.akashic.library", "1")
    assert [int(n) for n in identity] == derived(COLLECTION, b"corpus")
    assert rows[2] == "0 0 Sample subject 2 1"
    assert rows[3] == f"{OK}"
    assert rows[4] == "0 0 Sample subject 2 1"
    # A capture, Markdown, titled with its file's name.
    assert rows[5] == f"0 0 2 2 orbits.md {len('# Orbits Kepler.')}"
    assert rows[6] == f"0 0 2 1 moons.txt {len('Moons of Jupiter')}"


def test_no_seed_makes_an_empty_collection_and_a_file_one_of_it(forth):
    rows = lines_of(forth, [
        'S" empty" T-REQ T-REALIZE T-COLLECTION',
        'S" Sun" S" /one/sun.md" T-WRITE',
        'S" single" T-REQ S" /one/sun.md" T-SEED T-REALIZE T-COLLECTION',
    ])
    assert rows[0] == f"{OK}"
    assert rows[1] == "0 0 Sample subject 0 1"
    assert rows[2] == f"{OK}"
    assert rows[3] == "0 0 Sample subject 1 1"


@pytest.mark.parametrize(
    ("setup", "said"),
    [
        ('S" other" T-REQ S" org.akashic.streams" RQ PRQ-OWNER!',
         "Library realizes collections, whose owner is org.akashic.library"),
        ('S" other" T-REQ S" https://example.test/feed.xml" RQ PRQ-URL!',
         "a collection's seed is a file or a folder it imports, not a URL"),
        ('S" other" T-REQ S" A title that runs on past the sixty four bytes a collection title holds" RQ PRQ-LABEL!',
         "its label is longer than a collection title's 64 bytes"),
        ('255 TBUF C! 254 TBUF 1+ C! 2 TLEN ! S" /one/bytes.md" T-PUT-AT S" other" T-REQ S" /one/bytes.md" T-SEED',
         "a file of its seed is not UTF-8 text"),
    ],
)
def test_it_refuses_what_it_cannot_realize(forth, setup, said):
    rows = lines_of(forth, [f"{setup} T-REALIZE"])
    assert rows[0] == f"{REFUSED} {said}"


def address(forth, word: str) -> int:
    """The address WORD leaves, in the shared machine."""

    return int(lines_of(forth, [f"{word} U. CR"])[0])


def put(forth, path: str, data: bytes) -> None:
    """Writes DATA as the file at PATH in the RAM volume."""

    forth.runtime.memory.write_bytes(address(forth, "TBUF"), data)
    assert lines_of(forth, [f'{len(data)} TLEN ! S" {path}" T-PUT-AT TLEN @ . CR']) == [str(len(data))]


SAMPLE_PDF = AKASHIC_ROOT / "assets" / "samples" / "desktop" / "sample.pdf"


def test_a_pdf_in_the_seed_becomes_a_capture_of_its_text(forth):
    pdf = SAMPLE_PDF.read_bytes()
    put(forth, "/pdfs/notes.md", b"Notes on the sample")
    put(forth, "/pdfs/sample.pdf", pdf)
    status, length = (int(n) for n in lines_of(forth, ["PT-TEXT"])[0].split())
    assert status == 0
    text = forth.runtime.memory.read_bytes(address(forth, "PT-OUT"), length)
    rows = lines_of(forth, [
        'S" papers" T-REQ S" /pdfs" T-SEED T-REALIZE T-COLLECTION',
        forth_id(derived(CAPTURE, b"papers", b"/pdfs/sample.pdf")) + " T-DOCUMENT T-RECEIPT",
        forth_id(derived(CAPTURE, b"papers", b"/pdfs/notes.md")) + " T-DOCUMENT T-RECEIPT",
    ])
    assert rows[0] == f"{OK}"
    assert rows[1] == "0 0 Sample subject 2 1"
    # Plain text titled with the file's name, as long as the reader's text.
    assert rows[2] == f"0 0 2 1 sample.pdf {len(text)}"
    method, *digests = (int(n) for n in rows[3].split())
    assert method == 4
    assert bytes(digests[:32]) == hashlib.sha3_256(text).digest()
    assert bytes(digests[32:]) == hashlib.sha3_256(pdf).digest()
    # The text keeps each page's start, by the label the file gives it.
    starts = [line for line in text.decode("utf-8").split("\n") if line.startswith("[page ")]
    assert starts == ["[page 1]", "[page 2]", "[page 3]"]
    # A text file beside it is still a snapshot of its bytes.
    method, *digests = (int(n) for n in rows[5].split())
    assert method == 2
    assert bytes(digests[:32]) == bytes(digests[32:]) == hashlib.sha3_256(b"Notes on the sample").digest()


def test_a_pdf_that_cannot_be_read_is_refused(forth, tmp_path):
    put(forth, "/one/broken.pdf", b"%PDF-1.7\nnot a document at all\n")
    rows = lines_of(forth, ['S" broken" T-REQ S" /one/broken.pdf" T-SEED T-REALIZE'])
    assert rows[0] == f"{REFUSED} a PDF of its seed cannot be read"
    # qpdf makes the locked file, as the PDF reader's own suite does.
    if shutil.which("qpdf") is None:
        pytest.skip("qpdf is not installed")
    put(forth, "/one/locked.pdf", encrypt(tmp_path, "128", "--use-aes=n", user="secret"))
    rows = lines_of(forth, ['S" locked" T-REQ S" /one/locked.pdf" T-SEED T-REALIZE'])
    assert rows[0] == f"{REFUSED} a PDF of its seed needs a password"


def test_the_describe_word_answers_a_collections_exact_state(forth):
    rows = lines_of(forth, ['S" corpus" T-REQ S" /seeds" T-SEED T-REALIZE T-DESCRIBE'])
    assert rows[0] == f"{OK}"
    assert rows[1] == "0 0 0 -1 2 1 1 org.akashic.library.collection-seal.v1 -1 -1"


def test_its_work_over_the_open_store_is_one_call(forth):
    """Once the store is open, the realize word's work over it, the store's
    close included, is one call over Library's repository: the call checks
    the repository's whole structure once, and every check after that
    answers from the one.  Realizing a binding whose collection is there
    makes the whole checks of the store's opening, counted here as an owner
    opens the store, and one more."""

    rows = lines_of(forth, [
        'S" checked" T-REQ T-REALIZE',
        'K-BEGIN T-OPEN K. T-CLOSE CR',
        'S" checked" T-REQ K-BEGIN T-REALIZE K. CR',
    ])
    assert rows[0] == f"{OK}"
    status, opening = (int(n) for n in rows[1].split())
    assert status == 0 and opening > 0
    assert rows[2] == f"{OK}"
    assert int(rows[3]) == opening + 1
