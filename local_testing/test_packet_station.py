# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
from packet_station import Station


def test_attachments_share_the_same_fifo_and_metadata():
    s = Station("N0CALL", 1, 48000, clock=11)
    frame = s.encode("APRS", 0, b"binary\xc0\xdb")
    wire = s.kiss_write(frame)
    assert s.kiss_receive(wire) == frame
    assert s.g.call("@", s.g.call("FRAME.SAMPLED?", s.desc)) == 0
    assert [f for f, _ in s.receive(s.transmit(frame), deliver=s.deliver)] == [frame]
    assert s.g.call("@", s.g.call("FRAME.SAMPLED?", s.desc)) == -1


def test_queue_backpressure_and_descriptor_ownership():
    s = Station("N0CALL", 0, 44100)
    frame = s.encode("N0CALL", 2, b"hold")
    g = s.g

    def blocked(buffer, index):
        assert s.offer(buffer, index, room=len(frame)-1) == 3
        assert s.offer(buffer, index) == 0
        # Separate descriptor and destination belong to the next producer.
        held, s.desc = s.desc, g.record("FRAME-DESC-SIZE")
        s.storage = g.reserve(s.capacity)
        assert s.offer(buffer, index) == 1
        assert g.call("@", g.call("FRAME.LENGTH", s.desc)) == s.capacity
        got, n, status = g.call("FRAME-TAKE", s.capacity, s.queue, results=3)
        assert got == held and status == 0 and g.read(g.call("@", got), n) == frame
        assert s.offer(buffer, index) == 0
        return s.take()

    assert [f for f, _ in s.receive(s.transmit(frame), deliver=blocked)] == [frame]


def test_overlapping_ui_scratch_preserves_borrowed_frame():
    s = Station("N0CALL", 1, 48000)
    frame = s.encode("N0CALL", 2, b"ownership")

    def deliver(buffer, index):
        g = s.g
        assert g.call("FRAME-INIT", s.storage, s.capacity, 0, 0, 0, s.desc) == 0
        before = g.read(s.desc, 64)
        assert g.call("AX25-PORT-OFFER", buffer, s.desc, s.desc, s.queue) == -24
        assert g.read(s.desc, 64) == before
        return s.deliver(buffer, index)

    assert [f for f, _ in s.receive(s.transmit(frame), deliver=deliver)] == [frame]
