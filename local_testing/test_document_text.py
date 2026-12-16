#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Akashic media/document-text.f: a document's text, a piece at a time.

DOC-TEXT-EACH reads a document whole and gives its text to a word of the
caller's: each block's text, a blank line between two blocks, and at each
page's start a line "[page LABEL]" holding the label the file gives the
page.  The oracle is the document's own blocks as pdf/document.f gives
them once every page is read, so the text follows the reader by
construction.  The caller's answer stops the reading; a throw from the
caller's word partway reaches the caller, with the document closed; a file
that needs a password and one that is no PDF answer their status; and
every byte the document took from its memory source is given back each
time.
"""

from __future__ import annotations

import shutil

import pytest

from toolchain.image.closure import dependency_order
from test_pdf_crypt import encrypt
from test_pdf_document import LOCKED, OK, PAGE, READ, Reader, _labelled, pages_pdf
from test_uidl_collection_snapshot import AK, KDOS_PATH, _load_forth_lines
from simulator.platform import create_address_space
from simulator.runtime import MegaForthRuntime

FILE_BYTES = 8 << 20
TEXT_BYTES = 1 << 20
STOPPED = 77
THROWN = 4242

PRELUDE = f"""
{FILE_BYTES} XBUF DT-BYTES
{TEXT_BYTES} XBUF DT-OUT
VARIABLE DT-LEN  VARIABLE DT-LIMIT  VARIABLE DT-PIECES
CREATE DT-SRCS MEDSRC-SIZE 7 + ALLOT  : DT-SRC  DT-SRCS 7 + -8 AND ;
CREATE DT-MSRCS MSRC-SIZE 7 + ALLOT  : DT-MSRC  DT-MSRCS 7 + -8 AND ;
: DT-ALLOC  ( bytes ctx -- addr|0 )  DROP ALLOCATE IF DROP 0 THEN ;
: DT-FREE  ( addr bytes ctx -- )  2DROP FREE ;
\\ Keeps each piece, until the text would pass DT-LIMIT bytes.
: DT-ADD  ( a u ctx -- ior )
    DROP 1 DT-PIECES +!
    DUP DT-LEN @ + DT-LIMIT @ > IF 2DROP {STOPPED} EXIT THEN
    DT-OUT DT-LEN @ + SWAP DUP DT-LEN +! CMOVE 0 ;
