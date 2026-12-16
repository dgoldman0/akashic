# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Guest APRS station routing, durable delivery and fault recovery."""
from radio_station_endpoint import Endpoint, ax25_call, packet


def test_storage_pressure_offline_expiry_and_unaddressed_frames():
    # Room to bind the station and keep a commit's reclaim headroom, but not
    # to store a message.
    a, b = Endpoint(b"N0CALL", 14), Endpoint(b"NOCALL", limit=52*1024)
    assert a.queue_text(b"NOCALL", b"longer lived", b"A", expires=300) == (1, 0)
    assert a.queue_text(number=b"B", expires=15) == (2, 0)
    assert a.station("SERVICE", 16, results=3) == (2, 0, 0)
    assert a.call("STATUS", 2, results=5) == (5, 0, 16, 15, 0)
    a.arm()
    assert a.station("SERVICE", 20, results=3) == (1, 1, 0)
    request = a.take()
    b.arm()
    assert b.receive(request, 20) == (0, 3)
    assert b.take() is None and b.call("COUNTS", results=3) == (0, 0, 0)
    for raw in [packet(b"OTHER", b"!4903.50N/07201.75W-"), packet(b"OTHER", b":SOMEONE  :x{1")]:
        assert b.receive(raw, 21) == (0, 0)
    assert b.receive(request, 21, port=4) == (0, 0)
    assert b.take() is None


def test_auto_number_rejection_and_unnumbered_delivery():
    a, b = Endpoint(b"N0CALL", 1), Endpoint(b"NOCALL")
    assert a.queue_text(number=b"00002") == (1, 0)
    assert a.station("QUEUE-TEXT", *a.span(b"NOCALL"), *a.span(b"next"), 10, 200, 30, results=2) == (2, 0)
    data, n, err = a.call("PAYLOAD", 2, results=3)
    assert err == 0 and a.g.read(data, n) == packet(b"N0CALL", b":NOCALL   :next{00003", 1)
    assert a.call("NEXT-OUT", 1, results=2) == (2, 0)
    assert a.call("NEXT-OUT", 2, results=2) == (0, 0)
    assert a.call("NEXT-IN", 0, results=2) == (0, 0)
    a.arm()
    assert a.station("SERVICE", 10, results=3) == (1, 1, 0)
    a.take()
    assert a.receive(packet(b"NOCALL", b":N0CALL-1 :rej00002"), 11) == (1, 0)
    assert a.call("STATUS", 1, results=5) == (4, 1, 11, 200, 0)
    b.arm()
    raw = packet(b"N0CALL", b":NOCALL   :Testing", 1)
    assert b.receive(raw, 12) == (1, 0)
    assert b.receive(raw, 13) == (2, 0)
    assert b.take() is None
    assert b.call("NEXT-IN", 0, results=2) == (1, 0)
    assert b.call("NEXT-IN", 1, results=2) == (2, 0)
    assert b.call("NEXT-IN", 2, results=2) == (0, 0)
    assert b.receive(packet(b"N0CALL", b":NOCALL   :bad{123456", 1), 14) == (0, 0)
    assert b.station("DISCARDS", results=2) == (1, -24)
    assert b.call("COUNTS", results=3) == (2, 0, 0)


def test_duplicate_via_different_repeater_and_occupied_output():
    a, b = Endpoint(b"N0CALL", 1), Endpoint(b"NOCALL")
    raw = packet(b"N0CALL", b":NOCALL   :via either path{a1", 1)
    assert b.receive(raw, 5) == (1, 1)  # committed, no output slot yet
    repeated = raw[:7] + ax25_call(b"N0CALL", 1) + ax25_call(b"WIDE1", 1, last=True, high=True) + raw[14:]
    b.arm()
    assert b.receive(repeated, 40) == (1, 0)
    assert b.take() == packet(b"NOCALL", b":N0CALL-1 :acka1")
    assert b.call("COUNTS", results=3) == (1, 0, 0)
    stored, n, status = b.call("PAYLOAD", 1, results=3)
    assert status == 0 and b.g.read(stored, n) == raw
    b.arm()
    assert b.receive(repeated.replace(b"either", b"other!"), 71) == (0, 0)
    assert b.station("DISCARDS", results=2) == (1, 7)
    assert b.take() is None
    assert a.queue_text(b"NOCALL", b"short output", b"1") == (1, 0)
    a.arm(room=4)
    assert a.station("SERVICE", 10, results=3) == (1, 1, 3)
    assert a.call("ATTEMPT", 1, 1, results=4) == (10, 10, 7, 0)
    assert a.take() is None and a.station("OUTPUT-CANCEL") != 0


