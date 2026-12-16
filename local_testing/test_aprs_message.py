# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""APRS 1.0.1 chapter 14 wire vectors and complete-or-unchanged guest calls."""
import pytest

from packet_radio_guest import Guest


@pytest.fixture(scope="module")
def guest():
    return Guest("net/aprs/message.f")


@pytest.mark.parametrize("wire,kind,recipient,body,number", [
    (b":NOCALL   :Testing", 0, b"NOCALL", b"Testing", b""),
    (b":NOCALL   :Testing{003", 0, b"NOCALL", b"Testing", b"003"),
    (b":N0CALL-14:ack003", 1, b"N0CALL-14", b"", b"003"),
    (b":N0CALL-14:rej003", 2, b"N0CALL-14", b"", b"003"),
    (b":N0CALL   :" + b"x"*67 + b"{aB09Z", 0, b"N0CALL", b"x"*67, b"aB09Z"),
    (b":X        :{1", 0, b"X", b"", b"1"),
    (b":X        :acknowledged", 0, b"X", b"acknowledged", b""),
    (b":X        :ack003{1", 0, b"X", b"ack003", b"1"),
])
def test_published_fields_and_encoding(guest, wire, kind, recipient, body, number):
    g = guest
    msg, data = g.record("APRS-MESSAGE-SIZE"), g.put(wire)
    assert g.call("APRS-MESSAGE-DECODE", data, len(wire), msg) == 0
    assert g.call("@", msg) == kind
    for name, expected in (("ADDRESS", recipient), ("BODY", body), ("ID", number)):
        a, n = g.call("2@", g.call("APRS." + name, msg), results=2)
        assert (g.read(a, n) if n else b"") == expected
    out = g.put(b"!" * len(wire))
    assert g.call("APRS-MESSAGE-ENCODE", msg, out, len(wire)-1, results=2) == (len(wire), -18)
    assert g.read(out, len(wire)) == b"!" * len(wire)
    assert g.call("APRS-MESSAGE-ENCODE", msg, data, len(wire), results=2) == (0, -24)
    assert g.call("APRS-MESSAGE-ENCODE", msg, out, len(wire), results=2) == (len(wire), 0)
    assert g.read(out, len(wire)) == wire


def test_malformed_input_preserves_previous_view(guest):
    g = guest
    size = g.call("APRS-MESSAGE-SIZE")
    msg = g.put(b"!" * size)
    for wire in (b"", b"!", b":         :hello", b":AB CD    :hello", b":X        ?hello",
                 b":X        :a|b", b":X        :~", b":X        :x\x1f", b":X        :x{",
                 b":X        :x{123456", b":X        :x{1 2", b":X        :" + b"x"*68):
        assert g.call("APRS-MESSAGE-DECODE", g.put(wire), len(wire), msg) == -24, wire
        assert g.read(msg, size) == b"!" * size


def test_unrepresentable_message_preserves_output(guest):
    g = guest
    msg, out = g.record("APRS-MESSAGE-SIZE"), g.put(b"!"*84)
    for kind, body, number in [(0, b"ack1", b""), (0, b"~", b""), (1, b"text", b"1"), (2, b"", b""), (9, b"", b"1")]:
        g.call("APRS-MESSAGE!", kind, g.put(b"X"), 1, g.put(body), len(body), g.put(number),
               len(number), msg, results=0)
        assert g.call("APRS-MESSAGE-ENCODE", msg, out, 84, results=2) == (0, -24)
        assert g.read(out, 84) == b"!"*84
