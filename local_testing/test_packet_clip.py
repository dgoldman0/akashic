# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Exercise the operator's native recorder on a mounted KDOS volume."""
import hashlib
import io
import json
import struct
import wave
import zipfile

import pytest

from packet_radio_guest import Guest
from test_zip_stored import make_volume


def path(g, name):
    raw = name.encode()
    return g.put(raw), len(raw)


def contents(g, name, volume):
    fd = g.call("VFS-OPEN", *path(g, name), volume)
    assert fd
    n = g.call("VFS-SIZE", fd)
    buf = g.reserve(n)
    try:
        assert g.call("VFS-READ-EXACT", buf, n, fd) == 0
        return g.read(buf, n)
    finally:
        g.call("FREE", buf, results=0)
        assert g.call("VFS-CLOSE?", fd) == 0


def install(g, name, volume, raw):
    p = path(g, name)
    assert g.call("VFS-CREATE", *p, volume)
    fd = g.call("VFS-OPEN", *p, volume)
    assert g.call("VFS-WRITE-EXACT", g.put(raw), len(raw), fd) == 0
    assert g.call("VFS-CLOSE?", fd) == 0


def test_lossless_history_with_wrapped_audio_hole_and_unavailable_edges():
    g = Guest("radio/clip-console.f")
    v = make_volume(g)
    m, err = g.call("PMON-NEW", 48000, 128, 8, 8, results=2)
    assert err == 0
    g.call("PMON-ORIGIN!", 10, 44, m, results=0)
    clock = 0xffff_ffff_ffff_fffa
    raw = struct.pack("<4h", -32768, 0, -2, 32767)
    for where, pcm in [(2, b"\xff\xff"*3), (7, raw)]:
        assert g.call("PMON-FEED", g.put(pcm), len(pcm), where, clock, m) == 0
        assert g.call("PMON-RX-NEXT", 11, m, results=2) == (0, 0)
    p = path(g, "/trace")
    assert g.call("PCLIP-SAVE-HISTORY", *p, v, 1, 13, clock, 0, 0, m) == 0
    artifact = contents(g, "/trace", v)
    assert g.call("PCLIP-SAVE-HISTORY", *p, v, 1, 13, clock, 0, 0, m) != 0
    assert contents(g, "/trace", v) == artifact
    g.call("PMON-FREE", m, results=0)
    with zipfile.ZipFile(io.BytesIO(artifact)) as z:
        meta = json.loads(z.read("manifest.json"))
        assert meta["clock"] == clock
        assert [(r["first"], r["frames"], r["kind"]) for r in meta["spans"]] == [
            (1, 2, "expired"), (3, 2, "data"), (5, 2, "gap"), (7, 4, "data"), (11, 2, "pending")]
        assert meta["levels"] == dict(count=6, rails=2, peak=32768, total=-5,
                                      squares=32768**2 + 32767**2 + 6)
        for i, expected in [(1, b"\xff\xff"*2), (3, raw)]:
            row = meta["spans"][i]
            assert row["pcm_sha256"] == hashlib.sha256(expected).hexdigest()
            with wave.open(io.BytesIO(z.read(row["wav"]))) as src:
                assert src.getframerate() == 48000 and src.readframes(40) == expected
    clip, err = g.call("PCLIP-OPEN", *p, v, results=2)
    assert err == 0 and clip
    g.call("PCLIP-INSPECT", clip, results=0)
    report = g.machine.drain_uart_output()
    assert b"gap 5 to 7 " in report and b"pending 11 to 13 " in report
    assert b"Mean -0.833" in report and b"RMS " in report
    assert g.call("PCLIP-EXPORT-WAV", *path(g, "/missing"), v, 2, clip) != 0
    assert not g.call("VFS-OPEN", *path(g, "/missing"), v)
    assert g.call("PCLIP-EXPORT-WAV", *path(g, "/part.wav"), v, 3, clip) == 0
    with wave.open(io.BytesIO(contents(g, "/part.wav", v))) as wav:
        assert wav.readframes(4) == raw

    # A sample consumer can see gaps and the original positions without a packet decoder.
    for name, code in (
        ("visitor-stop", ": visitor-stop 2DROP 2DROP 2DROP -91 ;"),
        ("visitor-row", ": visitor-row ( pcm first frames kind clip table -- ior )"
         " >R DROP ROT R@ BBUF-UDEC 32 R@ BBUF-BYTE SWAP R@ BBUF-UDEC 32 R@ BBUF-BYTE"
         " R@ BBUF-UDEC 32 R@ BBUF-BYTE IF 49 ELSE 48 THEN R@ BBUF-BYTE 10 R> BBUF-BYTE 0 ;"),
        ("visitor-xt", ": visitor-stop-xt ['] visitor-stop ; : visitor-xt ['] visitor-row ;"),
    ):
        g.machine.evaluate(code.encode(), source_name=name, step_budget=g.call_steps)
    table = g.record("BBUF-SIZE")
    g.call("FILL", table, g.call("BBUF-SIZE"), 0, results=0)
    try:
        assert g.call("PCLIP-VISIT-SAMPLES", 2, g.call("visitor-stop-xt"), table, clip) == -91
        assert g.call("PCLIP-VISIT-SAMPLES", 2, g.call("visitor-xt"), table, clip) == 0
        a, n = g.call("BBUF$", table, results=2)
        assert g.read(a, n).decode().splitlines() == [
            "1 2 2 0", "3 2 0 1", "5 2 1 0", "7 2 0 1", "9 2 0 1", "11 2 3 0"]
    finally:
        g.call("BBUF-FREE", table, results=0)
        g.call("FREE", table, results=0)

    assert g.call("VFS-MKDIR", *path(g, "pieces"), v) == 0
    target = (*path(g, "/pieces"), v)
    install(g, "/pieces/span-0003.wav", v, b"occupied")
    cursor, err = g.call("PCLIP-EXPORT-DIR", *target, clip, results=2)
    assert cursor == 2 and err != 0 and contents(g, "/pieces/span-0003.wav", v) == b"occupied"
    assert g.call("VFS-RM", *path(g, "/pieces/span-0003.wav"), v) == 0
    cursor, done, err = g.call("PCLIP-EXPORT-STEP", *target, cursor, clip, results=3)
    assert (cursor, done, err) == (4, 0, 0)
    cursor, done, err = g.call("PCLIP-EXPORT-STEP", *target, cursor, clip, results=3)
    assert done and err == 0
    assert b"pending 11 to 13 " in contents(g, "/pieces/recording.txt", v)

    assert g.call("PCLIP-SPANS", clip) == 5
    assert g.call("PCLIP-RANGE", clip, results=2) == (1, 13)
    assert g.call("PCLIP-SAVE-AS", *path(g, "/again"), v, clip) == 0
    assert contents(g, "/again", v) == artifact
    g.call("PCLIP-CLOSE", clip, results=0)