def test_receiver_fault_after_publication_withholds_ack_until_retry():
    b = Endpoint(b"NOCALL")
    b.arm()
    raw = packet(b"N0CALL", b":NOCALL   :Testing{003", 14)
    b.g.call("!", b.g.call("PERSIST-FAULT-ROOT-PUBLISHED"), b.g.call("MAIL-FAULT-POINT"), results=0)
    assert b.receive(raw, 10) == (0, b.g.call("PERSIST-S-FAULT"))
    assert b.take() is None
    b = Endpoint(b"NOCALL", files=b.files())
    assert b.call("COUNTS", results=3) == (1, 0, 0)
    b.arm()
    assert b.receive(raw, 40) == (1, 0)
    assert b.take() == packet(b"NOCALL", b":N0CALL-14:ack003")
    assert b.call("COUNTS", results=3) == (1, 0, 0)


def test_refused_rebind_preserves_the_station_and_armed_output():
    a = Endpoint(b"N0CALL", 14)
    a.arm()
    route = a.g.put(ax25_call(b"APRS", high=True) + ax25_call(b"OTHER", last=True))
    assert a.station("OPEN", route, 2, 9, 0, a.queue, 600, a.d) == 7
    assert a.queue_text() == (1, 0)
    assert a.station("SERVICE", 10, results=3) == (1, 1, 0)
    assert a.take() == packet(b"N0CALL", b":NOCALL   :Testing{003", 14)


def test_heard_path_of_eight_repeaters_and_unusable_frames():
    b = Endpoint(b"NOCALL")
    digis = b"".join(ax25_call(b"DIGI%d" % n, n, high=True) for n in range(1, 8))
    far = (ax25_call(b"APRS", high=True) + ax25_call(b"N0CALL", 1) + digis
           + ax25_call(b"DIGI8", 8, last=True, high=True) + b"\x03\xf0:NOCALL   :far away{9")
    b.arm()
    assert b.receive(far, 30) == (1, 0)
    assert b.take() == packet(b"NOCALL", b":N0CALL-1 :ack9")
    connected = ax25_call(b"NOCALL") + ax25_call(b"N0CALL", 1, last=True) + b"\x00\xf0hello"
    eleven = far[:-21] + bytes([far[-21] & 0xFE]) + ax25_call(b"DIGI9", 9, last=True) + far[-20:]
    b.arm()
    for raw, reason in ((connected, -24), (eleven, -24)):
        assert b.receive(raw, 31) == (0, 0)
    assert b.station("DISCARDS", results=2) == (2, -24)
    assert b.take() is None and b.call("COUNTS", results=3) == (1, 0, 0)


def test_station_upkeep_runs_at_the_callers_pace():
    a, b = Endpoint(b"N0CALL", 1), Endpoint(b"NOCALL")
    most = a.g.call("DELIVERY-STEPS-MAX")
    for every, steps in ((-1, 1), (1, 0), (1, most + 1)):
        assert a.station("TIDY!", every, steps) == -24
    assert a.queue_text(number=b"7") == (1, 0)
    a.arm()
    assert a.station("SERVICE", 10, results=3) == (1, 1, 0)
    b.arm()
    assert b.receive(a.take(), 11) == (1, 0)
    assert a.receive(b.take(), 12) == (1, 0)
    assert a.call("STATUS", 1, results=5)[:2] == (3, 1)
    assert a.call("RETENTION!", 5, 0) == 0
    # Without a pace, upkeep never runs.
    generation = a.station("GENERATION@")
    assert a.station("TIDY", 100) == 0 and a.station("GENERATION@") == generation
    assert a.station("TIDY!", 30, most) == 0
    assert a.station("TIDY", 16) == 0 and a.call("COUNTS", results=3) == (0, 1, 0)
    assert a.station("TIDY", 17) == 0 and a.call("COUNTS", results=3) == (0, 1, 0)
    assert a.station("TIDY", 46) == 0 and a.call("COUNTS", results=3) == (0, 0, 0)
