# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""A retained frame owns its bytes and the original descriptor's provenance."""
import pytest

from packet_radio_guest import Guest


@pytest.mark.parametrize("direction,sampled", [(0,False), (0,True), (1,True)])
def test_observations_survive_releasing_and_reusing_frame_storage(direction, sampled):
    g = Guest("net/packet-observe.f")
    raw = b"\x00\xc0\xdb\xff"
    data, desc = g.put(raw), g.record("FRAME-DESC-SIZE")
    assert g.call("FRAME-INIT", data, len(raw), 12, 14, 123456, desc) == 0
    if sampled:
        g.call("FRAME-SAMPLE!", 922, 5, desc, results=0)
    required = g.call("OBSERVATION-BYTES", len(raw))
    out = g.reserve(required)
    before = g.read(out, required)
    for dst, room, expected in ((out,required-1,(required,-18)), (desc,required,(0,-24)),
                                (data,required,(0,-24)), (out,-1,(0,-24))):
        assert g.call("PACKET-OBSERVE", desc, direction, dst, room, results=2) == expected
    assert g.read(out, required) == before
    assert g.call("PACKET-OBSERVE", desc, 2, out, required, results=2) == (0,-24)
    assert g.call("PACKET-OBSERVE", desc, direction, out, required, results=2) == (required,0)
    g.machine.memory.write_bytes(data, bytes(len(raw)))
    g.call("FRAME-INIT", 0, 0, 0, 0, 0, desc)
    def field(name):
        return g.call("@", g.call(name, out))
    assert g.read(field("FRAME.DATA"), field("FRAME.LENGTH")) == raw
    assert (field("OBS.DIRECTION"), field("FRAME.PORT"), field("FRAME.SOURCE"),
            field("FRAME.ARRIVAL-NS")) == (direction,12,14,123456)
    assert (field("FRAME.SAMPLED?"), field("FRAME.SAMPLE-CLOCK"), field("FRAME.SAMPLE-INDEX")) == (
        (-1,5,922) if sampled else (0,0,0))