def test_packet_only_preserves_uint64_and_never_supplies_audio():
    g = Guest("radio/clip-console.f")
    v = make_volume(g)
    m, err = g.call("PMON-NEW", 48000, 128, 4, 4, results=2)
    assert err == 0
    raw = bytes.fromhex("82a0a4a64040609c60868298986303f0") + b"binary\x00\xff"
    obs, err = g.call("PMON-EXTERNAL", g.put(raw), len(raw), 1, 9, 17, (1<<64)-1, m, results=2)
    assert err == 0
    p = path(g, "/frame")
    assert g.call("PCLIP-SAVE-PACKET", *p, v, obs) == 0
    g.call("PMON-FREE", m, results=0)
    artifact = contents(g, "/frame", v)
    with zipfile.ZipFile(io.BytesIO(artifact)) as z:
        assert z.namelist() == ["manifest.json"]
        meta = json.loads(z.read("manifest.json"))
    assert (meta["direction"], meta["clock"], meta["rate"], meta["spans"]) == ("tx", None, None, [])
    assert meta["packet"] == dict(direction="tx", raw=raw.hex(), sender="N0CALL-1", destination="APRS",
                                  port=9, source=17, arrival_ns=(1<<64)-1, clock=None, sample=None)
    clip, err = g.call("PCLIP-OPEN", *p, v, results=2)
    assert err == 0
    assert g.call("PCLIP-OBSERVATION", clip)
    assert g.call("PCLIP-REPLAY", 99, 0, 0, 4, clip) != 0
    g.call("PCLIP-CLOSE", clip, results=0)


