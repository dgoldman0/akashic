#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A Practice grants pad.document.create, headless.

pad.document.create is the reviewed Pad operation that writes a new file
into a bound writable place, never over a file, and opens it.  No shipped
configuration grants it yet, so this suite's Practice does: a linked Desk
over a Practice that binds workspace and notes, writable folders of the
boot volume, which enrollment made, and lets Pad, an entry lens, write
them.  Its preset practice-assist reaches pad.document.create, narrowed by
its resource to workspace, the result bound "locator" as the description
states it until owners state their results.

Desk runs once.  Its authority service compiles the run's facet under
practice-assist, as the Agent's run asks for it, and the suite checks that
the facet binds pad.document.create to Pad's live instance, with its
effects, mutate and persist, and its scope, which allows a new file in
workspace and refuses one in notes, one in the documents place and one
whose path climbs out of workspace.  A request the scope allows then goes
to Pad's handler: the file is written in workspace with the request's
text, Pad opens it as its active document, and the answer is its locator;
the same request again is refused as stale, since a file is there, which
keeps its text.  The run's teardown returns the stack depth it found.
Machine trust is composed first, as a boot composition composes it.
"""

from __future__ import annotations

from pathlib import Path
import sys

import pytest

LOCAL_TESTING = Path(__file__).resolve().parent
sys.path.insert(0, str(LOCAL_TESTING))

import akashic_tui as harness  # noqa: E402

PROFILE = "pad-document-create"
COLS, ROWS = 100, 32
MAX_STEPS = 2_000_000_000
TIMEOUT = 300.0

PRACTICE = b"""
[[practice.preset]]
selector = "practice-assist"
id = "test.practice-assist"
label = "Practice assist"
flags = ["chat-history", "context-observe", "review-changes"]
effects = ["observe", "navigate", "mutate", "persist"]
disposition = "commit"
history-items = 12
history-bytes = 4096
time-ms = 600000
memory = "any"
tokens = "any"
tools = 8
disclosure = 49152

[[practice.entry]]
component = "org.akashic.pad"

[practice.places]
writers = ["org.akashic.pad"]

[[practice.binding]]
name = "workspace"
label = "Workspace"
volume = "boot"
folder = "/workspace"
access = "writable"

[[practice.binding]]
name = "notes"
label = "Notes"
volume = "boot"
folder = "/notes"
access = "writable"

[[practice.operation]]
component = "org.akashic.pad"
operation = "pad.document.create"
effects = ["mutate", "persist"]
result = "locator"
presets = ["practice-assist"]

