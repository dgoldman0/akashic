# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Compare guest UTF-16 arithmetic with Python's encoding and exercise JSON escapes."""

import struct

from native_forth import NativeForth


def test_surrogate_boundaries_and_supplementary_scalars():
    guest = NativeForth(("text/utf16.f",), external_size=4 << 20).shared()
    lines = []
    expected = []
    for unit in (0, 0xd7ff, 0xd800, 0xdbff, 0xdc00, 0xdfff, 0xe000, 0xffff, 0x10000, -1):
        lines.append(f"{unit} UTF16-HIGH? . {unit} UTF16-LOW? . CR")
        expected.extend([-int(0xd800 <= unit <= 0xdbff), -int(0xdc00 <= unit <= 0xdfff)])
    for cp in (0x10000, 0x10001, 0x103ff, 0x10400, 0x1d11e, 0x1f600, 0x80000, 0x10fffe, 0x10ffff):
        high, low = struct.unpack(">HH", chr(cp).encode("utf-16-be"))
        lines.append(f"{cp} UTF16-SPLIT SWAP . . {high} {low} UTF16-JOIN . CR")
        expected.extend([high, low, cp])
    for high, low in ((0xd800, 0xdc00), (0xdbff, 0xdfff), (0xdc00, 0xd800),
                      (0xd800, 0xd800), (0x10000, 0xdfff), (-1, 0xdc00)):
        lines.append(f"{high} {low} UTF16-PAIR? . CR")
        expected.append(-int(0xd800 <= high <= 0xdbff and 0xdc00 <= low <= 0xdfff))
    output = guest.run(lines + ["DEPTH . CR"], 100_000).decode().split()
    assert list(map(int, output)) == expected + [0]


def test_json_escapes_require_pairs_and_encode_them_as_utf8():
    guest = NativeForth(("utils/json.f",), external_size=4 << 20,
                        prelude=("CREATE JIN 32 ALLOT CREATE JOUT 16 ALLOT",)).shared()
    src, dst = map(int, guest.run(["JIN U. JOUT U. CR"], 5000).split())
    for spelling, decoded in [(rb"\uD800\uDC00", "\U00010000"), (rb"\uDBFF\uDFFF", "\U0010ffff"),
                              (rb"\uD83D\uDE00", "😀"), (rb"\uD800", None),
                              (rb"\uDFFF", None), (rb"\uD800\u0041", None)]:
        guest.runtime.memory.write_bytes(src, spelling)
        program = f"JIN {len(spelling)} JOUT 16 JSON-UNESCAPE-CHECKED SWAP . . DEPTH . CR"
        length, status, depth = map(int, guest.run([program], 30_000).split())
        assert depth == 0
        if decoded is None:
            assert (length, status) == (0, 4)
        else:
            assert status == 0
            assert guest.runtime.memory.read_bytes(dst, length) == decoded.encode()