def altered_member(manifest, pcm, *, duplicate=False, damage_crc=False):
    out = io.BytesIO()
    audio = io.BytesIO()
    with wave.open(audio, "wb") as wav:
        wav.setparams((1, 2, 8000, 0, "NONE", ""))
        wav.writeframes(pcm)
    with zipfile.ZipFile(out, "w") as z:
        z.writestr("manifest.json", manifest)
        z.writestr("span-0000.wav", audio.getvalue() + (b"tail-padding" if damage_crc else b""))
        if duplicate:
            with pytest.warns(UserWarning, match="Duplicate name"):
                z.writestr("span-0000.wav", audio.getvalue())
    raw = out.getvalue()
    if damage_crc:
        start = raw.index(b"tail-padding")
        raw = raw[:start] + b"T" + raw[start+1:]
    return raw


def test_bad_archives_leave_no_handle_and_valid_files_still_open():
    g = Guest("radio/clip-file.f")
    v = make_volume(g)
    pcm = struct.pack("<3h", -1, 5, -8)
    row = dict(first=4, frames=3, kind="data", wav="span-0000.wav", pcm_sha256=hashlib.sha256(pcm).hexdigest())
    meta = dict(format="akashic-packet-recording/1", direction="rx", rate=8000, clock=0,
                first=4, end=7, port=1, source=0, packet=None, spans=[row],
                levels=dict(count=3, peak=8, rails=0, total=-4, squares=90))
    good = json.dumps(meta)
    cases = [
        altered_member(json.dumps({**meta, "spans": [{**row, "pcm_sha256": "0"*64}]}), pcm),
        altered_member(json.dumps({**meta, "spans": [{**row, "first": 3}]}), pcm),
        altered_member(json.dumps({**meta, "spans": [{**row, "wav": "../other.wav"}]}), pcm),
        altered_member(json.dumps({**meta, "levels": {**meta["levels"], "squares": 91}}), pcm),
        altered_member(good.replace('"port": 1', '"port": 1, "p\\u006frt": 1'), pcm),
        altered_member(good.replace('"port": 1', '"port": 18446744073709551616'), pcm),
        altered_member(good, pcm, duplicate=True), altered_member(good, pcm, damage_crc=True),
        altered_member(good, pcm)[:-14],
    ]
    p = path(g, "/probe")
    for number, raw in enumerate(cases):
        install(g, "/probe", v, raw)
        clip, err = g.call("PCLIP-OPEN", *p, v, results=2)
        assert err != 0 and clip == 0, number
        assert g.call("VFS-RM", *p, v) == 0
    install(g, "/probe", v, altered_member(good.replace('"port"', '"p\\u006frt"'), pcm))
    clip, err = g.call("PCLIP-OPEN", *p, v, results=2)
    assert err == 0 and clip
    g.call("PCLIP-CLOSE", clip, results=0)


def test_failed_stream_is_unpublished_and_same_path_can_be_retried():
    g = Guest("utils/fs/vfs-publish-new.f", prelude=[
        ': clip-stage ( fd fail? -- ior ) >R S" recorded" ROT VFS-WRITE-EXACT THROW R> ;',
        ": clip-stage-xt ['] clip-stage ;",
    ])
    v = make_volume(g)
    p = path(g, "/retry")
    xt = g.call("clip-stage-xt")
    assert g.call("VFS-PUBLISH-NEW", *p, v, xt, -77) == -77
    assert not g.call("VFS-OPEN", *p, v)
    assert g.call("VFS-PUBLISH-NEW", *p, v, xt, 0) == 0
    assert contents(g, "/retry", v) == b"recorded"
    assert g.call("VFS-PUBLISH-NEW", *p, v, xt, -77) == g.call("VFS-E-EXISTS")
    assert contents(g, "/retry", v) == b"recorded"


def test_consumer_failure_releases_the_decoder_for_a_fresh_replay():
    g = Guest("radio/clip-file.f", prelude=[
        "VARIABLE clip-calls",
        ": clip-callback ( obs status -- status ) NIP 1 clip-calls +! ;",
        ": clip-callback-xt ['] clip-callback ;",
    ])
    v = make_volume(g)
    m, err = g.call("PMON-NEW", 8000, 32, 4096, 53, results=2)
    assert err == 0
    payload = b"test"
    assert g.call("PMON-TX-START", g.put(payload), len(payload), 12, 4, 12000, 0, 0, m) == 0
    obs = 0
    while not obs:
        _, obs, err = g.call("PMON-TX-NEXT", 990, m, results=3)
        assert err == 0
    end = g.call("@", g.call("FRAME.SAMPLE-INDEX", obs)) + 1
    p = path(g, "/tone")
    assert g.call("PCLIP-SAVE-HISTORY", *p, v, 0, end, 0, 1, obs, m) == 0
    g.call("PMON-FREE", m, results=0)
    clip, err = g.call("PCLIP-OPEN", *p, v, results=2)
    assert err == 0
    xt = g.call("clip-callback-xt")
    for count, status in [(1, -77), (2, 0)]:
        assert g.call("PCLIP-REPLAY-WITH", 120, xt, status, 32, 61, clip) == status
        assert g.call("@", g.call("clip-calls")) == count
    g.call("PCLIP-CLOSE", clip, results=0)


