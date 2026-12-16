#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A conversation bounded by memory alone.

A conversation keeps its messages, and its model context its items, in
tables that grow as they fill (conversation.f, model-context.f), and the
snapshot codec (storage/thread-codec.f) sizes a snapshot to what it holds.
These tests build conversations natively.  One holds 300 messages and 400
context items, past the 64 and 128 the tables once held, with a provider
item whose thinking signature is 400,000 bytes, so its snapshot is far
past the 262,144 bytes the codec once allowed: it encodes, decodes and
encodes again to the same bytes.  Saved through the VFS store
(storage/vfs-conversation.f), it loads back byte for byte.  A save that
cannot get its snapshot buffer, with the machine's memory taken, fails
with ACSTORE-S-NOMEM and leaves both slots as they were; once the memory
is back, the next save succeeds.  Freeing a conversation leaves the stack
as it was.  Every fixture is synthetic.
"""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from native_forth import NativeForth


ROOT_PLACE = (Path(__file__).resolve().parent / "test-root-place.f").read_text(
    encoding="utf-8")

SIGNATURE_U = 400_000
PRELUDE = ROOT_PLACE + r"""
: N.  ( n -- ) NUM>STR TYPE ;
VARIABLE VA  VARIABLE ST  VARIABLE CV  VARIABLE BACK
4194304 A-XMEM ARENA-NEW IF -1 THROW THEN
VFS-RAM-BINDING 0 VFS-NEW ?DUP IF THROW THEN VA !
: STORE  ( -- )
    VA @ S" ag" _t-root-place AVFSSTORE-NEW ACSTORE-S-OK <> IF -1 THROW THEN ST ! ;
STORE
ACONV-NEW THROW CV !

\ Messages and items of lengths that vary, from one buffer of text.
CREATE TXT 400 ALLOT  TXT 400 109 FILL
: MESSAGES  ( n -- )
    0 ?DO
        I 2 MOD IF AROLE-ASSISTANT ELSE AROLE-USER THEN AMSG-S-COMPLETE I 1+
        TXT I 7 MOD 50 * 10 + CV @ ACONV-APPEND NIP IF ." append failed" CR LEAVE THEN
    LOOP ;
: ITEMS  ( n -- )
    0 ?DO
        AROLE-USER I 1+ TXT I 5 MOD 60 * 8 + CV @ ACONV.MODEL-CONTEXT @
        ACTX-APPEND-MESSAGE NIP IF ." item failed" CR LEAVE THEN
    LOOP ;

\ A provider item holding one assistant message whose thinking block has a
\ signature of SIG-U bytes.  Its JSON is written with ' for each quote,
\ which QUOTES then makes one.
VARIABLE SIG-U  VARIABLE J-A  VARIABLE J-U
: PRE$  ( -- a u )
    S" {'messages':[{'role':'assistant','content':[{'type':'thinking','thinking':'','signature':'" ;
: POST$  ( -- a u ) S" '}]}]}" ;
: QUOTES  ( addr len -- ) 0 ?DO DUP I + C@ 39 = IF 34 OVER I + C! THEN LOOP DROP ;
: SIGNED  ( sig-u -- )
    SIG-U ! PRE$ NIP SIG-U @ + POST$ NIP + DUP J-U ! ALLOCATE THROW J-A !
    PRE$ J-A @ SWAP CMOVE
    J-A @ PRE$ NIP + SIG-U @ 65 FILL
    POST$ J-A @ PRE$ NIP + SIG-U @ + SWAP CMOVE
    J-A @ J-U @ QUOTES
    7 S" org.akashic.agent.anthropic" S" messages" J-A @ J-U @
    CV @ ACONV.MODEL-CONTEXT @ ACTX-APPEND-PROVIDER ." provider " N. DROP CR
    J-A @ FREE ;

\ CONV's snapshot, in a buffer of the size the codec measures; its
\ address and length.
VARIABLE E-C  VARIABLE E-U  VARIABLE E-B
: SNAPSHOT  ( conversation -- addr len )
    E-C ! E-C @ ATHREAD-ENCODE-SIZE ." sized " N. E-U !
    E-U @ ALLOCATE ." buffer " N. E-B !
    1 E-C @ E-B @ E-U @ ATHREAD-ENCODE ." encoded " N. CR
    E-B @ SWAP ;
