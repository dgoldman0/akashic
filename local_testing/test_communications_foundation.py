# SPDX-FileCopyrightText: 2026 Daniel Goldman
# SPDX-License-Identifier: Apache-2.0
"""Stage 1 through Akashic's public interfaces on the native MegaPad guest."""

import binascii
import struct

import pytest

from native_forth import NativeForth


SAMPLES = (-32768, -1, 0, 1, 30000, 30001, 32767, -219, 802)
PCM = struct.pack(f"<{len(SAMPLES)}h", *SAMPLES)
SCHEDULES = ((9,), (1,) * 9, (2, 1, 5, 1))


def chunk(name, body):
    return name + struct.pack("<I", len(body)) + body + bytes(len(body) % 2)


def wave(data=PCM, *, channels=1, bits=16, rate=48000):
    stride = channels * (bits // 8)
    fmt = struct.pack("<HHIIHH", 1, channels, rate, rate * stride, stride, bits)
    body = b"WAVE" + chunk(b"JUNK", b"odd") + chunk(b"fmt ", fmt) + chunk(b"data", data)
    return b"RIFF" + struct.pack("<I", len(body)) + body


def install(name, data):
    return [f"{byte} {name} {index} + C!" for index, byte in enumerate(data)]


def aligned(name, size):
    return f"HERE NEGATE 7 AND ALLOT HERE {size} ALLOT CONSTANT {name}"


@pytest.fixture(scope="module")
def guest():
    records = {
        "t-file": 512, "t-data": 256, "t-out": 256,
        "t-src": "MEDSRC-SIZE", "t-other-src": "MEDSRC-SIZE",
        "t-vsrc": "MEDSRC-VFS-SIZE", "t-reader": "WAV-READER-SIZE",
        "t-other": "WAV-READER-SIZE", "t-block": "SAMPLE-BLOCK-SIZE",
        "t-stream": "SAMPLE-STREAM-SIZE", "t-rbits": "BITSTREAM-SIZE",
        "t-wbits": "BITSTREAM-SIZE", "t-f1": "FRAME-DESC-SIZE",
        "t-f2": "FRAME-DESC-SIZE", "t-f3": "FRAME-DESC-SIZE", "t-port": "2 FRAME-PORT-BYTES",
        "t-p1": "NET-IO-PORT-SIZE", "t-p2": "NET-IO-PORT-SIZE",
        "t-e1": "NMD-ENDPOINT-SIZE", "t-e2": "NMD-ENDPOINT-SIZE",
        "t-ring1": 1, "t-ring2": 1, "t-window": 3840,
    }
    return NativeForth(
        ("audio/wav.f", "media/vfs-source.f", "net/frame-port.f",
         "net/transports/memory-duplex.f", "utils/bitstream.f", "math/crc16-x25.f"),
        prelude=tuple(aligned(name, size) for name, size in records.items()) + (
            ": t-yes 0= IF -407 THROW THEN ;",
            ': t-done DEPTH 0= t-yes ." DONE" ;',
            ": t-ram-vfs 524288 A-XMEM ARENA-NEW THROW VFS-RAM-BINDING 0 VFS-NEW THROW ;",
            ": t-read t-block t-reader WAV-SOURCE-READ THROW ;",
        ),
        load_steps=5_000_000,
    ).shared()


def check(guest, lines, expected=()):
    output = guest.run([*lines, "t-done"], max_steps=1_000_000).decode().strip()
    assert output.split() == [*(str(n) for n in expected), "DONE"], output


def test_packet_check_octets_and_residue(guest):
    # AX.25 UI, destination APRS, source N0CALL-1, control UI, no L3 PID.
    def address(callsign, ssid, last):
        return bytes(ord(c) << 1 for c in callsign.ljust(6)) + bytes([0x60 | ssid << 1 | last])

    frame = address("APRS", 0, 0) + address("N0CALL", 1, 1) + b"\x03\xf0Hello"
    reverse = bytes(int(f"{n:08b}"[::-1], 2) for n in range(256))
    ccitt = binascii.crc_hqx(frame.translate(reverse), 0xffff)
    wire_fcs = bytes(reverse[b] ^ 0xff for b in ccitt.to_bytes(2, "big"))
    assert frame.hex() == "82a0a4a64040609c60868298986303f048656c6c6f"
    assert wire_fcs == bytes.fromhex("00 33")
    check(guest, [
        'S" 123456789" X25-FCS .', '0 0 X25-FCS .', *install("t-data", frame),
        f"X25-INITIAL t-data 3 X25-UPDATE t-data 3 + {len(frame)-3} X25-UPDATE X25-FINAL",
        f"t-data {len(frame)} + X25-FCS!",
        f"t-data {len(frame)} + DUP C@ . 1+ C@ .",
        f"t-data {len(frame)+2} X25-FRAME? .",
        f"t-data DUP C@ 1 XOR SWAP C! t-data {len(frame)+2} X25-FRAME? .",
    ], [0x906e, 0, *wire_fcs, -1, 0])


@pytest.mark.parametrize("msb", [False, True])
def test_split_octet_and_retry(guest, msb):
    value = 0x96
    bits = [(value >> (7-i if msb else i)) & 1 for i in range(8)]
    init = "BITS-MSB-FIRST" if msb else "BITS-LSB-FIRST"
    check(guest, [
        f"{init} t-wbits BITS-INIT {init} t-rbits BITS-INIT",
        *[f"{b} t-wbits BITW-PUT t-yes" for b in bits[:3]],
        "t-wbits BITW-PEEK . .",
        *[f"{b} t-wbits BITW-PUT t-yes" for b in bits[3:]],
        "0 t-wbits BITW-PUT . t-wbits BITW-PEEK t-rbits BITR-FEED t-yes",
        "0 8 t-rbits BITR-FEED . t-wbits BITW-PEEK . . t-wbits BITW-ACK",
        *["t-rbits BITR-NEXT t-yes ." for _ in bits],
        "t-rbits BITR-NEXT . . t-wbits BITW-PEEK . .",
    ], [3, value & (0xe0 if msb else 7), 0, 0, 8, value, *bits, 0, 0, 0, 0])


@pytest.mark.parametrize("schedule", SCHEDULES)
def test_recording_replay(guest, schedule):
    wav = wave()
    lines = [*install("t-file", wav), f"t-file {len(wav)} t-src MEDSRC-MEMORY",
             "t-src 17 t-reader WAV-SOURCE-OPEN THROW"]
    offset = 0
    expected = []
    for frames in schedule:
        lines.extend([f"t-out {2*frames+1} t-read .",
                      "t-block SAMPLE.FIRST @ . t-block SAMPLE.MISSED @ .",
                      "t-block SAMPLE.CLOCK @ . t-block SAMPLE.RATE @ . t-block SAMPLE.ENCODING @ ."])
        lines.extend(f"t-out {i} + C@ ." for i in range(2*frames))
        expected += [frames, offset, 0, 17, 48000, 16, *PCM[2*offset:2*(offset+frames)]]
        offset += frames
    lines += ["t-out 2 t-read .", f"t-file {len(wav)} WAV-INFO . . . ."]
    check(guest, lines, [*expected, 0, len(SAMPLES), 1, 16, 48000])


def test_gap_reset_and_rejected_overlap(guest):
    check(guest, [
        "SAMPLE-S16LE 2 SAMPLE-IQ 48000 3 t-stream SAMPLE-INIT THROW",
        "80 1300000000 90 t-stream SAMPLE-ANCHOR!",
        "t-data 8 0 t-stream t-block SAMPLE-PUBLISH THROW",
        "t-data 12 9 t-stream t-block SAMPLE-PUBLISH THROW",
        "t-block SAMPLE.FIRST @ . t-block SAMPLE.MISSED @ . t-block SAMPLE.FRAMES @ .",
        "t-block SAMPLE.UTC? @ . t-block SAMPLE.UTC-FRAME @ . t-block SAMPLE.ERROR-NS @ .",
        "t-data 4 10 t-stream t-block SAMPLE-PUBLISH . t-stream SAMPLE.NEXT @ .",
        "t-data 3 12 t-stream t-block SAMPLE-PUBLISH . t-block SAMPLE.FIRST @ .",
        "t-data 4 -1 t-stream t-block SAMPLE-PUBLISH .",
        "20 t-stream SAMPLE-RESET t-data 4 20 t-stream t-block SAMPLE-PUBLISH THROW",
        "t-block SAMPLE.MISSED @ . t-block SAMPLE.UTC? @ .",
    ], [9, 7, 3, -1, 80, 90, -24, 12, -24, 9, -24, 0, 0])


def test_packet_backpressure_size_retry_and_close(guest):
    check(guest, [
        "6 2 t-port 2 FRAME-PORT-BYTES FRAME-PORT-INIT THROW",
        *install("t-data", b"onelonger"),
        "t-data 3 4 23 1001 t-f1 FRAME-INIT THROW",
        "t-data 3 + 6 6 24 1002 t-f2 FRAME-INIT THROW",
        "0 0 7 25 1003 t-f3 FRAME-INIT THROW",
        "140 17 t-f2 FRAME-SAMPLE!",
        "0 t-port FRAME-TAKE . . .",
        "t-f1 t-port FRAME-OFFER . t-f2 t-port FRAME-OFFER .",
        "t-f3 t-port FRAME-OFFER . t-port FRAME-CLOSE",
        "t-out 2 85 FILL t-out 2 t-port FRAME-RECV . . . t-out C@ .",
        "t-out 3 t-port FRAME-RECV . . t-f1 = . t-out C@ .",
        "9 t-port FRAME-TAKE . . t-f2 = .",
        "t-f2 FRAME.PORT @ . t-f2 FRAME.SOURCE @ . t-f2 FRAME.ARRIVAL-NS @ .",
        "t-f2 FRAME.SAMPLED? @ . t-f2 FRAME.SAMPLE-INDEX @ . t-f2 FRAME.SAMPLE-CLOCK @ .",
        "9 t-port FRAME-TAKE . . . t-f1 t-port FRAME-OFFER .",
    ], [1, 0, 0, 0, 0, 1, 3, 3, 0, 85, 0, 3, -1, ord("o"),
        0, 6, -1, 6, 24, 1002, -1, 140, 17, 2, 0, 0, 2])


def test_seek_vfs_and_interleaved_independent_raw_source(guest):
    wav = wave()
    check(guest, [
        *install("t-file", wav), *install("t-data", PCM[::-1]),
        ": t-make-file ( vfs -- )",
        '  >R S" /recording.wav" R@ VFS-CREATE 0<> t-yes',
        '  S" /recording.wav" VFS-FF-WRITE R> VFS-OPEN? THROW',
        f"  DUP t-file {len(wav)} ROT VFS-WRITE-EXACT THROW VFS-CLOSE? THROW ;",
        "t-ram-vfs CONSTANT t-vfs t-vfs t-make-file",
        'S" /recording.wav" t-vfs t-vsrc MEDSRC-VFS-OPEN THROW',
        "t-vsrc 99 t-reader WAV-SOURCE-OPEN THROW",
        f"t-data {len(PCM)} t-other-src MEDSRC-MEMORY",
        "t-other-src SAMPLE-S16LE 1 SAMPLE-REAL 11025 5 t-other PCM-SOURCE-OPEN THROW",
        "t-out 1 t-block t-reader WAV-SOURCE-READ . . t-reader SAMPLE.NEXT @ .",
        "5 t-reader WAV-SOURCE-SEEK THROW t-out 2 t-read . t-out W@ .",
        "t-out 3 t-block t-other WAV-SOURCE-READ THROW . t-out W@ .",
        "t-block SAMPLE.CLOCK @ . t-block SAMPLE.FIRST @ .",
        "90 t-reader WAV-SOURCE-SEEK . t-reader SAMPLE.NEXT @ .",
        "0 t-reader WAV-SOURCE-SEEK THROW t-out 18 t-read .",
        *[f"t-out {i} + C@ ." for i in range(len(PCM))],
        "t-other SAMPLE.NEXT @ . t-other-src MEDSRC-RELEASE",
        "t-vsrc MEDSRC-RELEASE t-vfs VFS-DESTROY",
    ], [-18, 0, 0, 1, 30001, 1, int.from_bytes(PCM[::-1][:2], "little"),
        5, 0, -24, 6, 9, *PCM, 1])


def test_failed_source_read_preserves_block_and_position(guest):
    check(guest, [
        "VARIABLE t-io-error",
        ": t-read-device t-io-error @ IF 2DROP 2DROP -93 ELSE + -ROT MOVE 0 THEN ;",
        *install("t-data", PCM),
        f"{len(PCM)} ' t-read-device 0 t-data t-src MEDSRC-INIT",
        "t-src SAMPLE-S16LE 1 SAMPLE-REAL 48000 37 t-reader PCM-SOURCE-OPEN THROW",
        "0 t-io-error ! t-out 2 t-read . -1 t-io-error !",
        "t-out 8 t-block t-reader WAV-SOURCE-READ . .",
        "t-reader SAMPLE.NEXT @ . t-block SAMPLE.FIRST @ . t-block SAMPLE.BYTES @ .",
        "0 t-io-error ! t-out 4 t-read . t-out W@ .",
    ], [1, -93, 0, 1, 0, 2, 2, 65535])


def test_one_minute_in_3840_bytes_from_a_day_of_audio(guest):
    # One day of this format is 8,294,400,000 bytes. The guest source
    # exposes it by offset and refuses every request larger than the window.
    check(guest, [
        "VARIABLE t-transferred VARIABLE t-largest",
        ": t-constant-pcm ( dest bytes offset ctx -- ior )",
        "  2DROP DUP 3840 > IF 2DROP -71 EXIT THEN",
        "  DUP t-largest @ MAX t-largest ! DUP t-transferred +! 85 FILL 0 ;",
        "0 t-transferred ! 0 t-largest !",
        "8294400000 ' t-constant-pcm 0 0 t-src MEDSRC-INIT",
        "t-src SAMPLE-S16LE 1 SAMPLE-REAL 48000 6 t-reader PCM-SOURCE-OPEN THROW",
        ": t-windows 0 DO t-window 3840 t-read 1920 = t-yes",
        "  t-block SAMPLE.FIRST @ t-transferred @ 2 / 1920 - = t-yes",
        "  t-window 3838 + W@ 21845 = t-yes LOOP ;",
    ])
    for _ in range(15):
        check(guest, ["100 t-windows"])
    check(guest, [
        "t-transferred @ . t-largest @ . t-reader SAMPLE.NEXT @ .",
        "t-reader WAV-FRAMES@ 1- t-reader WAV-SOURCE-SEEK THROW",
        "t-window 3840 t-read . t-block SAMPLE.FIRST @ . t-window 3840 t-read .",
    ], [5760000, 3840, 2880000, 1, 4147199999, 0])


def test_frame_check_on_a_stalled_byte_port(guest):
    body = bytes.fromhex("82 a0 a4 a6 40 40 60 9c 60 86 82 98 98 63 03 f0") + b"Hello"
    lines = [
        *install("t-data", body), f"t-data {len(body)} X25-FCS t-data {len(body)} + X25-FCS!",
        "t-ring1 1 t-e1 NMD-ENDPOINT-INIT THROW t-ring2 1 t-e2 NMD-ENDPOINT-INIT THROW",
        "t-e1 t-e2 NMD-PAIR THROW t-e1 t-p1 NMD-BIND THROW t-e2 t-p2 NMD-BIND THROW",
        "t-p1 NIO-OPEN THROW t-p2 NIO-OPEN THROW",
        "BITS-LSB-FIRST t-wbits BITS-INIT BITS-LSB-FIRST t-rbits BITS-INIT",
        ": t-pack-bit ( octet bit-index -- ) RSHIFT 1 AND t-wbits BITW-PUT t-yes ;",
        ": t-pack ( octet -- ) 3 0 DO DUP I t-pack-bit LOOP",
        "  8 3 DO DUP I t-pack-bit LOOP DROP ;",
        ": t-send-packed t-wbits BITW-PEEK 8 = t-yes t-window C!",
        "  t-window 1 t-p1 NIO-SEND THROW DUP IF t-wbits BITW-ACK THEN ;",
        ": t-unpack t-window 4 t-p2 NIO-RECV THROW 1 = t-yes",
        "  t-window C@ 8 t-rbits BITR-FEED t-yes",
        "  0 8 0 DO t-rbits BITR-NEXT t-yes I LSHIFT OR LOOP ;",
        "t-out 1 t-p2 NIO-RECV . .",
        # A short write fills the transport. The second octet stays in the
        # writer across a failed send, then the consumer drains the first.
        f"t-data {len(body)+2} t-p1 NIO-SEND THROW .",
        "t-data 1+ C@ t-pack t-send-packed . t-wbits BITS-COUNT@ .",
        "t-unpack t-out C! t-send-packed . t-unpack t-out 1+ C!",
        f": t-rest {len(body)+2} 2 DO t-data I + C@ t-pack t-send-packed 1 = t-yes",
        "  t-unpack t-out I + C! LOOP ; t-rest",
        f"t-out {len(body)+2} X25-FRAME? .",
        "6 2 t-port 2 FRAME-PORT-BYTES FRAME-PORT-INIT THROW",
        f"t-out {len(body)} 4 23 1005 t-f1 FRAME-INIT THROW t-f1 t-port FRAME-OFFER THROW",
        "t-window 256 t-port FRAME-RECV THROW . t-f1 = .",
        *[f"t-window {i} + C@ ." for i in range(len(body))],
        "t-p1 NIO-CLOSE t-window 1 t-p2 NIO-RECV . .",
        "t-p2 NIO-CANCEL . t-window 1 t-p2 NIO-RECV . .",
        "t-e1 t-e2 NMD-PAIR-FINI THROW",
    ]
    check(guest, lines, [0, 0, 1, 0, 8, 1, -1, len(body), -1, *body, 1, 0, 3, 3, 0])


@pytest.mark.parametrize("bits,samples", [
    (8, b"\x00\x80\xff"),
    (16, struct.pack("<3h", -32768, 0, 32767)),
    (24, bytes.fromhex("00 00 80 00 00 00 ff ff 7f")),
    (32, struct.pack("<3i", -(2**31), 0, 2**31 - 1)),
])
def test_bounded_integer_replay_and_existing_float_codec(guest, bits, samples):
    wav = wave(samples, bits=bits)
    check(guest, [
        *install("t-file", wav), f"t-file {len(wav)} t-src MEDSRC-MEMORY",
        "t-src 8 t-reader WAV-SOURCE-OPEN THROW t-out 64 t-read .",
        *[f"t-out {i} + C@ ." for i in range(len(samples))],
        f"t-file {len(wav)} WAV-DECODE DUP 0<> t-yes",
        "0 OVER PCM-FRAME@ . 1 OVER PCM-FRAME@ . 2 OVER PCM-FRAME@ .",
        "DUP t-out 64 WAV-ENCODE . PCM-FREE t-out 50 WAV-INFO . . . .",
        "t-out 44 + W@ . t-out 46 + W@ . t-out 48 + W@ .",
    ], [3, *samples, 0xbc00, 0, 0x3c00, 50, 3, 1, 16, 48000, 0x8000, 0, 0x7fff])


def malformed_waves():
    valid = wave()
    yield "truncated", valid[:-1]
    for name, offset, fmt, value in [
        ("riff-magic", 0, "4s", b"RIFX"), ("form", 8, "4s", b"AVI "),
        ("riff-size", 4, "I", 0xffffffff), ("chunk-boundary", 16, "I", 0xfffffff0),
        ("short-fmt", 28, "I", 12), ("compressed", 32, "H", 3),
        ("zero-channels", 34, "H", 0), ("zero-rate", 36, "I", 0),
        ("byte-rate", 40, "I", 1), ("alignment", 44, "H", 1),
        ("noninteger-encoding", 46, "H", 272), ("partial-frame", 52, "I", 17),
        ("missing-format", 24, "4s", b"JUNK"), ("missing-data", 48, "4s", b"INFO"),
    ]:
        changed = bytearray(valid)
        struct.pack_into("<" + fmt, changed, offset, value)
        yield name, changed
    for name, extra in [("duplicate-data", chunk(b"data", PCM)),
                        ("duplicate-format", valid[24:48]), ("trailing-fragment", b"ab")]:
        result = bytearray(valid + extra)
        struct.pack_into("<I", result, 4, len(result) - 8)
        yield name, result


@pytest.mark.parametrize("name,wav", list(malformed_waves()), ids=lambda x: x if isinstance(x, str) else "")
def test_malformed_recording_is_unreadable(guest, name, wav):
    check(guest, [
        *install("t-file", wav), f"t-file {len(wav)} t-src MEDSRC-MEMORY",
        "t-src 0 t-reader WAV-SOURCE-OPEN . t-out 2 t-block t-reader WAV-SOURCE-READ . .",
        f"t-file {len(wav)} WAV-INFO .",
    ], [-24, -24, 0, 0])


def test_raw_layout_bounds_and_empty_recording(guest):
    empty = wave(b"")
    check(guest, [
        *install("t-file", empty), f"t-file {len(empty)} t-src MEDSRC-MEMORY",
        "t-src 1 t-reader WAV-SOURCE-OPEN THROW t-out 0 t-read .",
        f"t-file {len(empty)} WAV-INFO .",
        "SAMPLE-S16LE 1 SAMPLE-IQ SAMPLE-STRIDE . 99 2 SAMPLE-REAL SAMPLE-STRIDE .",
        "SAMPLE-S32LE 0x4000000000000000 SAMPLE-REAL SAMPLE-STRIDE .",
        "t-data 5 t-src MEDSRC-MEMORY",
        "t-src SAMPLE-FP16LE 2 SAMPLE-IQ 48000 5 t-reader PCM-SOURCE-OPEN .",
        "t-data 4 t-src MEDSRC-MEMORY",
        "t-src SAMPLE-FP16LE 2 SAMPLE-IQ 48000 5 t-reader PCM-SOURCE-OPEN THROW",
        "t-out 4 t-read . t-block SAMPLE.ENCODING @ . t-block SAMPLE.LAYOUT @ .",
        "t-block SAMPLE.CHANNELS @ .",
    ], [0, 0, 0, 0, 0, -24, 1, 272, 1, 2])


def test_invalid_buffers_and_queue_geometry_are_retryable(guest):
    check(guest, [
        "SAMPLE-S16LE 1 SAMPLE-REAL 48000 5 t-stream SAMPLE-INIT THROW",
        "t-block 4 0 t-stream t-block SAMPLE-PUBLISH .",
        "t-data 4 0 t-stream t-stream SAMPLE-PUBLISH . t-stream SAMPLE.NEXT @ .",
        "t-data 4 t-src MEDSRC-MEMORY",
        "t-src SAMPLE-S16LE 1 SAMPLE-REAL 48000 5 t-reader PCM-SOURCE-OPEN THROW",
        "t-reader 8 t-block t-reader WAV-SOURCE-READ . .",
        "t-block 8 t-block t-reader WAV-SOURCE-READ . . t-reader SAMPLE.NEXT @ .",
        "0 FRAME-PORT-BYTES . -1 FRAME-PORT-BYTES . 0x4000000000000000 FRAME-PORT-BYTES .",
        "6 2 t-port 2 FRAME-PORT-BYTES 1- FRAME-PORT-INIT .",
        "8 2 t-port 2 FRAME-PORT-BYTES FRAME-PORT-INIT .",
        "6 2 t-port 2 FRAME-PORT-BYTES FRAME-PORT-INIT THROW",
        "0 t-port FRAME-OFFER . t-f1 1 2 3 4 t-f1 FRAME-INIT .",
        "0 0 2 3 4 t-f1 FRAME-INIT THROW t-f1 t-port FRAME-OFFER THROW",
        "0 0 t-port FRAME-RECV . . t-f1 = . t-port CHAN-COUNT .",
    ], [-24, -24, 0, -24, 0, -24, 0, 0, 0, 0, 0, -24, -24, -24, -24, 0, 0, -1, 0])


@pytest.mark.parametrize("msb", [False, True])
@pytest.mark.parametrize("parts", [(8,), (1,) * 8, (3, 1, 4)])
def test_partial_final_octets_in_both_orders(guest, parts, msb):
    bits = [1, 0, 1, 1, 0, 1, 0, 0]
    lines = [f"{int(msb)} t-rbits BITS-INIT"]
    pos = 0
    for count in parts:
        value = sum(bit << (7-i if msb else i) for i, bit in enumerate(bits[pos:pos+count]))
        lines += [f"{value} {count} t-rbits BITR-FEED t-yes"]
        lines += ["t-rbits BITR-NEXT t-yes ." for _ in range(count)]
        pos += count
    lines += ["t-rbits BITR-NEXT . ."]
    check(guest, lines, [*bits, 0, 0])


def test_signed_pcm_rounds_at_every_binary16_exponent(guest):
    # Python's IEEE binary16 packer receives the exact normalized value in
    # binary64. Probe both sides of even and odd midpoints and of carries.
    magnitudes = {0, 1, 63, 64, 65, 127, 128, 129, 0x7fffffff, 0x80000000}
    for shift in range(7, 22):
        for mantissa in (1023, 1024, 1025, 2046, 2047):
            midpoint = (mantissa << shift) + (1 << (shift-1))
            magnitudes.update(midpoint+d for d in (-1, 0, 1))
    values = sorted({sign*n for n in magnitudes for sign in (-1, 1)
                     if -(1 << 31) <= sign*n < (1 << 31)})
    for start in range(0, len(values), 64):
        selection = values[start:start+64]
        expected = [int.from_bytes(struct.pack("<e", n / 2**31), "little") for n in selection]
        check(guest, [f"{n} PCM-S32>FP16 ." for n in selection], expected)


def test_stalled_port_and_failed_size_callback_keep_the_first_frame(guest):
    check(guest, [
        aligned("t-small-port", "1 FRAME-PORT-BYTES"),
        "6 1 t-small-port 1 FRAME-PORT-BYTES FRAME-PORT-INIT THROW",
        "6 2 t-port 2 FRAME-PORT-BYTES FRAME-PORT-INIT THROW",
        "t-data 3 0 11 55 t-f1 FRAME-INIT THROW t-f1 t-small-port FRAME-OFFER THROW",
        "t-data 3 + 2 1 12 56 t-f2 FRAME-INIT THROW",
        "t-f2 t-small-port FRAME-OFFER . t-f2 t-port FRAME-OFFER THROW",
        "2 t-port FRAME-TAKE THROW . t-f2 = .",
        ": t-bad-size DROP -91 THROW ;",
        ": t-bad-take 9 ['] t-bad-size t-small-port CHAN-TAKE-FIT DROP 2DROP ;",
        "' t-bad-take CATCH . t-small-port CHAN-COUNT .",
        "3 t-small-port FRAME-TAKE THROW . t-f1 = . t-small-port CHAN-COUNT .",
        "t-small-port FRAME-CLOSE t-port FRAME-CLOSE",
    ], [1, 2, -1, -91, 1, 3, -1, 0])
