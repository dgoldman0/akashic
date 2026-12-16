#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The JSON value codec reads back the typed form it writes (json-value.f).

IVJSON-TYPED-ENCODE labels every node of a value with its type, so a
resource and a string of the same text never share bytes.
IVJSON-TYPED-DECODE reads that form back: a value of every type the codec
supports, nested in lists and maps, comes back with each node's own type
and encodes to the same bytes again.  A pair whose label is unknown, whose
payload is not of its label's type, that is not a pair, or a document that
is not JSON is refused, and the value the caller gave is left as it was.
Each pair spends a level of the plain reader's nesting, so a typed value
nests half as deep as a plain one: seven lists around an integer read
back, and the document of eight nests past what the JSON reader takes.
"""

from __future__ import annotations

import json

import pytest

from native_forth import NativeForth


OK, INVALID, TYPE = 0, 1, 2
T_STRING, T_RESOURCE, T_MAP = 4, 8, 7

PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE SPACE ;
CREATE V CV-SIZE ALLOT  V CV-INIT
CREATE W CV-SIZE ALLOT  W CV-INIT
CREATE BUF 4096 ALLOT
VARIABLE BUF-U
CREATE BUF2 4096 ALLOT
VARIABLE IN-A
\ A map of every type the codec supports, with a list and a map inside.
: SAMPLE  ( -- )
    V CV-FREE 7 V CV-MAP! DROP
    S" n" 0 V CV-MAP-SLOT! DROP CV-NULL!
    S" b" 1 V CV-MAP-SLOT! DROP -1 SWAP CV-BOOL!
    S" i" 2 V CV-MAP-SLOT! DROP -42 SWAP CV-INT!
    S" s" 3 V CV-MAP-SLOT! DROP >R S" vfs://work/a" R> CV-STRING! DROP
    S" r" 4 V CV-MAP-SLOT! DROP >R S" vfs://work/a" R> CV-RESOURCE! DROP
    S" l" 5 V CV-MAP-SLOT! DROP 3 OVER CV-LIST! DROP
        0 OVER CV-LIST-NTH 1 SWAP CV-INT!
        >R S" two" 1 R@ CV-LIST-NTH CV-STRING! DROP
        S" r3" 2 R> CV-LIST-NTH CV-RESOURCE! DROP
    S" m" 6 V CV-MAP-SLOT! DROP 1 OVER CV-MAP! DROP
        S" k" 0 3 ROLL CV-MAP-SLOT! DROP 0 SWAP CV-BOOL! ;
: ENC  ( value -- ) BUF 4096 IVJSON-TYPED-ENCODE N. DUP BUF-U ! N. ;
\ Decodes the typed form in BUF into W.
: DEC  ( -- ) BUF BUF-U @ W IVJSON-TYPED-DECODE N. ;
: TYPE-OF  ( a u -- ) W CV-MAP-FIND CV-TYPE@ N. ;
\ K lists around an integer, in V.
: NEST  ( k -- )
    V CV-FREE 7 V CV-INT!
    0 ?DO
        CV-SIZE ALLOCATE DROP DUP CV-INIT DUP V SWAP CV-SIZE CMOVE  V CV-INIT
        1 V CV-LIST! DROP 0 V CV-LIST-NTH CV-SIZE CMOVE
    LOOP ;
: IN  ( u -- ) DUP ALLOCATE DROP IN-A ! ;
"""

SUITE = NativeForth(
    ("interop/codecs/json-value.f",),
    prelude=tuple(PRELUDE.strip().splitlines()),
)


@pytest.fixture()
def forth():
    return SUITE.shared()


def run(forth, lines: list[str]) -> list[str]:
    output = forth.run(lines, 20_000_000_000).decode()
    assert "??" not in output, output[-2000:]
    return output.split()


def decode_text(forth, text: str) -> list[str]:
    data = text.encode()
    run(forth, [f"{len(data)} IN"])
    address = int(run(forth, ["IN-A @ N."])[0])
    forth.runtime.memory.write_bytes(address, data)
    return run(forth, [f"IN-A @ {len(data)} W IVJSON-TYPED-DECODE N."])


def test_every_type_reads_back_as_itself(forth):
    status, length = run(forth, ["SAMPLE V ENC"])
    assert status == "0"
    address = int(run(forth, ["BUF N."])[0])
    typed = json.loads(forth.runtime.memory.read_bytes(address, int(length)).decode())
    assert typed[0] == "map"
    assert typed[1]["r"] == ["resource", "vfs://work/a"]
    assert typed[1]["s"] == ["string", "vfs://work/a"]
    assert run(forth, ["W CV-FREE DEC"]) == ["0"]
    assert run(forth, ['S" s" TYPE-OF S" r" TYPE-OF W CV-TYPE@ N.']) == [
        str(T_STRING), str(T_RESOURCE), str(T_MAP),
    ]
    # The value read back writes the same typed form again.
    again = run(forth, ["W BUF2 4096 IVJSON-TYPED-ENCODE N. N."])
    assert again == ["0", length]
    second = int(run(forth, ["BUF2 N."])[0])
    assert (
        forth.runtime.memory.read_bytes(second, int(length))
        == forth.runtime.memory.read_bytes(address, int(length))
    )


@pytest.mark.parametrize(
    ("text", "status"),
    [
        ('["int","1"]', TYPE),
        ('["blob",1]', TYPE),
        ('[1,2]', TYPE),
        ('["int",1,2]', TYPE),
        ('{"a":["int",1]}', TYPE),
        ('["list",[1]]', TYPE),
        ('["map",{"a":1}]', TYPE),
        ('["bool",null]', TYPE),
        ('["null",0]', TYPE),
        ('["resource",7]', TYPE),
        ('["int"', INVALID),
    ],
)
def test_what_is_not_the_typed_form_is_refused(forth, text, status):
    run(forth, ["W CV-FREE 7 W CV-INT!"])
    assert decode_text(forth, text) == [str(status)]
    # The caller's value is as it was.
    assert run(forth, ["W CV-TYPE@ N. W CV-DATA@ N."]) == ["2", "7"]


def test_a_typed_value_nests_half_as_deep(forth):
    assert run(forth, ["7 NEST V ENC W CV-FREE DEC"])[0::2] == ["0", "0"]
    status, _length, decoded = run(forth, ["8 NEST V ENC W CV-FREE DEC"])
    assert (status, decoded) == ("0", str(INVALID))
