#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""The JSON value codec keeps the value format's own bounds (json-value.f).

A container holds at most CV-MAX-CONTAINER-LEN children (value.f) and a
value nests at most CS-MAX-DEPTH levels (schema.f); the codec once held
containers to 64 children.  These checks encode and decode a list and a
map of exactly 4,096 entries, refuse a JSON array of 4,097, find a
duplicate key in a map of 4,096, and nest a value to the last level the
format allows and refuse one more.  IVJSON-DECODE is bounded by the
document it is given, so a document past 64 KiB decodes.
"""

from __future__ import annotations

import json

import pytest

from native_forth import NativeForth


PRELUDE = r"""
: N.  ( n -- ) NUM>STR TYPE SPACE ;
CREATE V CV-SIZE ALLOT  V CV-INIT
CREATE W CV-SIZE ALLOT  W CV-INIT
CREATE OUT 0 , 0 ,
VARIABLE IN-A
CREATE KEY 16 ALLOT
\ "k" and four digits: the key of entry I.
: KEY$  ( i -- a u )
    107 KEY C!  4 0 DO DUP 10 MOD 48 + KEY 4 I - + C! 10 / LOOP DROP KEY 5 ;
: LIST  ( n -- ) V CV-FREE DUP V CV-LIST! N. 0 ?DO I I V CV-LIST-NTH CV-INT! LOOP ;
: MAP  ( n -- )
    V CV-FREE DUP V CV-MAP! N.
    0 ?DO I KEY$ I V CV-MAP-SLOT! DROP I SWAP CV-INT! LOOP ;
: ENC  ( -- ) V OUT IVJSON-ENCODE-GROWN N. N. ;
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


def encoded(forth, length: int):
    address = int(run(forth, ["OUT @ N."])[0])
    return json.loads(forth.runtime.memory.read_bytes(address, length).decode())


def decode(forth, data: bytes) -> list[str]:
    run(forth, [f"{len(data)} IN"])
    address = int(run(forth, ["IN-A @ N."])[0])
    forth.runtime.memory.write_bytes(address, data)
    return run(forth, [f"IN-A @ {len(data)} W CV-FREE W IVJSON-DECODE N. W CV-LEN@ N."])


def test_a_list_of_the_formats_bound_round_trips(forth):
    created, status, length = run(forth, ["4096 LIST ENC"])
    assert (created, status) == ("0", "0")
    assert encoded(forth, int(length)) == list(range(4096))
    assert run(forth, [f"OUT @ {length} W IVJSON-DECODE N. W CV-LEN@ N."]) == ["0", "4096"]


def test_a_map_of_the_formats_bound_round_trips(forth):
    created, status, length = run(forth, ["4096 MAP ENC"])
    assert (created, status) == ("0", "0")
    assert encoded(forth, int(length)) == {f"k{index:04d}": index for index in range(4096)}
    assert run(forth, [f"OUT @ {length} W IVJSON-DECODE N. W CV-LEN@ N."]) == ["0", "4096"]


def test_past_the_bound_and_duplicates_are_refused(forth):
    # The format itself holds no more, and the codec takes no more.
    assert run(forth, ["V CV-FREE 4097 V CV-LIST! N."]) != ["0"]
    assert decode(forth, json.dumps(list(range(4097))).encode())[0] == "5"   # CAPACITY
    # A map of 4,096 entries whose last key repeats the first.
    entries = [f'"k{index:04d}":{index}' for index in range(4095)] + ['"k0000":1']
    assert decode(forth, ("{" + ",".join(entries) + "}").encode())[0] == "1"  # INVALID


def test_a_value_nests_to_the_formats_last_level(forth):
    assert decode(forth, ("[" * 15 + "1" + "]" * 15).encode()) == ["0", "1"]
    assert decode(forth, ("[" * 16 + "1" + "]" * 16).encode())[0] == "4"   # DEPTH


def test_a_document_past_64_kib_decodes(forth):
    data = json.dumps(["s" * 20] * 4096).encode()
    assert len(data) > 65536
    assert decode(forth, data) == ["0", "4096"]
