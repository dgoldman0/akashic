# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Run the native station against the public audio registers and guest store."""
from radio_audio_endpoint import AudioEndpoint, Playback


def until_submitted(station, output, count, now):
    # A fully stuffed maximum-length frame bounds this watchdog in polls.
    for _ in range(400):
        status, error = station.tick(now)
        if error or len(output.frames) == count:
            return status, error
    raise AssertionError("guest did not submit the waveform")


def test_playback_backpressure_and_offline_expiry():
    a = AudioEndpoint(b"N0CALL", 14)
    assert a.queue(expires=15) == (1, 0)
    assert a.tick(10) == (4, 0)
    assert a.call("STATUS", 1, results=5)[:2] == (0, 0)
    assert a.tick(16) == (4, 0)
    assert a.call("STATUS", 1, results=5)[:2] == (5, 0)
    sink = Playback(a)
    assert a.queue(number=b"004", now=16) == (2, 0)
    assert until_submitted(a, sink, 1, 16) == (0, 0)
    assert a.call("ATTEMPT", 2, 1, results=4) == (16, 16, 2, 0)
    assert a.queue(number=b"005", now=16) == (3, 0)
    for _ in range(100):
        assert a.tick(16)[1] == 0
    assert len(sink.frames) == 1 and a.call("ATTEMPT", 3, 1, results=4) == (16, 0, 1, 0)
    sink.busy = False
    assert until_submitted(a, sink, 2, 17) == (0, 0)
    assert a.call("ATTEMPT", 3, 1, results=4) == (16, 17, 2, 0)
    a.close()


def test_sink_failure_keeps_an_unknown_attempt_and_requires_retry():
    a = AudioEndpoint(b"N0CALL", 14)
    sink = Playback(a)
    sink.accept = False
    assert a.queue() == (1, 0)
    assert until_submitted(a, sink, 1, 10) == (2, -262)
    assert a.call("ATTEMPT", 1, 1, results=4) == (10, 0, 1, 0)
    sink.accept = True
    assert a.tick(39) == (4, 0) and not sink.frames
    assert until_submitted(a, sink, 1, 40) == (0, 0)
    assert a.call("ATTEMPT", 1, 2, results=4) == (40, 40, 2, 0)
    a.close()


def test_expiry_cancels_a_waveform_queued_behind_a_busy_player():
    a = AudioEndpoint(b"N0CALL", 14)
    sink = Playback(a)
    try:
        assert a.queue() == (1, 0)
        assert until_submitted(a, sink, 1, 10) == (0, 0)
        assert a.queue(number=b"004", expires=12) == (2, 0)
        for _ in range(60):
            assert a.tick(11)[1] == 0
        assert a.call("STATUS", 2, results=5)[:2] == (1, 1)
        assert a.tick(12)[1] == 0
        assert a.call("STATUS", 2, results=5)[:2] == (5, 1)
        assert a.call("ATTEMPT", 2, 1, results=4) == (11, 12, 7, 0)
        sink.busy = False
        assert a.tick(13)[1] == 0 and len(sink.frames) == 1
    finally:
        a.close()


def test_peer_acknowledgement_cancels_an_unsubmitted_audio_retry():
    from radio_station_endpoint import packet

    a = AudioEndpoint(b"N0CALL", 14)
    sink = Playback(a)
    try:
        assert a.queue() == (1, 0)
        assert until_submitted(a, sink, 1, 10) == (0, 0)
        for _ in range(60):
            assert a.tick(40)[1] == 0
        assert a.call("ATTEMPT", 1, 2, results=4) == (40, 0, 1, 0)
        ack = packet(b"NOCALL", b":N0CALL-14:ack003")
        frame = a.g.record("FRAME-DESC-SIZE")
        assert a.g.call("FRAME-INIT", *a.span(ack), 3, 7, 41000, frame) == 0
        assert a.durable_call("STATION-RECEIVE", frame, 41, a.station, results=2) == (1, 0)
        sink.busy = False
        assert a.tick(41)[1] == 0 and len(sink.frames) == 1
        assert a.call("ATTEMPT", 1, 2, results=4) == (40, 41, 7, 0)
        assert a.call("STATUS", 1, results=5)[0] == 3
    finally:
        a.close()