def test_watch_preserves_overlapping_requests_and_retries_before_replacing_history():
    g = Guest("radio/monitor-record.f")
    v = make_volume(g)
    m, err = g.call("PMON-NEW", 48000, 128, 16, 8, results=2)
    assert err == 0
    watch, err = g.call("PWATCH-NEW", *path(g, "/"), v, 6, 2, m, results=2)
    assert err == 0
    try:
        for first, end in [(3, 12), (0, 3), (2, 8)]:
            assert g.call("PWATCH-RANGE", first, end, 7, watch) == 0
        assert g.call("PWATCH-RANGE", 2, 2, 7, watch) != 0
        collision = "/window-7-0-3.pktclip"
        install(g, collision, v, b"original")
        stream, block = g.record("SAMPLE-STREAM-SIZE"), g.record("SAMPLE-BLOCK-SIZE")
        def offer(clock, first, count):
            assert g.call("SAMPLE-INIT", 16, 1, 0, 48000, clock, stream) == 0
            assert g.call("SAMPLE-PUBLISH", g.put(bytes(2*count)), 2*count, first, stream, block) == 0
            return g.call("PWATCH-BLOCK", block, 123, watch)

        assert offer(7, 0, 8) != 0
        assert contents(g, collision, v) == b"original"
        assert g.call("PWATCH-COUNT", watch) == 0
        assert g.call("VFS-RM", *path(g, collision), v) == 0
        assert g.call("PWATCH-RESUME", watch) == 0
        assert g.call("PWATCH-COUNT", watch) == 2
        assert offer(9, 100, 3) == 0
        assert g.call("PWATCH-COUNT", watch) == 3
        with zipfile.ZipFile(io.BytesIO(contents(g, "/window-7-3-12.pktclip", v))) as z:
            spans = json.loads(z.read("manifest.json"))["spans"]
            assert [(s["first"], s["frames"], s["kind"]) for s in spans] == [(3, 5, "data"), (8, 4, "pending")]
        assert g.call("PWATCH-RANGE", 100, 105, 9, watch) == 0
        assert g.call("PWATCH-FLUSH", watch) == 0
        assert g.call("PWATCH-COUNT", watch) == 4
    finally:
        g.call("PWATCH-FREE", watch, results=0)
        g.call("PMON-FREE", m, results=0)


def test_native_listen_flushes_a_requested_range_when_the_operator_stops():
    g = Guest("radio/monitor-record.f", prelude=(
        ": listen-more ( budget -- flag ) DUP @ IF -1 SWAP +! -1 ELSE DROP 0 THEN ;",
        ": listen-predicate ['] listen-more ;",
    ))
    device = g.machine.memory.mmio.audio_input
    clock = device.attach(48000, 1, 8)
    volume = make_volume(g)
    m, err = g.call("PMON-NEW", 48000, 128, 8, 4, results=2)
    assert err == 0
    watch, err = g.call("PWATCH-NEW", *path(g, "/"), volume, 4, 2, m, results=2)
    assert err == 0
    try:
        assert g.call("PWATCH-RANGE", 0, 6, clock, watch) == 0
        assert device.offer(clock, 0, bytes(8), 123)
        budget = g.reserve(8)
        g.call("!", 2, budget, results=0)
        assert g.call("PWATCH-LISTEN", g.call("listen-predicate"), budget, watch) == 0
        g.call("FREE", budget, results=0)
        assert g.call("PWATCH-COUNT", watch) == 1
        with zipfile.ZipFile(io.BytesIO(contents(g, f"/window-{clock}-0-6.pktclip", volume))) as z:
            assert [(s["kind"], s["frames"]) for s in json.loads(z.read("manifest.json"))["spans"]] == [
                ("data", 4), ("pending", 2)]
    finally:
        g.call("PWATCH-FREE", watch, results=0)
        g.call("PMON-FREE", m, results=0)
        device.detach(clock)