: DT-RUN  ( u limit -- status len held )
    DT-LIMIT ! 0 DT-LEN ! 0 DT-PIECES !
    DT-BYTES SWAP DT-SRC MEDSRC-MEMORY
    ['] DT-ALLOC ['] DT-FREE 0 0 DT-MSRC MSRC-INIT
    DT-SRC PDF-DOC-READER DT-MSRC ['] DT-ADD 0 DOC-TEXT-EACH
    DT-LEN @ DT-MSRC MSRC-HELD@ ;
\\ Throws {THROWN} as it takes piece DT-AT.
VARIABLE DT-AT
: DT-THROWING  ( a u ctx -- ior )
    DROP 2DROP 1 DT-PIECES +!
    DT-PIECES @ DT-AT @ = IF {THROWN} THROW THEN 0 ;
: DT-EACH-THROWING  ( -- status )
    DT-SRC PDF-DOC-READER DT-MSRC ['] DT-THROWING 0 DOC-TEXT-EACH ;
\\ The throw the caller catches, or 0, the pieces given, and what the
\\ memory source held before and after the call.
: DT-THROW-RUN  ( u at -- caught pieces before after )
    DT-AT ! 0 DT-PIECES !
    DT-BYTES SWAP DT-SRC MEDSRC-MEMORY
    ['] DT-ALLOC ['] DT-FREE 0 0 DT-MSRC MSRC-INIT
    DT-MSRC MSRC-HELD@ >R
    ['] DT-EACH-THROWING CATCH ?DUP 0= IF DROP 0 THEN
    DT-PIECES @ R> DT-MSRC MSRC-HELD@ ;
"""


class DocumentText:
    def __init__(self):
        self.runtime = MegaForthRuntime(
            memory=create_address_space(external_size=96 << 20, hbw_size=1 << 20),
            execution_backend="native",
        )
        self.runtime.evaluate(KDOS_PATH.read_bytes(), source_name="kdos.f")
        self.runtime.evaluate(b"ENTER-USERLAND", source_name="userland")
        source = []
        for module in dependency_order(AK, ("pdf/document.f", "media/document-text.f")):
            source.extend(_load_forth_lines(AK / module))
        source.append(PRELUDE)
        self.runtime.evaluate(("\n".join(source) + "\n").encode(), source_name="document-text",
                              step_budget=800_000_000)
        self.runtime.drain_uart_output()
        self.bytes = self._word("DT-BYTES")
        self.out = self._word("DT-OUT")

    def _word(self, name: str) -> int:
        self.runtime.execute(name)
        return self.runtime.main_context.data.pop()

    def text(self, pdf: bytes, limit: int = TEXT_BYTES) -> tuple[int, bytes, int]:
        """DOC-TEXT-EACH over PDF: its status, the text kept, and the bytes
        the memory source still holds."""

        stack = self.runtime.main_context.data
        assert stack.depth() == 0, stack.snapshot()
        assert len(pdf) <= FILE_BYTES
        self.runtime.memory.write_bytes(self.bytes, pdf)
        stack.push(len(pdf))
        stack.push(limit)
        self.runtime.execute("DT-RUN", step_budget=8_000_000_000)
        held = stack.pop()
        length = stack.pop()
        status = stack.pop()
        assert stack.depth() == 0
        return status, self.runtime.memory.read_bytes(self.out, length), held


    def throwing(self, pdf: bytes, at: int) -> tuple[int, int, int, int]:
        """DOC-TEXT-EACH over PDF with a word that throws as it takes piece
        AT: the throw the caller caught, the pieces given, and what the
        memory source held before the call and after it."""

        stack = self.runtime.main_context.data
        assert stack.depth() == 0, stack.snapshot()
        self.runtime.memory.write_bytes(self.bytes, pdf)
        stack.push(len(pdf))
        stack.push(at)
        self.runtime.execute("DT-THROW-RUN", step_budget=8_000_000_000)
        after = stack.pop()
        before = stack.pop()
        pieces = stack.pop()
        caught = stack.pop()
        assert stack.depth() == 0
        return caught, pieces, before, after


@pytest.fixture(scope="module")
def document_text():
    return DocumentText()


@pytest.fixture(scope="module")
def reader():
    return Reader()


def _expected(reader: Reader, pdf: bytes) -> bytes:
    """The text of PDF's blocks once every page is read: a page's start as
    "[page LABEL]", each other block's text, blocks without text left out,
    a blank line between two."""

    assert reader.open(pdf) == OK
    for part in range(reader.call("PD-PARTS")[0]):
        assert reader.read(part) == OK
    pieces = [
        b"[page " + block["text"] + b"]" if block["kind"] == PAGE else block["text"]
        for block in reader.blocks()
        if block["text"]
    ]
    assert reader.close() == 0
    return b"\n\n".join(pieces)


@pytest.mark.parametrize("labelled", (False, True), ids=("numbered", "labelled"))
def test_a_pdfs_text_is_its_blocks_in_reading_order(document_text, reader, labelled):
    """Every page's start, then its blocks' text, page after page, with the
    label the file gives each page, and nothing left held."""

    pdf = (_labelled(b"<< /Nums [0 << /S /r >> 2 << /S /D >> ] >>") if labelled
           else pages_pdf())
    expected = _expected(reader, pdf)
    status, text, held = document_text.text(pdf)
    assert (status, held) == (OK, 0)
    assert text == expected
    labels = [b"i", b"ii", b"1", b"2"] if labelled else [b"1", b"2", b"3", b"4"]
    starts = [line for line in text.split(b"\n") if line.startswith(b"[page ")]
    assert starts == [b"[page " + label + b"]" for label in labels]
    assert b"The last page." in text
    text.decode("utf-8")


def test_the_callers_answer_stops_the_reading(document_text):
    """A nonzero answer from the caller's word ends the reading at once and
    is DOC-TEXT-EACH's answer; the document is closed all the same."""

    status, text, held = document_text.text(pages_pdf(), limit=12)
    assert (status, held) == (STOPPED, 0)
    assert len(text) <= 12 and text.startswith(b"[page 1]")


def test_a_throw_from_the_callers_word_reaches_the_caller(document_text):
    """A throw from the caller's word partway through the reading goes on to
    the caller, and the document is closed first: the memory source holds
    as much as it did before the call.  A reading that runs to its end
    without the throw answers as before."""

    pdf = pages_pdf()
    caught, pieces, before, after = document_text.throwing(pdf, at=10)
    assert (caught, pieces) == (THROWN, 10)
    assert after == before == 0
    caught, pieces, before, after = document_text.throwing(pdf, at=1 << 30)
    assert caught == 0 and pieces > 10
    assert after == before == 0


def test_a_locked_file_and_a_foreign_one_answer_their_status(document_text, tmp_path):
    status, text, held = document_text.text(b"plain text, not a PDF\n")
    assert (status, text, held) == (READ, b"", 0)
    # qpdf makes the locked file, as the PDF reader's own suite does.
    if shutil.which("qpdf") is None:
        pytest.skip("qpdf is not installed")
    status, text, held = document_text.text(
        encrypt(tmp_path, "128", "--use-aes=n", user="secret"))
    assert (status, text, held) == (LOCKED, b"", 0)