: AT.  ( addr len -- ) ." at " SWAP N. ." :" N. CR ;
: COUNTS.  ( conversation -- )
    ." counts " DUP ACONV.COUNT @ N. ." :" ACONV.MODEL-CONTEXT @ ACTX.COUNT @ N. CR ;

\ The words the checks print with.
: DECODE.  ( addr len -- ) ATHREAD-DECODE ." decoded " N. DROP BACK ! CR ;
: SAVE.  ( -- ) CV @ ST @ ACSTORE-SAVE ." status " N. CR ;
: LOAD.  ( -- ) ST @ ACSTORE-LOAD ." loaded " N. BACK ! CR ;
\ Frees what BACK holds; the stack is as deep as before.
: FREED.  ( -- ) DEPTH >R BACK @ ACONV-FREE DEPTH R> - ." depth " N. CR ;

\ Takes blocks of SIZE bytes until none is left, each linked to the one
\ before, then gives them all back.
VARIABLE HOG  0 HOG !
: TAKE  ( size -- )
    BEGIN DUP ALLOCATE 0= WHILE HOG @ OVER ! HOG ! REPEAT 2DROP ;
: TAKE-ALL  ( -- )
    1048576 TAKE 65536 TAKE 4096 TAKE 256 TAKE 16 TAKE ;
: GIVE-BACK  ( -- ) BEGIN HOG @ ?DUP WHILE DUP @ HOG ! FREE REPEAT ;
\ A save with every byte of memory taken.
: STARVED-SAVE.  ( -- )
    TAKE-ALL CV @ ST @ ACSTORE-SAVE GIVE-BACK ." status " N. CR ;
"""

SUITE = NativeForth(
    ("tui/applets/agent/storage/vfs-conversation.f",
     "tui/applets/agent/runtime.f"),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str], max_steps: int = 4_000_000_000) -> str:
    output = forth.run(lines, max_steps).decode("utf-8", "replace").replace("\r", "")
    assert "??" not in output and "failed" not in output, output[-3000:]
    return output


def snapshot_bytes(forth, word: str) -> bytes:
    """The bytes of the snapshot WORD leaves, as its address and length."""

    output = run(forth, [f"{word} AT."])
    assert "sized 0" in output and "buffer 0" in output and "encoded 0" in output, output
    address, length = (int(part) for part in
                       re.search(r"at (\d+):(\d+)", output).groups())
    return forth.runtime.memory.read_bytes(address, length)


def build(forth) -> None:
    output = run(forth, ["300 MESSAGES", "400 ITEMS", f"{SIGNATURE_U} SIGNED",
                         "CV @ COUNTS."])
    assert "provider 0" in output and "counts 300:401" in output, output


def test_a_conversation_past_the_old_bounds_round_trips_byte_for_byte(forth):
    build(forth)
    first = snapshot_bytes(forth, "CV @ SNAPSHOT")
    assert len(first) > 262_144 + SIGNATURE_U // 2
    assert b"A" * SIGNATURE_U in first
    output = run(forth, [
        "CV @ SNAPSHOT DECODE.",
        "BACK @ COUNTS."])
    assert "decoded 0" in output and "counts 300:401" in output, output
    assert snapshot_bytes(forth, "BACK @ SNAPSHOT") == first
    assert "depth 0" in run(forth, ["FREED."])


def test_the_store_keeps_it_and_a_save_without_memory_fails_cleanly(forth):
    build(forth)
    assert "status 0" in run(forth, ["SAVE."])
    saved = snapshot_bytes(forth, "CV @ SNAPSHOT")

    # A message more, and no memory for the snapshot: the save fails with
    # NOMEM, and both slots keep what they held.
    output = run(forth, [
        "1 MESSAGES CV @ COUNTS.",
        "STARVED-SAVE."])
    assert "counts 301:401" in output, output
    assert "status 5" in output, output          # ACSTORE-S-NOMEM
    output = run(forth, [
        "LOAD.", "BACK @ COUNTS."])
    assert "loaded 0" in output and "counts 300:401" in output, output
    assert snapshot_bytes(forth, "BACK @ SNAPSHOT") == saved

    # With the memory back, the next save succeeds and loads back exactly.
    current = snapshot_bytes(forth, "CV @ SNAPSHOT")
    output = run(forth, ["SAVE.", "LOAD.", "BACK @ COUNTS."])
    assert "status 0" in output and "loaded 0" in output, output
    assert "counts 301:401" in output, output
    assert snapshot_bytes(forth, "BACK @ SNAPSHOT") == current