[[practice.operation.scope]]
key = "resource"
bindings = ["workspace"]
"""

AUTOEXEC = r'''\ autoexec.f - a Practice grants pad.document.create
ENTER-USERLAND
REQUIRE tui/applets/desk/desk.f
REQUIRE tui/applets/pad/pad.f
." PDC-REQUIRE" CR

VARIABLE _pdc-fails
VARIABLE _pdc-checks
\ Count a check; report its number when FLAG is false.
: _pdc-check  ( flag n -- )
    1 _pdc-checks +!
    SWAP IF DROP EXIT THEN
    1 _pdc-fails +! ." PAD CREATE ASSERT " . CR ;

\ Pad, a built-in, opened as the Practice's entry lens.
CREATE _pdc-pad APP-DESC ALLOT
_pdc-pad PAD-ENTRY
_pdc-pad ACAT-F-ENABLED ACAT-F-BUILTIN OR DESK-QUEUE-BUILTIN
: _pdc-inst  ( -- instance )
    S" org.akashic.pad" _DESK-REGISTRY @ CREG-TYPE-FIND
    _DESK-REGISTRY @ CREG-INST-BY-DESC ;

\ The run's authority, compiled under the preset practice-assist as the
\ Agent's run asks Desk's authority service for it.
CREATE _pdc-profile-raw AGENT-ACCESS-PROFILE-SIZE 7 + ALLOT
: _pdc-profile  ( -- profile ) _pdc-profile-raw 7 + -8 AND ;
VARIABLE _pdc-child  VARIABLE _pdc-mandate  VARIABLE _pdc-facet
: _pdc-compile  ( -- status )
    _pdc-profile AAP-INIT
    AAP-PRESET-PRACTICE-ASSIST _pdc-profile _DESK-AUTH-SVC AUTHSVC-PRESET ?DUP IF EXIT THEN
    1 _pdc-profile _DESK-AUTH-SVC AUTHSVC-COMPILE >R _pdc-facet ! _pdc-mandate ! _pdc-child ! R> ;
: _pdc-release  ( -- )
    _pdc-facet @ ?DUP IF FREE THEN 0 _pdc-facet !
    _pdc-child @ ?DUP IF CTX-FREE THEN 0 _pdc-child ! ;
: _pdc-entry  ( -- entry | 0 )
    _pdc-inst DUP CINST.ID @ SWAP CINST.GENERATION @
    S" pad.document.create" _pdc-facet @ CFACET-FIND ;
\ The labels of the bindings the entry's scope lies within, run together.
CREATE _pdc-labels 64 ALLOT  VARIABLE _pdc-labels-u
: _pdc-label+  ( a u -- )
    DUP >R _pdc-labels _pdc-labels-u @ + SWAP MOVE R> _pdc-labels-u +! ;
: _pdc-labels$  ( -- a u )
    0 _pdc-labels-u ! ['] _pdc-label+ _pdc-entry _pdc-facet @ CFENTRY-SCOPE-LABELS
    _pdc-labels _pdc-labels-u @ ;

\ A create's request, { resource, content }: the locator URI and the text
\ TEXT, in the request's arguments.
VARIABLE _pdc-req
: _pdc-args  ( text-a text-u uri-a uri-u -- )
    _pdc-req @ CBR.ARGS DUP CV-FREE
    2 OVER CV-MAP! THROW
    >R S" resource" 0 R@ CV-MAP-SLOT! THROW CV-RESOURCE! THROW
    S" content" 1 R> CV-MAP-SLOT! THROW CV-STRING! THROW ;
\ Whether the entry's scope allows a create of URI.
: _pdc-allows?  ( uri-a uri-u -- flag )
    S" text" 2SWAP _pdc-args
    _pdc-req @ CBR.ARGS PAD-CAP-CREATE CAP.IN-SCHEMA @ _pdc-entry _pdc-facet @
    CFENTRY-SCOPE-ALLOWS? ;
\ The answer's text.
: _pdc-answer$  ( -- a u ) _pdc-req @ CBR.RESULT DUP CV-DATA@ SWAP CV-LEN@ ;

\ The file at PATH of the boot volume holds the U bytes at A.
CREATE _pdc-io 128 ALLOT  VARIABLE _pdc-fd
: _pdc-file=  ( a u path-a path-u -- flag )
    VFS-FF-READ PLACES-DEFAULT PLSET-HOME PLACE-OPEN IF DROP 2DROP 0 EXIT THEN
    _pdc-fd !
    _pdc-fd @ VFS-SIZE OVER <> IF _pdc-fd @ VFS-CLOSE 2DROP 0 EXIT THEN
    DUP 128 > IF _pdc-fd @ VFS-CLOSE 2DROP 0 EXIT THEN
    _pdc-io OVER _pdc-fd @ VFS-READ-EXACT _pdc-fd @ VFS-CLOSE IF 2DROP 0 EXIT THEN
    _pdc-io OVER COMPARE 0= ;

: _pdc-cases  ( -- )
    DESK-RECOVERY? 0= 1 _pdc-check
    _pdc-inst 0<> 2 _pdc-check
    _pdc-compile 0= 3 _pdc-check
    _pdc-facet @ CFACET-VALID? 4 _pdc-check
    \ The facet binds the operation to Pad's live instance, with its
    \ effects and its scope over workspace.
    _pdc-entry DUP 0<> 5 _pdc-check
    ?DUP IF
        CFENTRY.EFFECTS @ CAP-E-MUTATE CAP-E-PERSIST OR = 6 _pdc-check
        _pdc-labels$ S" Workspace" STR-STR= 7 _pdc-check
        CBR-NEW THROW _pdc-req !
        S" vfs://workspace/plan.f" _pdc-allows? 8 _pdc-check
        S" vfs://notes/plan.f" _pdc-allows? 0= 9 _pdc-check
        S" vfs://documents/plan.f" _pdc-allows? 0= 10 _pdc-check
        S" vfs://workspace/../plan.f" _pdc-allows? 0= 11 _pdc-check
        \ What the scope allows, Pad's handler writes once and opens.
        S" \ A plan" S" vfs://workspace/plan.f" _pdc-args
        _pdc-req @ _pdc-inst _PAD-CAP-CREATE-HANDLER CBUS-S-OK = 12 _pdc-check
        S" \ A plan" S" /workspace/plan.f" _pdc-file= 13 _pdc-check
        _pdc-answer$ S" vfs://workspace/plan.f" STR-STR= 14 _pdc-check
        _pdc-inst _PAD-ACTIVATE _PAD-ACTIVE @ 0< 0= 15 _pdc-check
        S" Over it" S" vfs://workspace/plan.f" _pdc-args
        _pdc-req @ _pdc-inst _PAD-CAP-CREATE-HANDLER CBUS-S-STALE-REVISION = 16 _pdc-check
        S" \ A plan" S" /workspace/plan.f" _pdc-file= 17 _pdc-check
        _pdc-req @ CBR-FREE
    THEN
    _pdc-release ;

VARIABLE _pdc-desk
: _pdc-driver  ( -- ) _pdc-desk @ DESK-INIT-CB _pdc-cases ;
: _pdc-desk-init  ( desk-instance -- )
    _pdc-desk !
    ['] _pdc-driver CATCH ?DUP IF
        1 _pdc-fails +! ." PAD CREATE DRIVER THROW " . CR
    THEN
    ASHELL-QUIT ;

_DESK-FILL-DESC
' _pdc-desk-init DESK-DESC APP.INIT-XT !

\ A declaration lasts the boot, so the boot declares workspace and notes
\ as Desk's activation does, labelled as their bindings label them.
: _pdc-declare  ( name-a name-u folder-a folder-u access label-a label-u -- )
    2>R S" boot" PLACES-VOLUME ABORT" PAD CREATE FAIL volume"
    PLACES-DECLARE ABORT" PAD CREATE FAIL declare"
    2R> ROT PLACE-LABEL! ABORT" PAD CREATE FAIL label" ;
: _pdc-places  ( -- )
    S" workspace" S" /workspace" PLACE-WRITABLE S" Workspace" _pdc-declare
    S" notes" S" /notes" PLACE-WRITABLE S" Notes" _pdc-declare ;
_pdc-places

\ The machine's trust, composed as a boot composition composes it: the
\ global root set read from the origin, then the freeze.
: _pdc-machine-trust  ( -- )
    PLACES-DEFAULT DUP 0= ABORT" PAD CREATE FAIL no places"
    PLSET-ORIGIN DUP 0= ABORT" PAD CREATE FAIL no origin"
    WEB-ROOTS-REGISTER MTRUST-S-OK <> ABORT" PAD CREATE FAIL root set"
    MTRUST-FREEZE MTRUST-S-OK <> ABORT" PAD CREATE FAIL machine trust" ;
_pdc-machine-trust

\ Runs Desk once, and checks that its teardown gave back the stack depth.
VARIABLE _pdc-depth
: _pdc-shell-run  ( -- ) DESK-DESC ASHELL-RUN ;
: _pdc-main  ( -- )
    DEPTH _pdc-depth !
    ['] _pdc-shell-run CATCH ?DUP IF
        1 _pdc-fails +! ." PAD CREATE SHELL THROW " . CR
    THEN
    DEPTH _pdc-depth @ = 20 _pdc-check
    _pdc-fails @ 0= IF
        ." PAD CREATE PASS " _pdc-checks @ .
    ELSE
        ." PAD CREATE FAIL " _pdc-fails @ .
    THEN CR ;
_pdc-main
'''


def test_a_practice_grants_pad_document_create(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(harness, "OUTPUT_ROOT", tmp_path)
    monkeypatch.setitem(harness.PROFILES, PROFILE, harness.Profile(
        roots=("tui/applets/desk/desk.f", "tui/applets/pad/pad.f"),
        # Pad's lens loads its UIDL as it opens.
        resources=("tui/applets/pad/pad.uidl",),
        autoexec=AUTOEXEC,
        practice=PRACTICE,
        ready_markers=("PAD CREATE PASS",),
        stable_markers=("PAD CREATE PASS",),
        failure_markers=(
            "PAD CREATE FAIL",
            "PAD CREATE ASSERT",
            "PAD CREATE DRIVER THROW",
            "PAD CREATE SHELL THROW",
        ),
        linked=True,
        include_large_sample=False,
        total_sectors=16384,
    ))
    image = harness.build_image(PROFILE, tmp_path / "pad-document-create.img")
    assert harness.smoke(
        PROFILE,
        image,
        cols=COLS,
        rows=ROWS,
        max_steps=MAX_STEPS,
        timeout=TIMEOUT,
    )
